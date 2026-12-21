# Repositories replacing the SDKs that rule sets download. Each one
# has the targets of the downloaded repository and leads to nixpkgs.
{
  lib,
  runCommand,
  replaceVars,
  writeText,
  symlinkJoin,
  stdenv,
  autoPatchelfHook,
  unzip,
  zlib,
}:
let
  inherit (stdenv.hostPlatform) isDarwin;
  cpu = stdenv.hostPlatform.parsed.cpu.name;
  # The names rule sets give the platform in their repositories.
  triple = if isDarwin then "${cpu}-apple-darwin" else "${cpu}-unknown-linux-gnu";
  os = if isDarwin then "macos" else "linux";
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
      nativeBuildInputs = [ unzip ] ++ lib.optional stdenv.hostPlatform.isElf autoPatchelfHook;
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
    "rules_java++toolchains+remotejdk${lib.versions.major jdk.version}_${os}${javaSuffix}" =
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
      "rules_rust++rust+rust_${os}_${cpu}__${triple}__stable_tools" = repo;
      "rules_rust++rust_host_tools+rust_host_tools" = repo;
      "rules_rust++rust+rust_${os}__stable__cargo" = repo;
      "rules_rust++rust+rust_${os}_${cpu}__stable__cargo" = repo;
    };

  # Laid out like the release archives rules_rust unpacks. Takes a set
  # with rustc, cargo, clippy and rustfmt, such as rustPackages.
  rustToolchain =
    rust:
    runCommand "bazel-repo-rust-${rust.rustc.version}" { } ''
      mkdir -p $out/bin
      touch $out/REPO.bazel
      ln -s ${rust.rustc.unwrapped}/lib $out/lib
      for program in ${rust.rustc.unwrapped}/bin/* ${rust.cargo}/bin/cargo ${rust.clippy}/bin/* ${rust.rustfmt}/bin/rustfmt; do
        ln -s $program $out/bin/
      done
      cp ${
        replaceVars ./toolchains/rust.BUILD.bazel {
          triple = builtins.toJSON triple;
          version = builtins.toJSON rust.rustc.version;
          dylibExt = builtins.toJSON stdenv.hostPlatform.extensions.sharedLibrary;
          # What rules_rust links the standard library with on each system.
          stdlibLinkflags = builtins.toJSON (
            if isDarwin then
              [
                "-lSystem"
                "-lresolv"
              ]
            else
              [
                "-ldl"
                "-lpthread"
              ]
          );
        }
      } $out/BUILD.bazel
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
      cp ${
        replaceVars ./toolchains/python.BUILD.bazel { version = builtins.toJSON python.version; }
      } $out/BUILD.bazel
    '';

  # For the remotejdk repositories of rules_java.
  jdkRuntime =
    jdk:
    runCommand "bazel-repo-jdk-${jdk.version}" { } ''
      mkdir $out
      touch $out/REPO.bazel
      cp ${
        replaceVars ./toolchains/jdk.BUILD.bazel {
          home = builtins.toJSON jdk.home;
          major = lib.toInt (lib.versions.major jdk.version);
        }
      } $out/BUILD.bazel
    '';

  # A directory laid out like a Debian sysroot, with the C library of
  # nixpkgs.
  sysroot = runCommand "bazel-repo-sysroot" { } ''
    mkdir -p $out/usr
    touch $out/REPO.bazel
    ln -s ${lib.getDev stdenv.cc.libc}/include $out/usr/include
    ln -s ${lib.getLib stdenv.cc.libc}/lib $out/usr/lib
    cp ${./toolchains/sysroot.BUILD.bazel} $out/BUILD.bazel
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
        cp ${./toolchains/pip-requirements.bzl} $out/requirements.bzl
        cp ${writeText "packages.bzl" "PACKAGES = ${builtins.toJSON (lib.attrNames packages)}\n"} $out/packages.bzl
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
          ${lib.optionalString (
            headers ? ${name}
          ) "ln -s site-packages/${headers.${name}} $out/${name}/headers"}
        '') packages
      )
      + lib.concatMapStrings (name: ''
        mkdir $out/${name}
      '') absent
      + ''
        for directory in $out/*/; do
          cp ${./toolchains/pip-package.BUILD.bazel} $directory/BUILD.bazel
        done
      ''
    );
}
