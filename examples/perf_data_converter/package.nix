# perf_to_profile, with protobuf, abseil, BoringSSL, gflags and zlib from
# nixpkgs. Its .proto files are compiled by the protoc of nixpkgs.
{
  lib,
  callPackage,
  fetchFromGitHub,
  abseil-cpp,
  boringssl,
  elfutils,
  gflags,
  protobuf,
  zlib,
}:
let
  systemModule = callPackage ../../nix/system-module.nix { };
in
callPackage ../../nix/build-bazel.nix { } {
  pname = "perf_data_converter";
  version = "0-unstable-2026-11-12";

  src = fetchFromGitHub {
    owner = "google";
    repo = "perf_data_converter";
    rev = "2e7cb63c9939dcd69080baa4de706db9f2385313";
    hash = "sha256-K1Ak06UmMfQ4VUZFXvwTOJJ4Z8ndlYc/kB/U8Lmt3WQ=";
  };

  recorded = ./.;

  buildInputs = [ elfutils ];

  systemModules = {
    abseil-cpp = systemModule {
      package = abseil-cpp;
      libraries = [ "absl_*" ];
    };
    protobuf = systemModule {
      package = protobuf;
      libraries = [
        "protobuf"
        "protoc"
        "utf8_*"
      ];
      binaries = {
        protoc = lib.getExe' protobuf "protoc";
        protoc_minimal = lib.getExe' protobuf "protoc";
      };
      # nixpkgs installs no protoc-gen-cpp. protoc has the generator built in.
      prepare = "sed -i /protoc-gen-cpp/d BUILD.bazel";
      moduleDeps = [
        "abseil-cpp"
        "rules_java"
        "rules_python"
        "rules_license"
        "rules_pkg"
        "rules_shell"
        "bazel_features"
      ];
    };
    boringssl = systemModule {
      package = boringssl;
      libraries = [
        "ssl"
        "crypto"
      ];
      moduleDeps = [ "rules_license" ];
    };
    gflags = systemModule {
      package = gflags;
      targets = [ "//:gflags" ];
      libraries = [ "gflags" ];
    };
    zlib = systemModule {
      package = zlib;
      targets = [
        "//:zlib"
        "//:z"
      ];
      libraries = [ "z" ];
    };
  };

  unusedModules = [ "rules_kotlin" ];
  targets = [ "//src:perf_to_profile" ];
  bazelFlags = [
    "-c"
    "opt"
    # The installed abseil stands on C++20 types, and the project asks
    # for C++17.
    "--cxxopt=-std=c++20"
    "--host_cxxopt=-std=c++20"
  ];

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
