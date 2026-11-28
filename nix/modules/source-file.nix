# A single file of the source of a package, such as the licence that
# projects list for redistribution.
{ runCommand }:
package: path:
runCommand "${package.pname}-${baseNameOf path}" { inherit (package) src; } ''
  unpackFile $src
  cp */${path} $out
''
