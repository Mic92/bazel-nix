# Everything needed to package a Bazel project, as one scope.
{ lib, newScope }:
lib.makeScope newScope (self: {
  # The programs behind the functions below.
  bazelNixTooling = self.callPackage ./tooling.nix { };

  # Builds Bazel targets in the sandbox. See build-bazel-module.nix.
  buildBazelModule = self.callPackage ./build-bazel-module.nix { };

  # Turns a nixpkgs package into a system module.
  mkBazelSystemModule = self.callPackage ./mk-bazel-system-module.nix { };

  # System modules ready to be used in systemModules.
  bazelSystemModules = lib.recurseIntoAttrs (self.callPackage ./modules { });

  # Replacements for downloaded SDKs, for repositoryOverrides.
  bazelToolchainRepos = self.callPackage ./toolchain-repos.nix { };

  # A --repository_cache directory from the crates of fetchCargoVendor.
  bazelCrateCache = self.callPackage ./crate-cache.nix { };

  # A --repository_cache directory from the downloads of a recording.
  bazelRepositoryCache = self.callPackage ./repository-cache.nix { };
})
