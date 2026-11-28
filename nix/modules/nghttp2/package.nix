{
  mkBazelModule,
  nghttp2,
}:
mkBazelModule {
  package = nghttp2;
  targets = [ "//:nghttp2" ];
  libraries = [ "nghttp2" ];
}
