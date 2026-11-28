{
  mkBazelModule,
  c-ares,
}:
mkBazelModule {
  package = c-ares;
  name = "c-ares";
  targets = [ "//:ares" ];
  libraries = [ "cares" ];
}
