{
  mkBazelModule,
  yaml-cpp,
}:
mkBazelModule {
  package = yaml-cpp;
  libraries = [ "yaml-cpp" ];
}
