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
  ];

  extendDrvArgs =
    finalAttrs:
    {
      bazelLock,
      bazelTargets,
      bazelFlags ? [ ],
      systemModules ? [ ],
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
        ++ map (module: "--override_module=${module.moduleName}=${module}") modules;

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
      + (args.postPatch or "")
      + lib.optionalString (builtins.pathExists lockFile) ''
        cp ${lockFile} MODULE.bazel.lock
      '';

      buildPhase =
        args.buildPhase or ''
          runHook preBuild
          ${setup}
          # Bazel adds to its cache, so it gets a writable directory of links.
          cp -rs ${cache} $NIX_BUILD_TOP/repository-cache
          chmod -R u+w $NIX_BUILD_TOP/repository-cache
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
          trap 'status=$?; chmod -R u+w "$work"; if [ $status = 0 ]; then rm -rf "$work"; else echo "kept $work" >&2; fi' EXIT
          cd "$work"
          set +u
          source ${environment}
          export NIX_BUILD_TOP=$work TMPDIR=$work TMP=$work TEMP=$work TEMPDIR=$work out=$work/out
          source $stdenv/setup
          phases="unpackPhase patchPhase" genericBuild
          ${setup}
          rm -f MODULE.bazel.lock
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
        '';
      };
    };
}
