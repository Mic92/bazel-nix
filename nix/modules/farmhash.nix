# Not a module anywhere. For repositories that projects define.
{
  mkBazelModule,
  farmhash,
}:
mkBazelModule {
  package = farmhash;
  targets = [ "//:farmhash" ];
  libraries = [ "farmhash" ];
}
