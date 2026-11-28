{
  mkBazelModule,
  lz4,
}:
mkBazelModule {
  package = lz4;
  libraries = [ "lz4" ];
}
