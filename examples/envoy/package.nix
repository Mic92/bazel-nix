# Envoy. So far only what Bazel downloads is recorded.
{
  lib,
  stdenv,
  buildBazelModule,
  bazelSystemModules,
  bazelToolchainRepos,
  fetchFromGitHub,
  fetchurl,
  python3,
  jdk25_headless,
  python312,
  rustPackages,
  rustPlatform,
  llvmPackages,
  libiconv,
  symlinkJoin,
}:
let
  version = "1.40.2";
  revision = "b2d89e0ae53916f28770771fbdd49c5c99c5c5a2";

  # Envoy takes objcopy and libclang, for its Rust bindings, from one
  # LLVM installation directory.
  llvmRoot = symlinkJoin {
    name = "llvm-${llvmPackages.llvm.version}";
    paths = with llvmPackages; [
      clang-unwrapped
      clang-unwrapped.lib
      libclang.dev
      llvm
      libllvm.lib
    ];
  };
in
buildBazelModule (finalAttrs: {
  pname = "envoy";
  inherit version;

  src = fetchFromGitHub {
    owner = "envoyproxy";
    repo = "envoy";
    tag = "v${version}";
    hash = "sha256-Ni+vX3rqo8s7000IPjzg2B7smtFm3SQF501tdRZAv4M=";
  };

  bazelLock = ./.;

  # crate_universe downloads the crates of Cargo.lock one by one.
  cargoDeps = [
    (rustPlatform.fetchCargoVendor {
      inherit (finalAttrs) pname version src;
      hash = "sha256-Pl5FkT/g1GSnNOZqrUYvXPowD86KpDPVUapQvjblVfk=";
    })
  ];

  systemModules = {
    inherit (bazelSystemModules)
      abseil-cpp
      boringssl
      brotli
      c-ares
      flatbuffers
      fmt
      libmaxminddb
      lz4
      msgpack-c
      nlohmann_json
      protobuf
      protoc-gen-validate
      re2
      rules_go
      spdlog
      tclap
      xxhash
      yaml-cpp
      zlib
      zstd
      ;
  }
  // lib.optionalAttrs stdenv.hostPlatform.isLinux { inherit (bazelSystemModules) liburing; };

  repositoryOverrides =
    bazelToolchainRepos.jdkOverrides jdk25_headless
    // bazelToolchainRepos.pythonOverrides python312
    // bazelToolchainRepos.rustOverrides rustPackages
    // {
      # ijar and singlejar, built for other distributions.
      "rules_java++toolchains+remote_java_tools_linux" = bazelToolchainRepos.prebuilt {
        name = "java_tools_linux";
        src = fetchurl {
          url = "https://mirror.bazel.build/bazel_java_tools/releases/java/v21.0/java_tools_linux-v21.0.zip";
          sha256 = "cf585d7dddf524672815bb09d92bcc8a54f55e5ee7b7e5c862756b6e5ef1be1d";
        };
      };
      # Headers for the Rust bindings, which are generated for the host only.
      "envoy_toolshed++sysroot_extension+sysroot_linux_amd64" = bazelToolchainRepos.sysroot;
      "envoy_toolshed++sysroot_extension+sysroot_linux_arm64" = bazelToolchainRepos.sysroot;
    };

  # The lockfile of crate_universe holds a digest that covers the Rust
  # version, so it is written anew for the Rust of nixpkgs.
  recordedFiles = [ "Cargo.Bazel.envoy.lock" ];
  recordEnv.CARGO_BAZEL_REPIN = "true";

  toolPackages = [ python312 ];

  # The rules of googleapis look at which of these are in the graph.
  usedModules = [
    "googleapis-cc"
    "googleapis-grpc-cc"
  ];

  # The ANTLR rule of cel-cpp runs "bash" by name, with no PATH to find
  # it on.
  fixFetched = ''
    sed -i "s|\"//conditions:default\": \"bash\"|\"//conditions:default\": \"$bazelShell\"|" \
      cel-cpp+/bazel/antlr.bzl
  '';

  nativeBuildInputs = [
    python3
  ];

  postPatch = ''
    echo ${revision} > SOURCE_VERSION
    sed -i '/^envoy_llvm_ext = use_extension/a envoy_llvm_ext.host(path = "${llvmRoot}")' MODULE.bazel
  ''
  # Envoy finds the library directory of LLVM by its Linux file name, and
  # sets a PATH of /usr/bin and Homebrew, where clang is a launcher for
  # the one of Xcode.
  + lib.optionalString stdenv.hostPlatform.isDarwin ''
    sed -i '/^build:macos --\(host_\)\?action_env=PATH=/d' .bazelrc
    substituteInPlace bazel/extensions.bzl \
      --replace-fail '"libclang-cpp.so.%s" % major' '"libclang-cpp.dylib"'
  '';

  # A compiler download with sysroots, a GCC expected in /usr, and Go,
  # which only built protoc-gen-validate.
  dropToolchains = [
    "@llvm_toolchain//:all"
    "@envoy//bazel/rbe/toolchains/configs/linux/gcc/config:cc-toolchain"
    "@go_toolchains//:all"
  ];
  dropExtensions = [
    "llvm"
    "go_sdk"
  ];

  bazelTargets = [ "//source/exe:envoy-static" ];
  bazelFlags = [
    "--compilation_mode=opt"
    # Envoy uses zlib-ng through the interface of zlib.
    "--//bazel:zlib=@@zlib+//:zlib"
    # Envoy sets -Werror in the rules, after --copt. A newer GCC than
    # upstream tests finds new warnings; these flags come last.
    "--per_file_copt=.*@-Wno-error"
    "--host_per_file_copt=.*@-Wno-error"
    # The toolchains that were dropped set the standard.
    "--cxxopt=-std=c++20"
    "--host_cxxopt=-std=c++20"
    "--@proxy-wasm-cpp-host//bazel:engine=disabled"
    "--define=tcmalloc=disabled"
    "--allow_yanked_versions=all"
  ]
  # rules_rust withholds libtool, the archiver of the toolchain on macOS,
  # from the build scripts of crates, which then look for ar.
  ++ lib.optionals stdenv.hostPlatform.isDarwin (
    let
      ar = "AR_${
        lib.replaceStrings [ "-" ] [ "_" ] stdenv.hostPlatform.rust.rustcTarget
      }=${lib.getExe' stdenv.cc.bintools "ar"}";
    in
    [
      "--action_env=${ar}"
      "--host_action_env=${ar}"
      # The standard library of Rust links libiconv.
      "--linkopt=-L${lib.getLib libiconv}/lib"
      "--host_linkopt=-L${lib.getLib libiconv}/lib"
    ]
  )
  ++ lib.optionals stdenv.cc.isGNU [
    # What --config=gcc sets, without its platform for remote execution.
    "--copt=-fno-debug-types-section"
    "--cxxopt=-Wno-missing-requires"
    "--cxxopt=-Wno-dangling-reference"
    "--cxxopt=-Wno-nonnull-compare"
    "--cxxopt=-Wno-trigraphs"
  ];

  installPhase = ''
    runHook preInstall
    install -Dm755 bazel-bin/source/exe/envoy-static $out/bin/envoy
    runHook postInstall
  '';

  meta = {
    description = "Cloud-native edge and service proxy";
    homepage = "https://envoyproxy.io";
    license = lib.licenses.asl20;
    mainProgram = "envoy";
  };
})
