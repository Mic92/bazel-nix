"""Name the origin of every file in a Bazel repository cache.

Run a build once with network access and an empty ``--repository_cache``.
The cache then holds exactly what the build downloaded, keyed by hash. This
finds the URL behind each hash so that Nix can fetch the files one by one.
"""

from __future__ import annotations

import argparse
import base64
import json
import sys
from pathlib import Path


def hex_digest(integrity: str) -> str | None:
    """The hex form of a ``sha256-<base64>`` integrity value."""
    algorithm, _, value = integrity.partition("-")
    if algorithm != "sha256":
        return None
    return base64.b64decode(value).hex()


def origins(lock: dict, cache: Path) -> dict[str, str]:
    """Hash -> URL for everything the lockfile and the registry describe."""
    found: dict[str, str] = {}
    for url, digest in lock.get("registryFileHashes", {}).items():
        if not isinstance(digest, str):
            continue
        found.setdefault(digest, url)
        if not url.endswith("/source.json"):
            continue
        path = cache / digest / "file"
        if not path.exists():
            continue
        source = json.loads(path.read_text())
        base = url.removesuffix("source.json")
        named = {source.get("url"): source.get("integrity")}
        named.update(
            {
                f"{base}patches/{name}": value
                for name, value in source.get("patches", {}).items()
            }
        )
        named.update(
            {
                f"{base}overlay/{name}": value
                for name, value in source.get("overlay", {}).items()
            }
        )
        for location, integrity in named.items():
            digest = hex_digest(integrity) if location and integrity else None
            if digest:
                found.setdefault(digest, location)
    return found


def is_metadata(path: Path) -> bool:
    """Whether this is a module's metadata.json, which lists its versions.

    Bazel reads it to warn about yanked versions. It changes with every
    release of the module, has no pinned hash, and a build works without it.
    """
    try:
        return "versions" in json.loads(path.read_text())
    except (ValueError, TypeError):
        return False


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument(
        "--lockfile",
        type=Path,
        required=True,
        help="MODULE.bazel.lock written by the build",
    )
    parser.add_argument(
        "--cache",
        type=Path,
        required=True,
        help="the --repository_cache directory the build filled",
    )
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()

    store = args.cache / "content_addressable" / "sha256"
    known = origins(json.loads(args.lockfile.read_text()), store)
    files: list[dict[str, str]] = []
    unknown: list[str] = []
    for entry in sorted(store.iterdir()):
        url = known.get(entry.name)
        if url is None:
            if not is_metadata(entry / "file"):
                unknown.append(entry.name)
        else:
            # Bazel only takes a file from the cache for a download that
            # names the same source. It notes each source as an empty file
            # named after a hash of it.
            ids = sorted(path.name for path in entry.glob("id-*"))
            files.append(
                {"url": url, "sha256": entry.name, **({"ids": ids} if ids else {})}
            )
    files.sort(key=lambda item: item["url"])
    args.output.write_text(json.dumps(files, indent=2) + "\n")
    print(f"{len(files)} files, {len(unknown)} of unknown origin", file=sys.stderr)
    for digest in unknown:
        size = (store / digest / "file").stat().st_size
        print(f"  {digest} ({size} bytes)", file=sys.stderr)
    return 1 if unknown else 0


if __name__ == "__main__":
    sys.exit(main())
