{
  mkBazelModule,
  brotli,
}:
mkBazelModule {
  package = brotli;
  targets = [
    "//:brotlicommon"
    "//:brotlidec"
    "//:brotlienc"
  ];
  libraries = [ "brotli*" ];
}
