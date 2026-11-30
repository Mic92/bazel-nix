# The build files of gRPC lean on a dozen modules to describe how it is
# built. These are replaced by ones that name the installed libraries.
# The .bzl files projects load for generated code stay.
{
  lib,
  mkBazelSystemModule,
  bazelSystemModules,
  bazelPythonPackages,
  grpc,
}:
mkBazelSystemModule {
  package = grpc;
  # Third-party sources are of no use here.
  src = grpc.src.override { fetchSubmodules = false; };
  # The unsecure variants and the authorization provider hold the core
  # a second time. Loaded beside libgrpc it registers everything twice
  # and aborts.
  libraries = [
    "grpc"
    "grpc++"
    "grpc++_alts"
    "grpc++_error_details"
    "grpc++_reflection"
    "grpcpp_channelz"
    "gpr"
    "address_sorting"
    "upb*"
  ];
  binaries = {
    grpc_cpp_plugin = lib.getExe' grpc "grpc_cpp_plugin";
    grpc_python_plugin = lib.getExe' grpc "grpc_python_plugin";
  };
  deps = [
    bazelSystemModules.abseil-cpp
    bazelSystemModules.protobuf
  ];
  ruleSets = [
    "rules_proto"
    "rules_python"
  ];
  prepare = ''
    find . \( -name BUILD -o -name BUILD.bazel \) -delete
    install -m644 ${./MODULE.bazel} MODULE.bazel
    install -m644 ${./BUILD.bazel} BUILD.bazel
    install -m644 ${./compiler.BUILD.bazel} src/compiler/BUILD.bazel
    echo 'exports_files(glob(["*"]))' > bazel/BUILD.bazel
  ''
  + lib.optionalString (bazelPythonPackages != null) ''
    ln -s ${bazelPythonPackages.grpcio}/${bazelPythonPackages.python.sitePackages} src/python/grpcio/grpc/site-packages
    install -m644 ${./python.BUILD.bazel} src/python/grpcio/grpc/BUILD.bazel
  '';
}
