{
  mkBazelSystemModule,
  gflags,
}:
mkBazelSystemModule {
  package = gflags;
  # The library is built by a macro.
  libraries = [ "gflags" ];
}
