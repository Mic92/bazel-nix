# Bazel 8 takes the Android rules from here for every BUILD file, and
# projects with an Android port load them in packages that also hold
# what is built here. This has the rules, making no targets.
{
  runCommand,
}:
runCommand "bazel-module-rules_android-none"
  {
    passthru = {
      moduleName = "rules_android";
      moduleDeps = [ ];
    };
  }
  "cp -r ${
    builtins.path {
      path = ./module;
      name = "rules_android";
    }
  } $out"
