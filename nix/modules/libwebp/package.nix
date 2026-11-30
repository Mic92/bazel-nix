{
  mkBazelSystemModule,
  libwebp,
}:
mkBazelSystemModule {
  package = libwebp;
  targets = [
    "//:webp_demux"
    "//:webp_utils"
  ];
  # TensorFlow includes them by the path its build file gives them.
  sourceHeaders."third_party/libwebp/src/webp" = "webp";
  libraries = [
    "webp"
    "webpdemux"
    "sharpyuv"
  ];
}
