{
  mkBazelModule,
  boringssl,
}:
mkBazelModule {
  package = boringssl;
  inherit (boringssl) src;
  libraries = [
    "ssl"
    "crypto"
  ];
  ruleSets = [ "rules_license" ];
}
