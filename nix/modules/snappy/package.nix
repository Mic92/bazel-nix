{
  mkBazelSystemModule,
  snappy,
}:
mkBazelSystemModule {
  package = snappy;
  files."//:COPYING" = "${snappy.src}/COPYING";
  libraries = [ "snappy" ];
}
