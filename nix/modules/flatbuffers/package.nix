# Without the compiler: for projects that only use the library.
{
  mkBazelModule,
  flatbuffers,
}:
mkBazelModule {
  package = flatbuffers;
  libraries = [ "flatbuffers" ];
}
