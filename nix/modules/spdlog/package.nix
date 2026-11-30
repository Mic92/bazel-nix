{
  mkBazelSystemModule,
  bazelSystemModules,
  spdlog,
}:
mkBazelSystemModule {
  package = spdlog;
  libraries = [ "spdlog" ];
  deps = [ bazelSystemModules.fmt ];
}
