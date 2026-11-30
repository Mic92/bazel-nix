{
  mkBazelSystemModule,
  fmt,
}:
mkBazelSystemModule {
  package = fmt;
  libraries = [ "fmt" ];
}
