{
  mkBazelSystemModule,
  farmhash,
}:
mkBazelSystemModule {
  package = farmhash;
  libraries = [ "farmhash" ];
}
