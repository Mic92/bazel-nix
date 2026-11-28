"""C++ rules of a module whose code comes from an installed package.

The BUILD files of the module load these in place of the rules of
rules_cc, so every label stays where projects expect it.
"""

load(
    "@rules_cc//cc:defs.bzl",
    _cc_binary = "cc_binary",
    _cc_library = "cc_library",
    _cc_import = "cc_import",
    _objc_library = "objc_library",
    _objc_import = "objc_import",
    _cc_proto_library = "cc_proto_library",
    _cc_toolchain = "cc_toolchain",
    _fdo_profile = "fdo_profile",
    _fdo_prefetch_hints = "fdo_prefetch_hints",
    _cc_toolchain_suite = "cc_toolchain_suite",
    _compiler_flag = "compiler_flag",
    _cc_flags_supplier = "cc_flags_supplier",
    _cc_common = "cc_common",
    _CcInfo = "CcInfo",
    _DebugPackageInfo = "DebugPackageInfo",
    _CcToolchainConfigInfo = "CcToolchainConfigInfo",
)
load(":installed.bzl", "BINARIES", "REPOS")

# Everything else passes through.
cc_import = _cc_import
objc_library = _objc_library
objc_import = _objc_import
cc_proto_library = _cc_proto_library
cc_toolchain = _cc_toolchain
fdo_profile = _fdo_profile
fdo_prefetch_hints = _fdo_prefetch_hints
cc_toolchain_suite = _cc_toolchain_suite
compiler_flag = _compiler_flag
cc_flags_supplier = _cc_flags_supplier
cc_common = _cc_common
CcInfo = _CcInfo
DebugPackageInfo = _DebugPackageInfo
CcToolchainConfigInfo = _CcToolchainConfigInfo

def _external(labels):
    # Stand-ins of other modules pass on their headers the way the real
    # targets do. Targets of this module all lead to the same package.
    if type(labels) != "list":
        return []
    return [
        label
        for label in labels
        if label.startswith("@") and label.lstrip("@").split("//")[0] in REPOS and not label.startswith("@rules_cc//")
    ]

# For the few libraries of a stand-in that no package installs.
source_cc_library = _cc_library

def _elsewhere():
    # Macros of the module that projects call make libraries of the
    # project's code. Those are built as usual.
    return native.repo_name() != Label("//bazel_nix:installed").repo_name

def cc_library(name, deps = [], visibility = None, testonly = None, tags = None, **kwargs):
    if _elsewhere():
        _cc_library(name = name, deps = deps, visibility = visibility, testonly = testonly, tags = tags, **kwargs)
        return
    _cc_library(
        name = name,
        # With the layering check of Clang, a header has to come from a
        # direct dependency.
        hdrs = [Label("//bazel_nix:headers")],
        deps = _external(deps) + [Label("//bazel_nix:installed")],
        visibility = visibility,
        testonly = testonly,
        tags = tags,
    )

def _installed_binary_impl(ctx):
    out = ctx.actions.declare_file(ctx.label.name)
    ctx.actions.symlink(output = out, target_file = ctx.file.src, is_executable = True)
    return [DefaultInfo(executable = out, files = depset([out]))]

_installed_binary = rule(
    implementation = _installed_binary_impl,
    attrs = {"src": attr.label(allow_single_file = True)},
    executable = True,
)

def installed_binary(name, visibility = None):
    """The installed program registered under this name."""
    _installed_binary(
        name = name,
        src = Label("//bazel_nix:bin/" + BINARIES[name]),
        visibility = visibility,
    )

def cc_binary(name, visibility = None, **kwargs):
    if _elsewhere():
        _cc_binary(name = name, visibility = visibility, **kwargs)
    elif name in BINARIES:
        installed_binary(name, visibility)

def cc_test(**_kwargs):
    pass

def cc_shared_library(**_kwargs):
    pass
