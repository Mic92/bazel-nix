{
  mkBazelSystemModule,
  hwloc,
}:
mkBazelSystemModule {
  package = hwloc;
  libraries = [ "hwloc" ];
}
