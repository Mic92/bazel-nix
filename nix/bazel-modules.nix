# Stand-ins for Bazel modules, made from the nixpkgs package of the same
# library. A project lists the ones it wants in systemModules. Stand-ins
# they depend on follow by themselves.
{
  lib,
  mkBazelModule,
  abseil-cpp,
  boringssl,
  gflags,
  protobuf,
  re2,
  zlib,
}:
lib.fix (self: {
  abseil-cpp = mkBazelModule {
    package = abseil-cpp;
    libraries = [ "absl_*" ];
  };

  boringssl = mkBazelModule {
    package = boringssl;
    libraries = [
      "ssl"
      "crypto"
    ];
    ruleSets = [ "rules_license" ];
  };

  gflags = mkBazelModule {
    package = gflags;
    # The library is built by a macro.
    targets = [ "//:gflags" ];
    libraries = [ "gflags" ];
  };

  protobuf = mkBazelModule {
    package = protobuf;
    libraries = [
      "protobuf"
      "protoc"
      "utf8_*"
    ];
    binaries = {
      protoc = lib.getExe' protobuf "protoc";
      protoc_minimal = lib.getExe' protobuf "protoc";
    };
    deps = [ self.abseil-cpp ];
    ruleSets = [
      "rules_java"
      "rules_python"
      "rules_license"
      "rules_pkg"
      "rules_shell"
      "bazel_features"
    ];
    # nixpkgs installs no protoc-gen-cpp. protoc has the generator built in.
    prepare = "sed -i /protoc-gen-cpp/d BUILD.bazel";
  };

  re2 = mkBazelModule {
    package = re2;
    libraries = [ "re2" ];
    deps = [ self.abseil-cpp ];
  };

  zlib = mkBazelModule {
    package = zlib;
    # The source has no Bazel files. The registry adds them.
    targets = [
      "//:zlib"
      "//:z"
    ];
    libraries = [ "z" ];
  };
})
