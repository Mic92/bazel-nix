{
  mkBazelModule,
  giflib,
}:
mkBazelModule {
  package = giflib;
  libraries = [ "gif" ];
}
