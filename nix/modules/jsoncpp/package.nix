{
  mkBazelSystemModule,
  jsoncpp,
}:
mkBazelSystemModule {
  package = jsoncpp;
  libraries = [ "jsoncpp" ];
}
