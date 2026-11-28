# A Bazel --repository_cache directory with the crates of Cargo.lock
# files, from what rustPlatform.fetchCargoVendor downloads.
{ runCommand, python3 }:
cargoDeps:
runCommand "bazel-crate-cache" { nativeBuildInputs = [ python3 ]; } ''
  python3 ${./crate-cache.py} $out ${toString (map (deps: deps.vendorStaging) cargoDeps)}
''
