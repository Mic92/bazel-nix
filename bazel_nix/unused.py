"""Find the modules of the dependency graph that an analysis never fetched.

Bazel resolves the whole graph, with rule sets for languages the build
does not touch. A module nothing loads from can be emptied, which takes
its own dependencies out of the graph as well.
"""

import argparse
import json
import re
from pathlib import Path

NONEXISTENT = re.compile(r"overrides on nonexistent module\(s\): ([^\n]*)")


def resolved(lock: dict) -> set[str]:
    """Names of the modules whose MODULE.bazel the registry served."""
    names = set()
    for url in lock.get("registryFileHashes", {}):
        match = re.search(r"/modules/([^/]+)/[^/]+/MODULE\.bazel$", url)
        if match:
            names.add(match.group(1))
    return names


def fetched(external: Path) -> set[str]:
    return {entry.name.split("+")[0] for entry in external.iterdir()}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--list", type=Path, required=True, help="JSON list to update")
    parser.add_argument("--lockfile", type=Path)
    parser.add_argument("--external", type=Path)
    parser.add_argument("--log", type=Path, help="output of a failed run")
    parser.add_argument(
        "--add", action="append", default=[], help="module to empty in any case"
    )
    parser.add_argument(
        "--keep", action="append", default=[], help="module to leave as it is"
    )
    args = parser.parse_args()

    unused = set(json.loads(args.list.read_text())) if args.list.exists() else set()
    before = set(unused)
    # Modules that left the graph when another one was emptied.
    gone_file = args.list.with_suffix(".gone")
    gone = set(json.loads(gone_file.read_text())) if gone_file.exists() else set()
    if args.log:
        # Emptying a module took these out of the graph with it.
        match = NONEXISTENT.search(args.log.read_text(errors="replace"))
        if match:
            gone |= {name.strip() for name in match.group(1).split(",")}
    elif args.lockfile:
        lock = json.loads(args.lockfile.read_text())
        unused |= resolved(lock) - fetched(args.external)
    unused |= set(args.add)
    unused -= gone
    gone_file.write_text(json.dumps(sorted(gone)))
    unused -= set(args.keep)
    args.list.write_text(json.dumps(sorted(unused), indent=2) + "\n")
    print(len(unused ^ before))


if __name__ == "__main__":
    main()
