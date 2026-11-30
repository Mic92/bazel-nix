# jaxlib with XLA, for the CPU or with the CUDA plugin beside it.
{
  lib,
  stdenv,
  buildBazelModule,
  bazel_9,
  bazelSystemModules,
  abseil-cpp,
  bazelToolchainRepos,
  llvmPackages_latest,
  python312,
  unzip,
  fetchFromGitHub,
  runCommand,
  symlinkJoin,
  autoAddDriverRunpath,
  cudaSupport ? false,
  cudaPackages,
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
  modules = bazelSystemModules.override {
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

  # rules_ml_toolchain downloads the CUDA libraries unless it is told
  # where they are installed, in one directory per group.
  installed =
    name: packages:
    symlinkJoin {
      inherit name;
      paths = lib.concatMap (
        package: map (output: package.${output}) (lib.remove "static" package.outputs)
      ) packages;
    };
  cudaToolkit = with cudaPackages; [
    cuda_crt
    cuda_cudart
    cuda_culibos
    cuda_cupti
    cuda_nvcc
    cuda_nvdisasm
    cuda_nvml_dev
    cuda_nvprune
    cuda_nvrtc
    cuda_profiler_api
    libcublas
    libcufft
    libcurand
    libcusolver
    libcusparse
    libnvfatbin
    libnvjitlink
    libnvptxcompiler
    libnvvm
    nvtx
  ];
  cuda = installed "cuda" cudaToolkit;
  # XLA expects these headers laid out like their source.
  cccl = runCommand "cccl" { } ''
    mkdir -p $out/thrust $out/cub $out/libcudacxx/include
    ln -s ${cudaPackages.cccl}/include/thrust $out/thrust/thrust
    ln -s ${cudaPackages.cccl}/include/cub $out/cub/cub
    ln -s ${cudaPackages.cccl}/include/cuda ${cudaPackages.cccl}/include/nv $out/libcudacxx/include/
  '';
  cudaMajor = lib.versions.major cudaPackages.cudaMajorMinorVersion;
in
(buildBazelModule.override { inherit (llvmPackages_latest) stdenv; }) (finalAttrs: {
  pname = "jaxlib";
  inherit version src;

  bazel = bazel_9;
  # The GPU side has no such option.
  hardeningDisable = lib.optional cudaSupport "zerocallusedregs";
  nativeBuildInputs = [
    python312
    unzip
  ]
  # Lets the plugin find the library of the GPU driver.
  ++ lib.optional cudaSupport autoAddDriverRunpath;

  # Bazel links the CUDA libraries by name.
  preFixup = lib.optionalString cudaSupport ''
    find $out -name '*.so' -exec patchelf --add-rpath ${
      lib.makeLibraryPath (
        cudaToolkit
        ++ (with cudaPackages; [
          cudnn
          nccl
          libnvshmem
        ])
      )
    } {} +
  '';

  # Lets it take versions of Clang and CUDA that are newer than its
  # tables, and options for compiling CUDA sources.
  modulePatches = lib.optionalAttrs cudaSupport {
    rules_ml_toolchain = [ ./rules_ml_toolchain-nixpkgs.patch ];
    # Since CUDA 13.4 cuda_fp16.h only declares the bfloat16 type.
    xla = [ ./xla-cuda-bf16.patch ];
  };

  # The targets differ, and with them what Bazel fetches.
  bazelLock = if cudaSupport then ./cuda else ./.;
  bazelTargets = [
    "//jaxlib/tools:jaxlib_wheel"
  ]
  # On Linux the libraries of nixpkgs are built by GCC. Clang since 18
  # mangles constrained templates another way, so abseil::Cord would
  # not be found in them.
  ++ lib.optionals stdenv.hostPlatform.isLinux [
    "--cxxopt=-fclang-abi-compat=17"
    "--host_cxxopt=-fclang-abi-compat=17"
  ]
  ++ lib.optionals cudaSupport [
    "//jaxlib/tools:jax_cuda${cudaMajor}_plugin_wheel"
    "//jaxlib/tools:jax_cuda${cudaMajor}_pjrt_wheel"
  ];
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
    "--inject_repository=pypi=${pipHub}"
    # A version without the suffix of a development build.
    "--repo_env=ML_WHEEL_TYPE=release"
    # Names the wheel after the Python that builds it.
    "--repo_env=HERMETIC_PYTHON_VERSION=${python312.pythonVersion}"
  ]
  ++ lib.optionals cudaSupport [
    # The GPU generations to compile for, with versions that the flags
    # below replace.
    "--config=cuda${cudaMajor}"
    # The wheels of JAX expect the libraries in pip packages of NVIDIA and
    # link stubs. Here they link the libraries of nixpkgs.
    "--@local_config_cuda//cuda:override_include_cuda_libs=true"
    # Clang compiles the CUDA sources itself.
    "--config=build_cuda_with_clang"
    "--repo_env=CLANG_CUDA_COPTS=${
      toString [
        "--cuda-path=${cuda}"
        # The wrapper of nixpkgs adds options for the CPU that the GPU
        # side rejects, unless the target is given, spelled another way.
        "--target=${stdenv.hostPlatform.parsed.cpu.name}-linux-gnu"
        # Clang has headers that make parts of the standard library
        # usable on the GPU. The wrapper puts libstdc++ before them.
        "-isystem"
        "${llvmPackages_latest.stdenv.cc}/resource-root/include/cuda_wrappers"
        # The headers of NCCL use the GNU spelling, which -std=c++20
        # turns off.
        "-Dtypeof=__typeof__"
      ]
    }"
    "--repo_env=HERMETIC_CUDA_VERSION=${cudaPackages.cudaMajorMinorVersion}"
    "--repo_env=HERMETIC_CUDNN_VERSION=${cudaPackages.cudnn.version}"
    "--repo_env=LOCAL_CUDA_PATH=${cuda}"
    "--repo_env=LOCAL_CCCL_PATH=${cccl}"
    "--repo_env=LOCAL_CUDNN_PATH=${installed "cudnn" [ cudaPackages.cudnn ]}"
    "--repo_env=LOCAL_NCCL_PATH=${installed "nccl" [ cudaPackages.nccl ]}"
    "--repo_env=LOCAL_NVSHMEM_PATH=${installed "nvshmem" [ cudaPackages.libnvshmem ]}"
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
    for wheel in bazel-bin/jaxlib/tools/dist/*.whl; do
      unzip -q "$wheel" -d $out/${python312.sitePackages}
    done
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
    ${lib.optionalString cudaSupport ''
      ! ldd $out/${python312.sitePackages}/jax_plugins/xla_cuda${cudaMajor}/xla_cuda_plugin.so | grep "not found"
    ''}
    runHook postInstallCheck
  '';

  meta = {
    description = "Support library for JAX, with XLA";
    homepage = "https://github.com/jax-ml/jax";
    license = lib.licenses.asl20;
  };
})
