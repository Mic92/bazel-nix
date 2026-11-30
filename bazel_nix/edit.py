"""Structural edits of Bazel files, done by buildozer.

As a program it edits the MODULE.bazel of a project:

    bazel-nix edit --drop-extension go_sdk --drop-toolchains @llvm_toolchain//:all
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

from bazel_nix.starlark import call, literal

CC_RULES = ["cc_library", "cc_binary", "cc_test", "cc_shared_library"]
MODULE = "//MODULE.bazel"


def buildozer(root: Path, commands: list[str], targets: list[str]) -> list[str]:
    """Run commands on targets and return what they print."""
    if not targets:
        return []
    result = subprocess.run(
        [
            "buildozer",
            "-root_dir",
            str(root),
            *commands,
            *targets,
        ],
        capture_output=True,
        text=True,
        check=False,
    )
    # 3 says that nothing had to change.
    if result.returncode not in (0, 3):
        sys.exit(f"buildozer {commands} {targets}: {result.stderr.strip()}")
    return result.stdout.splitlines()


def calls(root: Path, kind: str) -> list[tuple[str, str]]:
    """Target and text of every call of a function in MODULE.bazel."""
    found = []
    for line in buildozer(root, ["print startline"], [f"{MODULE}:%{kind}"]):
        target = f"{MODULE}:%{line.strip()}"
        text = "\n".join(buildozer(root, ["print rule"], [target]))
        found.append((target, text))
    return found


def kinds(root: Path) -> set[str]:
    return {line.strip() for line in buildozer(root, ["print kind"], [f"{MODULE}:all"])}


def delete(root: Path, targets: list[str]) -> None:
    # Line numbers move with every deletion, so the last one goes first.
    for target in sorted(
        targets, key=lambda item: int(item.rpartition("%")[2]), reverse=True
    ):
        buildozer(root, ["delete"], [target])


def drop_extension(root: Path, name: str) -> None:
    """Remove the tags and repositories of the extension bound to a name.

    The use_extension line stays. Bazel does not evaluate an extension
    that nothing is taken from.
    """
    tags = [f"{MODULE}:%{kind}" for kind in kinds(root) if kind.startswith(f"{name}.")]
    buildozer(root, ["delete"], tags)
    used = [
        target
        for target, text in calls(root, "use_repo")
        if text.split("(", 1)[1].lstrip().startswith(name)
    ]
    if not tags and not used:
        sys.exit(f"MODULE.bazel takes nothing from an extension called {name}")
    delete(root, used)


def drop_toolchains(root: Path, label: str) -> None:
    """Remove the register_toolchains call that names a label."""
    found = [
        target
        for target, text in calls(root, "register_toolchains")
        if f'"{label}"' in text
    ]
    if not found:
        sys.exit(f"MODULE.bazel registers no toolchains {label}")
    delete(root, found)


def reduced_module(root: Path, keep: list[str]) -> tuple[str, dict[str, str]]:
    """A MODULE.bazel with only the module and the named dependencies.

    Also returns the name each dependency goes by in the module.
    """

    def attributes(target: str, names: list[str]) -> list[dict[str, str]]:
        rows = buildozer(root, [f"print {' '.join(names)}"], [target])
        return [
            {
                name: value
                for name, value in zip(names, row.split(), strict=True)
                if value != "(missing)"
            }
            for row in rows
        ]

    module = attributes(f"{MODULE}:%module", ["name", "repo_name"])
    lines = [call("module", **(module[0] if module else {}))]
    repos = {}
    for dep in attributes(
        f"{MODULE}:%bazel_dep", ["name", "version", "repo_name", "dev_dependency"]
    ):
        if dep["name"] in keep and dep.pop("dev_dependency", "False") != "True":
            lines.append(call("bazel_dep", **dep))
            repos[dep["name"]] = dep.get("repo_name", dep["name"])
    return "".join(lines), repos


PATCHES = re.compile(r"\bpatches\s*=\s*\[")

OVERRIDES = [
    "single_version_override",
    "multiple_version_override",
    "archive_override",
    "git_override",
    "local_path_override",
]


def pin_versions(root: Path, versions: dict[str, str]) -> None:
    """Name the resolved version of each module in MODULE.bazel.

    Bazel reads the MODULE.bazel of every version that some module asks
    for before it picks the highest. With the outcome named it reads one.
    """
    overridden = {
        line.strip()
        for kind in OVERRIDES
        for line in buildozer(root, ["print module_name"], [f"{MODULE}:%{kind}"])
    }
    lines = [
        call("single_version_override", module_name=name, version=version)
        for name, version in sorted(versions.items())
        if name not in overridden
    ]
    with (root / "MODULE.bazel").open("a") as file:
        file.write("\n" + "".join(lines))
    # An override that only patches leaves the version open. buildozer
    # formats the file with every change, so the lines are read again.
    while True:
        rows = [
            row.split()
            for row in buildozer(
                root,
                ["print startline module_name version"],
                [f"{MODULE}:%single_version_override"],
            )
        ]
        open_ones = [
            (line, name)
            for line, name, version in rows
            if version == "(missing)" and name in versions
        ]
        if not open_ones:
            break
        line, name = open_ones[0]
        buildozer(root, [f"set version {versions[name]}"], [f"{MODULE}:%{line}"])


def patch_modules(root: Path, patches: dict[str, list[str]]) -> None:
    """Have Bazel apply patches, given as labels, to the source of modules."""
    kinds_ = ["single_version_override", "archive_override", "git_override"]
    for name, labels in sorted(patches.items()):
        found = [
            (kind, *row.split())
            for kind in kinds_
            for row in buildozer(
                root,
                ["print startline module_name patch_strip"],
                [f"{MODULE}:%{kind}"],
            )
        ]
        overrides = [row for row in found if row[2] == name]
        if not overrides:
            with (root / "MODULE.bazel").open("a") as file:
                file.write(
                    "\n"
                    + call(
                        "single_version_override",
                        module_name=name,
                        patch_strip=1,
                        patches=labels,
                    )
                )
            continue
        # The project overrides the module already, and Bazel takes one
        # override per module.
        _, line, _, strip = overrides[0]
        if strip not in ("1", "(missing)"):
            sys.exit(f"{name}: the override strips {strip} path components, not 1")
        target = f"{MODULE}:%{line}"
        (listed,) = buildozer(root, ["print patches"], [target])
        if listed == "(missing)":
            buildozer(root, [f"add patches {labels[0]}", "set patch_strip 1"], [target])
            labels = labels[1:]
        append_patches(root / "MODULE.bazel", int(line), labels)


def append_patches(file: Path, line: int, labels: list[str]) -> None:
    """Put labels at the end of the patches of the call that starts on a line.

    buildozer keeps a sorted list sorted when it adds to it, and patches
    apply in the order they are listed.
    """
    lines = file.read_text().splitlines(keepends=True)
    before, call_text = "".join(lines[: line - 1]), "".join(lines[line - 1 :])
    start = PATCHES.search(call_text)
    if not start:
        sys.exit(f"{file}:{line}: no list of patches")
    end = call_text.index("]", start.end())
    listed = call_text[start.end() : end].rstrip().rstrip(",")
    added = "".join(f", {literal(label)}" for label in labels)
    file.write_text(
        before + call_text[: start.end()] + listed + added + call_text[end:]
    )


def swap_cc_rules(root: Path, path: str) -> None:
    """Make the BUILD and .bzl files load the C++ rules from another file."""
    files = [*root.rglob("BUILD.bazel"), *root.rglob("BUILD"), *root.rglob("*.bzl")]
    for file in files:
        if not file.is_file():
            continue
        text = file.read_text()
        loaded = [
            rule
            for rule in CC_RULES
            if re.search(rf'^load\([^)]*"{rule}"', text, re.MULTILINE)
        ]
        if loaded:
            target = f"//{file.relative_to(root).as_posix()}:__pkg__"
            buildozer(root, [f"replace_load {path} {' '.join(loaded)}"], [target])


def arguments(parser: argparse.ArgumentParser) -> None:
    parser.add_argument("--root", type=Path, default=Path())
    parser.add_argument(
        "--drop-extension",
        action="append",
        default=[],
        metavar="NAME",
        help="name a use_extension result is bound to; its tags and repositories go",
    )
    parser.add_argument(
        "--drop-toolchains",
        action="append",
        default=[],
        metavar="LABEL",
        help="label in a register_toolchains call, which goes",
    )
    parser.add_argument(
        "--module-patches",
        type=Path,
        metavar="FILE",
        help="JSON object of module names and labels of patches for them",
    )
    parser.add_argument(
        "--pin-versions",
        type=Path,
        metavar="FILE",
        help="JSON object of module names and the versions they resolve to",
    )


def run(args: argparse.Namespace) -> int:
    for name in args.drop_extension:
        drop_extension(args.root, name)
    for label in args.drop_toolchains:
        drop_toolchains(args.root, label)
    if args.module_patches:
        patch_modules(args.root, json.loads(args.module_patches.read_text()))
    if args.pin_versions:
        pin_versions(args.root, json.loads(args.pin_versions.read_text()))
    return 0
