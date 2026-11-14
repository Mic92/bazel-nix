{
  lib,
  callPackage,
  fetchFromGitHub,
  abseil-cpp,
  re2,
}:
let
  systemModule = callPackage ../../nix/system-module.nix { };
in
callPackage ../../nix/build-bazel.nix { } rec {
  pname = "bant";
  version = "0.3.7";

  src = fetchFromGitHub {
    owner = "hzeller";
    repo = "bant";
    tag = "v${version}";
    hash = "sha256-AYjf4a5fKPEIQzFWGTDF2MGkVwZ5o7AP7I43whgcaMs=";
  };

  recorded = ./.;
  systemModules = {
    abseil-cpp = systemModule {
      package = abseil-cpp;
      libraries = [ "absl_*" ];
    };
    re2 = systemModule {
      package = re2;
      moduleDeps = [ "abseil-cpp" ];
      libraries = [ "re2" ];
    };
  };
  unusedModules = [ "rules_kotlin" ];
  targets = [ "//bant:bant" ];
  bazelFlags = [
    "-c"
    "opt"
  ];

  installPhase = ''
    runHook preInstall
    install -Dm755 bazel-bin/bant/bant $out/bin/bant
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    $out/bin/bant -V 2>&1 | grep -F ${version}
  '';

  meta = {
    description = "Navigate and edit Bazel build files";
    homepage = "https://github.com/hzeller/bant";
    license = lib.licenses.gpl3Only;
    mainProgram = "bant";
  };
}
