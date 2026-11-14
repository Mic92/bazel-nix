"""Turn the source of a Bazel module into a stand-in for its installed package.

The BUILD files stay, so every label of the module exists, along with its
.bzl files and data. Only the C++ rules change: libraries offer the
installed headers and libraries, and binaries are the installed ones.
"""

from __future__ import annotations

import argparse
import json
import re
import shutil
import sys
from pathlib import Path

CC_LOAD = re.compile(
    r'"@(?:rules_cc|com_google_protobuf|protobuf)?//cc:(?:defs|cc_library|cc_binary|cc_test|cc_shared_library)\.bzl"'
)
MODULE = re.compile(r"^module\(.*?^\)\n|^module\([^\n]*\)\n", re.MULTILINE | re.DOTALL)
DEP = re.compile(r"^bazel_dep\((.*?)\)\n", re.MULTILINE | re.DOTALL)
NAME = re.compile(r'\bname\s*=\s*"([^"]+)"')
REPO_NAME = re.compile(r'repo_name\s*=\s*"([^"]+)"')
# What BUILD files of about every C++ module load.
ALWAYS = ["rules_cc", "bazel_skylib", "platforms"]
RULES = Path(__file__).with_name("cc.bzl")


def libraries(directory: Path, patterns: list[str]) -> list[str]:
    return sorted(
        {
            path.name.removeprefix("lib").split(".")[0]
            for pattern in patterns
            for suffix in (".so", ".a")
            for path in directory.glob(f"lib{pattern}{suffix}")
        }
    )


def trim(text: str, keep: list[str]) -> tuple[str, list[str]]:
    """MODULE.bazel with only the listed dependencies, and their local names.

    The stand-in builds nothing, so the toolchains and libraries the real
    module asks for would only be resolved and fetched for nothing.
    """
    module = MODULE.search(text)
    lines = [module.group(0) if module else "module()\n", ""]
    repos = []
    for dep in DEP.finditer(text):
        name = NAME.search(dep.group(1))
        if name and name.group(1) in keep and "dev_dependency" not in dep.group(1):
            lines.append(dep.group(0).rstrip())
            repo = REPO_NAME.search(dep.group(1))
            repos.append(repo.group(1) if repo else name.group(1))
    return "\n".join(lines) + "\n", repos


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument(
        "--source",
        type=Path,
        required=True,
        help="source of the module, changed in place",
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
    parser.add_argument(
        "--binary",
        action="append",
        default=[],
        metavar="TARGET=PATH",
        help="installed program standing in for a cc_binary of that name",
    )
    parser.add_argument("--name", help="name of the module, with --target")
    parser.add_argument(
        "--target",
        action="append",
        default=[],
        help="label of a library, when the source has no Bazel files; the source directory then starts empty",
    )
    parser.add_argument(
        "--keep",
        action="append",
        default=[],
        help="module the stand-in still depends on, besides the basic rule sets",
    )
    args = parser.parse_args()

    source: Path = args.source
    if args.target:
        # The source has no usable Bazel files, so the targets are listed.
        packages: dict[str, list[str]] = {}
        for label in args.target:
            package, _, name = label.removeprefix("//").partition(":")
            packages.setdefault(package, []).append(name)
        for package, names in packages.items():
            (source / package).mkdir(parents=True, exist_ok=True)
            rules = [f"cc_library(name = {json.dumps(name)})" for name in names]
            (source / package / "BUILD.bazel").write_text(
                "\n".join(
                    [
                        'load("//bazel_nix:cc.bzl", "cc_library")',
                        'package(default_visibility = ["//visibility:public"])',
                        *rules,
                        "",
                    ]
                )
            )
        # Module resolution takes the highest version asked for, and gives
        # stand-ins whatever version they are.
        deps = 'bazel_dep(name = "rules_cc", version = "0.1.1")\n' + "".join(
            f'bazel_dep(name = "{name}", version = "0")\n' for name in args.keep
        )
        (source / "MODULE.bazel").write_text(
            f"module(\n    name = {json.dumps(args.name)},\n)\n{deps}"
        )
    for build in [
        *source.rglob("BUILD.bazel"),
        *source.rglob("BUILD"),
        *source.rglob("*.bzl"),
    ]:
        if not build.is_file():
            continue
        text = build.read_text()
        changed = CC_LOAD.sub('"//bazel_nix:cc.bzl"', text)
        if changed != text:
            build.write_text(changed)

    manifest = source / "MODULE.bazel"
    text, repos = trim(manifest.read_text(), ALWAYS + args.keep)
    manifest.write_text(text)
    (source / "MODULE.bazel.lock").unlink(missing_ok=True)

    package = source / "bazel_nix"
    package.mkdir()
    shutil.copy(RULES, package / "cc.bzl")
    # Bazel only takes files that belong to the module.
    (package / "include").symlink_to(args.include)
    (package / "bin").mkdir()
    binaries = {}
    for item in args.binary:
        target, _, path = item.partition("=")
        binaries[target] = target
        (package / "bin" / target).symlink_to(path)
    (package / "installed.bzl").write_text(
        f"BINARIES = {json.dumps(binaries)}\nREPOS = {json.dumps(repos)}\n"
    )

    names = libraries(args.lib, args.library)
    # Installed libraries need not follow the targets one to one, so every
    # target offers all of them and the linker keeps the ones in use.
    options = [
        f"-L{args.lib}",
        f"-Wl,-rpath,{args.lib}",
        "-Wl,--as-needed",
        *(f"-l{name}" for name in names),
    ]
    (package / "BUILD.bazel").write_text(
        "\n".join(
            [
                'load("@rules_cc//cc:defs.bzl", "cc_library")',
                "",
                'package(default_visibility = ["//visibility:public"])',
                "",
                'exports_files(glob(["bin/*"], allow_empty = True))',
                "",
                "cc_library(",
                '    name = "installed",',
                '    hdrs = glob(["include/**"]),',
                '    includes = ["include"],',
                f"    linkopts = {json.dumps(options if names else [])},",
                ")",
                "",
            ]
        )
    )
    print(f"{len(names)} libraries, {len(binaries)} programs", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
