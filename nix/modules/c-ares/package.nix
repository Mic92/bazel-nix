{
  mkBazelModule,
  c-ares,
}:
mkBazelModule {
  package = c-ares;
  targets = [ "//:ares" ];
  libraries = [ "cares" ];
}
