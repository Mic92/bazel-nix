{
  mkBazelModule,
  zstd,
}:
mkBazelModule {
  package = zstd;
  libraries = [ "zstd" ];
}
