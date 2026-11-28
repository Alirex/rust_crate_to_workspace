# Architecture of rust_crate_to_workspace

Reviewed against the code on 2026-11-28.

## Context

A developer (or an agent) downloads `scripts/rust_crate_to_workspace.sh`, reads it, and runs it in the root of a git repository that holds one crate. The script checks the tree, moves the crate with `git mv` into `<folder>/<crate>/`, rewrites path dependencies, writes a workspace `Cargo.toml` and stages everything. The developer reviews `git diff --cached` and commits. There is no package registry: a release is a `v*` tag and a GitHub release.

```mermaid
flowchart LR
  dev[Developer or agent] -->|download, read, run| sh[rust_crate_to_workspace.sh]
  sh -->|git mv, git add| repo[git repository]
  dev -->|git diff --cached, commit| repo
```

## Containers

One bash script, `scripts/rust_crate_to_workspace.sh` (bash 3.2, awk, git). `tests/smoke.sh` runs it on scratch `cargo new` crates (every refusal and the command line); `tests/golden.sh` runs it on the fixture crates in `tests/fixtures/`, compares output, staged changes and manifests with `tests/golden/*.txt`, and `cargo check`s each result. CI runs both on Linux, macOS and Windows. `scripts/release.sh` builds the release files (version-stamped script, `SHA256SUMS`) for the `release` workflow, which attests them and publishes the tag and GitHub release when the changelog has an untagged version. `scripts/needs.py` is a vendored helper for the `needs.yaml` table, not part of the tool.

## Invariants

- The script refuses (exit 1, message on stderr) on a dirty git tree, a missing `Cargo.toml`, an existing `[workspace]` or an existing target folder, and then changes nothing.
- Files move only with `git mv`; the result is staged, never committed. `--dry-run` runs every check and changes nothing.
- Root-only tables (`[profile.*]`, `[patch.*]`, `[replace]`) move to the workspace manifest; the resolver keeps the edition's default.
- It stays one self-contained file that runs on bash 3.2 with BSD or GNU tools.

## Where to start reading

- `scripts/rust_crate_to_workspace.sh`: the checks first, then the moves and the workspace `Cargo.toml`.
- `tests/smoke.sh`: one numbered case per behaviour, including every refusal.
- README "Details": what moves, what is copied and what stays at the root.
