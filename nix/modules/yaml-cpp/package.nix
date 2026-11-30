{
  mkBazelSystemModule,
  yaml-cpp,
}:
mkBazelSystemModule {
  package = yaml-cpp;
  libraries = [ "yaml-cpp" ];
}
