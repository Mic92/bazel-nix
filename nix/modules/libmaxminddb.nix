{
  mkBazelModule,
  libmaxminddb,
}:
mkBazelModule {
  package = libmaxminddb;
  targets = [ "//:libmaxminddb" ];
  libraries = [ "maxminddb" ];
}
