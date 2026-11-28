"""Lay out the crates of fetchCargoVendor as a Bazel repository cache.

crate_universe downloads each crate of Cargo.lock by itself, with the
checksum from there, so the files of a vendor staging directory are the
ones it asks for.
"""

import hashlib
import sys
import tomllib
from pathlib import Path


def main() -> None:
    out = Path(sys.argv[1]) / "content_addressable" / "sha256"
    for staging in map(Path, sys.argv[2:]):
        lock = tomllib.loads((staging / "Cargo.lock").read_text())
        for package in lock["package"]:
            checksum = package.get("checksum")
            if not checksum:
                continue
            name, version = package["name"], package["version"]
            entry = out / checksum
            entry.mkdir(parents=True, exist_ok=True)
            if not (entry / "file").exists():
                (entry / "file").symlink_to(
                    staging / "tarballs" / f"{name}-{version}.tar.gz"
                )
            # Bazel only takes a cached file that was stored for the same
            # URL, which it notes as a file named after the digest of it.
            url = f"https://static.crates.io/crates/{name}/{version}/download"
            (entry / f"id-{hashlib.sha256(url.encode()).hexdigest()}").touch()


if __name__ == "__main__":
    main()
