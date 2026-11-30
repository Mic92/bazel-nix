# Headers only.
{
  mkBazelSystemModule,
  nlohmann_json,
}:
mkBazelSystemModule {
  package = nlohmann_json;
  inherit (nlohmann_json) src;
  ruleSets = [ "rules_license" ];
  sourceHeaders."include/nlohmann/json.hpp" = "nlohmann/json.hpp";
}
