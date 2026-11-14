# Stand-ins for Bazel modules, made from the nixpkgs package of the same
# library. A project lists the ones it wants in systemModules. Stand-ins
# they depend on follow by themselves.
{
  lib,
  mkBazelModule,
  abseil-cpp,
  boringssl,
  gflags,
  nlohmann_json,
  protobuf,
  protoc-gen-validate,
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

  # Headers only.
  nlohmann_json = mkBazelModule { package = nlohmann_json; };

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

  # The plugin is a Go program. Built by Bazel it needs the Go SDK and the
  # Go modules it is made of, which Go fetches by itself.
  protoc-gen-validate = mkBazelModule {
    package = protoc-gen-validate;
    binaries.protoc-gen-validate = lib.getExe' protoc-gen-validate "protoc-gen-validate";
    swapLibraries = false;
    # Works with the protobuf of the project as well as with a stand-in.
    ruleSets = [
      "protobuf"
      "re2"
      "rules_java"
    ];
    # Projects pass their own re2 and protobuf, as the registry of Envoy
    # has it.
    prepare = ''
      cat > MODULE.bazel <<'EOF'
      module(
          name = "protoc-gen-validate",
          repo_name = "com_envoyproxy_protoc_gen_validate",
      )
      bazel_dep(name = "bazel_skylib", version = "1.8.1")
      bazel_dep(name = "protobuf", version = "33.0", repo_name = "com_google_protobuf")
      bazel_dep(name = "re2", version = "2024-07-02.bcr.1", repo_name = "com_googlesource_code_re2")
      bazel_dep(name = "rules_cc", version = "0.2.13")
      bazel_dep(name = "rules_java", version = "8.16.1")
      EOF
      cat > BUILD.bazel <<'EOF'
      load("//bazel_nix:cc.bzl", "installed_binary")

      installed_binary(
          name = "protoc-gen-validate",
          visibility = ["//visibility:public"],
      )
      EOF
      cat > validate/BUILD <<'EOF'
      load("@com_google_protobuf//bazel:cc_proto_library.bzl", "cc_proto_library")
      load("@com_google_protobuf//bazel:proto_library.bzl", "proto_library")
      load("@rules_cc//cc:defs.bzl", "cc_library")

      package(default_visibility = ["//visibility:public"])

      proto_library(
          name = "validate_proto",
          srcs = ["validate.proto"],
          deps = [
              "@com_google_protobuf//:descriptor_proto",
              "@com_google_protobuf//:duration_proto",
              "@com_google_protobuf//:timestamp_proto",
          ],
      )

      cc_proto_library(
          name = "validate_cc",
          deps = [":validate_proto"],
      )

      cc_library(
          name = "cc_validate",
          hdrs = ["validate.h"],
      )

      filegroup(
          name = "validate_src",
          srcs = ["validate.proto"],
      )
      EOF
      sed -i \
        -e '/^load("@io_bazel_rules_go/d' \
        -e 's|^        \*\*kargs):|        re2 = None,\n        protobuf = None,\n        **kargs):|' \
        -e 's|"@com_google_protobuf//:protobuf",|protobuf or "@com_google_protobuf//:protobuf",|' \
        -e 's|"@com_googlesource_code_re2//:re2",|re2 or "@com_googlesource_code_re2//:re2",|' \
        -e 's|^_DEFAULT_GO_PROTOC = .*|_DEFAULT_GO_PROTOC = []\ngo_proto_library = None|' \
        bazel/pgv_proto_library.bzl
      # Labels in macros are read in the repository of the caller.
      sed -i \
        -e 's|Label("@com_envoyproxy_protoc_gen_validate//|Label("//|g' \
        -e 's|"@com_envoyproxy_protoc_gen_validate//\([^"]*\)"|Label("//\1")|g' \
        bazel/*.bzl
      rm -r java python tests example-workspace
    '';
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
