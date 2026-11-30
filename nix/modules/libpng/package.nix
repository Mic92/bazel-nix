{
  mkBazelSystemModule,
  sourceFile,
  libpng,
}:
mkBazelSystemModule {
  package = libpng;
  files."//:LICENSE" = sourceFile libpng "LICENSE";
  libraries = [ "png" ];
}
