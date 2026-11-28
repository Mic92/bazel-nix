{
  mkBazelModule,
  libhwy,
}:
mkBazelModule {
  package = libhwy;
  inherit (libhwy) src;
  libraries = [ "hwy*" ];
  ruleSets = [ "rules_license" ];
}
