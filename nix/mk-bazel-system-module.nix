# A system module: a Bazel module that offers what a nixpkgs package
# installs.
#
# The result is the source of the module with its C++ rules swapped: a
# library offers the installed headers and libraries, a binary is the
# installed program. All labels, .bzl files and data stay where projects
# expect them.
{
  lib,
  stdenvNoCC,
  runCommand,
  bazel-buildtools,
  bazelNixTooling,
}:
{
  package,
  # Name of the Bazel module to replace.
  name ? package.pname,
  # Source with the Bazel files of the module, for projects that use
  # more of it than libraries. Its version should be the one of the
  # package, since generated code and headers have to agree. Without
  # one the module has a target for its name and for each library.
  src ? null,
  # Labels of further targets, for a module without source.
  targets ? [ ],
  # Label -> file, for files that projects take from a module without
  # source, such as the licence they ship.
  files ? { },
  # Installed libraries to link, as names or patterns like "absl_*".
  libraries ? [ ],
  # cc_binary name -> installed program.
  binaries ? { },
  # System modules of libraries whose headers the installed ones include.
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
  flag = option: value: "${option} ${lib.escapeShellArg value}";
in
stdenvNoCC.mkDerivation (finalAttrs: {
  name = "bazel-module-${name}-${package.version}";
  inherit src;
  dontUnpack = src == null;
  nativeBuildInputs = [
    bazelNixTooling
    bazel-buildtools
  ];
  inherit patches;
  dontConfigure = true;
  dontBuild = true;
  dontFixup = true;
  installPhase = ''
    ${prepare}
    bazel-nix system-module \
      --source . \
      ${lib.optionalString (src == null) (flag "--name" name)} \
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
    # A repository whose targets are the ones of this module, for a
    # project that has the library both as a module and as a repository
    # of its own. Bazel refuses to link one library from two places.
    alias = runCommand "bazel-repo-${name}-alias" { } ''
      mkdir $out
      touch $out/REPO.bazel
      cp ${./alias.BUILD.bazel} $out/BUILD.bazel
      cp ${finalAttrs.finalPackage}/aliases.bzl $out/aliases.bzl
    '';
  };
})
