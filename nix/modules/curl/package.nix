{
  mkBazelModule,
  sourceFile,
  curl,
}:
mkBazelModule {
  package = curl;
  files."//:COPYING" = sourceFile curl "COPYING";
  libraries = [ "curl" ];
}
