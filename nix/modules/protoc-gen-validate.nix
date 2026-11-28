# The plugin is a Go program. Built by Bazel it needs the Go SDK and the
# Go modules it is made of, which Go fetches by itself.
{
  lib,
  mkBazelModule,
  protoc-gen-validate,
}:
mkBazelModule {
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
    install -m644 ${./protoc-gen-validate/MODULE.bazel} MODULE.bazel
    install -m644 ${./protoc-gen-validate/BUILD.bazel} BUILD.bazel
    install -m644 ${./protoc-gen-validate/validate.BUILD.bazel} validate/BUILD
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
}
