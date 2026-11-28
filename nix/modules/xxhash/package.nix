{
  mkBazelModule,
  xxhash,
}:
mkBazelModule {
  package = xxhash;
  libraries = [ "xxhash" ];
}
