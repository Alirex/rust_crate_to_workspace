#!/usr/bin/env bash
# Release helpers. The version lives only in CHANGELOG.md (the newest `## [X.Y.Z]` heading).
#
# Usage: scripts/release.sh version             print the newest released version in CHANGELOG.md
#        scripts/release.sh notes X.Y.Z         print that version's changelog section (the release notes)
#        scripts/release.sh dist X.Y.Z DIR      write the stamped script and SHA256SUMS into DIR
#        scripts/release.sh cut X.Y.Z           turn the Unreleased section into `## [X.Y.Z] - <today>`
#
# The release workflow runs `version`, `notes` and `dist`; the maintainer runs `cut` (or edits CHANGELOG.md),
# commits and pushes to main, and the workflow then tags and publishes vX.Y.Z.

set -o errexit
set -o pipefail
set -o nounset

here="$(cd "$(dirname "$0")/.." && pwd -P)"
changelog="${here}/CHANGELOG.md"

die() {
  echo "error: $1" >&2
  exit 1
}

check_version() {
  [[ $1 =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "'$1' is not X.Y.Z."
}

cmd_version() {
  local version
  version="$(grep -m1 -oE '^## \[[0-9]+\.[0-9]+\.[0-9]+\]' "${changelog}" | tr -d '#[] ' || true)"
  [[ -n ${version} ]] || die "no released version in CHANGELOG.md."
  echo "${version}"
}

cmd_notes() {
  check_version "$1"
  local notes
  notes="$(awk -v head="## [$1]" '
    index($0, head) == 1 { on = 1; next }
    on && /^## \[/ { exit }
    on { print }
  ' "${changelog}")"
  [[ -n ${notes} ]] || die "no section for $1 in CHANGELOG.md."
  printf '%s\n' "${notes}" | awk 'NF { started = 1 } started'
}

sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$@"
  else
    shasum -a 256 "$@"
  fi
}

cmd_dist() {
  check_version "$1"
  local out="$2" name="rust_crate_to_workspace.sh"
  mkdir -p "${out}"
  awk -v v="$1" '
    !done && /^version="0\.0\.0-dev"$/ { print "version=\"" v "\""; done = 1; next }
    { print }
    END { if (!done) exit 1 }
  ' "${here}/scripts/${name}" >"${out}/${name}" || die "no version line to stamp in ${name}."
  chmod +x "${out}/${name}"
  [[ "$(bash "${out}/${name}" --version)" == "${name} $1" ]] || die "the stamped script reports another version."
  (cd "${out}" && sha256 "${name}" >SHA256SUMS)
  echo "wrote ${out}/${name} and ${out}/SHA256SUMS"
}

cmd_cut() {
  check_version "$1"
  grep -q "^## \[$1\]" "${changelog}" && die "CHANGELOG.md already has $1."
  local today tmp
  today="$(date -u +%Y-%m-%d)"
  tmp="${changelog}.tmp"
  awk -v v="$1" -v d="${today}" '
    !done && /^## \[Unreleased\]/ { print; print ""; print "## [" v "] - " d; done = 1; next }
    { print }
    END { if (!done) exit 1 }
  ' "${changelog}" >"${tmp}" || {
    rm -f "${tmp}"
    die "no '## [Unreleased]' heading in CHANGELOG.md."
  }
  mv "${tmp}" "${changelog}"
  echo "CHANGELOG.md: Unreleased is now $1 (${today}). Commit and push to main to release v$1."
}

[[ $# -ge 1 ]] || die "usage: scripts/release.sh version | notes X.Y.Z | dist X.Y.Z DIR | cut X.Y.Z"
command="$1"
shift
case "${command}" in
  version) cmd_version ;;
  notes)
    [[ $# -eq 1 ]] || die "usage: notes X.Y.Z"
    cmd_notes "$1"
    ;;
  dist)
    [[ $# -eq 2 ]] || die "usage: dist X.Y.Z DIR"
    cmd_dist "$1" "$2"
    ;;
  cut)
    [[ $# -eq 1 ]] || die "usage: cut X.Y.Z"
    cmd_cut "$1"
    ;;
  *) die "unknown command '${command}'." ;;
esac
