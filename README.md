# bazel-nix

Experiments in building Bazel projects in Nix with real Bazel, from
individually fetched downloads and libraries from nixpkgs.

Working name. Local only.

## Pieces

- `nix/build-bazel.nix` runs Bazel in the sandbox against a repository
  cache that `nix/repository-cache.nix` assembles from one `fetchurl` per
  file. The list of files is `downloads.json`, written by the record script.
- `nix/system-module.nix` turns the source of a Bazel module into a
  stand-in for the nixpkgs package of the same library, used through
  `--override_module`. The BUILD files stay, so all labels, `.bzl` files and
  `.proto` files are where projects expect them. Only the C++ rules are
  swapped: a library offers the installed headers and libraries, a binary
  is the installed program. The module's own dependencies are cut down to
  the ones named, since it builds nothing.
- Sources that have no usable Bazel files (zlib, gflags) get their targets
  listed by hand.
- `unusedModules` empties modules of the dependency graph that the build
  never loads from.

## Recording

In the project source, with network access:

    nix develop .#bant -c $(nix build .#bant.record --print-out-paths) examples/bant

This builds once with an empty cache and writes `downloads.json` and
`MODULE.bazel.lock`. URLs come from the lockfile, the registry's
`source.json` files and Bazel's log of repository rules. A download whose
URL cannot be found fails the recording.

## Findings

| | actions | downloads |
|---|---|---|
| bant, all from Bazel's registry | 192 | 200 files, 40 MB |
| bant, abseil and re2 from nixpkgs | 50 | 141 files, 15 MB |
| perf_to_profile, all from Bazel's registry | not finished | 86 MB or more |
| perf_to_profile, protobuf, abseil, BoringSSL, gflags, zlib from nixpkgs | 45 | 123 files, 3.7 MB |

- Bazel takes a cached file only when an empty `id-<hash>` file beside it
  names the same source.
- Bazel hands actions an empty environment. The compiler wrapper of
  nixpkgs needs its `NIX_*` variables to find build inputs such as libelf,
  so they are passed with `--action_env`.
- The headers of an installed library fix the C++ standard. abseil from
  nixpkgs needs C++20 where perf_data_converter asks for C++17.
- A module's dependency graph matters even when nothing is built from
  it. With abseil's real `MODULE.bazel`, rules_go joined the graph and its
  extension fetched the list of Go releases, an unpinned download.
- rules_kotlin (22 MB) arrives through protobuf and rules_java and
  registers a toolchain, which is enough to fetch it.
- Bazel 8 loads its proto rules from the protobuf module in every build,
  so protobuf cannot be emptied. bant's remaining 11 MB are that.
- nixpkgs installs no `protoc-gen-cpp`. The stand-in's proto toolchain
  uses the generator built into protoc.
- Stand-ins use the `cc_library` of rules_cc and keep the visibility of
  the real targets.

## Open

- Libraries built by macros that call `native.cc_library`.
- Toolchains other than C++ (Java, Python, Go, Rust).
- The recording is not hermetic: it uses the registry as it is that day.
