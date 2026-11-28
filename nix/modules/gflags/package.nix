{
  mkBazelModule,
  gflags,
}:
mkBazelModule {
  package = gflags;
  # The library is built by a macro.
  libraries = [ "gflags" ];
}
