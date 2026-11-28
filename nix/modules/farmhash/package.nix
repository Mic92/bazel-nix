{
  mkBazelModule,
  farmhash,
}:
mkBazelModule {
  package = farmhash;
  libraries = [ "farmhash" ];
}
