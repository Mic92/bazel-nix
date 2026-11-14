# The source of a Bazel module turned into a stand-in for a nixpkgs package.
{
  lib,
  stdenvNoCC,
  python3,
}:
{
  package,
  # Source with the Bazel files of the module. Its version should be the
  # one of the package, since generated code and headers have to agree.
  src ? package.src,
  # Name of the module and labels of its libraries, for a source that has
  # no usable Bazel files. The source is then left out.
  name ? package.pname,
  targets ? [ ],
  # Installed libraries to link, as names or patterns like "absl_*".
  libraries ? [ ],
  # Modules the stand-in still depends on: stand-ins of libraries whose
  # headers the installed ones include, and rule sets its BUILD files load.
  moduleDeps ? [ ],
  # cc_binary name -> installed program.
  binaries ? { },
  # Shell commands changing the source first.
  prepare ? "",
}:
stdenvNoCC.mkDerivation {
  name = "bazel-module-${package.pname}-${package.version}";
  src = if targets == [ ] then src else null;
  dontUnpack = targets != [ ];
  nativeBuildInputs = [ python3 ];
  dontConfigure = true;
  dontBuild = true;
  dontFixup = true;
  installPhase = ''
    ${prepare}
    PYTHONPATH=${../.} python3 -m bazel_nix.standin \
      --source . \
      ${lib.optionalString (targets != [ ]) "--name ${lib.escapeShellArg name}"} \
      ${lib.concatMapStringsSep " " (label: "--target ${lib.escapeShellArg label}") targets} \
      --include ${lib.getDev package}/include \
      --lib ${lib.getLib package}/lib \
      ${lib.concatMapStringsSep " " (name: "--library ${lib.escapeShellArg name}") libraries} \
      ${lib.concatMapStringsSep " " (name: "--keep ${lib.escapeShellArg name}") moduleDeps} \
      ${lib.concatStringsSep " " (
        lib.mapAttrsToList (name: path: "--binary ${lib.escapeShellArg "${name}=${path}"}") binaries
      )}
    cp -r . $out
  '';
}
