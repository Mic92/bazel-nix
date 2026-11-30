{
  mkBazelSystemModule,
  xxhash,
}:
mkBazelSystemModule {
  package = xxhash;
  libraries = [ "xxhash" ];
}
