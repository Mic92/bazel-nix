# Repositories standing in for the SDKs that rule sets download. Each one
# has the targets of the downloaded repository and leads to nixpkgs.
{
  lib,
  runCommand,
  symlinkJoin,
  stdenv,
  autoPatchelfHook,
  unzip,
  zlib,
}:
let
  triple = "${stdenv.hostPlatform.parsed.cpu.name}-unknown-linux-gnu";
  javaSuffix = lib.optionalString stdenv.hostPlatform.isAarch64 "_aarch64";
in
rec {
  # An archive of prebuilt programs, unpacked and made to run on NixOS.
  # For repositories that hold tools of a rule set, which Bazel would
  # unpack as they are.
  prebuilt =
    { name, src }:
    stdenv.mkDerivation {
      name = "bazel-repo-${name}";
      inherit src;
      sourceRoot = ".";
      nativeBuildInputs = [
        autoPatchelfHook
        unzip
      ];
      buildInputs = [
        stdenv.cc.cc.lib
        zlib
      ];
      dontConfigure = true;
      dontBuild = true;
      installPhase = ''
        mkdir $out
        cp -r . $out
        rm -f $out/env-vars
        touch $out/REPO.bazel
      '';
    };

  # repositoryOverrides making rules_java use a JDK of nixpkgs where it
  # would download the remote JDK of that major version.
  jdkOverrides = jdk: {
    "rules_java++toolchains+remotejdk${lib.versions.major jdk.version}_linux${javaSuffix}" =
      jdkRuntime jdk;
  };

  # repositoryOverrides making rules_python use an interpreter of nixpkgs
  # where it would download a standalone build of that version.
  pythonOverrides = python: {
    "rules_python++python+python_${lib.replaceStrings [ "." ] [ "_" ] python.pythonVersion}_${triple}" =
      pythonRuntime python;
  };

  # repositoryOverrides making rules_rust use the Rust of nixpkgs for the
  # host, both to compile and to resolve crates.
  rustOverrides =
    rust:
    let
      repo = rustToolchain rust;
    in
    {
      "rules_rust++rust+rust_linux_${stdenv.hostPlatform.parsed.cpu.name}__${triple}__stable_tools" =
        repo;
      "rules_rust++rust_host_tools+rust_host_tools" = repo;
    };

  # Laid out like the release archives rules_rust unpacks. Takes a set
  # with rustc, cargo, clippy and rustfmt, such as rustPackages.
  rustToolchain =
    rust:
    let
      lib' = "lib/rustlib/${triple}";
    in
    runCommand "bazel-repo-rust-${rust.rustc.version}" { } ''
      mkdir -p $out/bin
      touch $out/REPO.bazel
      ln -s ${rust.rustc.unwrapped}/lib $out/lib
      for program in ${rust.rustc.unwrapped}/bin/* ${rust.cargo}/bin/cargo ${rust.clippy}/bin/* ${rust.rustfmt}/bin/rustfmt; do
        ln -s $program $out/bin/
      done
      cat > $out/BUILD.bazel <<'EOF'
      load("@rules_rust//rust:toolchain.bzl", "rust_stdlib_filegroup", "rust_toolchain")

      package(default_visibility = ["//visibility:public"])

      [
          filegroup(
              name = name,
              srcs = ["bin/" + program],
          )
          for name, program in {
              "rustc": "rustc",
              "rustdoc": "rustdoc",
              "cargo": "cargo",
              "clippy_driver_bin": "clippy-driver",
              "cargo_clippy_bin": "cargo-clippy",
              "rustfmt_bin": "rustfmt",
              "rustfmt": "rustfmt",
          }.items()
      ]

      filegroup(
          name = "rustc_lib",
          srcs = glob(
              [
                  "lib/*.so*",
                  "${lib'}/codegen-backends/*.so",
                  "${lib'}/lib/*.so*",
                  "${lib'}/lib/*.rmeta",
              ],
              allow_empty = True,
          ),
      )

      filegroup(
          name = "rust-objcopy",
          srcs = glob(["${lib'}/bin/rust-objcopy"], allow_empty = True),
      )

      rust_stdlib_filegroup(
          name = "rust_std-${triple}",
          srcs = glob(
              [
                  "${lib'}/lib/*.rlib",
                  "${lib'}/lib/*.rmeta",
                  "${lib'}/lib/*.so*",
                  "${lib'}/lib/*.a",
                  "${lib'}/lib/self-contained/**",
              ],
              allow_empty = True,
          ),
      )

      alias(
          name = "rust_lib-${triple}",
          actual = "rust_std-${triple}",
      )

      # Links through the C++ toolchain. nixpkgs ships no rust-lld.
      rust_toolchain(
          name = "rust_toolchain",
          rust_doc = "//:rustdoc",
          rust_std = "//:rust_std-${triple}",
          rustc = "//:rustc",
          rust_objcopy = "//:rust-objcopy",
          rustfmt = "//:rustfmt_bin",
          cargo = "//:cargo",
          clippy_driver = "//:clippy_driver_bin",
          cargo_clippy = "//:cargo_clippy_bin",
          rustc_lib = "//:rustc_lib",
          allocator_library = None,
          global_allocator_library = None,
          binary_ext = "",
          staticlib_ext = ".a",
          dylib_ext = ".so",
          stdlib_linkflags = ["-ldl", "-lpthread"],
          default_edition = "2021",
          exec_triple = "${triple}",
          target_triple = "${triple}",
          version = "${rust.rustc.version}",
          channel = "stable",
          tags = ["rust_version=${rust.rustc.version}"],
      )
      EOF
    '';

  # Laid out like the standalone builds rules_python unpacks.
  pythonRuntime =
    python:
    runCommand "bazel-repo-python-${python.version}" { } ''
      mkdir $out
      touch $out/REPO.bazel
      for directory in bin include lib share; do
        ln -s ${python}/$directory $out/$directory
      done
      ln -s bin/python3 $out/python
      cat > $out/BUILD.bazel <<'EOF'
      load("@rules_python//python/private:hermetic_runtime_repo_setup.bzl", "define_hermetic_runtime_toolchain_impl")

      package(default_visibility = ["//visibility:public"])

      define_hermetic_runtime_toolchain_impl(
          name = "define_runtime",
          extra_files_glob_include = ["lib/**"],
          extra_files_glob_exclude = [
              "**/__pycache__/*.pyc*",
              "**/__pycache__/*.pyo*",
          ],
          python_version = "${python.version}",
          python_bin = "bin/python3",
          coverage_tool = "",
      )
      EOF
    '';

  # For the remotejdk repositories of rules_java.
  jdkRuntime =
    jdk:
    runCommand "bazel-repo-jdk-${jdk.version}" { } ''
      mkdir $out
      touch $out/REPO.bazel
      cat > $out/BUILD.bazel <<'EOF'
      load("@rules_java//java:defs.bzl", "java_runtime")

      java_runtime(
          name = "jdk",
          java_home = "${jdk.home}",
          version = ${lib.versions.major jdk.version},
          visibility = ["//visibility:public"],
      )
      EOF
    '';

  # A directory laid out like a Debian sysroot, with the C library of
  # nixpkgs.
  sysroot = runCommand "bazel-repo-sysroot" { } ''
    mkdir -p $out/usr
    touch $out/REPO.bazel
    ln -s ${lib.getDev stdenv.cc.libc}/include $out/usr/include
    ln -s ${lib.getLib stdenv.cc.libc}/lib $out/usr/lib
    cat > $out/BUILD.bazel <<'EOF'
    package(default_visibility = ["//visibility:public"])

    exports_files(glob(["usr/include/**"]))

    filegroup(
        name = "headers",
        srcs = glob(["usr/include/**"]),
    )

    filegroup(
        name = "sysroot",
        srcs = glob(["usr/**"]),
    )
    EOF
  '';

  # The hub repository that pip.parse of rules_python makes, with the
  # Python packages of nixpkgs. It goes in the place of the hub, so the
  # extension has nothing to do. That one reads the index page of every
  # requirement and keeps the hashes of all their wheels in the lockfile.
  #
  #   packages    name -> Python package, offered with the packages it
  #               depends on
  #   headers     name -> directory of C headers below site-packages,
  #               offered as <name>_headers
  #   absent      names of packages that are only needed when the result
  #               runs, offered empty
  pipHub =
    {
      python,
      packages,
      headers ? { },
      absent ? [ ],
    }:
    runCommand "bazel-repo-pip-hub" { } (
      ''
        mkdir $out
        touch $out/REPO.bazel
        echo 'exports_files(["requirements.bzl"])' > $out/BUILD.bazel
        cat > $out/requirements.bzl <<'EOF'
        def requirement(name):
            return str(Label("//" + name.replace("-", "_").replace(".", "_").lower() + ":pkg"))

        all_requirements = [${
          lib.concatMapStringsSep ", " (name: "str(Label(\"//${name}:pkg\"))") (lib.attrNames packages)
        }]
        EOF
      ''
      + lib.concatStrings (
        lib.mapAttrsToList (name: package: ''
          mkdir $out/${name}
          ln -s ${
            symlinkJoin {
              name = "${package.name}-with-dependencies";
              paths = python.pkgs.requiredPythonModules [ package ];
            }
          }/${python.sitePackages} $out/${name}/site-packages
          cat > $out/${name}/BUILD.bazel <<'EOF'
          load("@rules_cc//cc:cc_library.bzl", "cc_library")
          load("@rules_python//python:py_library.bzl", "py_library")

          package(default_visibility = ["//visibility:public"])

          py_library(
              name = "pkg",
              srcs = glob(["site-packages/**/*.py"], allow_empty = True),
              data = glob(["site-packages/**"], exclude = ["site-packages/**/*.py"], allow_empty = True),
              imports = ["site-packages"],
          )

          alias(
              name = "${name}",
              actual = ":pkg",
          )
          ${lib.optionalString (headers ? ${name}) ''

            cc_library(
                name = "${name}_headers",
                hdrs = glob(["site-packages/${headers.${name}}/**/*.h"]),
                includes = ["site-packages/${headers.${name}}"],
            )
          ''}
          EOF
        '') packages
      )
      + lib.concatMapStrings (name: ''
        mkdir $out/${name}
        cat > $out/${name}/BUILD.bazel <<'EOF'
        load("@rules_python//python:py_library.bzl", "py_library")

        package(default_visibility = ["//visibility:public"])

        py_library(name = "pkg")

        alias(
            name = "${name}",
            actual = ":pkg",
        )
        EOF
      '') absent
    );
}
