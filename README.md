# bazel-nix

Experiments in building Bazel projects in Nix with real Bazel, from
individually fetched downloads and libraries from nixpkgs.

Working name. Local only.

## Pieces

- `bazel_nix.record` names the URL behind every file of a Bazel repository
  cache. `nix/repository-cache.nix` rebuilds that cache from one `fetchurl`
  per file, and `nix/build-bazel.nix` runs Bazel against it with no network.
- `bazel_nix.targets` lists the library targets of a Bazel module.
  `nix/system-module.nix` turns that list and a nixpkgs package into a
  stand-in module with the same labels, used through `--override_module`.

## Updating an example

1. Build the stand-ins and get their flags:
   `nix eval --raw .#bant.overrideFlags`.
2. In the project source, with network access and an empty cache directory:
   `bazel build --repository_cache=$cache --lockfile_mode=update $flags //bant:bant`.
3. `python3 -m bazel_nix.record --lockfile MODULE.bazel.lock --cache $cache
   --output examples/bant/downloads.json`, and copy the lockfile next to it.

## Findings

bant, a C++ program with abseil and re2 as its only libraries:

| | actions | downloads |
|---|---|---|
| all sources from Bazel's registry | 192 | 200 files, 40 MB |
| abseil and re2 from nixpkgs | 50 | 133 files, 36 MB |

What is left of the downloads is not bant's: rules_kotlin (22 MB) and
protobuf (11 MB), which Bazel's own rule sets pull in for any C++ build.
