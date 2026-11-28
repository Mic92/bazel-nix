#include <stdio.h>

#include "tensorflow/lite/c/c_api.h"

int main(void) {
  TfLiteInterpreterOptions *options = TfLiteInterpreterOptionsCreate();
  TfLiteInterpreterOptionsSetNumThreads(options, 1);
  TfLiteInterpreterOptionsDelete(options);
  printf("TensorFlow Lite %s\n", TfLiteVersion());
  return 0;
}
