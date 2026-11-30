# System modules, made from the nixpkgs package of the same
# library. A project lists the ones it wants in
# systemModules. System modules they depend on follow by themselves.
#
# Every package a file takes can be replaced with override on this set.
{
  lib,
  callPackage,
  mkBazelSystemModule,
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
    bazelSystemModules = self;
    sourceFile = callPackage ./source-file.nix { };
  };
  callFile =
    file: extra:
    callPackage file (lib.intersectAttrs (lib.functionArgs (import file)) (given // extra));
  module =
    name: args:
    mkBazelSystemModule (
      {
        inherit name;
        patches = modulePatches.${name} or [ ];
      }
      // args
    );
  # One directory for each, with package.nix in it.
  self = lib.mapAttrs (
    name: _: callFile (./. + "/${name}/package.nix") { mkBazelSystemModule = module name; }
  ) (lib.filterAttrs (_: type: type == "directory") (builtins.readDir ./.));
in
self
