# bazel-nix

Builds Bazel projects in the Nix sandbox with Bazel itself. Libraries and
toolchains come from nixpkgs wherever a compatible version is packaged.
Everything else Bazel wants to download is listed in a lock file and
fetched one file at a time.

**Status: work in progress.** The packages in [examples/](examples) serve
as tests, for example `nix build .#bant`.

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

  installPhase = "install -Dm755 bazel-bin/bant/bant $out/bin/bant";
})
```

Then record what Bazel downloads, and build:

    nix run .#bant.record -- examples/bant
    nix build .#bant

`buildBazelPackage` extends `stdenv.mkDerivation` with these arguments:

| argument | meaning |
|---|---|
| `bazelLock` | Directory with the two files of the recording. |
| `bazelTargets` | Labels to build. |
| `bazelFlags` | Further options of `bazel build`. |
| `bazel` | The Bazel to use. Bazel 8 by default. |
| `systemModules` | Bazel modules provided by nixpkgs packages. See below. |
| `linkAsNeeded` | Link only the libraries of system modules that a result takes symbols from. On by default. Turn it off for projects whose libraries find symbols through the dependencies of another one of them. |
| `extraUnusedModules` | Modules to leave empty besides the ones the recording finds. For modules that are fetched, give the build nothing and escape detection, such as rule sets that only register a toolchain. |
| `usedModules` | Modules the recording must leave alone. |
| `dropExtensions` | Names that `MODULE.bazel` binds `use_extension` results to. Their tags and repositories are removed, so the extension fetches nothing. |
| `dropToolchains` | Labels whose `register_toolchains` calls are removed, such as downloaded compilers. |
| `repositoryOverrides` | Canonical repository name to directory, for repositories that module extensions create. |
| `toolPackages` | Packages with programs that build actions expect in `/bin` or `/usr/bin`. Interpreter lines of fetched scripts are rewritten to point at them. |
| `fixFetched` | Shell commands to run in the directory of fetched repositories before the build. |
| `recordedFiles` | Files of the source that the recording rewrites. They are kept beside the lock and restored in the build. |
| `recordEnv` | Environment variables for the recording. |

## System modules

A system module is the source of a Bazel module with its C++ rules
replaced. A library target offers the installed headers and libraries of
the nixpkgs package, and a binary target is the installed program. Labels,
`.bzl` files and `.proto` files stay where projects expect them.

`bazelModules` has ready-made ones in [nix/modules](nix/modules), and adds
the system modules that others depend on automatically.

`mkBazelModule` makes one from any package, for `systemModules` beside the
ready-made ones:

```nix
systemModules = [
  bazelModules.abseil-cpp
  (mkBazelModule {
    package = libuv;
    targets = [ "//:libuv" ];
    libraries = [ "uv" ];
  })
];
```

The usual arguments are `libraries` (installed libraries to link, as names
or patterns like `absl_*`), `binaries` (target name to installed program),
`targets` (labels of the libraries, for a source without usable Bazel
files) and `deps` (system modules whose headers the installed ones
include). The rest is described in
[nix/mk-bazel-module.nix](nix/mk-bazel-module.nix).

Things to know when using them:

- Actions have to run sandboxed (`--spawn_strategy=sandboxed`). Without a
  sandbox the compiler finds the module's own sources before the installed
  headers.
- The C++ standard has to match the installed headers. abseil from nixpkgs
  needs C++20, even when the project asks for C++17.
- Bazel 8 loads its proto rules from the protobuf module in every build,
  so `protobuf` belongs in `systemModules` even for projects without
  `.proto` files.
- A project built with Clang against the GCC-built libraries of nixpkgs
  needs `-fclang-abi-compat=17`, because newer Clang versions mangle
  constrained templates differently.

### Patched dependencies

Some projects patch their dependencies. Patches to the code of a library go
on the nixpkgs package, which is passed to `bazelModules.override`.
protobuf, re2 and gRPC are rebuilt against the abseil given there. Patches
to the Bazel files of a dependency go to `modulePatches`:

```nix
bazelModules.override {
  abseil-cpp = abseil-cpp.overrideAttrs (old: {
    patches = old.patches or [ ] ++ [ ./btree.patch ];
  });
  modulePatches.grpc = [ ./grpc.patch ];
}
```

## Toolchains and Python packages

`bazelToolchainRepos` has replacements for repositories that rule sets
download, for use in `repositoryOverrides`: the JDK, the Python interpreter
and the Rust toolchain of nixpkgs, a sysroot, and `pipHub`, which stands in
for the repository that `pip.parse` of rules_python creates and holds
Python packages of nixpkgs.

Projects that build Python modules of protobuf or gRPC pass
`bazelPythonPackages` to `bazelModules.override`. The system modules then
offer the Python packages of nixpkgs under the labels Bazel would build.

[examples/jaxlib](examples/jaxlib/package.nix) and
[examples/envoy](examples/envoy/package.nix) show all of this together.

## Recording

    nix run .#bant.record -- examples/bant

The recording unpacks and patches the source like the build does, runs the
analysis phase of Bazel with network access, and writes two files to the
given directory. Both are generated. Your own choices live in the package.

- `MODULE.bazel.lock`
- `bazel-nix.lock.json`:
  - `downloads`: URL and hash of every download. Each one becomes a
    `fetchurl`, so an update only fetches the files that changed.
  - `unusedModules`: modules that are never fetched, or fetched and outside
    the targets. Modules that the analysis fails without are kept.
  - `moduleVersions`: the version every module resolved to. The build pins
    them, so Bazel reads the registry files of one version only.

A recording starts from the unused modules of the previous one. When one of
them comes into use, pass `--fresh`:

    nix run .#bant.record -- --fresh examples/bant

## Compared to `buildBazelPackage` in nixpkgs

| | nixpkgs | bazel-nix |
|---|---|---|
| downloads | one fixed-output derivation with everything | one `fetchurl` per file |
| hash | maintained by hand, changes with Bazel and nixpkgs updates | listed in the lock |
| update | fetch everything again | record again, fetch what changed |
| libraries | built from the sources Bazel downloads | nixpkgs packages through `systemModules` |

Measured on the examples:

| | build actions | downloads | `MODULE.bazel.lock` |
|---|---|---|---|
| bant, everything from the Bazel registry | 192 | 200 files, 40 MB | |
| bant, 3 system modules | 50 | 32 files | 25 KB |
| perf_to_profile, 5 system modules | 45 | 35 files | 26 KB |
| Envoy, everything from the Bazel registry | 10,086 | 1,272 files, 1.6 GB | 191 KB |
| Envoy, 16 system modules, toolchains from nixpkgs | 8,159 | 494 files | 47 KB |
| jaxlib, everything from the Bazel registry | 20,122 | 710 files | 1.5 MB |
| jaxlib wheel, 10 system modules, LLVM built from source | 20,023 | 75 files | 187 KB |

The jaxlib rows are different targets: the first builds the library only,
the second the whole wheel.

## Limitations

- System modules whose libraries are created by macros calling
  `native.cc_library`. Those calls are left as they are.
- Go is unsupported. `bazelModules.rules_go` provides the Go rules as
  no-ops, for dependencies that describe Go libraries beside their C++ ones.
- Recordings are per platform. Only x86_64-linux is tested, and the
  rewriting of interpreter lines is untested on macOS.
