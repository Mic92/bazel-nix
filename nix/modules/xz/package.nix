{
  mkBazelSystemModule,
  xz,
}:
mkBazelSystemModule {
  package = xz;
  libraries = [ "lzma" ];
}
