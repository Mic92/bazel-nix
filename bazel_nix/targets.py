"""List the C++ library targets of a Bazel module, package by package.

A stand-in for the module has to offer the same labels, since projects
depend on targets deep inside it.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

RULE = re.compile(r"^(?:cc_library|alias)\(\s*name\s*=\s*\"([^\"]+)\"", re.MULTILINE)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument(
        "--source", type=Path, required=True, help="unpacked source of the module"
    )
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()

    packages: dict[str, list[str]] = {}
    for build in sorted(
        [*args.source.rglob("BUILD.bazel"), *args.source.rglob("BUILD")]
    ):
        if not build.is_file():
            continue
        names = sorted(set(RULE.findall(build.read_text())))
        if names:
            packages[
                build.parent.relative_to(args.source).as_posix().removeprefix(".")
            ] = names
    args.output.write_text(json.dumps(packages, indent=2, sort_keys=True) + "\n")
    print(
        f"{sum(map(len, packages.values()))} targets in {len(packages)} packages",
        file=sys.stderr,
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
