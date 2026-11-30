{
  mkBazelSystemModule,
  bazelSystemModules,
  re2,
}:
mkBazelSystemModule {
  package = re2;
  inherit (re2) src;
  libraries = [ "re2" ];
  deps = [ bazelSystemModules.abseil-cpp ];
}
