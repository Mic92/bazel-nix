# Without the compiler: for projects that only use the library.
{
  mkBazelSystemModule,
  flatbuffers,
}:
mkBazelSystemModule {
  package = flatbuffers;
  libraries = [ "flatbuffers" ];
}
