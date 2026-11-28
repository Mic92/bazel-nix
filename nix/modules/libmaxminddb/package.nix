{
  mkBazelModule,
  libmaxminddb,
}:
mkBazelModule {
  package = libmaxminddb;
  libraries = [ "maxminddb" ];
}
