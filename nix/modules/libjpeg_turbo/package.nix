{
  mkBazelSystemModule,
  sourceFile,
  libjpeg_turbo,
}:
mkBazelSystemModule {
  package = libjpeg_turbo;
  files."//:LICENSE.md" = sourceFile libjpeg_turbo "LICENSE.md";
  libraries = [ "jpeg" ];
}
