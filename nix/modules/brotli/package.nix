{
  mkBazelSystemModule,
  sourceFile,
  brotli,
}:
mkBazelSystemModule {
  package = brotli;
  files."//:LICENSE" = sourceFile brotli "LICENSE";
  libraries = [ "brotli*" ];
}
