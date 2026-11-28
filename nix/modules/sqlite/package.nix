{
  mkBazelModule,
  sqlite,
}:
mkBazelModule {
  package = sqlite;
  targets = [ "//:org_sqlite" ];
  libraries = [ "sqlite3" ];
}
