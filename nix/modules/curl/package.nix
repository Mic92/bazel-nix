{
  mkBazelSystemModule,
  sourceFile,
  curl,
}:
mkBazelSystemModule {
  package = curl;
  files."//:COPYING" = sourceFile curl "COPYING";
  libraries = [ "curl" ];
}
