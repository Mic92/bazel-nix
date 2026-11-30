# TensorFlow with XLA, for the CPU.
{
  lib,
  stdenv,
  buildBazelModule,
  bazelSystemModules,
  abseil-cpp,
  protobuf,
  bazelToolchainRepos,
  llvmPackages_latest,
  python312,
  unzip,
  runCommand,
  patchutils,
  fetchFromGitHub,
  # Other targets of this source need a recording of their own, and may
  # run other programs.
  bazelLock ? ./.,
  toolPackages ? [ ],
}:
let
  # The first revisions that build with bzlmod are after 2.21.
  rev = "70808601ec8873e39b3e3849989f40329ccb7d23";
  version = "2.23.0-unstable-2026-11-20";
  src = fetchFromGitHub {
    owner = "tensorflow";
    repo = "tensorflow";
    inherit rev;
    hash = "sha256-0CPF+RprWOtnZgHD6ge4rQAuK4BdnKJrUmmhfAk92uw=";
  };

  # TensorFlow patches some of its dependencies. Changes to their code
  # go on the packages of nixpkgs.
  abseil = abseil-cpp.overrideAttrs (old: {
    patches = old.patches or [ ] ++ [
      # raw_hash_set.patch is part of the abseil of nixpkgs.
      "${src}/third_party/absl/btree.patch"
    ];
  });
  # Upstream every library holds a private protobuf.
  # _pywrap_profiler_plugin.so carries its own copy of the generated
  # files that libtensorflow_framework.so has. With one shared protobuf
  # both register in the same pool.
  protobuf' = protobuf.overrideAttrs (old: {
    patches = old.patches or [ ] ++ [ ./protobuf-repeated-registration.patch ];
  });
  modules = bazelSystemModules.override {
    abseil-cpp = abseil;
    protobuf = protobuf';
    bazelPythonPackages = python.pkgs;
    # Changes to their Bazel files go on the system modules.
    modulePatches = {
      protobuf = [ "${src}/third_party/protobuf/protobuf_arena.patch" ];
      # The rest of it changes how gRPC itself is built.
      grpc = [
        (runCommand "grpc-plugin-flags.patch" { nativeBuildInputs = [ patchutils ]; } ''
          filterdiff -i '*/bazel/cc_grpc_library.bzl' ${src}/third_party/grpc.patch > $out
        '')
      ];
    };
  };
  python = python312;
  pipHub = bazelToolchainRepos.pipHub {
    inherit python;
    packages = {
      inherit (python.pkgs)
        astunparse
        build
        flatbuffers
        gast
        h5py
        numpy
        packaging
        protobuf
        requests
        setuptools
        termcolor
        wheel
        wrapt
        ;
      absl_py = python.pkgs.absl-py;
      google_pasta = python.pkgs.google-pasta;
      ml_dtypes = python.pkgs.ml-dtypes;
      opt_einsum = python.pkgs.opt-einsum;
      typing_extensions = python.pkgs.typing-extensions;
    };
    headers.numpy = "numpy/_core/include";
    # Loaded when a program asks for them. Keras itself needs TensorFlow.
    absent = [
      "keras_nightly"
      "tb_nightly"
      "jax"
      "dill"
      "portpicker"
      "scipy"
      "tblib"
    ];
  };
in
(buildBazelModule.override { inherit (llvmPackages_latest) stdenv; }) (finalAttrs: {
  pname = "tensorflow";
  inherit version src;

  nativeBuildInputs = [
    python
    unzip
  ];

  # The protobuf of nixpkgs is newer than the one TensorFlow asks for.
  # These are the changes pybind11_protobuf made for it since.
  modulePatches.pybind11_protobuf = [ ./pybind11_protobuf.patch ];

  inherit bazelLock toolPackages;
  bazelTargets = [ "//tensorflow/tools/pip_package:wheel" ];
  bazelFlags = [
    # The compiler of the build environment in place of a downloaded
    # Clang with its sysroot.
    "--config=clang_local"
    # TensorFlow runs actions outside of a sandbox, where the compiler
    # finds the sources that system modules are made of before the installed
    # headers.
    "--spawn_strategy=sandboxed"
    # TensorFlow is developed against libc++, whose headers bring the
    # fixed-width integers along.
    "--cxxopt=-include"
    "--cxxopt=cstdint"
    "--host_cxxopt=-include"
    "--host_cxxopt=cstdint"
    # Newer libraries than TensorFlow asks for mark more results as not to
    # be ignored.
    "--copt=-Wno-error=unused-result"
    "--host_copt=-Wno-error=unused-result"
    "--inject_repository=pypi=${pipHub}"
    # A version without the suffix of a development build.
    "--repo_env=ML_WHEEL_TYPE=release"
    # Names the wheel after the Python that builds it.
    "--repo_env=HERMETIC_PYTHON_VERSION=${python.pythonVersion}"
  ]
  # On Linux the libraries of nixpkgs are built by GCC. Clang since 18
  # mangles constrained templates another way, so abseil::Cord would
  # not be found in them.
  ++ lib.optionals stdenv.hostPlatform.isLinux [
    "--cxxopt=-fclang-abi-compat=17"
    "--host_cxxopt=-fclang-abi-compat=17"
  ];

  # Python modules of TensorFlow take the symbols of abseil from what
  # libtensorflow_framework depends on.
  linkAsNeeded = false;

  systemModules = {
    inherit (modules)
      abseil-cpp
      boringssl
      brotli
      curl
      google_cloud_cpp
      grpc
      highway
      jsoncpp
      libpng
      protobuf
      re2
      rules_android
      snappy
      zlib
      zstd
      ;
  };

  # TensorFlow gives pip its whole list of requirements, tests and GPU
  # plugins included.
  dropExtensions = [ "pip" ];
  repositoryOverrides = bazelToolchainRepos.pythonOverrides python // {
    "rules_python++pip+tf_pypi" = pipHub;
    # Libraries that TensorFlow and XLA define as repositories of their
    # own.
    "+third_party_ext+gif" = modules.giflib;
    "+third_party_ext+icu" = modules.icu;
    "+third_party_ext+jpegxl" = modules.libjxl;
    "+third_party_ext+libjpeg_turbo" = modules.libjpeg_turbo;
    "+third_party_ext+libwebp" = modules.libwebp;
    "+third_party_ext+org_sqlite" = modules.sqlite;
    # nixpkgs has farmhash for Linux only.
    ${if stdenv.hostPlatform.isLinux then "xla++third_party_ext+farmhash_archive" else null} =
      modules.farmhash;
    "xla++third_party_ext+dlpack" = modules.dlpack;
    "xla++third_party_ext+hwloc" = modules.hwloc;
    "xla++third_party_ext+robin_map" = modules.robin_map;
    "xla++third_party_ext+net_zstd" = modules.zstd.alias;
    "xla++third_party_ext+org_brotli" = modules.brotli.alias;
    "xla++llvm_extension+llvm_xz" = modules.xz;
  };

  installPhase = ''
    runHook preInstall
    mkdir -p $out/${python.sitePackages}
    unzip -q bazel-bin/tensorflow/tools/pip_package/wheel_house/tensorflow-*.whl -d $out/${python.sitePackages}
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    PYTHONPATH=$out/${python.sitePackages} HOME=$TMPDIR ${
      python.withPackages (
        ps: with ps; [
          absl-py
          astunparse
          flatbuffers
          gast
          google-pasta
          grpcio
          h5py
          ml-dtypes
          numpy
          opt-einsum
          packaging
          protobuf
          requests
          six
          termcolor
          typing-extensions
          wrapt
        ]
      )
    }/bin/python ${./smoke-test.py}
    runHook postInstallCheck
  '';

  meta = {
    description = "Machine learning framework";
    homepage = "https://www.tensorflow.org";
    license = lib.licenses.asl20;
  };
})
