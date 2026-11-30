{
  mkBazelSystemModule,
  libhwy,
}:
mkBazelSystemModule {
  package = libhwy;
  inherit (libhwy) src;
  libraries = [ "hwy*" ];
  ruleSets = [ "rules_license" ];
}
