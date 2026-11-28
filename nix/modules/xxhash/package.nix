{
  mkBazelModule,
  xxhash,
}:
mkBazelModule {
  package = xxhash;
  name = "xxhash";
  targets = [ "//:xxhash" ];
  libraries = [ "xxhash" ];
}
