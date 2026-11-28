# jaxlib with XLA, for the CPU.
{
  lib,
  stdenv,
  buildBazelPackage,
  bazel_9,
  bazelModules,
  abseil-cpp,
  bazelToolchainRepos,
  llvmPackages_latest,
  python312,
  unzip,
  fetchFromGitHub,
}:
let
  src = fetchFromGitHub {
    owner = "jax-ml";
    repo = "jax";
    tag = "jax-v${version}";
    hash = "sha256-um7ZO79sZCVFW0Ci4igjabBXildH698V1mCKpIBUVe8=";
  };
  version = "0.12.0.1";

  # JAX patches some of its dependencies. Changes to their code go on the
  # packages of nixpkgs, and the libraries built on abseil follow it.
  abseil = abseil-cpp.overrideAttrs (old: {
    patches = old.patches or [ ] ++ [
      # raw_hash_set.patch is part of the abseil of nixpkgs.
      "${src}/third_party/absl/btree.patch"
    ];
  });
  modules = bazelModules.override {
    abseil-cpp = abseil;
    # Changes to their Bazel files go on the system modules.
    modulePatches = {
      protobuf = [ "${src}/third_party/protobuf/protobuf_arena.patch" ];
      grpc = [ "${src}/third_party/grpc/grpc.patch" ];
    };
  };
  pipHub = bazelToolchainRepos.pipHub {
    python = python312;
    packages = {
      # The wheel is made with these.
      inherit (python312.pkgs)
        build
        numpy
        setuptools
        wheel
        ;
      ml_dtypes = python312.pkgs.ml-dtypes;
    };
    headers.numpy = "numpy/_core/include";
  };
in
(buildBazelPackage.override { inherit (llvmPackages_latest) stdenv; }) (finalAttrs: {
  pname = "jaxlib";
  inherit version src;

  bazel = bazel_9;
  nativeBuildInputs = [
    python312
    unzip
  ];

  bazelLock = ./.;
  bazelTargets = [ "//jaxlib/tools:jaxlib_wheel" ];
  bazelFlags = [
    # The compiler of the build environment in place of a downloaded
    # Clang with its sysroot.
    "--config=clang_local"
    # JAX runs actions outside of a sandbox, where the compiler finds
    # the sources that system modules are made of before the installed
    # headers.
    "--spawn_strategy=sandboxed"
    # The installed abseil stands on C++20 types.
    "--cxxopt=-std=c++20"
    "--host_cxxopt=-std=c++20"
    # The libraries of nixpkgs are built by GCC. Clang since 18 mangles
    # constrained templates another way, so abseil::Cord would not be
    # found in them.
    "--cxxopt=-fclang-abi-compat=17"
    "--host_cxxopt=-fclang-abi-compat=17"
    "--inject_repository=pypi=${pipHub}"
    # A version without the suffix of a development build.
    "--repo_env=ML_WHEEL_TYPE=release"
    # Names the wheel after the Python that builds it.
    "--repo_env=HERMETIC_PYTHON_VERSION=${python312.pythonVersion}"
  ];

  systemModules = {
    inherit (modules)
      abseil-cpp
      boringssl
      curl
      grpc
      highway
      jsoncpp
      protobuf
      re2
      snappy
      zlib
      ;
  };

  # Rule sets that only register toolchains here.
  extraUnusedModules = [
    "aspect_rules_esbuild"
    "rules_android"
    "rules_nodejs"
    "rules_rust"
  ];

  # JAX gives pip its whole list of requirements, tests and GPU plugins
  # included. The library needs these two.
  dropExtensions = [ "pip" ];
  repositoryOverrides = bazelToolchainRepos.pythonOverrides python312 // {
    "rules_python++pip+xla_pypi" = pipHub;
    # nixpkgs has farmhash for Linux only.
    ${if stdenv.hostPlatform.isLinux then "xla++third_party_ext+farmhash_archive" else null} =
      modules.farmhash;
    "xla++third_party_ext+hwloc" = modules.hwloc;
    "xla++third_party_ext+robin_map" = modules.robin_map;
    "xla++third_party_ext+net_zstd" = modules.zstd;
    "xla++third_party_ext+org_brotli" = modules.brotli;
    "xla++third_party_ext+org_sqlite" = modules.sqlite;
    "xla++llvm_extension+llvm_xz" = modules.xz;
  };

  installPhase = ''
    runHook preInstall
    mkdir -p $out/${python312.sitePackages}
    unzip -q bazel-bin/jaxlib/tools/dist/jaxlib-*.whl -d $out/${python312.sitePackages}
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    PYTHONPATH=$out/${python312.sitePackages}:${
      python312.pkgs.makePythonPath [
        python312.pkgs.numpy
        python312.pkgs.ml-dtypes
        python312.pkgs.scipy
      ]
    } python3 -c '
    import jaxlib, jaxlib.version
    from jaxlib import _jax
    assert jaxlib.version.__version__ == "${version}", jaxlib.version.__version__
    print("jaxlib", jaxlib.version.__version__)
    '
    runHook postInstallCheck
  '';

  meta = {
    description = "Support library for JAX, with XLA";
    homepage = "https://github.com/jax-ml/jax";
    license = lib.licenses.asl20;
  };
})
