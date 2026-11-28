{
  description = "Build Bazel projects in Nix from individually fetched sources and nixpkgs libraries";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  outputs =
    { nixpkgs, ... }:
    let
      inherit (nixpkgs) lib;
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      # buildBazelPackage, mkBazelModule and bazelModules.
      legacyPackages = forAllSystems (pkgs: pkgs.callPackage ./nix { });

      packages = forAllSystems (
        pkgs:
        let
          bazelNix = pkgs.callPackage ./nix { };
        in
        lib.genAttrs [
          "bant"
          "envoy"
          "jaxlib"
          "tensorflow"
          "tensorflow-lite"
          "perf_data_converter"
          "protoc-gen-js"
          "verible"
        ] (name: bazelNix.callPackage ./examples/${name}/package.nix { })
      );

      formatter = forAllSystems (
        pkgs:
        pkgs.treefmt.withConfig {
          runtimeInputs = [
            pkgs.nixfmt
            pkgs.ruff
          ];
          settings = {
            on-unmatched = "info";
            tree-root-file = "flake.nix";
            formatter.nixfmt = {
              command = "nixfmt";
              includes = [ "*.nix" ];
            };
            formatter.ruff = {
              command = "ruff";
              options = [ "format" ];
              includes = [ "*.py" ];
            };
          };
        }
      );
    };
}
