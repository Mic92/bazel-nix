# Stand-ins for Bazel modules, made from the nixpkgs package of the same
# library, one directory each. A project lists the ones it wants in
# systemModules. Stand-ins they depend on follow by themselves.
#
# Every package a file takes can be replaced with override on this set.
{
  lib,
  callPackage,
  mkBazelModule,
  abseil-cpp,
  protobuf,
  re2,
  grpc,
  # Module name -> patches to its Bazel files, for projects that patch
  # the build files of a dependency. Patches to the code of a library go
  # on the package.
  modulePatches ? { },
  # The Python packages of the project, for libraries that Bazel would
  # build a Python module of as well.
  bazelPythonPackages ? null,
  ...
}@args:
let
  # The libraries built on abseil follow the one given here, so a project
  # with a patched abseil overrides one package.
  protobuf' = protobuf.override { inherit abseil-cpp; };
  re2' = re2.override { inherit abseil-cpp; };
  grpc' = grpc.override {
    inherit abseil-cpp;
    protobuf = protobuf';
    re2 = re2';
  };
  given = args // {
    inherit bazelPythonPackages;
    protobuf = protobuf';
    re2 = re2';
    grpc = grpc';
    bazelModules = self;
  };
  call =
    name: file:
    callPackage file (
      lib.intersectAttrs (lib.functionArgs (import file)) (
        given
        // {
          mkBazelModule = args: mkBazelModule ({ patches = modulePatches.${name} or [ ]; } // args);
        }
      )
    );
  # One directory for each, with package.nix in it.
  self = lib.mapAttrs (name: _: call name (./. + "/${name}/package.nix")) (
    lib.filterAttrs (_: type: type == "directory") (builtins.readDir ./.)
  );
in
self
