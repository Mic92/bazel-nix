{
  mkBazelModule,
  nghttp2,
}:
mkBazelModule {
  package = nghttp2;
  libraries = [ "nghttp2" ];
}
