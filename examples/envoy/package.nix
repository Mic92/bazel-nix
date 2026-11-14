# Envoy. So far only what Bazel downloads is recorded.
{
  lib,
  buildBazelPackage,
  fetchFromGitHub,
  python3,
}:
let
  version = "1.40.2";
  revision = "b2d89e0ae53916f28770771fbdd49c5c99c5c5a2";
in
buildBazelPackage {
  pname = "envoy";
  inherit version;

  src = fetchFromGitHub {
    owner = "envoyproxy";
    repo = "envoy";
    tag = "v${version}";
    hash = "sha256-Ni+vX3rqo8s7000IPjzg2B7smtFm3SQF501tdRZAv4M=";
  };

  bazelLock = ./.;

  nativeBuildInputs = [ python3 ];

  postPatch = ''
    echo ${revision} > SOURCE_VERSION
  '';

  bazelTargets = [ "//source/exe:envoy-static" ];
  bazelFlags = [
    "--config=gcc"
    "-c"
    "opt"
    "--@proxy-wasm-cpp-host//bazel:engine=disabled"
    "--define=tcmalloc=disabled"
    "--allow_yanked_versions=all"
  ];

  installPhase = ''
    runHook preInstall
    install -Dm755 bazel-bin/source/exe/envoy-static $out/bin/envoy
    runHook postInstall
  '';

  meta = {
    description = "Cloud-native edge and service proxy";
    homepage = "https://envoyproxy.io";
    license = lib.licenses.asl20;
    mainProgram = "envoy";
  };
}
