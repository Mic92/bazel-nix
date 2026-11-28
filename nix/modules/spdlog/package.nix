{
  mkBazelModule,
  bazelModules,
  spdlog,
}:
mkBazelModule {
  package = spdlog;
  libraries = [ "spdlog" ];
  deps = [ bazelModules.fmt ];
}
