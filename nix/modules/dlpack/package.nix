{
  mkBazelModule,
  dlpack,
}:
mkBazelModule {
  package = dlpack;
  # TensorFlow and JAX include it by its place in the source.
  sourceHeaders."include/dlpack" = "dlpack";
}
