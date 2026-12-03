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
      # buildBazelModule, mkBazelSystemModule and bazelSystemModules.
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
          "protoc-gen-js"
          "verible"
        ] (name: bazelNix.callPackage ./examples/${name}/package.nix { })
        # It reads ELF files with elfutils.
        // lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
          perf_data_converter = bazelNix.callPackage ./examples/perf_data_converter/package.nix { };
        }
        // lib.optionalAttrs (pkgs.stdenv.hostPlatform.system == "x86_64-linux") {
          jaxlib-cuda =
            let
              unfree = import nixpkgs {
                inherit (pkgs.stdenv.hostPlatform) system;
                config.allowUnfree = true;
              };
            in
            (unfree.callPackage ./nix { }).callPackage ./examples/jaxlib/package.nix { cudaSupport = true; };
        }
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
