{
  mkBazelSystemModule,
  msgpack-cxx,
}:
mkBazelSystemModule {
  package = msgpack-cxx;
  targets = [ "//:msgpack" ];
  defines = [ "MSGPACK_NO_BOOST" ];
}
