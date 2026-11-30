"""Write values and calls as Starlark.

Everything this project writes into a Bazel file goes through here, so a
name with a quote in it stays a name. Whole BUILD files are files of
their own that load the values.
"""

from __future__ import annotations

import json
from collections.abc import Mapping, Sequence

Value = str | bool | int | Sequence["Value"] | Mapping[str, "Value"]


def literal(value: Value) -> str:
    """A string, a number, or lists and dictionaries of them."""
    match value:
        case bool():
            return "True" if value else "False"
        case str() | int():
            # Starlark reads the escapes JSON writes.
            return json.dumps(value)
        case Sequence():
            return "[" + ", ".join(literal(item) for item in value) + "]"
        case Mapping():
            items = (f"{literal(key)}: {literal(item)}" for key, item in value.items())
            return "{" + ", ".join(items) + "}"
    raise TypeError(f"no Starlark for {value!r}")


def call(function: str, **arguments: Value) -> str:
    """A call with keyword arguments, on a line."""
    passed = ", ".join(
        f"{name} = {literal(value)}" for name, value in arguments.items()
    )
    return f"{function}({passed})\n"


def constants(**values: Value) -> str:
    """The text of a .bzl file that holds these values."""
    return "".join(f"{name} = {literal(value)}\n" for name, value in values.items())
