"""The extension for Go SDKs, defining none."""

def _go_sdk_impl(_ctx):
    pass

_any = tag_class(attrs = {
    name: attr.string()
    for name in ["name", "version", "goos", "goarch", "go_mod", "experiments", "nogo", "root_file", "path"]
} | {
    name: attr.string_list()
    for name in ["urls", "patches", "includes", "excludes"]
} | {
    "sdks": attr.string_list_dict(),
    "patch_strip": attr.int(),
    "strip_prefix": attr.string(),
})

go_sdk = module_extension(
    implementation = _go_sdk_impl,
    tag_classes = {name: _any for name in ["download", "host", "nogo", "from_file", "wrap"]},
)
