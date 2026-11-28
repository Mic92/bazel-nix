"""Build Bazel projects in Nix."""

import argparse
import sys

from bazel_nix import build, edit, lock, record, system_module

COMMANDS = {
    "build": build,
    "edit": edit,
    "lock": lock,
    "record": record,
    "system-module": system_module,
}


def main() -> int:
    parser = argparse.ArgumentParser(prog="bazel-nix", description=__doc__)
    commands = parser.add_subparsers(required=True, metavar="command")
    for name, module in COMMANDS.items():
        description = (module.__doc__ or "").splitlines()[0]
        command = commands.add_parser(name, help=description, description=description)
        module.arguments(command)
        command.set_defaults(run=module.run)
    args = parser.parse_args()
    return args.run(args) or 0


if __name__ == "__main__":
    sys.exit(main())
