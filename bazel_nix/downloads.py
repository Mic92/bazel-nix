"""Name the origin of every file in a Bazel repository cache.

After an analysis with network access and an empty ``--repository_cache``
the cache holds exactly what was downloaded, keyed by hash. This finds the
URL behind each hash so that Nix can fetch the files one by one.
"""

from __future__ import annotations

import base64
import json
import sys
from collections.abc import Iterator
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


def varint(data: bytes, position: int) -> tuple[int, int]:
    """The number at a position, and the position behind it."""
    value = shift = 0
    while True:
        byte = data[position]
        position += 1
        value |= (byte & 0x7F) << shift
        shift += 7
        if byte < 0x80:
            return value, position


def fields(data: bytes) -> list[tuple[int, bytes]] | None:
    """The length-delimited fields of a protobuf message, if it is one."""
    found = []
    position = 0
    try:
        while position < len(data):
            key, position = varint(data, position)
            kind = key & 7
            if kind == 0:
                _, position = varint(data, position)
            elif kind == 1:
                position += 8
            elif kind == 5:
                position += 4
            elif kind == 2:
                length, position = varint(data, position)
                if position + length > len(data):
                    return None
                found.append((key >> 3, data[position : position + length]))
                position += length
            else:
                return None
    except IndexError:
        return None
    return found


def delimited(data: bytes) -> Iterator[bytes]:
    """Messages that each follow their length."""
    position = 0
    while position < len(data):
        length, position = varint(data, position)
        yield data[position : position + length]
        position += length


def logged(data: bytes) -> dict[str, list[str]]:
    """Hash -> URLs for the downloads of repository rules.

    The log of ``--experimental_workspace_rules_log_file`` is a sequence of
    messages. A download is a message with URLs and a checksum among its
    strings, wherever it is nested.
    """
    found: dict[str, list[str]] = {}
    parsed = fields(data)
    if parsed is None:
        return found
    urls = []
    digest = None
    for _, value in parsed:
        try:
            text = value.decode()
        except UnicodeDecodeError:
            text = ""
        if text.startswith(("http://", "https://")):
            urls.append(text)
        elif text.startswith("sha256-"):
            digest = hex_digest(text)
        elif len(text) == 64 and all(c in "0123456789abcdef" for c in text):
            digest = text
        else:
            found.update(logged(value))
    if urls and digest:
        found.setdefault(digest, urls)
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


def sources(
    lockfile: Path, cache: Path, rules_logs: list[Path]
) -> dict[str, list[str]]:
    """Hash -> URLs, from the lockfile, the registry and the logs."""
    store = cache / "content_addressable" / "sha256"
    known = {
        digest: [url]
        for digest, url in origins(json.loads(lockfile.read_text()), store).items()
    }
    for rules_log in rules_logs:
        for message in delimited(rules_log.read_bytes()):
            for origin in logged(message).items():
                known.setdefault(*origin)
    return known


def unexplained(lockfile: Path, cache: Path, rules_logs: list[Path]) -> list[str]:
    """Files of the cache that nothing names a URL for."""
    store = cache / "content_addressable" / "sha256"
    known = sources(lockfile, cache, rules_logs)
    return [
        entry.name
        for entry in sorted(store.iterdir())
        if entry.name not in known and not is_metadata(entry / "file")
    ]


def downloads(
    lockfile: Path, cache: Path, rules_logs: list[Path], provided: list[Path]
) -> list[dict]:
    """The files of a repository cache with where each came from.

    Files that one of the provided caches has are left out.
    """
    store = cache / "content_addressable" / "sha256"
    given = {
        entry.name
        for other in provided
        for entry in (other / "content_addressable" / "sha256").iterdir()
    }
    known = sources(lockfile, cache, rules_logs)
    files: list[dict] = []
    unknown: list[str] = []
    for entry in sorted(store.iterdir()):
        if entry.name in given:
            continue
        urls = known.get(entry.name)
        if urls is None:
            if not is_metadata(entry / "file"):
                unknown.append(entry.name)
        else:
            # Bazel only takes a file from the cache for a download that
            # names the same source. It notes each source as an empty file
            # named after a hash of it.
            ids = sorted(path.name for path in entry.glob("id-*"))
            # A rule may name mirrors, and the first is not always there.
            files.append(
                {
                    "url": urls[0],
                    **({"mirrors": urls[1:]} if urls[1:] else {}),
                    "sha256": entry.name,
                    **({"ids": ids} if ids else {}),
                }
            )
    files.sort(key=lambda item: item["url"])
    print(f"{len(files)} files", file=sys.stderr)
    if given:
        taken = len(given & {entry.name for entry in store.iterdir()})
        print(f"{taken} more are provided", file=sys.stderr)
    if unknown:
        # Such a download has no checksum, so Bazel cannot take it from a
        # cache. A build only works if it does not ask for it again, which
        # is the case for what module extensions keep in the lockfile.
        print(
            f"{len(unknown)} downloads without a known URL are left out:",
            file=sys.stderr,
        )
    for digest in unknown:
        size = (store / digest / "file").stat().st_size
        print(f"  {digest} ({size} bytes)", file=sys.stderr)
    return files
