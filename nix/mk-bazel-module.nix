# A Bazel module standing in for a nixpkgs package.
#
# The result is the source of the module with its C++ rules swapped: a
# library offers the installed headers and libraries, a binary is the
# installed program. All labels, .bzl files and data stay where projects
# expect them.
{
  lib,
  stdenvNoCC,
  python3,
  bazel-buildtools,
}:
{
  package,
  # Name of the Bazel module to replace.
  name ? package.pname,
  # Source with the Bazel files of the module. Its version should be the
  # one of the package, since generated code and headers have to agree.
  src ? package.src,
  # Labels of the libraries, for a source without usable Bazel files. The
  # source is then left out.
  targets ? [ ],
  # Installed libraries to link, as names or patterns like "absl_*".
  libraries ? [ ],
  # cc_binary name -> installed program.
  binaries ? { },
  # Stand-ins of libraries whose headers the installed ones include.
  deps ? [ ],
  # Names of rule sets the BUILD files load, besides rules_cc,
  # bazel_skylib and platforms. All other dependencies of the module are
  # dropped, since it builds nothing.
  ruleSets ? [ ],
  # Whether libraries of the module are the installed ones. Otherwise only
  # the programs named in binaries are, through installed_binary of
  # //bazel_nix:cc.bzl.
  swapLibraries ? true,
  # Shell commands changing the source first.
  prepare ? "",
}:
let
  flag = option: value: "${option} ${lib.escapeShellArg value}";
in
stdenvNoCC.mkDerivation {
  name = "bazel-module-${name}-${package.version}";
  src = if targets == [ ] then src else null;
  dontUnpack = targets != [ ];
  nativeBuildInputs = [
    python3
    bazel-buildtools
  ];
  dontConfigure = true;
  dontBuild = true;
  dontFixup = true;
  installPhase = ''
    ${prepare}
    PYTHONPATH=${../.} python3 -m bazel_nix.standin \
      --source . \
      ${lib.optionalString (targets != [ ]) (flag "--name" name)} \
      ${
        if swapLibraries then
          "--include ${lib.getDev package}/include --lib ${lib.getLib package}/lib"
        else
          "--keep-rules"
      } \
      ${lib.concatStringsSep " " (
        map (flag "--target") targets
        ++ map (flag "--library") libraries
        ++ map (flag "--keep") (map (dep: dep.moduleName) deps ++ ruleSets)
        ++ lib.mapAttrsToList (target: path: flag "--binary" "${target}=${path}") binaries
      )}
    cp -r . $out
  '';
  passthru = {
    moduleName = name;
    moduleDeps = deps;
    inherit package;
  };
}
