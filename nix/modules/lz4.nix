{
  mkBazelModule,
  lz4,
}:
mkBazelModule {
  package = lz4;
  targets = [ "//:lz4" ];
  libraries = [ "lz4" ];
}
