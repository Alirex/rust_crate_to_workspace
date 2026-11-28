---
name: rust-crate-to-workspace
description: Restructure a single Rust crate into a cargo workspace with rust_crate_to_workspace.sh. Use when the user asks to convert a crate to a workspace, add a second crate to a single-crate repo, or move a crate under crates/ or rust/.
---

# rust_crate_to_workspace

Run it in the root of a git repository that holds one crate, with a clean working tree:

```shell
git clone --depth 1 --branch v0.1.0 https://github.com/evocaslab/rust_crate_to_workspace.git /tmp/rctw
less /tmp/rctw/scripts/rust_crate_to_workspace.sh            # read it before running it
bash /tmp/rctw/scripts/rust_crate_to_workspace.sh . crates   # repo path, members folder (default: rust)
```

Use the newest release tag in place of `v0.1.0`; a tag pins the code you read to the code you run. Run it with
`--dry-run` first to show the user the plan (moves and both new `Cargo.toml` files) without changing anything. Then review `git diff --cached` and run `cargo check --workspace` before committing; the script stages, it never
commits. It refuses (exit 1) on a dirty tree, a missing `Cargo.toml`, an existing `[workspace]` or an existing
target folder: fix the cause, do not work around the refusal. Never pipe the download into a shell.

## Rules

- This skill runs no scripts and fetches nothing; it tells you which command or API to use.
- Read the README before you change how the project is used; the repo's own rules for agents are in AGENTS.md.
