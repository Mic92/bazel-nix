{
  mkBazelSystemModule,
  c-ares,
}:
mkBazelSystemModule {
  package = c-ares;
  targets = [ "//:ares" ];
  libraries = [ "cares" ];
}
