# Build Bazel targets in the sandbox, with no network access.
#
# Takes what stdenv.mkDerivation takes, and:
#
#   bazelTargets   labels to build
#   bazelFlags     further options of `bazel build`
#   bazelLock      directory holding bazel-nix.lock.json and MODULE.bazel.lock.
#                  `nix run .#<package>.record -- <directory>` writes both.
#   systemModules  name of a Bazel module -> stand-in from bazelModules or
#                  mkBazelModule, which Bazel uses in its place.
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
#   linkAsNeeded   whether results only depend on the libraries of
#                  stand-ins that they take symbols from. Off for
#                  projects whose libraries count on finding symbols in
#                  what another one of them depends on.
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
#   extraUnusedModules
#                  names of modules to leave empty besides the ones the
#                  recording finds: those that are fetched, give the
#                  build nothing and escape detection, such as rule sets
#                  that only register a toolchain. An empty module saves
#                  fetching it and what it registers. The recording
#                  lists all of them as unusedModules in
#                  bazel-nix.lock.json.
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
  patchelf,
  bazelRepositoryCache,
  bazelNixTooling,
  buildEnv,
  which,
  unzip,
  zip,
  bash,
  runCommand,
  writeShellScriptBin,
  writeText,
}:
lib.extendMkDerivation {
  constructDrv = stdenv.mkDerivation;

  excludeDrvArgNames = [
    "bazelLock"
    "systemModules"
    "extraUnusedModules"
    "repositoryOverrides"
    "unusedRepositories"
    "dropExtensions"
    "dropToolchains"
    "recordedFiles"
    "recordEnv"
    "toolPackages"
    "usedModules"
    "fixFetched"
    "linkAsNeeded"
  ];

  extendDrvArgs =
    finalAttrs:
    {
      bazelLock,
      bazelTargets,
      bazelFlags ? [ ],
      systemModules ? { },
      linkAsNeeded ? true,
      repositoryOverrides ? { },
      unusedRepositories ? [ ],
      dropExtensions ? [ ],
      dropToolchains ? [ ],
      recordedFiles ? [ ],
      recordEnv ? { },
      toolPackages ? [ ],
      usedModules ? [ ],
      fixFetched ? "",
      extraUnusedModules ? [ ],
      bazel ? bazel_8,
      ...
    }@args:
    let
      lockFile = bazelLock + "/MODULE.bazel.lock";
      # Written by the recording. Before the first one there is nothing
      # to fetch and nothing known to be unused.
      recordedFile = bazelLock + "/bazel-nix.lock.json";
      recorded =
        if builtins.pathExists recordedFile then
          lib.importJSON recordedFile
        else
          {
            downloads = [ ];
            moduleVersions = { };
            unusedModules = extraUnusedModules;
          };
      cache = bazelRepositoryCache recorded.downloads;

      # Stand-ins bring the stand-ins their headers need. One that the
      # project names stands for its module everywhere, also where
      # another stand-in asks for the ready-made one.
      modules =
        assert lib.assertMsg (lib.all (name: systemModules.${name}.moduleName == name) (
          lib.attrNames systemModules
        )) "systemModules: every name has to be the one of the Bazel module its stand-in replaces";
        map (item: item.module) (
          builtins.genericClosure {
            startSet = map toItem (lib.attrValues systemModules);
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
          cp ${writeText "MODULE.bazel" "module(name = ${builtins.toJSON name})\n"} $out/MODULE.bazel
          touch $out/BUILD.bazel
        '';
      overrides =
        map (name: "--override_module=${name}=${emptyModule name}") recorded.unusedModules
        ++ fixedOverrides;
      fixedOverrides =
        map (module: "--override_module=${module.moduleName}=${module}") modules
        ++ lib.mapAttrsToList (name: path: "--override_repository=${name}=${path}") (
          lib.genAttrs unusedRepositories (_: emptyRepository) // repositoryOverrides
        );
      run = command: "${lib.getExe bazelNixTooling} ${command}";
      # Programs that scripts of rule sets expect on any system.
      toolList = [
        which
        unzip
        zip
      ]
      ++ stdenv.initialPath
      ++ toolPackages;
      toolPath = lib.makeBinPath toolList;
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
        paths = [ shell ] ++ toolList;
        pathsToLink = [ "/bin" ];
      };
      fixFetchedScript = writeText "fix-fetched" ''
        bazelShell=${shell}/bin/bash
        ${fixFetched}
      '';
      emptyRepository = runCommand "bazel-repo-empty" { } ''
        mkdir $out
        touch $out/REPO.bazel
      '';

      flags = lib.escapeShellArgs (
        overrides
        # Stand-ins offer every library of their package. The toolchain
        # that Bazel configures turns --as-needed off, and puts these
        # options behind that.
        ++ lib.optional (systemModules != { } && linkAsNeeded) "--repo_env=BAZEL_LINKOPTS=-Wl,--as-needed"
        ++ finalAttrs.bazelFlags
        ++ finalAttrs.bazelTargets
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

      nativeBuildInputs = (args.nativeBuildInputs or [ ]) ++ [
        bazel
      ];

      # A configure script beside Bazel files is not for this build.
      dontConfigure = args.dontConfigure or true;

      # Rules that link by themselves can lose the options of stand-ins,
      # the search path of their libraries among them. The fixup phase
      # removes the directories a file has no use for.
      preFixup =
        (args.preFixup or "")
        + lib.optionalString (modules != [ ]) ''
          for output in $(getAllOutputNames); do
            find "''${!output}" -type f -print0 | while IFS= read -r -d "" file; do
              if isELF "$file" && patchelf --print-needed "$file" > /dev/null 2>&1; then
                patchelf --add-rpath ${lib.makeLibraryPath (lib.catAttrs "package" modules)} "$file"
              fi
            done
          done
        '';

      # The Bazel of nixpkgs refuses to run for another version.
      postPatch = ''
        rm -f .bazelversion
      ''
      + lib.optionalString (dropExtensions != [ ] || dropToolchains != [ ]) ''
        ${run "edit"} ${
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
          ${lib.optionalString (recorded.moduleVersions != { }) ''
            ${run "edit"} --pin-versions ${writeText "module-versions.json" (builtins.toJSON recorded.moduleVersions)}
          ''}
          # Actions that name no shell get the one that knows the tools.
          PATH=${shell}/bin:$PATH
          bazelArgs+=(
            --repository_cache=$NIX_BUILD_TOP/repository-cache
            --lockfile_mode=error
            # Bazel 9 would keep repositories in a cache of their own and
            # replace the ones that were changed there.
            --repo_contents_cache=
          )
          ${run "build"} \
            --output-user-root "$NIX_BUILD_TOP/bazel" --tools ${tools} \
            ${lib.optionalString (fixFetched != "") "--fix-fetched ${fixFetchedScript}"} \
            -- "''${bazelArgs[@]}" ${flags}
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
          fresh=()
          if [ "''${1:-}" = --fresh ]; then
            fresh=(--fresh)
            shift
          fi
          if [ $# != 1 ]; then
            echo "usage: $0 [--fresh] <directory for bazel-nix.lock.json and MODULE.bazel.lock>" >&2
            echo "--fresh finds the unused modules anew, for when one of them came into use" >&2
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
          ${run "record"} \
            --work "$work" --output "$target" "''${fresh[@]}" \
            ${
              lib.escapeShellArgs (
                map (name: "--target=${name}") finalAttrs.bazelTargets
                ++ map (name: "--keep=${name}") usedModules
                ++ map (name: "--add=${name}") extraUnusedModules
                ++ map (name: "--file=${name}") recordedFiles
              )
            } \
            -- "''${bazelArgs[@]}" ${lib.escapeShellArgs (fixedOverrides ++ finalAttrs.bazelFlags)}
        '';
      };
    };
}
