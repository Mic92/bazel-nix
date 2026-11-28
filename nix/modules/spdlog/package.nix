{
  mkBazelModule,
  bazelModules,
  spdlog,
}:
mkBazelModule {
  package = spdlog;
  targets = [ "//:spdlog" ];
  libraries = [ "spdlog" ];
  deps = [ bazelModules.fmt ];
}
