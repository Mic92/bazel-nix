{
  mkBazelModule,
  jsoncpp,
}:
mkBazelModule {
  package = jsoncpp;
  libraries = [ "jsoncpp" ];
}
