# bazel-nix

Experiments in building Bazel projects in Nix with real Bazel, from
individually fetched downloads and libraries from nixpkgs.

Working name. Local only.

## Use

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

`buildBazelPackage` takes what `stdenv.mkDerivation` takes, with
`finalAttrs` and `overrideAttrs` working as usual.

- `bazelLock` is a directory with `downloads.json` and
  `MODULE.bazel.lock`. `nix run .#bant.record -- examples/bant` writes both
  in seconds: it unpacks and patches the source like the build, lets Bazel
  analyse the targets with network access, and notes every download with
  its URL and hash. Nix fetches each one separately, so there is no hash to
  maintain and an update refetches only what changed.
- `systemModules` lists libraries to take from nixpkgs. `bazelModules` has
  them ready, and stand-ins that others need follow by themselves.
  `mkBazelModule` makes new ones from a package: the module source stays,
  with its labels, `.bzl` and `.proto` files, and only the C++ rules are
  swapped for ones giving the installed headers, libraries and programs.
- `unusedModules` empties modules of the dependency graph that the build
  never loads from.

Against `buildBazelPackage` of nixpkgs:

| | nixpkgs | here |
|---|---|---|
| downloads | one fixed-output derivation with everything | one `fetchurl` per file |
| hash | by hand, changes with Bazel and with nixpkgs | none, the lock lists them |
| update | refetch all | `nix run .#pkg.record`, refetch what changed |
| libraries | built from Bazel's sources | `systemModules` from nixpkgs |
| attributes | `fetchAttrs` and `buildAttrs` | those of `mkDerivation` |

## Findings

| | actions | downloads |
|---|---|---|
| bant, all from Bazel's registry | 192 | 200 files, 40 MB |
| bant, abseil, re2 and protobuf from nixpkgs | 50 | 107 files, 3.3 MB |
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
  so protobuf cannot be emptied. bant lists the stand-in for that reason.
- Envoy with nothing replaced: 1,272 files, 1.6 GB, a lockfile of 2,848
  lines, and one download without a fixed content (the list of Go releases).
- nixpkgs installs no `protoc-gen-cpp`. The stand-in's proto toolchain
  uses the generator built into protoc.
- Stand-ins use the `cc_library` of rules_cc and keep the visibility of
  the real targets.

## Open

- Libraries built by macros that call `native.cc_library`.
- Toolchains other than C++ (Java, Python, Go, Rust).
- The recording is not hermetic: it uses the registry as it is that day.
