{
  mkBazelModule,
  msgpack-cxx,
}:
mkBazelModule {
  package = msgpack-cxx;
  name = "msgpack-c";
  targets = [ "//:msgpack" ];
  defines = [ "MSGPACK_NO_BOOST" ];
}
