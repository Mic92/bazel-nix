# jaxlib with XLA, for the CPU.
{
  lib,
  buildBazelPackage,
  bazel_9,
  bazelToolchainRepos,
  llvmPackages_latest,
  python312,
  fetchFromGitHub,
}:
(buildBazelPackage.override { inherit (llvmPackages_latest) stdenv; }) (finalAttrs: {
  pname = "jaxlib";
  version = "0.12.0.1";

  src = fetchFromGitHub {
    owner = "jax-ml";
    repo = "jax";
    tag = "jax-v${finalAttrs.version}";
    hash = "sha256-um7ZO79sZCVFW0Ci4igjabBXildH698V1mCKpIBUVe8=";
  };

  bazel = bazel_9;
  nativeBuildInputs = [ python312 ];

  bazelLock = ./.;
  bazelTargets = [ "//jaxlib:jaxlib" ];
  bazelFlags = [
    # The compiler of the build environment in place of a downloaded
    # Clang with its sysroot.
    "--config=clang_local"
  ];

  repositoryOverrides = bazelToolchainRepos.pythonOverrides python312;

  installPhase = ''
    runHook preInstall
    mkdir -p $out
    runHook postInstall
  '';

  meta = {
    description = "Support library for JAX, with XLA";
    homepage = "https://github.com/jax-ml/jax";
    license = lib.licenses.asl20;
  };
})
