# perf_to_profile. Its .proto files are compiled by the protoc of nixpkgs.
{
  lib,
  buildBazelModule,
  bazelSystemModules,
  fetchFromGitHub,
  elfutils,
}:
buildBazelModule {
  pname = "perf_data_converter";
  version = "0-unstable-2026-11-12";

  src = fetchFromGitHub {
    owner = "google";
    repo = "perf_data_converter";
    rev = "2e7cb63c9939dcd69080baa4de706db9f2385313";
    hash = "sha256-K1Ak06UmMfQ4VUZFXvwTOJJ4Z8ndlYc/kB/U8Lmt3WQ=";
  };

  buildInputs = [ elfutils ];

  bazelLock = ./.;
  bazelTargets = [ "//src:perf_to_profile" ];
  bazelFlags = [
    "--compilation_mode=opt"
    # The installed abseil stands on C++20 types, and the project asks
    # for C++17.
    "--cxxopt=-std=c++20"
    "--host_cxxopt=-std=c++20"
  ];

  systemModules = {
    inherit (bazelSystemModules)
      abseil-cpp
      boringssl
      gflags
      protobuf
      zlib
      ;
  };
  extraUnusedModules = [ "rules_kotlin" ];

  installPhase = ''
    runHook preInstall
    install -Dm755 bazel-bin/src/perf_to_profile $out/bin/perf_to_profile
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    ($out/bin/perf_to_profile -h 2>&1 || true) | grep -F 'output profile'
  '';

  meta = {
    description = "Converter from Linux perf data to pprof profiles";
    homepage = "https://github.com/google/perf_data_converter";
    license = lib.licenses.bsd3;
    mainProgram = "perf_to_profile";
  };
}
