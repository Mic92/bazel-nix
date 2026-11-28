"""Give MODULE.bazel.lock the entries of one system.

bazel-nix.lock.json holds what the recording on each system found. Most
of it is the same everywhere, so a download names its systems only when
some recorded system does without it, and MODULE.bazel.lock is the one
of a single system with the differences of the others beside it.
"""

import argparse
import json
from pathlib import Path


def difference(base: dict, other: dict) -> dict:
    """What turns one lockfile into another, two levels deep.

    None stands for an entry the other lockfile does not have.
    """
    changes: dict = {}
    for section in sorted(base.keys() | other.keys()):
        ours, theirs = base.get(section), other.get(section)
        if ours == theirs:
            continue
        if not isinstance(ours, dict) or not isinstance(theirs, dict):
            changes[section] = theirs
            continue
        changes[section] = {
            key: theirs.get(key)
            for key in sorted(ours.keys() | theirs.keys())
            if ours.get(key) != theirs.get(key)
        }
    return changes


def changed(base: dict, changes: dict) -> dict:
    """The lockfile that a difference leads to."""
    result = dict(base)
    for section, change in changes.items():
        if isinstance(change, dict) and isinstance(base.get(section), dict):
            merged = base[section] | change
            result[section] = {k: v for k, v in merged.items() if v is not None}
        elif change is None:
            result.pop(section, None)
        else:
            result[section] = change
    return result


def module_lock(recorded: dict, system: str, base: dict) -> dict:
    """The MODULE.bazel.lock of a system, from the one in the file."""
    return changed(base, recorded["systems"][system].get("moduleLock", {}))


def downloads_of(recorded: dict, system: str) -> list[dict]:
    return [
        {key: value for key, value in item.items() if key != "systems"}
        for item in recorded["downloads"]
        if system in item.get("systems", [system])
    ]


def record(
    recorded: dict | None, base: dict | None, system: str, found: dict, lock: dict
) -> tuple[dict, dict]:
    """Add the recording of a system to those of the others.

    Returns the new bazel-nix.lock.json and MODULE.bazel.lock.
    """
    recorded = recorded or {"systems": {}, "downloads": []}
    sections: dict[str, dict] = {
        name: {key: value for key, value in section.items() if key != "moduleLock"}
        for name, section in recorded["systems"].items()
        if name != system
    }
    per_system = {name: downloads_of(recorded, name) for name in sections}
    locks = {name: module_lock(recorded, name, base or {}) for name in sections}
    # The lockfile stays that of the system it was written for, as long
    # as that one is recorded.
    owner = recorded.get("moduleLockOf", system)
    if owner != system and owner not in sections:
        owner = system
    sections[system] = {key: found[key] for key in ("unusedModules", "moduleVersions")}
    per_system[system] = found["downloads"]
    locks[system] = lock
    systems = {}
    for name in sorted(locks):
        changes = difference(locks[owner], locks[name])
        systems[name] = sections[name] | ({"moduleLock": changes} if changes else {})

    files: dict[str, dict] = {}
    wanted: dict[str, list[str]] = {}
    # The recording at hand goes last, so its sources win.
    for name in [*sorted(set(locks) - {system}), system]:
        for item in per_system[name]:
            files[item["sha256"]] = item
            wanted.setdefault(item["sha256"], []).append(name)
    merged = [
        item
        | (
            {"systems": sorted(wanted[digest])}
            if len(wanted[digest]) < len(locks)
            else {}
        )
        for digest, item in files.items()
    ]
    merged.sort(key=lambda item: item["url"])
    return (
        {"moduleLockOf": owner, "systems": systems, "downloads": merged},
        locks[owner],
    )


def arguments(parser: argparse.ArgumentParser) -> None:
    parser.add_argument("--system", required=True)
    parser.add_argument("recorded", type=Path, help="bazel-nix.lock.json")
    parser.add_argument("lock", type=Path, help="MODULE.bazel.lock, rewritten")


def run(args: argparse.Namespace) -> None:
    recorded = json.loads(args.recorded.read_text())
    base = json.loads(args.lock.read_text())
    args.lock.write_text(
        json.dumps(module_lock(recorded, args.system, base), indent=2) + "\n"
    )
