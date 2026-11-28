# Everything needed to package a Bazel project, as one scope.
{ lib, newScope }:
lib.makeScope newScope (self: {
  # The Python tooling by itself, so that other changes here rebuild
  # nothing.
  bazelNixTooling = lib.fileset.toSource {
    root = ../.;
    fileset = ../bazel_nix;
  };

  # Builds Bazel targets in the sandbox. See build-bazel-package.nix.
  buildBazelPackage = self.callPackage ./build-bazel-package.nix { };

  # Turns a nixpkgs package into a Bazel module standing in for it.
  mkBazelModule = self.callPackage ./mk-bazel-module.nix { };

  # Stand-ins ready to be listed in systemModules.
  bazelModules = lib.recurseIntoAttrs (self.callPackage ./modules { });

  # Stand-ins for downloaded SDKs, for repositoryOverrides.
  bazelToolchainRepos = self.callPackage ./toolchain-repos.nix { };

  # A --repository_cache directory from a downloads.json.
  bazelRepositoryCache = self.callPackage ./repository-cache.nix { };
})
