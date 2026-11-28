{
  mkBazelModule,
  hwloc,
}:
mkBazelModule {
  package = hwloc;
  libraries = [ "hwloc" ];
}
