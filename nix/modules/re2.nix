{
  mkBazelModule,
  bazelModules,
  re2,
}:
mkBazelModule {
  package = re2;
  libraries = [ "re2" ];
  deps = [ bazelModules.abseil-cpp ];
}
