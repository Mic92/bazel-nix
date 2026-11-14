# jaxlib with XLA, for the CPU.
{
  lib,
  buildBazelPackage,
  bazel_9,
  fetchFromGitHub,
  python3,
}:
buildBazelPackage (finalAttrs: {
  pname = "jaxlib";
  version = "0.12.0.1";

  src = fetchFromGitHub {
    owner = "jax-ml";
    repo = "jax";
    tag = "jax-v${finalAttrs.version}";
    hash = "sha256-um7ZO79sZCVFW0Ci4igjabBXildH698V1mCKpIBUVe8=";
  };

  bazel = bazel_9;
  nativeBuildInputs = [ python3 ];

  bazelLock = ./.;
  bazelTargets = [ "//jaxlib:jaxlib" ];
  bazelFlags = [ ];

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
