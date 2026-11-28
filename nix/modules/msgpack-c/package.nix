{
  mkBazelModule,
  msgpack-cxx,
}:
mkBazelModule {
  package = msgpack-cxx;
  targets = [ "//:msgpack" ];
  defines = [ "MSGPACK_NO_BOOST" ];
}
