# Build Bazel targets in the sandbox, with no network access.
#
# Takes what stdenv.mkDerivation takes, and:
#
#   bazelTargets   labels to build
#   bazelFlags     further options of `bazel build`
#   bazelLock      directory holding downloads.json and MODULE.bazel.lock.
#                  `nix run .#<package>.record -- <directory>` writes both.
#   systemModules  stand-ins from bazelModules or mkBazelModule. Bazel
#                  uses them in place of the modules of the same name.
#   repositoryOverrides
#                  canonical repository name -> directory, for the
#                  repositories that module extensions make, such as
#                  downloaded SDKs. bazelToolchainRepos has stand-ins.
#   recordedFiles  files of the source that the recording rewrites, such
#                  as the lockfile of crate_universe when the Rust
#                  version differs. Kept beside the lock and put back in
#                  the build.
#   toolPackages   packages whose programs actions find in /bin and
#                  /usr/bin, besides a shell and the tools of stdenv.
#   fixFetched     shell commands run in the directory of fetched
#                  repositories before anything is built, for what the
#                  rewriting of interpreter lines does not reach.
#                  $bazelShell is a bash that knows the usual tools.
#   recordEnv      environment variables for the recording only.
#   dropExtensions names that MODULE.bazel binds use_extension results
#                  to. Their tags and repositories are removed, so the
#                  extension is never evaluated and fetches nothing.
#   dropToolchains labels whose register_toolchains calls are removed.
#                  A registered toolchain is fetched even when another
#                  one is chosen.
#   unusedRepositories
#                  canonical names of repositories that are fetched and
#                  never read, to leave empty.
#   unusedModules  names of modules in the dependency graph that the build
#                  never loads from, such as rule sets for other
#                  languages. They become empty, which saves fetching them
#                  and the toolchains they register.
#                  The recording finds the ones that are never fetched
#                  by itself and lists them in unused-modules.json,
#                  with the ones named here that are in the graph.
#   usedModules    names of modules the recording must leave alone:
#                  ones that are never fetched and still matter, since
#                  an extension looks for them in the graph.
#
# Everything Bazel would download comes from a repository cache made of
# one fetchurl per file, so an update only fetches what changed.
{
  lib,
  stdenv,
  bazel_8,
  bazelRepositoryCache,
  bazel-buildtools,
  jq,
  buildEnv,
  which,
  unzip,
  zip,
  bash,
  python3,
  runCommand,
  writeShellScriptBin,
}:
lib.extendMkDerivation {
  constructDrv = stdenv.mkDerivation;

  excludeDrvArgNames = [
    "bazelLock"
    "systemModules"
    "unusedModules"
    "repositoryOverrides"
    "unusedRepositories"
    "dropExtensions"
    "dropToolchains"
    "recordedFiles"
    "recordEnv"
    "toolPackages"
    "usedModules"
    "fixFetched"
  ];

  extendDrvArgs =
    finalAttrs:
    {
      bazelLock,
      bazelTargets,
      bazelFlags ? [ ],
      systemModules ? [ ],
      repositoryOverrides ? { },
      unusedRepositories ? [ ],
      dropExtensions ? [ ],
      dropToolchains ? [ ],
      recordedFiles ? [ ],
      recordEnv ? { },
      toolPackages ? [ ],
      usedModules ? [ ],
      fixFetched ? "",
      unusedModules ? [ ],
      bazel ? bazel_8,
      ...
    }@args:
    let
      downloads = bazelLock + "/downloads.json";
      lockFile = bazelLock + "/MODULE.bazel.lock";
      recorded = builtins.pathExists downloads;
      cache = bazelRepositoryCache (
        if recorded then downloads else builtins.toFile "downloads.json" "[]"
      );

      # Stand-ins bring the stand-ins their headers need.
      modules = map (item: item.module) (
        builtins.genericClosure {
          startSet = map toItem systemModules;
          operator = item: map toItem item.module.moduleDeps;
        }
      );
      toItem = module: {
        key = module.moduleName;
        inherit module;
      };
      emptyModule =
        name:
        runCommand "bazel-module-${name}-empty" { } ''
          mkdir $out
          echo 'module(name = "${name}")' > $out/MODULE.bazel
          touch $out/BUILD.bazel
        '';
      # Written by the recording: modules that the analysis never fetched.
      detectedFile = bazelLock + "/unused-modules.json";
      detected = lib.importJSON detectedFile;
      overrides =
        map (name: "--override_module=${name}=${emptyModule name}") (
          if builtins.pathExists detectedFile then detected else unusedModules
        )
        ++ fixedOverrides;
      fixedOverrides =
        map (module: "--override_module=${module.moduleName}=${module}") modules
        ++ lib.mapAttrsToList (name: path: "--override_repository=${name}=${path}") (
          lib.genAttrs unusedRepositories (_: emptyRepository) // repositoryOverrides
        );
      tooling = lib.fileset.toSource {
        root = ../.;
        fileset = ../bazel_nix;
      };
      # Programs that scripts of rule sets expect on any system.
      toolPath = lib.makeBinPath (
        stdenv.initialPath
        ++ [
          which
          unzip
          zip
        ]
        ++ toolPackages
      );
      # The bash of nixpkgs sets PATH to /no-such-path when it is unset,
      # where others fall back to /bin and /usr/bin. Actions without an
      # environment count on that.
      shell = runCommand "bazel-shell" { } ''
        mkdir -p $out/bin
        for name in bash sh; do
          cat > $out/bin/$name <<'EOF'
        #!${lib.getExe bash}
        if [ "$PATH" = /no-such-path ]; then export PATH=${toolPath}; fi
        exec -a "$0" ${lib.getExe bash} "$@"
        EOF
          chmod +x $out/bin/$name
        done
      '';
      tools = buildEnv {
        name = "bazel-tools";
        ignoreCollisions = true;
        paths = [
          shell
          which
          unzip
          zip
        ]
        ++ stdenv.initialPath
        ++ toolPackages;
        pathsToLink = [ "/bin" ];
      };
      # Scripts and launcher templates of fetched rule sets start with
      # #!/usr/bin/env bash or #!/bin/bash, which the sandbox of Nix lacks.
      # Bazel is patched in nixpkgs for the ones it ships. This does the
      # same to everything it fetched. Starlark files are left alone:
      # the lockfile holds hashes of the ones module extensions load.
      # So are patches, which other repositories are fetched with.
      fixInterpreters = ''
        fixes=(-e 's|#!/bin/\(ba\)\?sh\b|#!${tools}/bin/bash|g')
        for name in bash sh python3 python perl; do
          if [ -e ${tools}/bin/$name ]; then
            fixes+=(-e "s|#!/usr/bin/env $name\b|#!${tools}/bin/$name|g")
          fi
        done
        (grep -rlI --null --exclude='*.bzl' --exclude='*.patch' --exclude='*.diff' -e '#!/usr/bin/env ' -e '#!/bin/sh' -e '#!/bin/bash' \
          "$NIX_BUILD_TOP"/bazel/*/external || true) | xargs -0 -r sed -i "''${fixes[@]}"
      '';
      emptyRepository = runCommand "bazel-repo-empty" { } ''
        mkdir $out
        touch $out/REPO.bazel
      '';

      flags = lib.escapeShellArgs (overrides ++ finalAttrs.bazelFlags ++ finalAttrs.bazelTargets);
      recordFlags = lib.escapeShellArgs (
        fixedOverrides ++ finalAttrs.bazelFlags ++ finalAttrs.bazelTargets
      );

      # The compiler wrapper of nixpkgs finds the build inputs through
      # its NIX_ variables, and Bazel hands actions an empty environment
      # otherwise.
      setup = ''
        export HOME=$NIX_BUILD_TOP/home USER=nix
        mkdir -p $HOME
        bazelArgs=(--curses=no "--jobs=$NIX_BUILD_CORES")
        for name in ''${!NIX_@}; do
          bazelArgs+=("--action_env=$name" "--host_action_env=$name")
        done
      '';

      # The environment of the build before any of it ran, the way
      # `nix develop` gets at it.
      environment = finalAttrs.finalPackage.overrideAttrs (old: {
        name = "${old.pname}-environment";
        # Recording must not wait for the downloads of the last recording.
        buildPhase = null;
        builder = lib.getExe bash;
        args = [
          "-c"
          "export -p > $out"
        ];
        outputs = [ "out" ];
      });
    in
    {
      inherit bazelTargets bazelFlags;

      nativeBuildInputs = (args.nativeBuildInputs or [ ]) ++ [ bazel ];

      # The Bazel of nixpkgs refuses to run for another version.
      postPatch = ''
        rm -f .bazelversion
      ''
      + lib.optionalString (dropExtensions != [ ] || dropToolchains != [ ]) ''
        PYTHONPATH=${tooling} BUILDOZER=${lib.getExe' bazel-buildtools "buildozer"} \
          ${lib.getExe python3} -m bazel_nix.edit ${
            lib.escapeShellArgs (
              lib.concatMap (name: [
                "--drop-extension"
                name
              ]) dropExtensions
              ++ lib.concatMap (label: [
                "--drop-toolchains"
                label
              ]) dropToolchains
            )
          }
      ''
      + (args.postPatch or "")
      + lib.optionalString (builtins.pathExists lockFile) ''
        cp ${lockFile} MODULE.bazel.lock
      ''
      + lib.concatMapStrings (
        file:
        lib.optionalString (builtins.pathExists (bazelLock + "/files/${file}")) ''
          cp ${bazelLock + "/files/${file}"} ${lib.escapeShellArg file}
        ''
      ) recordedFiles;

      buildPhase =
        args.buildPhase or ''
          runHook preBuild
          ${setup}
          # Bazel adds to its cache, so it gets a writable directory of links.
          cp -rs ${cache} $NIX_BUILD_TOP/repository-cache
          chmod -R u+w $NIX_BUILD_TOP/repository-cache
          # Actions that name no shell get the one that knows the tools.
          PATH=${shell}/bin:$PATH
          bazelArgs+=(
            --repository_cache=$NIX_BUILD_TOP/repository-cache
            --lockfile_mode=error
            # Bazel 9 would keep repositories in a cache of their own and
            # replace the ones that were changed there.
            --repo_contents_cache=
          )
          # Fetching happens during analysis, and what it brought is fixed
          # before the build runs any of it. A repository rule can run a
          # script of a repository fetched before it, which fails the
          # analysis. That script is fixed by then, so the analysis is
          # repeated as long as it gets further.
          fetched=-1
          while true; do
            if bazel --output_user_root=$NIX_BUILD_TOP/bazel build --nobuild "''${bazelArgs[@]}" ${flags}; then
              analysed=1
            else
              analysed=
            fi
            ${fixInterpreters}
            (
              cd "$NIX_BUILD_TOP"/bazel/*/external
              bazelShell=${shell}/bin/bash
              ${fixFetched}
            )
            if [ -n "$analysed" ]; then
              break
            fi
            now=$(ls "$NIX_BUILD_TOP"/bazel/*/external | wc -l)
            if [ "$now" = "$fetched" ]; then
              exit 1
            fi
            fetched=$now
            # The server remembers the failure.
            bazel --output_user_root=$NIX_BUILD_TOP/bazel shutdown
          done
          bazel --output_user_root=$NIX_BUILD_TOP/bazel build "''${bazelArgs[@]}" ${flags}
          runHook postBuild
        '';

      passthru = (args.passthru or { }) // {
        bazelCache = cache;
        bazelModules = modules;

        # Unpacks and patches the source like the build does, lets Bazel
        # analyse the targets with network access and an empty cache, and
        # writes down what it fetched. Bazel fetches nothing after analysis.
        record = writeShellScriptBin "record-${finalAttrs.pname}" ''
          set -euo pipefail
          if [ $# != 1 ]; then
            echo "usage: $0 <directory for downloads.json and MODULE.bazel.lock>" >&2
            exit 1
          fi
          target=$(realpath "$1")
          work=$(mktemp -d)
          cd "$work"
          set +u
          source ${environment}
          export NIX_BUILD_TOP=$work TMPDIR=$work TMP=$work TEMP=$work TEMPDIR=$work out=$work/out
          source $stdenv/setup
          phases="unpackPhase patchPhase" genericBuild
          # After the setup of stdenv, which has an exit trap of its own.
          trap 'status=$?; chmod -R u+w "$work"; if [ $status = 0 ] && [ -z "''${BAZEL_NIX_KEEP:-}" ]; then rm -rf "$work"; else echo "kept $work" >&2; fi' EXIT
          ${setup}
          ${lib.concatStrings (
            lib.mapAttrsToList (name: value: "export ${name}=${lib.escapeShellArg value}\n") recordEnv
          )}
          unused() {
            PYTHONPATH=${tooling} ${lib.getExe python3} -m bazel_nix.unused --list $work/unused-modules.json ${
              lib.concatMapStringsSep " " (name: "--keep ${lib.escapeShellArg name}") usedModules
            } ${lib.concatMapStringsSep " " (name: "--add ${lib.escapeShellArg name}") unusedModules} "$@"
          }
          # The list of the last recording is the starting point. Delete
          # it when a module on it came into use.
          if [ -e "$target/unused-modules.json" ]; then
            cp "$target/unused-modules.json" $work/unused-modules.json
            chmod u+w $work/unused-modules.json
          fi
          # Emptying the modules that were never fetched changes the
          # dependency graph, so this repeats until nothing is left to empty.
          unused > /dev/null
          rounds=0
          while true; do
            rounds=$((rounds + 1))
            rm -f MODULE.bazel.lock
            empty=()
            for name in $(${lib.getExe jq} -r '.[]' $work/unused-modules.json 2>/dev/null); do
              mkdir -p $work/empty/$name
              echo "module(name = \"$name\")" > $work/empty/$name/MODULE.bazel
              touch $work/empty/$name/BUILD.bazel
              empty+=("--override_module=$name=$work/empty/$name")
            done
            if bazel --output_user_root=$work/bazel build \
              --repository_cache=$work/cache \
              --lockfile_mode=update \
              --nobuild \
              --experimental_workspace_rules_log_file=$work/rules.log \
              "''${bazelArgs[@]}" "''${empty[@]}" \
              ${recordFlags} 2>&1 | tee $work/analysis.log; then
              if [ "$(unused --lockfile MODULE.bazel.lock --external $work/bazel/*/external)" = 0 ]; then
                if [ $rounds = 1 ]; then
                  break
                fi
                # The cache holds what earlier rounds fetched. The list of
                # downloads comes from a run that starts without it.
                bazel --output_user_root=$work/bazel shutdown
                chmod -R u+w $work/bazel
                rm -rf $work/bazel $work/cache
                rounds=0
              fi
            elif [ "$(unused --log $work/analysis.log)" = 0 ]; then
              exit 1
            fi
          done
          cp $work/unused-modules.json "$target/unused-modules.json"
          bazel --output_user_root=$work/bazel shutdown
          PYTHONPATH=${tooling} ${lib.getExe python3} -m bazel_nix.record \
            --lockfile MODULE.bazel.lock --cache $work/cache --rules-log $work/rules.log \
            --output "$target/downloads.json"
          cp MODULE.bazel.lock "$target/MODULE.bazel.lock"
          for file in ${lib.escapeShellArgs recordedFiles}; do
            mkdir -p "$(dirname "$target/files/$file")"
            cp "$file" "$target/files/$file"
          done
        '';
      };
    };
}
