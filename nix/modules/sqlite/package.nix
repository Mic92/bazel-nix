{
  mkBazelSystemModule,
  sqlite,
}:
mkBazelSystemModule {
  package = sqlite;
  targets = [ "//:org_sqlite" ];
  libraries = [ "sqlite3" ];
}
