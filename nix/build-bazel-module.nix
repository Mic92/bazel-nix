# Build Bazel targets in the sandbox, with no network access.
#
# Takes what stdenv.mkDerivation takes, and:
#
#   bazelTargets   labels to build
#   bazelFlags     further options of `bazel build`
#   bazelLock      directory holding bazel-nix.lock.json and MODULE.bazel.lock.
#                  `nix run .#<package>.record -- <directory>` writes both.
#   bazel          the Bazel to build with, Bazel 8 by default
#   systemModules  name of a Bazel module -> system module from
#                  bazelSystemModules or mkBazelSystemModule, which Bazel uses in
#                  its place.
#   linkAsNeeded   whether binaries and shared libraries only depend on
#                  the libraries of system modules they use. Off for
#                  projects with a library that relies on symbols
#                  another library links in.
#   modulePatches  name of a Bazel module -> patches for its source, for
#                  modules that Bazel fetches. Patches for a system
#                  module go to bazelSystemModules.override.
#   repositoryOverrides
#                  canonical repository name -> directory, for the
#                  repositories that module extensions create, such as
#                  downloaded SDKs. bazelToolchainRepos has replacements.
#   dropExtensions names that MODULE.bazel assigns use_extension results
#                  to. Their tags and repositories are removed, so the
#                  extension is never evaluated and fetches nothing.
#   dropToolchains labels whose register_toolchains calls are removed.
#                  A registered toolchain is fetched even when another
#                  one is chosen.
#   extraUnusedModules
#                  names of modules to leave empty in addition to the
#                  ones the recording finds, which misses modules that
#                  are fetched and only register a toolchain. The
#                  recording lists all of them as unusedModules in
#                  bazel-nix.lock.json.
#   usedModules    names of modules the recording must keep. It empties
#                  modules that are never fetched, and an extension may
#                  still look for one in the dependency graph.
#   toolPackages   packages whose programs fetched scripts and actions
#                  may run, in addition to a shell and stdenv's tools.
#   fixFetched     shell commands run in the directory of fetched
#                  repositories before the build, for what the rewriting
#                  of interpreter lines misses. $bazelShell is a bash
#                  with the tools on its PATH.
#   cargoDeps      results of rustPlatform.fetchCargoVendor for the
#                  Cargo.lock files that crate_universe reads. Their
#                  crates stay out of the lock.
#   recordedFiles  source files that the recording regenerates, such as
#                  crate_universe's lock file when the Rust version
#                  differs. Kept beside the lock and restored in the
#                  build.
#   recordEnv      environment variables for the recording only.
#
# Everything Bazel would download comes from a repository cache made of
# one fetchurl per file, so an update only fetches what changed.
{
  lib,
  stdenv,
  bazel_8,
  bazelRepositoryCache,
  bazelCrateCache,
  symlinkJoin,
  bazelNixTooling,
  buildEnv,
  which,
  cctools,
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
    "modulePatches"
    "dropExtensions"
    "dropToolchains"
    "recordedFiles"
    "cargoDeps"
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
      modulePatches ? { },
      dropExtensions ? [ ],
      dropToolchains ? [ ],
      recordedFiles ? [ ],
      recordEnv ? { },
      toolPackages ? [ ],
      usedModules ? [ ],
      fixFetched ? "",
      cargoDeps ? [ ],
      extraUnusedModules ? [ ],
      bazel ? bazel_8,
      ...
    }@args:
    let
      lockFile = bazelLock + "/MODULE.bazel.lock";
      # Written by the recording. Before the first one there is nothing
      # to fetch and nothing known to be unused.
      recordedFile = bazelLock + "/bazel-nix.lock.json";
      lock =
        if builtins.pathExists recordedFile then
          lib.importJSON recordedFile
        else
          {
            systems = { };
            downloads = [ ];
          };
      # A system without a recording takes that of another one, first
      # of the same kernel. Often it fetches the same files.
      system = stdenv.hostPlatform.system;
      recordedSystem =
        if lock.systems ? ${system} then
          system
        else
          lib.findFirst (name: lib.hasSuffix stdenv.hostPlatform.parsed.kernel.name name) (lib.head (
            lib.attrNames lock.systems ++ [ system ]
          )) (lib.attrNames lock.systems);
      recorded = {
        moduleVersions = { };
        unusedModules = extraUnusedModules;
        moduleLock = { };
      }
      // lock.systems.${recordedSystem} or { }
      // {
        downloads = lib.filter (
          file: lib.elem recordedSystem (file.systems or [ recordedSystem ])
        ) lock.downloads;
      };
      crates = bazelCrateCache cargoDeps;
      downloaded = bazelRepositoryCache recorded.downloads;
      cache =
        if cargoDeps == [ ] then
          downloaded
        else
          symlinkJoin {
            name = "bazel-repository-cache";
            paths = [
              downloaded
              crates
            ];
          };

      # System modules bring the ones their headers need. One that the
      # project names replaces its module everywhere, also where another
      # system module asks for the ready-made one.
      modules =
        assert lib.assertMsg (lib.all (name: systemModules.${name}.moduleName == name) (
          lib.attrNames systemModules
        )) "systemModules: every name has to be the name of the Bazel module that its value replaces";
        map (item: item.module) (
          builtins.genericClosure {
            startSet = map toItem (lib.attrValues systemModules);
            operator = item: map toItem item.module.moduleDeps;
          }
        );
      # System modules also replace repositories that projects define.
      libraryPackages = lib.catAttrs "package" (
        modules ++ lib.filter lib.isAttrs (lib.attrValues repositoryOverrides)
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
        ++ lib.mapAttrsToList (name: path: "--override_repository=${name}=${path}") (repositoryOverrides);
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
      # environment count on that, and genrules with a PATH of their own
      # still name programs like perl.
      shell = runCommand "bazel-shell" { } ''
        mkdir -p $out/bin
        for name in bash sh; do
          cat > $out/bin/$name <<'EOF'
        #!${lib.getExe bash}
        case "$PATH" in
          /no-such-path) export PATH=${toolPath} ;;
          *${toolPath}*) ;;
          *) export PATH=$PATH:${toolPath} ;;
        esac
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
      # Bazel takes patches for a module from a package of the project.
      patchPackage = "bazel-nix-patches";
      # Lets the toolchain that rules_cc configures stand in for the one
      # made for Xcode: with Objective-C, and with the SDK of nixpkgs.
      fetchedPatches = lib.zipAttrsWith (_: lib.concatLists) [
        (lib.optionalAttrs stdenv.hostPlatform.isDarwin { rules_cc = [ ./rules_cc-darwin.patch ]; })
        modulePatches
      ];
      patchLabels = lib.mapAttrs (
        name: patches:
        assert lib.assertMsg (
          !systemModules ? ${name}
        ) "modulePatches.${name}: patches for a system module go to bazelSystemModules.override";
        lib.imap0 (index: _: "//${patchPackage}:${name}-${toString index}.patch") patches
      ) fetchedPatches;

      # What the recording analyses with as well.
      toolchainFlags =
        # System modules offer every library of their package. The toolchain
        # that Bazel configures turns --as-needed off, and puts these
        # options behind that.
        lib.optional (systemModules != { } && linkAsNeeded)
          "--repo_env=BAZEL_LINKOPTS=-Wl,${
            if stdenv.hostPlatform.isDarwin then "-dead_strip_dylibs" else "--as-needed"
          }"
        # Bazel would target macOS 11, older than the libraries of nixpkgs.
        ++ lib.optionals stdenv.hostPlatform.isDarwin [
          "--macos_minimum_os=${stdenv.hostPlatform.darwinMinVersion}"
          "--host_macos_minimum_os=${stdenv.hostPlatform.darwinMinVersion}"
          # The toolchain for the compiler of nixpkgs is the one rules_cc
          # configures. With Bazel 9 it only does so on request, and
          # apple_support would add one for Xcode that Bazel prefers.
          "--repo_env=BAZEL_USE_LEGACY_MACOS_TOOLCHAIN=1"
          "--repo_env=BAZEL_USE_CPP_ONLY_TOOLCHAIN=1"
          # That toolchain's list of system headers misses some on macOS,
          # so the check for undeclared dependencies cannot pass.
          "--features=-layering_check"
          "--host_features=-layering_check"
        ];

      flags = lib.escapeShellArgs (
        overrides ++ toolchainFlags ++ finalAttrs.bazelFlags ++ finalAttrs.bazelTargets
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

      nativeBuildInputs =
        (args.nativeBuildInputs or [ ])
        ++ [
          bazel
        ]
        # The toolchain Bazel configures on macOS archives with libtool.
        ++ lib.optional stdenv.hostPlatform.isDarwin cctools;

      # A configure script beside Bazel files is not for this build.
      dontConfigure = args.dontConfigure or true;

      # Rules that link by themselves can lose the options of system modules,
      # the search path of their libraries among them. The fixup phase
      # removes the directories a file has no use for.
      preFixup =
        (args.preFixup or "")
        + lib.optionalString (libraryPackages != [ ] && stdenv.hostPlatform.isElf) ''
          for output in $(getAllOutputNames); do
            find "''${!output}" -type f -print0 | while IFS= read -r -d "" file; do
              if isELF "$file" && patchelf --print-needed "$file" > /dev/null 2>&1; then
                patchelf --add-rpath ${lib.makeLibraryPath libraryPackages} "$file"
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
      + lib.optionalString (fetchedPatches != { }) ''
        mkdir ${patchPackage}
        touch ${patchPackage}/BUILD.bazel
        ${lib.concatStrings (
          lib.mapAttrsToList (
            name: patches:
            lib.concatImapStrings (index: patch: ''
              cp ${patch} ${patchPackage}/${lib.escapeShellArg "${name}-${toString (index - 1)}.patch"}
            '') patches
          ) fetchedPatches
        )}
        ${run "edit"} --module-patches ${writeText "module-patches.json" (builtins.toJSON patchLabels)}
      ''
      + lib.optionalString (builtins.pathExists lockFile) ''
        cp ${lockFile} MODULE.bazel.lock
      ''
      + lib.optionalString (recorded.moduleLock != { }) ''
        chmod u+w MODULE.bazel.lock
        ${run "lock"} --system ${recordedSystem} ${recordedFile} MODULE.bazel.lock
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
            # The Bazel of nixpkgs runs genrules with a bash of its own,
            # whatever is first on PATH.
            --shell_executable=${shell}/bin/bash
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
        bazelSystemModules = modules;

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
            echo "--fresh ignores the unused modules of the previous recording" >&2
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
            --work "$work" --output "$target" --system ${system} "''${fresh[@]}" \
            ${
              lib.escapeShellArgs (
                map (name: "--target=${name}") finalAttrs.bazelTargets
                ++ map (name: "--keep=${name}") usedModules
                ++ map (name: "--add=${name}") extraUnusedModules
                ++ map (name: "--file=${name}") recordedFiles
                ++ lib.optional (cargoDeps != [ ]) "--provided=${crates}"
              )
            } \
            -- "''${bazelArgs[@]}" ${
              lib.escapeShellArgs (fixedOverrides ++ toolchainFlags ++ finalAttrs.bazelFlags)
            }
        '';
      };
    };
}
