# Build Bazel targets with no network access.
#
# Everything Bazel would download comes from a repository cache that Nix
# assembles from individually fetched files.
{
  lib,
  stdenv,
  bazel_8,
  callPackage,
}:
{
  pname,
  version,
  src,
  # Written by bazel_nix.record.
  downloads,
  # MODULE.bazel.lock matching the downloads, if the source has none.
  lockFile ? null,
  targets,
  bazelFlags ? [ ],
  installPhase,
  ...
}@args:
let
  cache = callPackage ./repository-cache.nix { } downloads;
in
stdenv.mkDerivation (
  removeAttrs args [
    "downloads"
    "lockFile"
    "targets"
    "bazelFlags"
  ]
  // {
    nativeBuildInputs = (args.nativeBuildInputs or [ ]) ++ [ bazel_8 ];

    postPatch =
      (args.postPatch or "")
      + lib.optionalString (lockFile != null) ''
        cp ${lockFile} MODULE.bazel.lock
      '';

    buildPhase = ''
      runHook preBuild
      export HOME=$NIX_BUILD_TOP/home USER=nix
      mkdir -p $HOME
      # Bazel adds to its cache, so it gets a writable directory of links.
      cp -rs ${cache} $NIX_BUILD_TOP/repository-cache
      chmod -R u+w $NIX_BUILD_TOP/repository-cache
      bazel --output_user_root=$NIX_BUILD_TOP/bazel build \
        --repository_cache=$NIX_BUILD_TOP/repository-cache \
        --lockfile_mode=error \
        --jobs=$NIX_BUILD_CORES \
        --curses=no \
        ${lib.escapeShellArgs (bazelFlags ++ targets)}
      runHook postBuild
    '';

    inherit installPhase;

    passthru = (args.passthru or { }) // {
      inherit cache;
    };
  }
)
