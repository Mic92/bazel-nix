import shutil
from pathlib import Path

import pytest

from bazel_nix.edit import drop_extension, drop_toolchains, patch_modules, pin_versions

pytestmark = pytest.mark.skipif(not shutil.which("buildozer"), reason="needs buildozer")

MODULE = """\
module(name = "project")

bazel_dep(name = "rules_cc", version = "0.2.0")
bazel_dep(name = "zlib", version = "1.3")
bazel_dep(name = "xla")

archive_override(
    module_name = "xla",
    urls = ["https://example.org/xla.tar.gz"],
)

single_version_override(
    module_name = "zlib",
    patch_strip = 1,
    patches = ["//third_party:zlib.patch"],
)

llvm = use_extension("@toolchains_llvm//toolchain/extensions:llvm.bzl", "llvm")
llvm.toolchain(llvm_version = "18.1.8")
use_repo(llvm, "llvm_toolchain")

register_toolchains("@llvm_toolchain//:all")
"""


@pytest.fixture
def root(tmp_path: Path) -> Path:
    (tmp_path / "MODULE.bazel").write_text(MODULE)
    return tmp_path


def module(root: Path) -> str:
    """MODULE.bazel without the layout buildozer gives it."""
    text = "".join((root / "MODULE.bazel").read_text().split())
    return text.replace(",]", "]").replace(",)", ")")


def test_drop_extension_and_toolchains(root: Path) -> None:
    drop_extension(root, "llvm")
    drop_toolchains(root, "@llvm_toolchain//:all")

    text = module(root)
    assert "llvm.toolchain" not in text
    assert "use_repo" not in text
    assert "register_toolchains" not in text
    assert "use_extension" in text


def test_drop_unknown_extension_fails(root: Path) -> None:
    with pytest.raises(SystemExit):
        drop_extension(root, "go_sdk")


def test_patches_join_the_override_of_the_project(root: Path) -> None:
    patch_modules(
        root,
        {
            "xla": ["//p:xla-1.patch", "//p:xla-0.patch"],
            "zlib": ["//p:zlib-0.patch", "//p:a.patch"],
            "rules_cc": ["//p:rules_cc-0.patch"],
        },
    )

    text = module(root)
    assert text.count("single_version_override") == 2
    assert text.count("archive_override") == 1
    # In the order given, behind the ones of the project.
    assert 'patches=["//p:xla-1.patch","//p:xla-0.patch"]' in text
    assert (
        'patches=["//third_party:zlib.patch","//p:zlib-0.patch","//p:a.patch"]' in text
    )
    assert (
        'module_name="rules_cc",patch_strip=1,patches=["//p:rules_cc-0.patch"]' in text
    )


def test_pin_versions_fills_overrides_without_one(root: Path) -> None:
    patch_modules(root, {"rules_cc": ["//p:rules_cc-0.patch"]})
    pin_versions(
        root, {"rules_cc": "0.2.25", "zlib": "1.3.1", "platforms": "1.0.0", "xla": "1"}
    )

    text = module(root)
    assert 'module_name="platforms",version="1.0.0"' in text
    assert text.count('module_name="rules_cc"') == 1
    assert 'version="0.2.25"' in text
    assert 'version="1.3.1"' in text
    assert text.count('module_name="xla"') == 1
