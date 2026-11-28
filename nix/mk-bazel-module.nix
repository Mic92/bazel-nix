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
  # Label -> file, for files that projects take from a source left out,
  # such as the licence they ship.
  files ? { },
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
  # Labels of toolchains the module registers, for those that work on
  # installed programs. All others are dropped with the dependencies.
  toolchains ? [ ],
  # Whether libraries of the module are the installed ones. Otherwise only
  # the programs named in binaries are, through installed_binary of
  # //bazel_nix:cc.bzl.
  swapLibraries ? true,
  # Shell commands changing the source first.
  prepare ? "",
  # Macros that users of the installed headers must define.
  defines ? [ ],
  # Path of a header or a directory of them in the source -> installed
  # one, for projects that include headers by their place in the source.
  sourceHeaders ? { },
  # Patches to the Bazel files of the module.
  patches ? [ ],
}:
let
  # Only the tooling, so that other changes here rebuild no stand-in.
  tooling = lib.fileset.toSource {
    root = ../.;
    fileset = ../bazel_nix;
  };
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
  inherit patches;
  dontConfigure = true;
  dontBuild = true;
  dontFixup = true;
  installPhase = ''
    ${prepare}
    PYTHONPATH=${tooling} python3 -m bazel_nix.standin \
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
        ++ map (flag "--toolchains") toolchains
        ++ map (flag "--keep") (map (dep: dep.moduleName) deps ++ ruleSets)
        ++ map (dep: flag "--dep" dep.moduleName) deps
        ++ map (flag "--define") defines
        ++ lib.mapAttrsToList (path: installed: flag "--source-header" "${path}=${installed}") sourceHeaders
        ++ lib.mapAttrsToList (label: path: flag "--file" "${label}=${path}") files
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
