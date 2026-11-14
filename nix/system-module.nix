# A Bazel module standing in for a library from nixpkgs.
{
  lib,
  runCommand,
  python3,
}:
{
  # Name of the Bazel module to replace.
  name,
  package,
  # Written by bazel_nix.targets.
  targets,
  # Installed libraries to link, as names or patterns like "absl_*".
  libraries,
}:
runCommand "bazel-module-${name}" { nativeBuildInputs = [ python3 ]; } ''
  PYTHONPATH=${../.} python3 -m bazel_nix.standin \
    --name ${lib.escapeShellArg name} \
    --targets ${targets} \
    --include ${lib.getDev package}/include \
    --lib ${lib.getLib package}/lib \
    ${lib.concatMapStringsSep " " (name: "--library ${lib.escapeShellArg name}") libraries} \
    --output $out
''
