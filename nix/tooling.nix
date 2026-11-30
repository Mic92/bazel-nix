# The programs that record, build and make system modules.
{
  lib,
  python3Packages,
  bazel-buildtools,
}:
python3Packages.buildPythonApplication {
  pname = "bazel-nix";
  version = "0.1.0";
  pyproject = true;

  # Only the tooling, so that other changes here rebuild nothing.
  src = lib.fileset.toSource {
    root = ../.;
    fileset = lib.fileset.unions [
      ../pyproject.toml
      ../bazel_nix
      ../tests
    ];
  };

  build-system = [ python3Packages.uv-build ];

  # Bazel files are edited by buildozer.
  makeWrapperArgs = [
    "--prefix"
    "PATH"
    ":"
    (lib.makeBinPath [ bazel-buildtools ])
  ];

  nativeCheckInputs = [
    python3Packages.pytestCheckHook
    bazel-buildtools
  ];

  pythonImportsCheck = [ "bazel_nix" ];

  meta = {
    license = lib.licenses.mit;
    mainProgram = "bazel-nix";
  };
}
