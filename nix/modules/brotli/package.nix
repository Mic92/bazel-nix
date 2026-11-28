{
  mkBazelModule,
  sourceFile,
  brotli,
}:
mkBazelModule {
  package = brotli;
  files."//:LICENSE" = sourceFile brotli "LICENSE";
  libraries = [ "brotli*" ];
}
