{
  mkBazelSystemModule,
  zlib,
}:
mkBazelSystemModule {
  package = zlib;
  # The source has no Bazel files. The registry adds them.
  libraries = [ "z" ];
}
