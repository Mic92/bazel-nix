{
  mkBazelSystemModule,
  lib,
  sourceFile,
  libjxl,
}:
mkBazelSystemModule {
  package = libjxl;
  targets = [
    "//:jpegxl"
    "//:jpegxl_threads"
  ];
  files."//:LICENSE" = sourceFile libjxl "LICENSE";
  # TensorFlow includes them by their place in the source.
  sourceHeaders."lib/include/jxl" = "jxl";
  libraries = [
    "jxl"
    "jxl_threads"
  ];
}
