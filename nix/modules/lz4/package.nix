{
  mkBazelSystemModule,
  lz4,
}:
mkBazelSystemModule {
  package = lz4;
  libraries = [ "lz4" ];
}
