{
  mkBazelModule,
  boringssl,
}:
mkBazelModule {
  package = boringssl;
  libraries = [
    "ssl"
    "crypto"
  ];
  ruleSets = [ "rules_license" ];
}
