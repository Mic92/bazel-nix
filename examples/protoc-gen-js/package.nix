# protoc-gen-js. A protoc plugin linking the compiler library of protobuf.
{
  lib,
  buildBazelModule,
  bazelSystemModules,
  fetchFromGitHub,
  protobuf,
}:
buildBazelModule (finalAttrs: {
  pname = "protoc-gen-js";
  version = "4.0.3";

  src = fetchFromGitHub {
    owner = "protocolbuffers";
    repo = "protobuf-javascript";
    tag = "v${finalAttrs.version}";
    hash = "sha256-fcLtBXXAnK1iunrDfT9V8aX6AbaWgCeS0lcueuThM5s=";
  };

  bazelLock = ./.;
  bazelTargets = [ "//generator:protoc-gen-js" ];
  bazelFlags = [
    "--compilation_mode=opt"
    "--cxxopt=-std=c++20"
    "--host_cxxopt=-std=c++20"
  ];

  systemModules = {
    inherit (bazelSystemModules) abseil-cpp protobuf;
  };

  installPhase = ''
    runHook preInstall
    install -Dm755 bazel-bin/generator/protoc-gen-js $out/bin/protoc-gen-js
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    echo 'syntax = "proto3"; message M { int32 a = 1; }' > m.proto
    ${lib.getExe protobuf} --plugin=$out/bin/protoc-gen-js --js_out=. m.proto
    grep -q proto.M m.js
  '';

  meta = {
    description = "Protobuf plugin for generating JavaScript code";
    homepage = "https://github.com/protocolbuffers/protobuf-javascript";
    license = lib.licenses.bsd3;
    mainProgram = "protoc-gen-js";
  };
})
