# Stand-ins for Bazel modules, made from the nixpkgs package of the same
# library, one file each. A project lists the ones it wants in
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
  self = lib.mapAttrs call {
    abseil-cpp = ./abseil-cpp.nix;
    boringssl = ./boringssl.nix;
    brotli = ./brotli.nix;
    c-ares = ./c-ares.nix;
    curl = ./curl.nix;
    farmhash = ./farmhash.nix;
    fmt = ./fmt.nix;
    gflags = ./gflags.nix;
    grpc = ./grpc.nix;
    highway = ./highway.nix;
    jsoncpp = ./jsoncpp.nix;
    libmaxminddb = ./libmaxminddb.nix;
    lz4 = ./lz4.nix;
    msgpack-c = ./msgpack-c.nix;
    nghttp2 = ./nghttp2.nix;
    nlohmann_json = ./nlohmann_json.nix;
    protobuf = ./protobuf.nix;
    protoc-gen-validate = ./protoc-gen-validate.nix;
    re2 = ./re2.nix;
    rules_go = ./rules_go.nix;
    snappy = ./snappy.nix;
    spdlog = ./spdlog.nix;
    xxhash = ./xxhash.nix;
    yaml-cpp = ./yaml-cpp.nix;
    zlib = ./zlib.nix;
    zstd = ./zstd.nix;
  };
in
self
