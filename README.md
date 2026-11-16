# bazel-nix

Build Bazel projects in Nix with Bazel itself, taking dependencies from
nixpkgs.

Bazel projects tend to vendor large amounts of third-party dependencies,
which makes them hostile to packaging in downstream distributions that want
to ship security updates across the ecosystem.

This project allows to take dependencies from nixpkgs, wherever a compatible
version is packaged. The remaining downloads are fetched as individual files
listed in a lock file.

**Status: work in progress.** The packages in [examples/](examples) are used
for testing, i.e. `nix build .#bant`.

## Usage

```nix
{ buildBazelPackage, bazelModules, fetchFromGitHub }:
buildBazelPackage (finalAttrs: {
  pname = "bant";
  version = "0.3.7";
  src = fetchFromGitHub { ... };

  bazelLock = ./.;
  bazelTargets = [ "//bant:bant" ];
  bazelFlags = [ "--compilation_mode=opt" ];

  systemModules = with bazelModules; [ abseil-cpp re2 protobuf ];
  unusedModules = [ "rules_kotlin" ];

  installPhase = "install -Dm755 bazel-bin/bant/bant $out/bin/bant";
})
```

`buildBazelPackage` accepts the arguments of `stdenv.mkDerivation`
including `finalAttrs` and `overrideAttrs`, and additionally:

- `bazelLock`: directory with `downloads.json` and `MODULE.bazel.lock`.
- `bazelTargets`: the targets to build.
- `bazelFlags`: extra flags for `bazel build`.
- `systemModules`: Bazel modules that are provided by nixpkgs packages.
  `bazelModules` contains the existing ones and `mkBazelModule` creates a
  new one from a package. The source of the module is kept for its labels,
  `.bzl` and `.proto` files. Its C++ rules are replaced by rules that
  return the installed headers, libraries and programs. Modules needed by
  other system modules are added automatically.

  Bazel 8 loads its proto rules from the protobuf module in every build,
  so `protobuf` is needed here even for projects without `.proto` files.

  The C++ standard has to match the installed headers. abseil from nixpkgs
  needs C++20, also if the project sets C++17.
- `unusedModules`: modules that are part of the dependency graph, but not
  loaded by the build. They are replaced by empty modules and not
  downloaded. An example is rules_kotlin (22 MB), a dependency of protobuf
  and rules_java, which is otherwise downloaded because it registers a
  toolchain.

## Updating the lock

    nix run .#bant.record -- examples/bant

This unpacks and patches the source like the build, runs the analysis phase
of Bazel with network access and writes the URL and hash of every download
to `downloads.json`. Each entry is fetched with `fetchurl`, so an update
only downloads the files that changed.

The result depends on the state of the Bazel registry at the time of
recording.

## Compared to `buildBazelPackage` in nixpkgs

| | nixpkgs | here |
|---|---|---|
| downloads | one fixed-output derivation with everything | one `fetchurl` per file |
| hash | maintained by hand, changes with Bazel and nixpkgs updates | none, the lock lists them |
| update | refetch everything | re-record, refetch what changed |
| libraries | built from Bazel's sources | from nixpkgs via `systemModules` |
| attributes | `fetchAttrs` and `buildAttrs` | plain `mkDerivation` |

Build actions and downloads with and without system modules:

| | actions | downloads |
|---|---|---|
| bant, everything from Bazel's registry | 192 | 200 files, 40 MB |
| bant, with abseil, re2 and protobuf from nixpkgs | 50 | 107 files, 3.3 MB |
| perf_to_profile, everything from Bazel's registry | did not finish | 86 MB or more |
| perf_to_profile, with protobuf, abseil, BoringSSL, gflags and zlib from nixpkgs | 45 | 123 files, 3.7 MB |

Envoy without system modules downloads 1,272 files (1.6 GB). One of them is
the list of Go releases, which has no fixed hash.

## Not supported yet

- Libraries built by macros that call `native.cc_library`.
- Toolchains other than C++ (Java, Python, Go, Rust).
