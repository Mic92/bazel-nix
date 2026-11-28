# Dependencies describe their protocol buffers for Go as well as for
# C++, so they load the Go rules. This has the rules, making no
# targets, and registers no toolchain, which would read the list of Go
# releases.
{
  runCommand,
}:
runCommand "bazel-module-rules_go-none"
  {
    passthru = {
      moduleName = "rules_go";
      moduleDeps = [ ];
    };
  }
  "cp -r ${
    builtins.path {
      path = ./module;
      name = "rules_go";
    }
  } $out"
