# bazel-nix

Builds Bazel projects in the Nix sandbox with Bazel itself. Libraries and
toolchains come from nixpkgs wherever a compatible version is packaged.
Everything else Bazel wants to download is listed in a lock file and
fetched one file at a time.

This is work in progress. The packages in [examples/](examples) are the
tests, for example `nix build .#bant`.

## Usage

```nix
{ buildBazelModule, bazelSystemModules, fetchFromGitHub }:
buildBazelModule (finalAttrs: {
  pname = "bant";
  version = "0.3.7";
  src = fetchFromGitHub { ... };

  bazelLock = ./.;
  bazelTargets = [ "//bant:bant" ];
  bazelFlags = [ "--compilation_mode=opt" ];

  systemModules = {
    inherit (bazelSystemModules) abseil-cpp re2 protobuf;
  };

  installPhase = "install -Dm755 bazel-bin/bant/bant $out/bin/bant";
})
```

Record what Bazel downloads into the `bazelLock` directory, then build:

    nix run .#bant.record -- examples/bant
    nix build .#bant

`buildBazelModule` extends `stdenv.mkDerivation`. It uses Bazel 8 unless
`bazel` is set.

## System modules

A system module is a Bazel module's source with its C++ rules replaced.
Its library targets provide the headers and libraries that the nixpkgs
package installs, and its binary targets are the installed programs.
Labels, `.bzl` files and `.proto` files stay where projects expect them.

```nix
# Name of the Bazel module -> system module that replaces it.
systemModules = {
  # Ready-made, from nix/modules. gRPC brings abseil-cpp and protobuf along.
  inherit (bazelSystemModules) grpc re2;

  # Your own, for a library that nix/modules lacks.
  libuv = mkBazelSystemModule {
    package = libuv;
    libraries = [ "uv" ];
  };
};
```

Without further arguments a system module has a target for its name and
for each of its libraries, here `//:libuv` and `//:uv`. `targets` adds
names, and `src` keeps the Bazel files of the source for projects that
load `.bzl` files or generate code with them.

[nix/modules](nix/modules) has more examples, and
[nix/mk-bazel-system-module.nix](nix/mk-bazel-system-module.nix) describes all arguments.

Depending on the project, system modules need flags:

```nix
bazelFlags = [
  # For projects that turn the sandbox off. Without it the compiler finds
  # the sources of the module before the installed headers.
  "--spawn_strategy=sandboxed"
  # For projects on an older standard. The installed headers set it, and
  # abseil from nixpkgs needs C++20.
  "--cxxopt=-std=c++20"
  "--host_cxxopt=-std=c++20"
  # For projects built with Clang. The libraries of nixpkgs are built
  # with GCC, and Clang 18 changed how constrained templates are mangled.
  "--cxxopt=-fclang-abi-compat=17"
  "--host_cxxopt=-fclang-abi-compat=17"
];
```

Bazel 8 loads its proto rules from the protobuf module in every build, so
`protobuf` belongs in `systemModules` even for projects without `.proto`
files.

Binaries and shared libraries are linked with `--as-needed`, so they only
depend on the nixpkgs libraries they use. Set `linkAsNeeded = false` for
projects with a library that relies on symbols another library links in.
TensorFlow is one.

### Patched dependencies

```nix
let
  modules = bazelSystemModules.override {
    # A patch to the code goes on the package. protobuf, re2 and gRPC
    # are rebuilt against this abseil.
    abseil-cpp = abseil-cpp.overrideAttrs (old: {
      patches = old.patches or [ ] ++ [ "${src}/third_party/absl/btree.patch" ];
    });
    # A patch to the Bazel files goes on the system module.
    modulePatches.grpc = [ "${src}/third_party/grpc/grpc.patch" ];
  };
in
buildBazelModule {
  systemModules = {
    inherit (modules) abseil-cpp protobuf grpc;
  };
  # ...
}
```

Patches for a dependency that Bazel fetches go to the package:

```nix
buildBazelModule {
  modulePatches.pybind11_protobuf = [ ./protobuf-34.patch ];
  # ...
}
```

## Fewer downloads

Bazel fetches every module in the dependency graph and every toolchain
that is registered, whether the targets need them or not. The recording
finds the modules that are never used and leaves them empty. The rest is
up to the package:

```nix
# The recording misses modules that are fetched and only register a
# toolchain.
extraUnusedModules = [ "rules_kotlin" ];

# It also empties modules that are never fetched. This keeps one that
# the dependency graph needs anyway.
usedModules = [ "googleapis-cc" ];

# Extensions that download SDKs, named like the variable that
# use_extension is assigned to in MODULE.bazel.
dropExtensions = [ "llvm" "go_sdk" ];
# register_toolchains calls for downloaded compilers.
dropToolchains = [ "@llvm_toolchain//:all" ];
```

## Toolchains from nixpkgs

Repositories that module extensions create are replaced by their canonical
name, which `bazel mod dump_repo_mapping ""` prints.
`bazelToolchainRepos` has replacements for common ones:

```nix
repositoryOverrides =
  bazelToolchainRepos.jdkOverrides jdk25_headless
  // bazelToolchainRepos.pythonOverrides python312
  // bazelToolchainRepos.rustOverrides rustPackages
  // {
    "envoy_toolshed++sysroot_extension+sysroot_linux_amd64" = bazelToolchainRepos.sysroot;
  };
```

Fetched scripts start with `#!/usr/bin/env bash` or `#!/usr/bin/env
python3`, which the Nix sandbox lacks. The build rewrites these lines to
stdenv's tools and to the packages in:

```nix
toolPackages = [ python312 ];
```

Actions that call a program by name, like a genrule running `perl`, find
these packages on their `PATH`.

`fixFetched` runs in the directory of fetched repositories and patches
what the rewriting misses:

```nix
# This rule runs "bash" by name with an empty PATH. $bazelShell is a
# bash with the tools on its PATH.
fixFetched = ''
  sed -i "s|\"//conditions:default\": \"bash\"|\"//conditions:default\": \"$bazelShell\"|" \
    cel-cpp+/bazel/antlr.bzl
'';
```

### Python packages

`pipHub` replaces the repository that rules_python's `pip.parse` creates
with Python packages from nixpkgs:

```nix
let
  pipHub = bazelToolchainRepos.pipHub {
    python = python312;
    packages = { inherit (python312.pkgs) numpy setuptools wheel; };
    # C headers, offered as //numpy:numpy_headers.
    headers.numpy = "numpy/_core/include";
    # Only needed when the result runs, so offered empty.
    absent = [ "scipy" ];
  };
in
buildBazelModule {
  dropExtensions = [ "pip" ];
  # The canonical name of the hub that MODULE.bazel calls "pypi".
  repositoryOverrides."rules_python++pip+pypi" = pipHub;
  # ...
}
```

### CUDA

The projects that use `rules_ml_toolchain` download the CUDA libraries
unless they are told where each group is installed:

```nix
bazelFlags = [
  "--config=cuda"
  "--repo_env=HERMETIC_CUDA_VERSION=${cudaPackages.cudaMajorMinorVersion}"
  "--repo_env=LOCAL_CUDA_PATH=${symlinkJoin { name = "cuda"; paths = [ /* cudaPackages.* */ ]; }}"
  "--repo_env=LOCAL_CUDNN_PATH=${cudaPackages.cudnn}"
];
```

[examples/jaxlib](examples/jaxlib/package.nix) builds the CUDA plugin of
JAX this way when `cudaSupport` is set, with Clang compiling the CUDA
sources. A build with other targets fetches other files, so it has a
recording of its own in `examples/jaxlib/cuda`.

Projects that build protobuf's or gRPC's Python modules get them from
nixpkgs with `bazelSystemModules.override { bazelPythonPackages = python312.pkgs; }`.

[examples/envoy](examples/envoy/package.nix),
[examples/jaxlib](examples/jaxlib/package.nix) and
[examples/tensorflow](examples/tensorflow/package.nix) are complete
packages.

## Recording

    nix run .#bant.record -- examples/bant

This unpacks and patches the source like the build does, runs Bazel's
analysis phase with network access, and writes `MODULE.bazel.lock` and
`bazel-nix.lock.json` to the directory. Both are generated:

```json
{
  "moduleLockOf": "x86_64-linux",
  "systems": {
    "x86_64-linux": {
      "unusedModules": ["googletest", "rules_pkg", "stardoc"],
      "moduleVersions": {
        "bazel_skylib": "1.9.2"
      }
    }
  },
  "downloads": [
    {
      "url": "https://bcr.bazel.build/bazel_registry.json",
      "sha256": "8a28e4aff06ee60aed2a8c281907fb8bcbf3b753c91fb5a5c57da3215d5b3497"
    }
  ]
}
```

- Every entry of `downloads` becomes a `fetchurl`, so an update only
  fetches the files that changed.
- `unusedModules` are left empty in the build.
- `moduleVersions` are pinned in the build, so Bazel reads one version's
  registry files per module.

A recording on another system adds to the same two files. A download that
only some systems fetch names them:

```json
{
  "url": "https://gitlab.arm.com/kleidi/kleidiai/-/archive/0ec849c4.zip",
  "sha256": "…",
  "systems": ["aarch64-darwin"]
}
```

`MODULE.bazel.lock` belongs to the system in `moduleLockOf`. The entries
that differ on another system are kept under its name as `moduleLock`. A
system without a recording builds with that of another one, which works
where the nixpkgs toolchains leave nothing platform specific to fetch.

A recording starts from the previous `unusedModules`. After an update that
needs one of them, start from scratch:

    nix run .#bant.record -- --fresh examples/bant

Some source files depend on the toolchain. crate_universe's lock file, for
example, changes with the Rust version. The recording regenerates such
files and keeps them beside the lock:

```nix
recordedFiles = [ "Cargo.Bazel.envoy.lock" ];
recordEnv.CARGO_BAZEL_REPIN = "true";
```

crate_universe downloads each crate of a `Cargo.lock` by itself. The
fetcher of nixpkgs gets the same files with one hash, and they stay out
of the lock:

```nix
cargoDeps = [
  (rustPlatform.fetchCargoVendor {
    inherit (finalAttrs) pname version src;
    hash = "sha256-Pl5FkT/g1GSnNOZqrUYvXPowD86KpDPVUapQvjblVfk=";
  })
];
```

## Compared to `buildBazelPackage` in nixpkgs

| | nixpkgs | bazel-nix |
|---|---|---|
| downloads | one fixed-output derivation with everything | one `fetchurl` per file |
| hash | maintained by hand, changes with Bazel and nixpkgs updates | listed in the lock |
| update | fetch everything again | record again, fetch what changed |
| libraries | built from the sources Bazel downloads | nixpkgs packages through `systemModules` |

What Bazel downloads for the same targets, without and with bazel-nix:

| project | plain Bazel | bazel-nix | taken from nixpkgs |
|---|---|---|---|
| bant | 200 files | 32 files | 3 libraries |
| Envoy | 1,272 files | 327 files | 20 libraries, 143 crates, JDK, Python, Rust, sysroot |
| jaxlib | 710 files | 70 files | 17 libraries, Python packages |

Fewer downloads also mean less to build. Envoy goes from 10,086 build
actions to 7,991, and its `MODULE.bazel.lock` from 191 KB to 45 KB.
TensorFlow was only built with bazel-nix and records 96 files.

## Limitations

- A system module still builds libraries from source when a macro creates
  them through `native.cc_library`.
- Go is unsupported. `bazelSystemModules.rules_go` turns the Go rules into
  no-ops, which is enough for dependencies that ship Go libraries beside
  the C++ ones a project uses.
- bant, verible and protoc-gen-js build on x86_64-linux, aarch64-linux
  and aarch64-darwin. jaxlib, TensorFlow and TensorFlow Lite build on
  x86_64-linux and aarch64-darwin. perf_data_converter needs Linux, and
  Envoy is only built on x86_64-linux.
- On macOS the toolchain is the one `rules_cc` configures, patched to
  compile Objective-C with the compiler of nixpkgs. Projects that need
  the rules of `apple_support` for more than that are untested.
