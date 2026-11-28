{
  mkBazelModule,
  icu,
}:
mkBazelModule {
  package = icu;
  targets = [
    "//:headers"
    "//:common"
    "//:nfkc"
  ];
  libraries = [
    "icuuc"
    "icui18n"
    "icudata"
  ];
}
