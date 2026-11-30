{
  mkBazelSystemModule,
  icu,
}:
mkBazelSystemModule {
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
