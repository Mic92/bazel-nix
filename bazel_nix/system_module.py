"""Turn the source of a Bazel module into a system module for its installed package.

The BUILD files stay, so every label of the module exists, along with its
.bzl files and data. Only the C++ rules change: libraries offer the
installed headers and libraries, and binaries are the installed ones.
"""

from __future__ import annotations

import argparse
import shutil
import sys
from pathlib import Path

from bazel_nix.edit import reduced_module, swap_cc_rules
from bazel_nix.starlark import call, constants, literal

# What BUILD files of about every C++ module load.
ALWAYS = ["rules_cc", "bazel_skylib", "platforms"]
TEMPLATES = Path(__file__).parent


# ELF and Mach-O.
SHARED = (".so", ".dylib")


def shared_library(directory: Path, name: str) -> str | None:
    for suffix in SHARED:
        if (directory / f"lib{name}{suffix}").exists():
            return f"lib/lib{name}{suffix}"
    return None


def libraries(directory: Path, patterns: list[str]) -> list[str]:
    return sorted(
        {
            path.name.removeprefix("lib").split(".")[0]
            for pattern in patterns
            for suffix in (*SHARED, ".a")
            for path in directory.glob(f"lib{pattern}{suffix}")
        }
    )


def arguments(parser: argparse.ArgumentParser) -> None:
    parser.add_argument(
        "--source",
        type=Path,
        required=True,
        help="source of the module, changed in place",
    )
    parser.add_argument(
        "--include",
        type=Path,
        help="directory with the installed headers",
    )
    parser.add_argument(
        "--lib", type=Path, help="directory with the installed libraries"
    )
    parser.add_argument(
        "--keep-rules",
        action="store_true",
        help="leave the C++ rules alone, for a module that only gets installed programs",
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
        help="installed program replacing a cc_binary of that name",
    )
    parser.add_argument(
        "--name",
        help="name of the module, when the source has no Bazel files; the source directory then starts empty",
    )
    parser.add_argument(
        "--target",
        action="append",
        default=[],
        help="label of a further target, with --name",
    )
    parser.add_argument(
        "--file",
        action="append",
        default=[],
        metavar="LABEL=PATH",
        help="file the system module offers under that label, with --target",
    )
    parser.add_argument(
        "--toolchains",
        action="append",
        default=[],
        help="label of toolchains the module registers and projects resolve",
    )
    parser.add_argument(
        "--keep",
        action="append",
        default=[],
        help="module the system module still depends on, besides the basic rule sets",
    )
    parser.add_argument(
        "--source-header",
        action="append",
        default=[],
        metavar="PATH=INSTALLED",
        help="path of a header or directory in the source, and the installed one",
    )
    parser.add_argument(
        "--define",
        action="append",
        default=[],
        help="macro that users of the installed headers must define",
    )
    parser.add_argument(
        "--dep",
        action="append",
        default=[],
        help="kept module that is a system module as well",
    )


def run(args: argparse.Namespace) -> int:

    source: Path = args.source
    names = libraries(args.lib, args.library) if args.lib else []
    if args.name:
        # No source with Bazel files: the targets are named after the
        # module and its libraries, besides the ones listed.
        packages: dict[str, list[str]] = {"": sorted({args.name, *names})}
        files: dict[str, dict[str, str]] = {}
        for label in args.target:
            package, _, name = label.removeprefix("//").partition(":")
            if name not in packages.setdefault(package, []):
                packages[package].append(name)
        for item in args.file:
            label, _, path = item.partition("=")
            package, _, name = label.removeprefix("//").partition(":")
            packages.setdefault(package, [])
            files.setdefault(package, {})[name] = path
        for package, targets in packages.items():
            (source / package).mkdir(parents=True, exist_ok=True)
            offered = files.get(package, {})
            for name, path in offered.items():
                shutil.copy(path, source / package / name)
            shutil.copy(
                TEMPLATES / "listed.BUILD.bazel", source / package / "BUILD.bazel"
            )
            (source / package / "listed.bzl").write_text(
                constants(LIBRARIES=targets, FILES=list(offered))
            )
        # For a repository that forwards to this module.
        (source / "aliases.bzl").write_text(
            constants(
                ALIASES={
                    name: f"@@{args.name}+//:{name}"
                    for name in [*packages[""], *files.get("", {})]
                }
            )
        )
        # Module resolution takes the highest version asked for, and gives
        # system modules whatever version they are.
        (source / "MODULE.bazel").write_text(
            call("module", name=args.name)
            + call("bazel_dep", name="rules_cc", version="0.1.1")
            + "".join(call("bazel_dep", name=name, version="0") for name in args.keep)
        )
    if not args.keep_rules:
        swap_cc_rules(source, "//bazel_nix:cc.bzl")

    # The system module builds nothing, so the toolchains and libraries the
    # real module asks for would only be resolved and fetched for nothing.
    text, repos = reduced_module(source, ALWAYS + args.keep)
    text += "".join(
        f"register_toolchains({literal(label)})\n" for label in args.toolchains
    )
    (source / "MODULE.bazel").write_text(text)
    (source / "MODULE.bazel.lock").unlink(missing_ok=True)

    package = source / "bazel_nix"
    package.mkdir()
    shutil.copy(TEMPLATES / "cc.bzl", package / "cc.bzl")
    shutil.copy(TEMPLATES / "installed.BUILD.bazel", package / "BUILD.bazel")
    # Bazel only takes files that belong to the module.
    if args.include:
        (package / "include").symlink_to(args.include)
    else:
        (package / "include").mkdir()
    # Projects that include a header by its place in the source find the
    # installed one there.
    for item in args.source_header:
        path, _, installed = item.partition("=")
        link = package / "source" / path
        link.parent.mkdir(parents=True, exist_ok=True)
        link.symlink_to(args.include / installed)
    (package / "bin").mkdir()
    binaries = {}
    for item in args.binary:
        target, _, path = item.partition("=")
        binaries[target] = target
        (package / "bin" / target).symlink_to(path)
    if args.lib:
        (package / "lib").symlink_to(args.lib)
    # Installed libraries need not follow the targets one to one, so every
    # target offers all of them, and the build links with --as-needed.
    found = {name: shared_library(args.lib, name) for name in names}
    shared = [path for path in found.values() if path]
    static = [name for name, path in found.items() if not path]
    options = [
        f"-Wl,-rpath,{args.lib}",
        *([f"-L{args.lib}"] if static else []),
        *(f"-l{name}" for name in static),
    ]
    (package / "installed.bzl").write_text(
        constants(
            BINARIES=binaries,
            REPOS=list(repos.values()),
            LIBRARIES=shared,
            DEFINES=args.define,
            LINKOPTS=options if names else [],
            DEPS=[f"@{repos[name]}//bazel_nix:installed" for name in args.dep],
        )
    )
    print(f"{len(names)} libraries, {len(binaries)} programs", file=sys.stderr)
    return 0
