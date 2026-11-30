"""Record what an analysis of the targets downloads.

Bazel resolves the whole dependency graph, with rule sets for languages
the build does not touch and sources of features that are switched off.
A module that gives the targets nothing is replaced by an empty one,
which takes its own dependencies out of the graph as well. This changes
the graph, so the analysis repeats until nothing is left to empty. The
downloads are then listed from a run that starts with an empty cache.
"""

import argparse
import json
import re
import shutil
import subprocess
import sys
from pathlib import Path

from bazel_nix.downloads import downloads, unexplained
from bazel_nix.edit import pin_versions
from bazel_nix.lock import record
from bazel_nix.starlark import call

NONEXISTENT = re.compile(r"overrides on nonexistent module\(s\): ([^\n]*)")
REGISTRY_SOURCE = re.compile(r"/modules/([^/]+)/([^/]+)/source\.json$")
REGISTRY_MODULE = re.compile(r"/modules/([^/]+)/[^/]+/MODULE\.bazel$")
# What the recording leaves beside the lockfile of Bazel.
LOCK = "bazel-nix.lock.json"
CANONICAL = re.compile(r"^@@([^/]*)//", re.MULTILINE)


def module_of(repository: str) -> str:
    """Module a canonical repository name like rules_cc++ext+repo is of."""
    return repository.split("+")[0]


class Recording:
    def __init__(self, args: argparse.Namespace, flags: list[str]) -> None:
        self.work: Path = args.work
        self.targets: list[str] = args.target
        self.flags = flags
        self.keep = set(args.keep)
        self.root = [
            "bazel",
            f"--output_user_root={self.work}/bazel",
        ]
        # System modules and other overrides of the project are settled.
        self.keep |= {
            flag.split("=")[1]
            for flag in flags
            if flag.startswith("--override_module=")
        }
        self.unused: set[str] = set(args.add)
        # Modules that analysis needs although the targets take nothing
        # from them, for the Starlark files others load.
        self.needed: set[str] = set()
        # Modules that left the graph when another one was emptied.
        self.gone: set[str] = set()
        self.module_file = Path("MODULE.bazel").read_text()
        self.pins: dict[str, str] = {}

    def empties(self) -> list[str]:
        flags = []
        for name in sorted(self.unused - self.gone - self.keep):
            directory = self.work / "empty" / name
            directory.mkdir(parents=True, exist_ok=True)
            (directory / "MODULE.bazel").write_text(call("module", name=name))
            (directory / "BUILD.bazel").touch()
            flags.append(f"--override_module={name}={directory}")
        return flags

    def bazel(self, command: str, *args: str) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            [
                *self.root,
                command,
                f"--repository_cache={self.work}/cache",
                *self.flags,
                *self.empties(),
                *args,
            ],
            capture_output=True,
            text=True,
            errors="replace",
            check=False,
        )

    def analyse(self) -> tuple[bool, str]:
        Path("MODULE.bazel.lock").unlink(missing_ok=True)
        print(f"analysing with {len(self.empties())} emptied modules", file=sys.stderr)
        result = self.bazel(
            "build",
            "--lockfile_mode=update",
            "--nobuild",
            f"--experimental_workspace_rules_log_file={self.work}/rules.log",
            *self.targets,
        )
        return result.returncode == 0, result.stderr

    def fetch_again(self, log: Path) -> None:
        """Fetch the repositories that the log of the analysis is silent on.

        Bazel fetches a repository that a flag is defined in before it
        starts the log, so its downloads have no URL there.
        """
        seen = (self.work / "rules.log").read_bytes()
        silent = [
            entry.name
            for entry in sorted(self.external().iterdir())
            if entry.is_dir()
            and entry.name != "_main"
            and f"@@{entry.name}".encode() not in seen
        ]
        result = self.bazel(
            "fetch",
            "--force",
            "--lockfile_mode=error",
            f"--experimental_workspace_rules_log_file={log}",
            *[f"--repo=@@{name}" for name in silent],
        )
        if result.returncode != 0:
            print(result.stderr, file=sys.stderr)

    def external(self) -> Path:
        (directory,) = (self.work / "bazel").glob("*/external")
        return directory

    def never_fetched(self) -> set[str]:
        lock = json.loads(Path("MODULE.bazel.lock").read_text())
        resolved = {
            match.group(1)
            for url in lock.get("registryFileHashes", {})
            if (match := REGISTRY_MODULE.search(url))
        }
        fetched = {module_of(entry.name) for entry in self.external().iterdir()}
        return resolved - fetched

    def outside_graph(self) -> set[str]:
        """Fetched modules that no target of the build is in."""
        result = self.bazel(
            "cquery",
            "--lockfile_mode=error",
            "--consistent_labels",
            "--output=label",
            f"deps(set({' '.join(self.targets)}))",
        )
        if result.returncode != 0:
            print(result.stderr, file=sys.stderr)
            return set()
        used = {module_of(name) for name in CANONICAL.findall(result.stdout)}
        fetched = {
            entry.name[:-1]
            for entry in self.external().iterdir()
            if entry.is_dir()
            and entry.name.endswith("+")
            and "+" not in entry.name[:-1]
        }
        return fetched - used

    def blamed(self, log: str, candidates: set[str]) -> set[str]:
        """Modules among the candidates that the errors of a run name."""
        errors = "\n".join(line for line in log.splitlines() if "ERROR" in line)
        return {
            name
            for name in candidates
            if re.search(rf"(@@?|'|/external/){re.escape(name)}\b\+?", errors)
        }

    def settle(self) -> None:
        """Repeat the analysis until the set of emptied modules holds."""
        trial: set[str] = set()
        while True:
            ok, log = self.analyse()
            if not ok:
                match = NONEXISTENT.search(log)
                missing = (
                    {name.strip() for name in match.group(1).split(",")}
                    if match
                    else set()
                )
                # An override of the project stays, so its module must too.
                if missing - self.gone - self.keep:
                    self.gone |= missing - self.keep
                    self.pin(self.pins)
                    continue
                if not trial:
                    sys.exit(log)
                blamed = self.blamed(log, trial)
                if not blamed and len(trial) > 1:
                    # Half of them wait for a later round.
                    later = set(sorted(trial)[len(trial) // 2 :])
                    print(f"trying without {sorted(later)}", file=sys.stderr)
                    self.unused -= later
                    trial -= later
                    # Modules that left the graph with these come back.
                    self.gone.clear()
                    continue
                blamed = blamed or set(trial)
                print(f"needed for analysis: {sorted(blamed)}", file=sys.stderr)
                self.needed |= blamed
                self.unused -= blamed
                trial -= blamed
                self.gone.clear()
                continue
            trial = (
                (self.never_fetched() | self.outside_graph())
                - self.unused
                - self.keep
                - self.needed
            )
            if not trial:
                return
            print(f"emptying: {sorted(trial)}", file=sys.stderr)
            self.unused |= trial

    def versions(self) -> dict[str, str]:
        """Version each module resolved to, for the ones that were fetched."""
        lock = json.loads(Path("MODULE.bazel.lock").read_text())
        return {
            match.group(1): match.group(2)
            for url, digest in lock.get("registryFileHashes", {}).items()
            if digest != "not found" and (match := REGISTRY_SOURCE.search(url))
        }

    def pin(self, versions: dict[str, str]) -> None:
        """Name the resolved versions in MODULE.bazel, for modules in the graph."""
        self.pins = {
            name: version for name, version in versions.items() if name not in self.gone
        }
        Path("MODULE.bazel").write_text(self.module_file)
        if self.pins:
            pin_versions(Path(), self.pins)

    def clean(self) -> None:
        subprocess.run([*self.root, "shutdown"], check=False)
        for directory in (self.work / "bazel", self.work / "cache"):
            if directory.exists():
                subprocess.run(["chmod", "-R", "u+w", str(directory)], check=True)
                shutil.rmtree(directory)


def arguments(parser: argparse.ArgumentParser) -> None:
    parser.add_argument("--work", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True, help="directory")
    parser.add_argument("--system", required=True, help="what the build is for")
    parser.add_argument("--target", action="append", default=[])
    parser.add_argument(
        "--add", action="append", default=[], help="module to empty in any case"
    )
    parser.add_argument(
        "--keep", action="append", default=[], help="module to leave as it is"
    )
    parser.add_argument(
        "--file", action="append", default=[], help="file the analysis rewrites"
    )
    parser.add_argument(
        "--provided",
        action="append",
        type=Path,
        default=[],
        help="repository cache whose files the build has without the lock",
    )
    parser.add_argument(
        "--fresh",
        action="store_true",
        help="find the unused modules anew, for when one of them came into use",
    )
    parser.add_argument("flags", nargs="*", help="arguments of bazel build")


def run(args: argparse.Namespace) -> None:

    recording = Recording(args, args.flags)
    lock = args.output / LOCK
    if lock.exists() and not args.fresh:
        # The list of the last recording is the starting point.
        systems = json.loads(lock.read_text())["systems"]
        # Another system's list is a better start than none.
        known = systems.get(args.system) or next(iter(systems.values()), {})
        recording.unused |= set(known.get("unusedModules", []))
    recording.settle()
    # Reading fewer versions can take modules out of the graph.
    recording.pin(recording.versions())
    recording.settle()
    # The cache holds what the trials fetched.
    recording.clean()
    ok, log = recording.analyse()
    if not ok:
        sys.exit(log)
    logs = [args.work / "rules.log"]
    cache = args.work / "cache"
    if set(unexplained(Path("MODULE.bazel.lock"), cache, logs)) - {
        entry.name
        for other in args.provided
        for entry in (other / "content_addressable" / "sha256").iterdir()
    }:
        logs.append(args.work / "fetch.log")
        recording.fetch_again(logs[-1])
    subprocess.run([*recording.root, "shutdown"], check=False)

    found = {
        "unusedModules": sorted(recording.unused - recording.gone - recording.keep),
        "moduleVersions": dict(sorted(recording.pins.items())),
        "downloads": downloads(
            Path("MODULE.bazel.lock"),
            cache,
            logs,
            args.provided,
        ),
    }
    module_lock = args.output / "MODULE.bazel.lock"
    recorded, base = record(
        json.loads(lock.read_text()) if lock.exists() else None,
        json.loads(module_lock.read_text()) if module_lock.exists() else None,
        args.system,
        found,
        json.loads(Path("MODULE.bazel.lock").read_text()),
    )
    lock.write_text(json.dumps(recorded, indent=2) + "\n")
    module_lock.write_text(json.dumps(base, indent=2) + "\n")
    for name in args.file:
        destination = args.output / "files" / name
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy(name, destination)
