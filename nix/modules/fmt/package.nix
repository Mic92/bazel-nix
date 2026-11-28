{
  mkBazelModule,
  fmt,
}:
mkBazelModule {
  package = fmt;
  targets = [ "//:fmt" ];
  libraries = [ "fmt" ];
}
