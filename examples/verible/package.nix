# Verible's formatter. Its lexer and parser come from the flex and bison
# of nixpkgs, through a switch the project has for that.
{
  lib,
  buildBazelModule,
  bazelSystemModules,
  fetchFromGitHub,
  flex,
  bison,
}:
buildBazelModule {
  pname = "verible";
  version = "0-unstable-2026-11-12";

  src = fetchFromGitHub {
    owner = "chipsalliance";
    repo = "verible";
    rev = "085eef056c31aacd7e16545051f8047b69c2d45b";
    hash = "sha256-GJQAMsFFmdEKJG29mhXj0/yCzAFhWAIik0fe4CfQ7N0=";
  };

  nativeBuildInputs = [
    flex
    bison
  ];
  buildInputs = [ flex ];

  bazelLock = ./.;
  bazelTargets = [ "//verible/verilog/tools/formatter:verible-verilog-format" ];
  bazelFlags = [
    "--compilation_mode=opt"
    "--//bazel:use_local_flex_bison"
  ];

  systemModules = {
    inherit (bazelSystemModules)
      abseil-cpp
      nlohmann_json
      protobuf
      re2
      rules_flex
      zlib
      ;
  };
  extraUnusedModules = [ "rules_kotlin" ];

  installPhase = ''
    runHook preInstall
    install -Dm755 bazel-bin/verible/verilog/tools/formatter/verible-verilog-format \
      $out/bin/verible-verilog-format
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    echo "module m; endmodule" > m.sv
    $out/bin/verible-verilog-format m.sv | grep -q endmodule
  '';

  meta = {
    description = "Suite of SystemVerilog developer tools";
    homepage = "https://github.com/chipsalliance/verible";
    license = lib.licenses.asl20;
    mainProgram = "verible-verilog-format";
  };
}
