{
  lib,
  callPackage,
  fetchFromGitHub,
}:
callPackage ../../nix/build-bazel.nix { } rec {
  pname = "bant";
  version = "0.3.7";

  src = fetchFromGitHub {
    owner = "hzeller";
    repo = "bant";
    tag = "v${version}";
    hash = "sha256-AYjf4a5fKPEIQzFWGTDF2MGkVwZ5o7AP7I43whgcaMs=";
  };

  downloads = ./downloads.json;
  lockFile = ./MODULE.bazel.lock;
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
