# Headers only.
{
  mkBazelModule,
  nlohmann_json,
}:
mkBazelModule {
  package = nlohmann_json;
  ruleSets = [ "rules_license" ];
  sourceHeaders."include/nlohmann/json.hpp" = "nlohmann/json.hpp";
}
