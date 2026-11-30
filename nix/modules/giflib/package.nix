{
  mkBazelSystemModule,
  giflib,
}:
mkBazelSystemModule {
  package = giflib;
  libraries = [ "gif" ];
}
