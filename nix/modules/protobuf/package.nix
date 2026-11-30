{
  lib,
  mkBazelSystemModule,
  bazelSystemModules,
  bazelPythonPackages,
  protobuf,
}:
mkBazelSystemModule {
  package = protobuf;
  inherit (protobuf) src;
  libraries = [
    "protobuf"
    "protoc"
    "upb"
    "utf8_*"
  ];
  binaries = {
    protoc = lib.getExe' protobuf "protoc";
    protoc_minimal = lib.getExe' protobuf "protoc";
  }
  # The generators of upb are built in stages, each one generating the
  # code of the next. The installed ones are the last stage.
  // lib.listToAttrs (
    lib.concatMap
      (
        name:
        map (stage: lib.nameValuePair "${name}${stage}" (lib.getExe' protobuf name)) [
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
  deps = [ bazelSystemModules.abseil-cpp ];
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
    install -m644 ${./python.BUILD.bazel} python/BUILD.bazel
  '';
}
