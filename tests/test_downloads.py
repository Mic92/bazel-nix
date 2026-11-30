import base64
import hashlib
import json
from pathlib import Path

from bazel_nix.downloads import downloads, hex_digest, logged, unexplained


def field(number: int, data: bytes) -> bytes:
    """A length-delimited protobuf field."""
    return bytes([number << 3 | 2]) + varint(len(data)) + data


def varint(value: int) -> bytes:
    encoded = b""
    while value >= 0x80:
        encoded += bytes([value & 0x7F | 0x80])
        value >>= 7
    return encoded + bytes([value])


def cached(cache: Path, content: bytes) -> str:
    digest = hashlib.sha256(content).hexdigest()
    entry = cache / "content_addressable" / "sha256" / digest
    entry.mkdir(parents=True)
    (entry / "file").write_bytes(content)
    return digest


def test_hex_digest() -> None:
    raw = hashlib.sha256(b"x").digest()
    assert hex_digest("sha256-" + base64.b64encode(raw).decode()) == raw.hex()
    assert hex_digest("sha512-abc") is None


def test_logged_finds_a_nested_download() -> None:
    digest = "ab" * 32
    download = (
        field(1, b"https://mirror.example/a.tar.gz")
        + field(1, b"https://example.org/a.tar.gz")
        + field(2, b"a.tar.gz")
        + field(3, digest.encode())
    )
    event = field(1, b"rules.bzl:3:1") + field(7, download)

    assert logged(event) == {
        digest: ["https://mirror.example/a.tar.gz", "https://example.org/a.tar.gz"]
    }


def test_downloads_names_sources_and_skips_provided(tmp_path: Path) -> None:
    cache, crates = tmp_path / "cache", tmp_path / "crates"
    module = cached(cache, b"module(name = 'a')")
    archive = cached(cache, b"archive")
    crate = cached(cache, b"crate")
    cached(crates, b"crate")
    cached(cache, json.dumps({"versions": ["1.0"]}).encode())
    stray = cached(cache, b"stray")
    lock = tmp_path / "MODULE.bazel.lock"
    lock.write_text(
        json.dumps(
            {"registryFileHashes": {"https://bcr.example/a/MODULE.bazel": module}}
        )
    )
    log = tmp_path / "rules.log"
    message = field(1, b"https://example.org/archive.tar.gz") + field(
        3, archive.encode()
    )
    log.write_bytes(varint(len(message)) + message)

    assert unexplained(lock, cache, [log]) == sorted([crate, stray])
    assert downloads(lock, cache, [log], [crates]) == [
        {"url": "https://bcr.example/a/MODULE.bazel", "sha256": module},
        {"url": "https://example.org/archive.tar.gz", "sha256": archive},
    ]
