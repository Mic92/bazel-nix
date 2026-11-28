{
  mkBazelModule,
  fmt,
}:
mkBazelModule {
  package = fmt;
  libraries = [ "fmt" ];
}
