"""Turn the source of a Bazel module into a stand-in for its installed package.

The BUILD files stay, so every label of the module exists, along with its
.bzl files and data. Only the C++ rules change: libraries offer the
installed headers and libraries, and binaries are the installed ones.
"""

from __future__ import annotations

import argparse
import json
import shutil
import sys
from pathlib import Path

from bazel_nix.edit import reduced_module, swap_cc_rules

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
        "--file",
        action="append",
        default=[],
        metavar="LABEL=PATH",
        help="file the stand-in offers under that label, with --target",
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
        help="module the stand-in still depends on, besides the basic rule sets",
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
        help="kept module that is a stand-in as well",
    )
    args = parser.parse_args()

    source: Path = args.source
    if args.target:
        # The source has no usable Bazel files, so the targets are listed.
        packages: dict[str, list[str]] = {}
        files: dict[str, dict[str, str]] = {}
        for label in args.target:
            package, _, name = label.removeprefix("//").partition(":")
            packages.setdefault(package, []).append(name)
        for item in args.file:
            label, _, path = item.partition("=")
            package, _, name = label.removeprefix("//").partition(":")
            packages.setdefault(package, [])
            files.setdefault(package, {})[name] = path
        for package, names in packages.items():
            (source / package).mkdir(parents=True, exist_ok=True)
            rules = [f"cc_library(name = {json.dumps(name)})" for name in names]
            offered = files.get(package, {})
            for name, path in offered.items():
                shutil.copy(path, source / package / name)
            if offered:
                rules.append(f"exports_files({json.dumps(list(offered))})")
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
    if not args.keep_rules:
        swap_cc_rules(source, "//bazel_nix:cc.bzl")

    # The stand-in builds nothing, so the toolchains and libraries the
    # real module asks for would only be resolved and fetched for nothing.
    text, repos = reduced_module(source, ALWAYS + args.keep)
    text += "".join(
        f"register_toolchains({json.dumps(label)})\n" for label in args.toolchains
    )
    (source / "MODULE.bazel").write_text(text)
    (source / "MODULE.bazel.lock").unlink(missing_ok=True)

    package = source / "bazel_nix"
    package.mkdir()
    shutil.copy(RULES, package / "cc.bzl")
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
    (package / "installed.bzl").write_text(
        f"BINARIES = {json.dumps(binaries)}\nREPOS = {json.dumps(list(repos.values()))}\n"
    )

    names = libraries(args.lib, args.library) if args.lib else []
    if args.lib:
        (package / "lib").symlink_to(args.lib)
    # Installed libraries need not follow the targets one to one, so every
    # target offers all of them, and the build links with --as-needed.
    # Shared ones are given as files: rules that link by themselves, like
    # the ones making several Python modules share libraries, pick the
    # files out of what they are handed and lose plain options.
    shared = [
        f"lib/lib{name}.so" for name in names if (args.lib / f"lib{name}.so").exists()
    ]
    static = [name for name in names if not (args.lib / f"lib{name}.so").exists()]
    options = [
        f"-Wl,-rpath,{args.lib}",
        *([f"-L{args.lib}"] if static else []),
        *(f"-l{name}" for name in static),
    ]
    needed = [f"@{repos[name]}//bazel_nix:installed" for name in args.dep]
    (package / "BUILD.bazel").write_text(
        "\n".join(
            [
                'load("@rules_cc//cc:defs.bzl", "cc_library")',
                "",
                'package(default_visibility = ["//visibility:public"])',
                "",
                'exports_files(glob(["bin/*"], allow_empty = True))',
                "",
                "filegroup(",
                '    name = "headers",',
                '    srcs = glob(["include/**", "source/**"], allow_empty = True),',
                ")",
                "",
                "cc_library(",
                '    name = "installed",',
                f"    srcs = {json.dumps(shared)},",
                '    hdrs = [":headers"],',
                '    includes = ["include", "source"],',
                f"    defines = {json.dumps(args.define)},",
                f"    linkopts = {json.dumps(options if names else [])},",
                # The installed headers include the ones of these.
                f"    deps = {json.dumps(needed)},",
                ")",
                "",
            ]
        )
    )
    print(f"{len(names)} libraries, {len(binaries)} programs", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
