{
  mkBazelModule,
  yaml-cpp,
}:
mkBazelModule {
  package = yaml-cpp;
  targets = [ "//:yaml-cpp" ];
  libraries = [ "yaml-cpp" ];
}
