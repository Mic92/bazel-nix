from bazel_nix.lock import downloads_of, module_lock, record

LINUX = "x86_64-linux"
DARWIN = "aarch64-darwin"


def found(unused: list[str], *files: str) -> dict:
    return {
        "unusedModules": unused,
        "moduleVersions": {"bazel_skylib": "1.9.2"},
        "downloads": [
            {"url": f"https://example.org/{name}", "sha256": name} for name in files
        ],
    }


def names(files: list[dict]) -> list[str]:
    return sorted(item["sha256"] for item in files)


LINUX_LOCK = {
    "registryFileHashes": {"r": "1"},
    "moduleExtensions": {"cuda": {"general": "linux"}, "sysroot": {}},
}
DARWIN_LOCK = {
    "registryFileHashes": {"r": "1"},
    "moduleExtensions": {"cuda": {"general": "darwin"}},
}


def test_first_recording_names_no_systems() -> None:
    recorded, lock = record(
        None, None, LINUX, found(["a"], "shared", "onednn"), LINUX_LOCK
    )

    assert lock == LINUX_LOCK
    assert recorded["moduleLockOf"] == LINUX
    assert recorded["systems"] == {
        LINUX: {"unusedModules": ["a"], "moduleVersions": {"bazel_skylib": "1.9.2"}}
    }
    assert all("systems" not in item for item in recorded["downloads"])


def test_second_system_keeps_the_first() -> None:
    linux = found(["a"], "shared", "onednn")
    darwin = found([], "shared", "kleidiai")
    recorded, lock = record(None, None, LINUX, linux, LINUX_LOCK)
    recorded, lock = record(recorded, lock, DARWIN, darwin, DARWIN_LOCK)

    assert lock == LINUX_LOCK
    assert module_lock(recorded, LINUX, lock) == LINUX_LOCK
    assert module_lock(recorded, DARWIN, lock) == DARWIN_LOCK
    assert names(downloads_of(recorded, LINUX)) == ["onednn", "shared"]
    assert names(downloads_of(recorded, DARWIN)) == ["kleidiai", "shared"]
    systems = {item["sha256"]: item.get("systems") for item in recorded["downloads"]}
    assert systems == {"shared": None, "onednn": [LINUX], "kleidiai": [DARWIN]}


def test_recording_the_owner_again_keeps_the_other_lock() -> None:
    recorded, lock = record(None, None, LINUX, found([], "shared"), LINUX_LOCK)
    recorded, lock = record(recorded, lock, DARWIN, found([], "shared"), DARWIN_LOCK)
    updated = LINUX_LOCK | {"registryFileHashes": {"r": "2"}}
    recorded, lock = record(recorded, lock, LINUX, found([], "shared", "new"), updated)

    assert lock == updated
    assert module_lock(recorded, DARWIN, lock) == DARWIN_LOCK
    assert names(downloads_of(recorded, DARWIN)) == ["shared"]
