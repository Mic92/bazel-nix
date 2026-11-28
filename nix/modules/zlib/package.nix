{
  mkBazelModule,
  zlib,
}:
mkBazelModule {
  package = zlib;
  # The source has no Bazel files. The registry adds them.
  targets = [
    "//:zlib"
    "//:z"
  ];
  libraries = [ "z" ];
}
