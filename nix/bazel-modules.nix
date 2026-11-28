# Stand-ins for Bazel modules, made from the nixpkgs package of the same
# library. A project lists the ones it wants in systemModules. Stand-ins
# they depend on follow by themselves.
{
  lib,
  mkBazelModule,
  runCommand,
  abseil-cpp,
  boringssl,
  brotli,
  c-ares,
  curl,
  fmt,
  libmaxminddb,
  lz4,
  msgpack-cxx,
  nghttp2,
  spdlog,
  xxhash,
  yaml-cpp,
  farmhash,
  grpc,
  jsoncpp,
  libhwy,
  snappy,
  zstd,
  gflags,
  nlohmann_json,
  protobuf,
  protoc-gen-validate,
  re2,
  zlib,
  # Module name -> patches to its Bazel files, for projects that patch
  # the build files of a dependency. Patches to the code of a library go
  # on the package, which is an argument here as well.
  modulePatches ? { },
  # The Python packages of the project, for libraries that Bazel would
  # build a Python module of as well.
  bazelPythonPackages ? null,
}:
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
  make =
    args:
    mkBazelModule (args // { patches = modulePatches.${args.name or args.package.pname} or [ ]; });
in
lib.fix (self: {
  abseil-cpp = make {
    package = abseil-cpp;
    libraries = [ "absl_*" ];
  };

  boringssl = make {
    package = boringssl;
    libraries = [
      "ssl"
      "crypto"
    ];
    ruleSets = [ "rules_license" ];
  };

  brotli = make {
    package = brotli;
    targets = [
      "//:brotlicommon"
      "//:brotlidec"
      "//:brotlienc"
    ];
    libraries = [ "brotli*" ];
  };

  c-ares = make {
    package = c-ares;
    name = "c-ares";
    targets = [ "//:ares" ];
    libraries = [ "cares" ];
  };

  fmt = make {
    package = fmt;
    targets = [ "//:fmt" ];
    libraries = [ "fmt" ];
  };

  libmaxminddb = make {
    package = libmaxminddb;
    targets = [ "//:libmaxminddb" ];
    libraries = [ "maxminddb" ];
  };

  lz4 = make {
    package = lz4;
    targets = [ "//:lz4" ];
    libraries = [ "lz4" ];
  };

  msgpack-c = make {
    package = msgpack-cxx;
    name = "msgpack-c";
    targets = [ "//:msgpack" ];
    defines = [ "MSGPACK_NO_BOOST" ];
  };

  nghttp2 = make {
    package = nghttp2;
    targets = [ "//:nghttp2" ];
    libraries = [ "nghttp2" ];
  };

  spdlog = make {
    package = spdlog;
    targets = [ "//:spdlog" ];
    libraries = [ "spdlog" ];
    deps = [ self.fmt ];
  };

  xxhash = make {
    package = xxhash;
    name = "xxhash";
    targets = [ "//:xxhash" ];
    libraries = [ "xxhash" ];
  };

  yaml-cpp = make {
    package = yaml-cpp;
    targets = [ "//:yaml-cpp" ];
    libraries = [ "yaml-cpp" ];
  };

  curl = make {
    package = curl;
    targets = [ "//:curl" ];
    files."//:COPYING" = runCommand "curl-COPYING" { } ''
      tar -xf ${curl.src} --wildcards 'curl-*/COPYING' -O > $out
    '';
    libraries = [ "curl" ];
  };

  # Not a module anywhere. For repositories that projects define.
  farmhash = make {
    package = farmhash;
    targets = [ "//:farmhash" ];
    libraries = [ "farmhash" ];
  };

  # The build files of gRPC lean on a dozen modules to describe how it is
  # built. These are replaced by ones that name the installed libraries.
  # The .bzl files projects load for generated code stay.
  grpc = make {
    package = grpc';
    # Third-party sources are of no use here.
    src = grpc'.src.override { fetchSubmodules = false; };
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
      grpc_cpp_plugin = lib.getExe' grpc' "grpc_cpp_plugin";
      grpc_python_plugin = lib.getExe' grpc' "grpc_python_plugin";
    };
    deps = [
      self.abseil-cpp
      self.protobuf
    ];
    ruleSets = [
      "rules_proto"
      "rules_python"
    ];
    prepare = ''
      find . \( -name BUILD -o -name BUILD.bazel \) -delete
      install -m644 ${./grpc/MODULE.bazel} MODULE.bazel
      install -m644 ${./grpc/BUILD.bazel} BUILD.bazel
      install -m644 ${./grpc/compiler.BUILD.bazel} src/compiler/BUILD.bazel
      echo 'exports_files(glob(["*"]))' > bazel/BUILD.bazel
    ''
    + lib.optionalString (bazelPythonPackages != null) ''
      ln -s ${bazelPythonPackages.grpcio}/${bazelPythonPackages.python.sitePackages} src/python/grpcio/grpc/site-packages
      cat > src/python/grpcio/grpc/BUILD.bazel <<'EOF'
      load("@rules_python//python:py_library.bzl", "py_library")

      py_library(
          name = "grpcio",
          srcs = glob(["site-packages/**/*.py"]),
          data = glob(["site-packages/**"], exclude = ["site-packages/**/*.py"]),
          imports = ["site-packages"],
          visibility = ["//visibility:public"],
      )
      EOF
    '';
  };

  highway = make {
    package = libhwy;
    name = "highway";
    libraries = [ "hwy*" ];
    ruleSets = [ "rules_license" ];
  };

  jsoncpp = make {
    package = jsoncpp;
    targets = [ "//:jsoncpp" ];
    libraries = [ "jsoncpp" ];
  };

  snappy = make {
    package = snappy;
    targets = [ "//:snappy" ];
    files."//:COPYING" = "${snappy.src}/COPYING";
    libraries = [ "snappy" ];
  };

  zstd = make {
    package = zstd;
    targets = [ "//:zstd" ];
    libraries = [ "zstd" ];
  };

  # Dependencies describe their protocol buffers for Go as well as for
  # C++, so they load the Go rules. This has the rules, making no
  # targets, and registers no toolchain, which would read the list of Go
  # releases.
  rules_go = runCommand "bazel-module-rules_go-none" {
    passthru = {
      moduleName = "rules_go";
      moduleDeps = [ ];
    };
  } "cp -r ${./rules_go} $out";

  gflags = make {
    package = gflags;
    # The library is built by a macro.
    targets = [ "//:gflags" ];
    libraries = [ "gflags" ];
  };

  # Headers only.
  nlohmann_json = make {
    package = nlohmann_json;
    ruleSets = [ "rules_license" ];
    sourceHeaders."include/nlohmann/json.hpp" = "nlohmann/json.hpp";
  };

  protobuf = make {
    package = protobuf';
    libraries = [
      "protobuf"
      "protoc"
      "upb"
      "utf8_*"
    ];
    binaries = {
      protoc = lib.getExe' protobuf' "protoc";
      protoc_minimal = lib.getExe' protobuf' "protoc";
    }
    # The generators of upb are built in stages, each one generating the
    # code of the next. The installed ones are the last stage.
    // lib.listToAttrs (
      lib.concatMap
        (
          name:
          map (stage: lib.nameValuePair "${name}${stage}" (lib.getExe' protobuf' name)) [
            ""
            "_stage0"
            "_stage1"
          ]
        )
        [
          "protoc-gen-upb"
          "protoc-gen-upb_minitable"
          "protoc-gen-upbdefs"
        ]
    );
    deps = [ self.abseil-cpp ];
    sourceHeaders = {
      "third_party/utf8_range/utf8_validity.h" = "utf8_validity.h";
      "src/google" = "google";
    };
    # Bazel 9 finds protoc through a toolchain. This one is the protoc
    # target, which is the installed program.
    toolchains = [ "//bazel/private/oss/toolchains:all" ];
    ruleSets = [
      "rules_java"
      "rules_python"
      "rules_license"
      "rules_pkg"
      "rules_shell"
      "bazel_features"
    ];
    # nixpkgs installs no protoc-gen-cpp. protoc has the generator built in.
    prepare = ''
      # The installed library holds the code of the well-known types.
      # Generated again it would be linked a second time, against
      # symbols the shared library keeps to itself.
      buildozer \
        'remove plugin' 'remove plugin_format_flag' \
        'add blacklisted_protos ${
          lib.concatMapStringsSep " " (name: "//src/google/protobuf:${name}_proto") [
            "any"
            "api"
            "duration"
            "empty"
            "field_mask"
            "source_context"
            "struct"
            "timestamp"
            "type"
            "wrappers"
          ]
        }' \
        //:cc_toolchain
      # The source calls itself a development version, and the check
      # of protoc compares it with what the installed one prints.
      sed -i 's|^RELEASE_VERSION = .*|RELEASE_VERSION = "v${protobuf.version}"|' \
        bazel/private/oss/toolchains/prebuilt/tool_integrity.bzl
      grep -q '^RELEASE_VERSION = "v${protobuf.version}"' \
        bazel/private/oss/toolchains/prebuilt/tool_integrity.bzl
    ''
    + lib.optionalString (bazelPythonPackages != null) ''
      ln -s ${bazelPythonPackages.protobuf}/${bazelPythonPackages.python.sitePackages} python/site-packages
      cat > python/BUILD.bazel <<'EOF'
      load("@rules_python//python:py_library.bzl", "py_library")
      load("//bazel_nix:cc.bzl", "source_cc_library")
      load("//bazel/toolchains:proto_lang_toolchain.bzl", "proto_lang_toolchain")

      package(default_visibility = ["//visibility:public"])

      proto_lang_toolchain(
          name = "python_toolchain",
          command_line = "--python_out=%s",
          progress_message = "Generating Python proto_library %{label}",
          runtime = ":protobuf_python",
      )

      py_library(
          name = "protobuf_python",
          srcs = glob(["site-packages/**/*.py"]),
          data = glob(["site-packages/**"], exclude = ["site-packages/**/*.py"]),
          imports = ["site-packages"],
      )

      # No package installs this. It reaches into the Python module from
      # C++, for bindings that pass messages across.
      source_cc_library(
          name = "proto_api",
          srcs = ["google/protobuf/proto_api.cc"],
          hdrs = ["google/protobuf/proto_api.h"],
          # Found by either path, in a sandbox as well.
          includes = ["."],
          deps = [
              "//src/google/protobuf",
              "//src/google/protobuf/io",
              "@abseil-cpp//absl/log:absl_check",
              "@abseil-cpp//absl/status",
              "@abseil-cpp//absl/status:statusor",
              "@rules_python//python/cc:current_py_cc_headers",
          ],
      )

      [alias(
          name = name,
          actual = ":protobuf_python",
      ) for name in ["python_srcs", "well_known_types_py_pb2"]]
      EOF
    '';
  };

  # The plugin is a Go program. Built by Bazel it needs the Go SDK and the
  # Go modules it is made of, which Go fetches by itself.
  protoc-gen-validate = make {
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

  re2 = make {
    package = re2';
    libraries = [ "re2" ];
    deps = [ self.abseil-cpp ];
  };

  zlib = make {
    package = zlib;
    # The source has no Bazel files. The registry adds them.
    targets = [
      "//:zlib"
      "//:z"
    ];
    libraries = [ "z" ];
  };
})
