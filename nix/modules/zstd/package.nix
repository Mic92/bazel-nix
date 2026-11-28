{
  mkBazelModule,
  zstd,
}:
mkBazelModule {
  package = zstd;
  targets = [ "//:zstd" ];
  libraries = [ "zstd" ];
}
