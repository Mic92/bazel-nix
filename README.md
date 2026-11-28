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

  systemModules = {
    inherit (bazelModules) abseil-cpp re2 protobuf;
  };

  installPhase = "install -Dm755 bazel-bin/bant/bant $out/bin/bant";
})
```

Then record what Bazel downloads, and build:

    nix run .#bant.record -- examples/bant
    nix build .#bant

`buildBazelPackage` extends `stdenv.mkDerivation`. `bazelLock` is the
directory with the two files of the recording, and `bazel` selects another
Bazel than the default Bazel 8.

## System modules

A system module is the source of a Bazel module with its C++ rules
replaced. A library target offers the installed headers and libraries of
the nixpkgs package, and a binary target is the installed program. Labels,
`.bzl` files and `.proto` files stay where projects expect them.

```nix
# Name of the Bazel module -> what stands in for it.
systemModules = {
  # Ready-made, from nix/modules. gRPC brings abseil-cpp and protobuf along.
  inherit (bazelModules) grpc re2;

  # Your own, for a library that nix/modules lacks.
  libuv = mkBazelModule {
    package = libuv;
    # The source of libuv has no Bazel files, so the labels are listed.
    targets = [ "//:libuv" ];
    libraries = [ "uv" ];
  };
};
```

[nix/modules](nix/modules) has more examples, and
[nix/mk-bazel-module.nix](nix/mk-bazel-module.nix) describes all arguments.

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
  # with GCC, and Clang since 18 mangles constrained templates another way.
  "--cxxopt=-fclang-abi-compat=17"
  "--host_cxxopt=-fclang-abi-compat=17"
];
```

Bazel 8 loads its proto rules from the protobuf module in every build, so
`protobuf` belongs in `systemModules` even for projects without `.proto`
files.

Results link only the libraries of system modules they take symbols from.
`linkAsNeeded = false` turns that off, for projects whose libraries find
symbols through the dependencies of another one of them.

### Patched dependencies

```nix
let
  modules = bazelModules.override {
    # A patch to the code goes on the package. protobuf, re2 and gRPC
    # are rebuilt against this abseil.
    abseil-cpp = abseil-cpp.overrideAttrs (old: {
      patches = old.patches or [ ] ++ [ "${src}/third_party/absl/btree.patch" ];
    });
    # A patch to the Bazel files goes on the system module.
    modulePatches.grpc = [ "${src}/third_party/grpc/grpc.patch" ];
  };
in
buildBazelPackage {
  systemModules = {
    inherit (modules) abseil-cpp protobuf grpc;
  };
  # ...
}
```

## Fewer downloads

Bazel fetches every module in the dependency graph and every toolchain
that is registered, whether the targets need them or not. The recording
finds the modules that are never used and leaves them empty. The rest is
up to the package:

```nix
# A module the recording cannot see through: fetched, used by nothing,
# and only registering a toolchain.
extraUnusedModules = [ "rules_kotlin" ];

# The opposite: never fetched, and still needed in the graph.
usedModules = [ "googleapis-cc" ];

# Module extensions that download SDKs, by the name MODULE.bazel binds
# them to, and register_toolchains calls by their label.
dropExtensions = [ "llvm" "go_sdk" ];
dropToolchains = [ "@llvm_toolchain//:all" ];
```

## Toolchains from nixpkgs

Repositories that module extensions create are replaced by canonical name.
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
python3`. The build rewrites these lines to the tools of stdenv and to:

```nix
toolPackages = [ python312 ];
```

What the rewriting does not reach is fixed by hand, in the directory of
fetched repositories:

```nix
# A rule that runs "bash" by name, with no PATH to find it on.
# $bazelShell is a bash that knows the tools.
fixFetched = ''
  sed -i "s|\"//conditions:default\": \"bash\"|\"//conditions:default\": \"$bazelShell\"|" \
    cel-cpp+/bazel/antlr.bzl
'';
```

### Python packages

`pipHub` stands in for the repository that `pip.parse` of rules_python
creates, with Python packages of nixpkgs:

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
buildBazelPackage {
  dropExtensions = [ "pip" ];
  # The canonical name of the hub that MODULE.bazel calls "pypi".
  repositoryOverrides."rules_python++pip+pypi" = pipHub;
  # ...
}
```

Projects that build the Python modules of protobuf or gRPC get the ones of
nixpkgs with `bazelModules.override { bazelPythonPackages = python312.pkgs; }`.

[examples/envoy](examples/envoy/package.nix) and
[examples/jaxlib](examples/jaxlib/package.nix) use all of the above.

## Recording

    nix run .#bant.record -- examples/bant

This unpacks and patches the source like the build does, runs the analysis
phase of Bazel with network access, and writes `MODULE.bazel.lock` and
`bazel-nix.lock.json` to the directory. Both are generated:

```json
{
  "unusedModules": ["googletest", "rules_pkg", "stardoc"],
  "moduleVersions": {
    "bazel_skylib": "1.9.2"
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
- `moduleVersions` are pinned in the build, so Bazel reads the registry
  files of one version only.

A recording starts from the unused modules of the previous one. When one of
them comes into use, find them anew:

    nix run .#bant.record -- --fresh examples/bant

Some projects have files that depend on the toolchain, like the lock file
of crate_universe with another Rust version. The recording rewrites them
and keeps them beside the lock:

```nix
recordedFiles = [ "Cargo.Bazel.envoy.lock" ];
recordEnv.CARGO_BAZEL_REPIN = "true";
```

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
| bant, 3 system modules | 145 | 32 files | 25 KB |
| perf_to_profile, 5 system modules | 146 | 35 files | 26 KB |
| Envoy, everything from the Bazel registry | 10,086 | 1,272 files, 1.6 GB | 191 KB |
| Envoy, 16 system modules, toolchains from nixpkgs | 8,159 | 494 files | 47 KB |
| jaxlib, everything from the Bazel registry | 20,122 | 710 files | 1.5 MB |
| jaxlib wheel, 10 system modules, LLVM built from source | 20,023 | 75 files | 187 KB |

Actions include the links Bazel makes for each installed library, about
100 for abseil. The jaxlib rows are different targets: the first builds the library only,
the second the whole wheel.

## Limitations

- System modules whose libraries are created by macros calling
  `native.cc_library`. Those calls are left as they are.
- Go is unsupported. `bazelModules.rules_go` provides the Go rules as
  no-ops, for dependencies that describe Go libraries beside their C++ ones.
- Recordings are per platform. Only x86_64-linux is tested, and the
  rewriting of interpreter lines is untested on macOS.
