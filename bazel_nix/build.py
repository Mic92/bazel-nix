"""Build targets in the sandbox of Nix from a recorded repository cache.

Scripts and launcher templates of fetched rule sets start with
#!/usr/bin/env bash or #!/bin/bash, which the sandbox lacks. Bazel is
patched in nixpkgs for the ones it ships, and this does the same to
everything it fetched.

Fetching happens during analysis, so the analysis runs first and what it
brought is fixed before the build runs any of it. A repository rule can
run a script of a repository fetched before it, which fails the
analysis. That script is fixed by then, so the analysis is repeated as
long as it fetches more.
"""

import argparse
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

# The lockfile holds hashes of the Starlark files that module extensions
# load, and other repositories are fetched with the patches.
UNTOUCHED = {".bzl", ".patch", ".diff"}
INTERPRETERS = ["bash", "sh", "python3", "python", "perl"]


def patterns(tools: Path) -> list[tuple[re.Pattern[bytes], bytes]]:
    bash = os.fsencode(tools / "bin" / "bash")
    found = [(re.compile(rb"#!/bin/(ba)?sh\b"), b"#!" + bash)]
    for name in INTERPRETERS:
        program = tools / "bin" / name
        if program.exists():
            found.append(
                (
                    re.compile(rb"#!/usr/bin/env " + name.encode() + rb"\b"),
                    b"#!" + os.fsencode(program),
                )
            )
    return found


def fix_interpreters(external: Path, tools: Path) -> int:
    """Point interpreter lines at the tools, also inside of templates."""
    rules = patterns(tools)
    changed = 0
    # Links lead to the store or to files that are visited by themselves.
    for directory, _, names in os.walk(external):
        for name in names:
            path = Path(directory, name)
            if path.suffix in UNTOUCHED or path.is_symlink() or not path.is_file():
                continue
            data = path.read_bytes()
            if b"#!/" not in data or b"\0" in data[:8192]:
                continue
            fixed = data
            for pattern, replacement in rules:
                fixed = pattern.sub(replacement, fixed)
            if fixed != data:
                mode = path.stat().st_mode
                temporary = path.with_name(path.name + ".bazel-nix")
                temporary.write_bytes(fixed)
                temporary.chmod(mode)
                temporary.replace(path)
                changed += 1
    return changed


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--output-user-root", type=Path, required=True)
    parser.add_argument("--tools", type=Path, required=True)
    parser.add_argument(
        "--fix-fetched",
        type=Path,
        help="shell script run in the directory of fetched repositories",
    )
    parser.add_argument("arguments", nargs="*", help="arguments of bazel build")
    args = parser.parse_args()
    bazel = ["bazel", f"--output_user_root={args.output_user_root}"]

    fetched = -1
    while True:
        analysed = (
            subprocess.run(
                [*bazel, "build", "--nobuild", *args.arguments], check=False
            ).returncode
            == 0
        )
        externals = list(args.output_user_root.glob("*/external"))
        if len(externals) != 1:
            return 1
        (external,) = externals
        changed = fix_interpreters(external, args.tools)
        print(f"interpreter lines fixed in {changed} files", file=sys.stderr)
        if args.fix_fetched:
            bash = shutil.which("bash") or "bash"
            subprocess.run([bash, "-eu", args.fix_fetched], cwd=external, check=True)
        if analysed:
            break
        now = len(os.listdir(external))
        if now == fetched:
            return 1
        fetched = now
        # The server remembers the failure.
        subprocess.run([*bazel, "shutdown"], check=False)
    return subprocess.run([*bazel, "build", *args.arguments], check=False).returncode


if __name__ == "__main__":
    sys.exit(main())
