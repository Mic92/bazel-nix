{
  mkBazelModule,
  bazelModules,
  re2,
}:
mkBazelModule {
  package = re2;
  inherit (re2) src;
  libraries = [ "re2" ];
  deps = [ bazelModules.abseil-cpp ];
}
