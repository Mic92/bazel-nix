# A Bazel --repository_cache directory made of one fetchurl per file,
# from the downloads a recording lists.
{
  lib,
  fetchurl,
  linkFarm,
}:
downloads:
linkFarm "bazel-repository-cache" (
  lib.concatMap (
    file:
    # Bazel only takes a cached file if an empty id-<hash> file next to it
    # names the same source.
    map (id: {
      name = "content_addressable/sha256/${file.sha256}/${id}";
      path = builtins.toFile "empty" "";
    }) (file.ids or [ ])
    ++ lib.singleton {
      name = "content_addressable/sha256/${file.sha256}/file";
      path = fetchurl {
        urls = [ file.url ] ++ (file.mirrors or [ ]);
        inherit (file) sha256;
        # Registry files are all called MODULE.bazel or source.json.
        name = lib.strings.sanitizeDerivationName (
          lib.removePrefix "https://" (
            lib.removePrefix "bcr.bazel.build/modules/" (lib.removePrefix "https://" file.url)
          )
        );
      };
    }
  ) downloads
)
