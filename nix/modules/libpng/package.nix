{
  mkBazelModule,
  sourceFile,
  libpng,
}:
mkBazelModule {
  package = libpng;
  files."//:LICENSE" = sourceFile libpng "LICENSE";
  libraries = [ "png" ];
}
