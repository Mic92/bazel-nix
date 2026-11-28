{
  mkBazelModule,
  abseil-cpp,
}:
mkBazelModule {
  package = abseil-cpp;
  libraries = [ "absl_*" ];
}
