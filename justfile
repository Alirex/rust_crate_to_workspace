# rust_crate_to_workspace recipes. Run `just` for the list. Prefixes: q- quality, dev- setup, rel- release.

set shell := ["bash", "-euo", "pipefail", "-c"]
set positional-arguments

[private]
default:
    @just --list

# Full gate: every prek hook on all files, then the tests. Run again if fixers changed files.
[group('quality')]
q-check: q-fast q-test

# Fast loop: prek hooks only.
[group('quality')]
q-fast:
    SKIP=pre-commit-update prek run --all-files

# Tests: the smoke test, then the golden tests on tests/fixtures (each result must pass `cargo check`).
[group('quality')]
q-test:
    tests/smoke.sh
    tests/golden.sh

# Rewrite tests/golden/*.txt from the current script; review `git diff tests/golden` before committing.
[group('quality')]
q-golden-update *fixtures:
    UPDATE_GOLDEN=1 tests/golden.sh "$@"

# Scan the whole git history for leaked secrets (gitleaks; monthly and when adopting).
[group('quality')]
q-secrets:
    prek run gitleaks-history --hook-stage manual --all-files

# Install the git hooks (once per clone).
[group('dev')]
dev-hooks:
    prek install

# Fail unless the tag matches the newest version in CHANGELOG.md: `just rel-check v0.1.0`.
[group('release')]
rel-check tag:
    #!/usr/bin/env bash
    set -euo pipefail
    version="$(scripts/release.sh version)"
    if [[ "{{ tag }}" != "v${version}" ]]; then
        echo "Tag {{ tag }} differs from the changelog version v${version}" >&2
        exit 1
    fi
    echo "ok: v${version}"

# Start a release: the Unreleased changelog section becomes X.Y.Z; commit and push to main to publish it.
[group('release')]
rel-cut version:
    scripts/release.sh cut "{{ version }}"

# Build the release files (stamped script and SHA256SUMS) into dist/ for a local look.
[group('release')]
rel-dist:
    scripts/release.sh dist "$(scripts/release.sh version)" dist
