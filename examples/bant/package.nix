{
  lib,
  buildBazelModule,
  bazelSystemModules,
  fetchFromGitHub,
}:
buildBazelModule (finalAttrs: {
  pname = "bant";
  version = "0.3.7";

  src = fetchFromGitHub {
    owner = "hzeller";
    repo = "bant";
    tag = "v${finalAttrs.version}";
    hash = "sha256-AYjf4a5fKPEIQzFWGTDF2MGkVwZ5o7AP7I43whgcaMs=";
  };

  bazelLock = ./.;
  bazelTargets = [ "//bant:bant" ];
  bazelFlags = [ "--compilation_mode=opt" ];

  systemModules = {
    inherit (bazelSystemModules)
      abseil-cpp
      re2
      # bant has no .proto files. Bazel loads its proto rules from here.
      protobuf
      ;
  };
  extraUnusedModules = [ "rules_kotlin" ];

  installPhase = ''
    runHook preInstall
    install -Dm755 bazel-bin/bant/bant $out/bin/bant
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    $out/bin/bant -V 2>&1 | grep -F ${finalAttrs.version}
  '';

  meta = {
    description = "Navigate, refactor and clean up Bazel projects";
    homepage = "https://github.com/hzeller/bant";
    license = lib.licenses.gpl3Only;
    mainProgram = "bant";
  };
})
