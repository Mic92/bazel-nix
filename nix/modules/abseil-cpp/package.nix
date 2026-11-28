{
  mkBazelModule,
  abseil-cpp,
}:
mkBazelModule {
  package = abseil-cpp;
  inherit (abseil-cpp) src;
  libraries = [ "absl_*" ];
}
