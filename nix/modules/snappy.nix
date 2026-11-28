{
  mkBazelModule,
  snappy,
}:
mkBazelModule {
  package = snappy;
  targets = [ "//:snappy" ];
  files."//:COPYING" = "${snappy.src}/COPYING";
  libraries = [ "snappy" ];
}
