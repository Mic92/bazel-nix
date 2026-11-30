{
  mkBazelSystemModule,
  nghttp2,
}:
mkBazelSystemModule {
  package = nghttp2;
  libraries = [ "nghttp2" ];
}
