"""Write a Bazel module that stands in for an installed library.

Every target of the real module exists under the same label and offers
the installed headers and libraries.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--name", required=True, help="name of the Bazel module")
    parser.add_argument(
        "--targets", type=Path, required=True, help="written by bazel_nix.targets"
    )
    parser.add_argument(
        "--include",
        type=Path,
        required=True,
        help="directory with the installed headers",
    )
    parser.add_argument(
        "--lib", type=Path, required=True, help="directory with the installed libraries"
    )
    parser.add_argument(
        "--library",
        action="append",
        default=[],
        help="installed library to link, as a name or a pattern like absl_*",
    )
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()

    out: Path = args.output
    out.mkdir(parents=True)
    (out / "MODULE.bazel").write_text(f"module(name = {json.dumps(args.name)})\n")
    # Bazel only takes headers that belong to the module.
    (out / "installed").symlink_to(args.include)
    packages: dict[str, list[str]] = json.loads(args.targets.read_text())
    packages.setdefault("", [])
    # Installed libraries need not follow the targets one to one, so every
    # target offers all of them and the linker keeps the ones in use.
    libraries = sorted(
        {
            path.name.removeprefix("lib").split(".")[0]
            for pattern in args.library
            for suffix in (".so", ".a")
            for path in args.lib.glob(f"lib{pattern}{suffix}")
        }
    )
    options = [
        f"-L{args.lib}",
        f"-Wl,-rpath,{args.lib}",
        "-Wl,--as-needed",
        *(f"-l{name}" for name in libraries),
    ]
    for package, names in packages.items():
        lines = ['package(default_visibility = ["//visibility:public"])', ""]
        if not package:
            lines += [
                "cc_library(",
                '    name = "bazel_nix_installed",',
                '    hdrs = glob(["installed/**"]),',
                '    includes = ["installed"],',
                f"    linkopts = {json.dumps(options if libraries else [])},",
                ")",
                "",
            ]
        for name in names:
            lines += [
                "cc_library(",
                f"    name = {json.dumps(name)},",
                '    deps = ["//:bazel_nix_installed"],',
                ")",
                "",
            ]
        directory = out / package
        directory.mkdir(parents=True, exist_ok=True)
        (directory / "BUILD.bazel").write_text("\n".join(lines))
    print(f"{len(libraries)} libraries", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
