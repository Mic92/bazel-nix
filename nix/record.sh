# shellcheck shell=bash
# Unpacks and patches the source like the build does, lets Bazel analyse
# the targets with network access and an empty cache, and writes down
# what it fetched. Bazel fetches nothing after analysis.
#
# Sourced by the record script of a package, which sets the record*
# variables. They are named apart from the attributes of the package,
# which the environment of its build brings along.
# shellcheck disable=SC2154
set -euo pipefail
fresh=()
if [ "${1:-}" = --fresh ]; then
  fresh=(--fresh)
  shift
fi
if [ $# != 1 ]; then
  echo "usage: $0 [--fresh] <directory for bazel-nix.lock.json and MODULE.bazel.lock>" >&2
  echo "--fresh ignores the unused modules of the previous recording" >&2
  exit 1
fi
target=$(realpath "$1")
work=$(mktemp -d)
cd "$work"
set +u
# shellcheck disable=SC1090
source "$recordEnvironment"
export NIX_BUILD_TOP=$work TMPDIR=$work TMP=$work TEMP=$work TEMPDIR=$work out=$work/out
# shellcheck disable=SC1091
source "$stdenv/setup"
phases="unpackPhase patchPhase" genericBuild

# After the setup of stdenv, which has an exit trap of its own.
finish() {
  local status=$?
  chmod -R u+w "$work"
  if [ $status = 0 ] && [ -z "${BAZEL_NIX_KEEP:-}" ]; then
    rm -rf "$work"
  else
    echo "kept $work" >&2
  fi
}
trap finish EXIT

recordSetup
for variable in "${recordVariables[@]}"; do
  export "${variable?}"
done
"$recordTooling" record \
  --work "$work" --output "$target" --system "$recordSystem" "${fresh[@]}" \
  "${recordArgs[@]}" \
  -- "${bazelArgs[@]}" "${recordFlags[@]}"
