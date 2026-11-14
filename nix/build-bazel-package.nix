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
#
# Everything Bazel would download comes from a repository cache made of
# one fetchurl per file, so an update only fetches what changed.
{
  lib,
  stdenv,
  bazel_8,
  bazelRepositoryCache,
  bazel-buildtools,
  bubblewrap,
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
      overrides =
        map (name: "--override_module=${name}=${emptyModule name}") unusedModules
        ++ map (module: "--override_module=${module.moduleName}=${module}") modules
        ++ lib.mapAttrsToList (name: path: "--override_repository=${name}=${path}") (
          lib.genAttrs unusedRepositories (_: emptyRepository) // repositoryOverrides
        );
      # The bash of nixpkgs sets PATH to /no-such-path when it is unset,
      # where others fall back to /bin and /usr/bin. Actions without an environment
      # count on that.
      shell = runCommand "bazel-shell" { } ''
        mkdir -p $out/bin
        for name in bash sh; do
          cat > $out/bin/$name <<'EOF'
        #!${lib.getExe bash}
        if [ "$PATH" = /no-such-path ]; then export PATH=/bin:/usr/bin; fi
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
      emptyRepository = runCommand "bazel-repo-empty" { } ''
        mkdir $out
        touch $out/REPO.bazel
      '';

      flags = lib.escapeShellArgs (overrides ++ finalAttrs.bazelFlags ++ finalAttrs.bazelTargets);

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
        PYTHONPATH=${../.} BUILDOZER=${lib.getExe' bazel-buildtools "buildozer"} \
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
          # Rule sets and their launcher scripts start with #!/usr/bin/env
          # or #!/bin/bash, and projects that fix PATH for actions set it to
          # /bin:/usr/bin. The sandbox of Nix has neither, so Bazel runs in
          # a root directory where both hold the usual tools.
          ${lib.getExe bubblewrap} \
            --ro-bind /nix /nix \
            --bind "$NIX_BUILD_TOP" "$NIX_BUILD_TOP" \
            --dev-bind /dev /dev \
            --bind /proc /proc \
            --ro-bind /etc /etc \
            --dir /tmp \
            --ro-bind ${tools}/bin /bin \
            --ro-bind ${tools}/bin /usr/bin \
            --chdir "$PWD" \
            --die-with-parent \
            bazel --output_user_root=$NIX_BUILD_TOP/bazel build \
            --repository_cache=$NIX_BUILD_TOP/repository-cache \
            --lockfile_mode=error \
            "''${bazelArgs[@]}" \
            ${flags}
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
          trap 'status=$?; chmod -R u+w "$work"; if [ $status = 0 ]; then rm -rf "$work"; else echo "kept $work" >&2; fi' EXIT
          ${setup}
          rm -f MODULE.bazel.lock
          ${lib.concatStrings (
            lib.mapAttrsToList (name: value: "export ${name}=${lib.escapeShellArg value}\n") recordEnv
          )}
          bazel --output_user_root=$work/bazel build \
            --repository_cache=$work/cache \
            --lockfile_mode=update \
            --nobuild \
            --experimental_workspace_rules_log_file=$work/rules.log \
            "''${bazelArgs[@]}" \
            ${flags}
          bazel --output_user_root=$work/bazel shutdown
          PYTHONPATH=${../.} ${lib.getExe python3} -m bazel_nix.record \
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
