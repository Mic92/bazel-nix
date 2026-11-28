# The libraries of TensorFlow Lite, built from the source of the
# TensorFlow example with a recording of their own: they load rule sets
# that the wheel has no use for.
{
  callPackage,
  perl,
  lib,
  stdenv,
  apple-sdk_15,
}:
(callPackage ../tensorflow/package.nix {
  bazelLock = ./.;
  # A genrule turns the output of flatc into a schema with perl.
  toolPackages = [ perl ];
}).overrideAttrs
  (
    old:
    let
      so = stdenv.hostPlatform.extensions.sharedLibrary;
      benchmark = !stdenv.hostPlatform.isDarwin;
    in
    {
      pname = "tensorflow-lite";

      # The Metal delegate uses a shading language newer than the SDK
      # that nixpkgs compiles against by default.
      buildInputs = old.buildInputs or [ ] ++ lib.optional stdenv.hostPlatform.isDarwin apple-sdk_15;

      bazelTargets = [
        "//tensorflow/lite:tensorflowlite"
        "//tensorflow/lite/c:tensorflowlite_c"
      ]
      # On macOS it links the Core ML delegate, and the proto files of
      # coremltools do not find each other with TensorFlow's BUILD file.
      ++ lib.optional benchmark "//tensorflow/lite/tools/benchmark:benchmark_model";

      installPhase = ''
        runHook preInstall
        install -Dm755 -t $out/lib \
          bazel-bin/tensorflow/lite/libtensorflowlite${so} \
          bazel-bin/tensorflow/lite/c/libtensorflowlite_c${so}
        ${lib.optionalString benchmark "install -Dm755 -t $out/bin bazel-bin/tensorflow/lite/tools/benchmark/benchmark_model"}
        find tensorflow/lite tensorflow/compiler/mlir/lite -name '*.h' | while read -r header; do
          install -Dm644 "$header" "$out/include/$header"
        done
        runHook postInstall
      '';

      installCheckPhase = ''
        runHook preInstallCheck
        $CC ${./smoke-test.c} -I$out/include -L$out/lib -ltensorflowlite_c -Wl,-rpath,$out/lib -o smoke-test
        ./smoke-test | grep -F "${lib.versions.majorMinor old.version}"
        runHook postInstallCheck
      '';
    }
  )
