{
  mkBazelSystemModule,
  liburing,
}:
mkBazelSystemModule {
  package = liburing;
  libraries = [ "uring" ];
}
