{
  mkBazelSystemModule,
  zstd,
}:
mkBazelSystemModule {
  package = zstd;
  libraries = [ "zstd" ];
}
