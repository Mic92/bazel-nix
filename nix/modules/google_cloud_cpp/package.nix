# Only the licence, for projects that name the module and link none of
# it in what is built here.
{
  mkBazelSystemModule,
  sourceFile,
  google-cloud-cpp,
}:
mkBazelSystemModule {
  package = google-cloud-cpp;
  files."//:LICENSE" = sourceFile google-cloud-cpp "LICENSE";
}
