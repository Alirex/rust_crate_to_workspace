#!/usr/bin/env bash
# Golden tests: run the script on every fixture crate in tests/fixtures/ and compare the result with
# tests/golden/<fixture>.txt (the dry-run output, the real run's output, the staged changes and every Cargo.toml).
# Each converted workspace must also pass `cargo check --workspace --all-targets`.
#
# Usage: tests/golden.sh [fixture...]          compare (all fixtures by default)
#        UPDATE_GOLDEN=1 tests/golden.sh        rewrite the golden files; review the diff before committing
# Extra arguments for a fixture go in tests/golden/<fixture>.args (one line).
# RCTW_BASH=/bin/bash runs the script with another bash (CI checks the macOS system bash 3.2 this way).

set -o errexit
set -o pipefail
set -o nounset

here="$(cd "$(dirname "$0")/.." && pwd -P)"
script="${here}/scripts/rust_crate_to_workspace.sh"
fixtures="${here}/tests/fixtures"
golden="${here}/tests/golden"
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT
export CARGO_TARGET_DIR="${tmp}/target"

if [[ $# -gt 0 ]]; then
  names=("$@")
else
  names=()
  for dir in "${fixtures}"/*/; do
    dir="${dir%/}"
    names+=("${dir##*/}")
  done
fi

# Print every file of the tree (git-tracked, sorted), then each Cargo.toml in full.
# Replace the scratch repository path with <repo> (a plain string match, not a regex).
mask_repo() {
  awk -v repo="$1" '{
    while ((i = index($0, repo)) > 0) { $0 = substr($0, 1, i - 1) "<repo>" substr($0, i + length(repo)) }
    print
  }'
}

snapshot() {
  local repo="$1" args="$2" dry run
  local -a argv=()
  if [[ -n ${args} ]]; then
    read -r -a argv <<<"${args}"
  fi
  dry="$(cd "${repo}" && "${RCTW_BASH:-bash}" "${script}" --dry-run ${argv[@]+"${argv[@]}"} 2>&1)"
  if [[ -n "$(git -C "${repo}" status --porcelain)" ]]; then
    echo "FAIL: --dry-run changed the tree of ${repo##*/}" >&2
    return 1
  fi
  run="$(cd "${repo}" && "${RCTW_BASH:-bash}" "${script}" ${argv[@]+"${argv[@]}"} 2>&1)"
  echo "\$ rust_crate_to_workspace.sh --dry-run${args:+ ${args}}"
  printf '%s\n' "${dry}" | mask_repo "${repo}"
  echo
  echo "\$ rust_crate_to_workspace.sh${args:+ ${args}}"
  printf '%s\n' "${run}" | mask_repo "${repo}"
  echo
  echo '$ git status --short'
  git -C "${repo}" status --short
  local toml
  for toml in $(git -C "${repo}" ls-files | grep -E '(^|/)Cargo\.toml$' | LC_ALL=C sort); do
    echo
    echo "--- ${toml}"
    cat "${repo}/${toml}"
  done
}

failed=0
for name in "${names[@]}"; do
  [[ -d ${fixtures}/${name} ]] || {
    echo "FAIL: no fixture ${name}" >&2
    exit 1
  }
  repo="${tmp}/${name}"
  cp -R "${fixtures}/${name}" "${repo}"
  repo="$(cd "${repo}" && pwd -P)"
  git -C "${repo}" init --quiet
  git -C "${repo}" config user.email test@example.com
  git -C "${repo}" config user.name test
  git -C "${repo}" config core.autocrlf false
  git -C "${repo}" add -A
  git -C "${repo}" commit --quiet -m fixture

  args=""
  if [[ -f ${golden}/${name}.args ]]; then
    args="$(cat "${golden}/${name}.args")"
  fi
  actual="${tmp}/${name}.txt"
  snapshot "${repo}" "${args}" >"${actual}"

  if [[ -n ${UPDATE_GOLDEN:-} ]]; then
    cp "${actual}" "${golden}/${name}.txt"
    echo "updated tests/golden/${name}.txt"
  elif ! diff -u "${golden}/${name}.txt" "${actual}"; then
    echo "FAIL: ${name} differs from tests/golden/${name}.txt (UPDATE_GOLDEN=1 rewrites it)" >&2
    failed=1
    continue
  fi

  if ! (cd "${repo}" && cargo check --quiet --offline --workspace --all-targets 2>"${tmp}/${name}.cargo"); then
    cat "${tmp}/${name}.cargo" >&2
    echo "FAIL: ${name}: the converted workspace does not pass cargo check" >&2
    failed=1
    continue
  fi
  echo "ok: ${name}"
done

[[ ${failed} -eq 0 ]] || exit 1
echo "OK: ${#names[@]} fixtures"
