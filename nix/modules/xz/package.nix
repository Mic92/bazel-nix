{
  mkBazelModule,
  xz,
}:
mkBazelModule {
  package = xz;
  libraries = [ "lzma" ];
}
