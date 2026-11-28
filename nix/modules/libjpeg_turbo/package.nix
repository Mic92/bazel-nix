{
  mkBazelModule,
  sourceFile,
  libjpeg_turbo,
}:
mkBazelModule {
  package = libjpeg_turbo;
  files."//:LICENSE.md" = sourceFile libjpeg_turbo "LICENSE.md";
  libraries = [ "jpeg" ];
}
