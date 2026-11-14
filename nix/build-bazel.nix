# Build Bazel targets with no network access.
#
# Everything Bazel would download comes from a repository cache that Nix
# assembles from individually fetched files.
{
  lib,
  stdenv,
  bazel_8,
  callPackage,
  python3,
  writeShellScript,
  runCommand,
}:
{
  pname,
  version,
  src,
  # Directory with downloads.json and MODULE.bazel.lock, both written by
  # the record script. Empty before the first recording.
  recorded,
  # Bazel module name -> stand-in made by system-module.nix.
  systemModules ? { },
  # Modules that are part of the dependency graph and that the build
  # never loads from, such as rule sets for other languages. They become
  # empty, which saves fetching them and the toolchains they register.
  unusedModules ? [ ],
  targets,
  bazelFlags ? [ ],
  installPhase,
  ...
}@args:
let
  downloads = recorded + "/downloads.json";
  lockFile = recorded + "/MODULE.bazel.lock";
  cache = callPackage ./repository-cache.nix { } (
    if builtins.pathExists downloads then downloads else builtins.toFile "downloads.json" "[]"
  );
  emptyModule =
    name:
    runCommand "bazel-module-${name}-empty" { } ''
      mkdir $out
      echo 'module(name = "${name}")' > $out/MODULE.bazel
      touch $out/BUILD.bazel
    '';
  overrides = lib.mapAttrsToList (name: module: "--override_module=${name}=${module}") (
    lib.genAttrs unusedModules emptyModule // systemModules
  );
  flags = lib.escapeShellArgs (overrides ++ bazelFlags ++ targets);
  # The compiler wrapper of nixpkgs finds the build inputs through these,
  # and Bazel hands actions an empty environment otherwise.
  wrapperEnv = ''
    wrapperEnv=()
    for name in ''${!NIX_@}; do
      wrapperEnv+=("--action_env=$name" "--host_action_env=$name")
    done
  '';
in
stdenv.mkDerivation (
  removeAttrs args [
    "recorded"
    "targets"
    "systemModules"
    "unusedModules"
    "bazelFlags"
  ]
  // {
    nativeBuildInputs = (args.nativeBuildInputs or [ ]) ++ [ bazel_8 ];

    postPatch =
      (args.postPatch or "")
      + lib.optionalString (builtins.pathExists lockFile) ''
        cp ${lockFile} MODULE.bazel.lock
      '';

    buildPhase = ''
      runHook preBuild
      export HOME=$NIX_BUILD_TOP/home USER=nix
      mkdir -p $HOME
      ${wrapperEnv}
      # Bazel adds to its cache, so it gets a writable directory of links.
      cp -rs ${cache} $NIX_BUILD_TOP/repository-cache
      chmod -R u+w $NIX_BUILD_TOP/repository-cache
      bazel --output_user_root=$NIX_BUILD_TOP/bazel build \
        --repository_cache=$NIX_BUILD_TOP/repository-cache \
        --lockfile_mode=error \
        --jobs=$NIX_BUILD_CORES \
        --curses=no \
        "''${wrapperEnv[@]}" \
        ${flags}
      runHook postBuild
    '';

    inherit installPhase;

    passthru = (args.passthru or { }) // {
      inherit cache systemModules;
      # Run in the source tree from `nix develop` of the package, with
      # network access: builds once with an empty cache and writes down
      # what Bazel fetched.
      record = writeShellScript "record-${pname}" ''
        set -euo pipefail
        out=$(realpath "$1")
        work=$(mktemp -d)
        trap 'if [ $? = 0 ]; then chmod -R u+w "$work"; rm -rf "$work"; else echo "kept $work" >&2; fi' EXIT
        ${wrapperEnv}
        rm -f MODULE.bazel.lock
        bazel --output_user_root="$work/bazel" build \
          --repository_cache="$work/cache" \
          --lockfile_mode=update \
          --experimental_workspace_rules_log_file="$work/rules.log" \
          "''${wrapperEnv[@]}" \
          ${flags}
        bazel --output_user_root="$work/bazel" shutdown
        PYTHONPATH=${../.} ${python3}/bin/python3 -m bazel_nix.record \
          --lockfile MODULE.bazel.lock --cache "$work/cache" --rules-log "$work/rules.log" --output "$out/downloads.json"
        cp MODULE.bazel.lock "$out/MODULE.bazel.lock"
      '';
    };
  }
)
