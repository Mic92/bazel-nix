"""Run a computation eagerly, as a graph, and compiled by XLA."""

import tensorflow as tf

x = tf.constant([[1.0, 2.0], [3.0, 4.0]])
assert tf.linalg.matmul(x, x).numpy().tolist() == [[7.0, 10.0], [15.0, 22.0]]


@tf.function
def graph(a):
    return tf.reduce_sum(a * a)


@tf.function(jit_compile=True)
def compiled(a):
    return tf.reduce_sum(a * a)


assert float(graph(x)) == 30.0
assert float(compiled(x)) == 30.0
print("tensorflow", tf.__version__)
