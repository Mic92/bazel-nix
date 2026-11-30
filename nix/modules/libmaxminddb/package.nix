{
  mkBazelSystemModule,
  libmaxminddb,
}:
mkBazelSystemModule {
  package = libmaxminddb;
  libraries = [ "maxminddb" ];
}
