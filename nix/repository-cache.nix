# A Bazel --repository_cache directory made of one fetchurl per file.
{
  lib,
  fetchurl,
  linkFarm,
}:
downloads:
linkFarm "bazel-repository-cache" (
  lib.concatMap (
    file:
    map (id: {
      name = "content_addressable/sha256/${file.sha256}/${id}";
      path = builtins.toFile "empty" "";
    }) (file.ids or [ ])
    ++ lib.singleton {
      name = "content_addressable/sha256/${file.sha256}/file";
      path = fetchurl {
        inherit (file) url sha256;
        # Registry files are all called MODULE.bazel or source.json.
        name = lib.strings.sanitizeDerivationName (
          lib.removePrefix "https://" (
            lib.removePrefix "bcr.bazel.build/modules/" (lib.removePrefix "https://" file.url)
          )
        );
      };
    }
  ) (lib.importJSON downloads)
)
