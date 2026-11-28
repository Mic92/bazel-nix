{
  mkBazelModule,
  jsoncpp,
}:
mkBazelModule {
  package = jsoncpp;
  targets = [ "//:jsoncpp" ];
  libraries = [ "jsoncpp" ];
}
