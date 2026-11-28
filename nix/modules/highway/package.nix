{
  mkBazelModule,
  libhwy,
}:
mkBazelModule {
  package = libhwy;
  name = "highway";
  libraries = [ "hwy*" ];
  ruleSets = [ "rules_license" ];
}
