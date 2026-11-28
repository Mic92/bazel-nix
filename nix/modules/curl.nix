{
  mkBazelModule,
  runCommand,
  curl,
}:
mkBazelModule {
  package = curl;
  targets = [ "//:curl" ];
  files."//:COPYING" = runCommand "curl-COPYING" { } ''
    tar -xf ${curl.src} --wildcards 'curl-*/COPYING' -O > $out
  '';
  libraries = [ "curl" ];
}
