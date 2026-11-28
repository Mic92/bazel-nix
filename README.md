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

- `bazelLock`: directory with the files written by the recording.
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
  needed by the build. They are replaced by empty modules and not
  downloaded. The recording detects them, so this is only needed for
  modules it cannot detect, such as rule sets that only register a
  toolchain.
- `usedModules`: modules the recording has to leave alone.
- `dropExtensions`, `dropToolchains`: module extensions and
  `register_toolchains` calls to remove from `MODULE.bazel`, such as
  downloaded compilers and SDKs.
- `repositoryOverrides`: canonical repository name to directory, for
  repositories created by module extensions. `bazelToolchainRepos` has
  replacements for the JDK, Python, Rust, sysroots and the pip hub of
  rules_python (`pipHub`), all taken from nixpkgs.
- `toolPackages`: packages with programs that actions expect in `/bin` or
  `/usr/bin`. Interpreter lines of fetched scripts are rewritten to them.
- `fixFetched`: shell commands to run in the directory of fetched
  repositories before the build.
- `recordedFiles`, `recordEnv`: files of the source that the recording
  rewrites, and environment variables for the recording.

## System modules

`mkBazelModule` takes a nixpkgs `package` and additionally:

- `libraries`: installed libraries to link, as names or patterns like
  `absl_*`.
- `binaries`: target name to installed program.
- `targets`: labels of the libraries, for packages whose source has no
  usable Bazel files.
- `deps`: system modules whose headers the installed headers include.
- `ruleSets`: other modules that the Bazel files of the module load from.
- `defines`: macros that users of the installed headers have to define.
- `sourceHeaders`: path in the source tree to installed header or
  directory, for projects that include headers by their source path.
- `prepare`: shell commands to run on the source before the conversion.

Projects that patch a dependency apply code patches to the nixpkgs package
and pass it to `bazelModules.override`. Patches to the Bazel files of the
dependency go to `modulePatches`:

```nix
bazelModules.override {
  abseil-cpp = abseil-cpp.overrideAttrs (old: {
    patches = old.patches or [ ] ++ [ ./btree.patch ];
  });
  modulePatches.grpc = [ ./grpc.patch ];
}
```

System modules need sandboxed actions (`--spawn_strategy=sandboxed`).

## Updating the lock

    nix run .#bant.record -- examples/bant

This unpacks and patches the source like the build, runs the analysis phase
of Bazel with network access and writes two files to the directory. Both
are generated and never edited by hand. What you decide goes into the
package: `unusedModules`, `usedModules` and the other attributes.

- `MODULE.bazel.lock`: the lock file of Bazel.
- `bazel-nix.lock.json`, with three entries:
  - `downloads`: URL and hash of every download. Each one is fetched with
    `fetchurl`, so an update only downloads the files that changed.
  - `unusedModules`: modules that are not fetched, or fetched and not part
    of the targets. The analysis is repeated without them. Modules that
    the analysis fails without are kept.
  - `moduleVersions`: the version every module resolved to. The build pins
    them, so Bazel only reads the registry files of one version.

A recording starts from the unused modules of the last one. When one of
them came into use, `nix run .#bant.record -- --fresh examples/bant` finds
them anew.

The result depends on the state of the Bazel registry at the time of
recording, and is valid for the platform it was recorded on.

## Compared to `buildBazelPackage` in nixpkgs

| | nixpkgs | here |
|---|---|---|
| downloads | one fixed-output derivation with everything | one `fetchurl` per file |
| hash | maintained by hand, changes with Bazel and nixpkgs updates | none, the lock lists them |
| update | refetch everything | re-record, refetch what changed |
| libraries | built from Bazel's sources | from nixpkgs via `systemModules` |
| attributes | `fetchAttrs` and `buildAttrs` | plain `mkDerivation` |

Build actions and downloads:

| | actions | downloads | lock file |
|---|---|---|---|
| bant, everything from Bazel's registry | 192 | 200 files, 40 MB | |
| bant, with abseil, re2 and protobuf from nixpkgs | 50 | 32 files | 25 KB |
| perf_to_profile, with 5 system modules | 45 | 35 files | 26 KB |
| Envoy, everything from Bazel's registry | 10,086 | 1,272 files, 1.6 GB | 191 KB |
| Envoy, with 16 system modules and toolchains from nixpkgs | 7,951 | 494 files | 47 KB |
| jaxlib, everything from Bazel's registry | 20,122 | 710 files | 1.5 MB |
| jaxlib, with 10 system modules, LLVM from source | 14,528 | 75 files | 187 KB |
| jaxlib wheel, same setup | 19,785 | 75 files | 187 KB |

## Not supported yet

- Libraries built by macros that call `native.cc_library`.
- Go: `bazelModules.rules_go` only provides the rules as no-ops, for
  dependencies that describe Go libraries next to the C++ ones.
- Platforms other than x86_64-linux. Recordings are per platform, and
  macOS is untested.
