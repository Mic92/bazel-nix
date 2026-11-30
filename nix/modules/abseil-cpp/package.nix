{
  mkBazelSystemModule,
  abseil-cpp,
}:
mkBazelSystemModule {
  package = abseil-cpp;
  inherit (abseil-cpp) src;
  libraries = [ "absl_*" ];
}
