{
  mkBazelModule,
  liburing,
}:
mkBazelModule {
  package = liburing;
  libraries = [ "uring" ];
}
