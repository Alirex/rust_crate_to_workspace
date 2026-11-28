# Rust crate to workspace

Turn a single-crate Rust repository into a Cargo workspace in one step: the crate moves into a members folder
(`rust/` by default) with `git mv`, a workspace `Cargo.toml` takes its place, and the result is staged for review.

---

## Usage

### Install

Download the script of the latest release with its checksum, verify it, read it, then run it:

```shell
base=https://github.com/evocaslab/rust_crate_to_workspace/releases/latest/download
curl -fsSLO "$base/rust_crate_to_workspace.sh"
curl -fsSLO "$base/SHA256SUMS"
sha256sum -c SHA256SUMS            # macOS: shasum -a 256 -c SHA256SUMS
less rust_crate_to_workspace.sh
```

Optional, with the [GitHub CLI](https://cli.github.com): check that the file was built by this repository's release
workflow (a signed build provenance attestation):

```shell
gh attestation verify rust_crate_to_workspace.sh --repo evocaslab/rust_crate_to_workspace
```

The newest code from `main`, without a checksum:
`curl -fsSLO https://raw.githubusercontent.com/evocaslab/rust_crate_to_workspace/main/scripts/rust_crate_to_workspace.sh`.

### Run

In the root of a git repository with a clean working tree:

```shell
bash rust_crate_to_workspace.sh --dry-run      # print the plan, change nothing
bash rust_crate_to_workspace.sh                # members folder: rust
bash rust_crate_to_workspace.sh . crates       # repository path, members folder
bash rust_crate_to_workspace.sh --help
```

The script stages the result and never commits: review `git diff --cached`, run `cargo check --workspace`, then
commit. Why the download is not piped into a shell:
[docs/decisions/D-261128-download-then-run.md](docs/decisions/D-261128-download-then-run.md).

### Before and after

A crate `shop` with a library, binaries, tests, examples, a build script and a release profile:

```text
Before                          After (bash rust_crate_to_workspace.sh)
.                               .
├── Cargo.toml   [package]      ├── Cargo.toml   [workspace] + [profile.release]
├── Cargo.lock                  ├── Cargo.lock
├── README.md                   ├── README.md
├── build.rs                    └── rust/
├── src/                            └── shop/
│   ├── lib.rs                          ├── Cargo.toml   [package]
│   └── main.rs                         ├── README.md    (copy)
├── tests/                              ├── build.rs
│   └── prices.rs                       ├── src/
└── examples/                           │   ├── lib.rs
    └── receipt.rs                      │   └── main.rs
                                        ├── tests/
                                        │   └── prices.rs
                                        └── examples/
                                            └── receipt.rs
```

The new root `Cargo.toml`:

```toml
[workspace]
resolver = "2"

members = [
    "rust/*",
]

[profile.release]
lto = true
```

The golden files in [tests/golden/](tests/golden) show the exact output, the staged changes and every
`Cargo.toml` for each fixture crate in [tests/fixtures/](tests/fixtures).

---

## Details

You started your project as crate, but now you want to use it as a workspace?

You can do it simply with this tool.

It is a relatively simple bash script.

It restructures your project to be a workspace.

Your crate is moved to "rust" folder. This can be customized via argument. This folder is marked as a folder for
workspace members.

Moved (with `git mv`, only what exists):

- src (with content)
- Cargo.toml
- tests, benches, examples and build.rs

Copied:

- the file named by `readme = "..."` in `[package]` (if it is a path inside the crate and not already moved), or,
  without a `readme` key, the `README.md`, `README.txt` or `README` Cargo would pick by itself. It is copied, not
  moved, because a README at the root is usually also the repository README. Delete either copy if you do not need
  both.

Nothing else is moved: `Cargo.lock`, `.git*`, `rust-toolchain.toml`, `.cargo/`, CI config and `target/` stay at the
root. Paths in `Cargo.toml` (`build`, `[lib]`/`[[bin]]`/`[[test]]`/`[[example]]`/`[[bench]]` `path`) stay valid, as
they are relative to the moved manifest. Relative path dependencies (`path = "../x"` in any `dependencies` table or
`[patch.*]`) get one `../` per added folder level, so `rust/<crate>` turns `../x` into `../../../x`. `include` and
`exclude` globs are not rewritten: the script warns when they exist.

Moved into the workspace `Cargo.toml` (Cargo ignores them in a member): `[profile.*]`, `[patch.*]` and `[replace]`,
unchanged, as their paths stay relative to the root.

Added:

- Cargo.toml (for workspace), with the resolver the crate's edition implied (`"1"` for 2015 and 2018, `"2"` for 2021,
  `"3"` for 2024), so dependency feature resolution does not change.

Extra:

- new cargo.toml is added to git staging area.

Now you can commit the changes after running the script.
Because, you may want to check the changes before committing and set specific commit message.

It is safe to run it multiple times. If a workspace is already created, it will not be recreated.

It refuses (exit code 1) when the git tree is dirty, `Cargo.toml` is missing, a `[workspace]` already exists, the
target folder exists, or a `readme`, `build` or target `path` points outside the crate or outside the moved
folders (the workspace would not build). Wrong usage (an unknown option, too many arguments, an absolute members
folder or one with `..`) exits with code 2. It needs bash 3.2+ (macOS and Git for Windows work), git and a POSIX awk.

### Why move in the "rust" folder?

Because, in my case, I have a lot of content in the root folder.
Sometimes, the project includes different languages.
So, if I can, I will group some things in the related folders.
If it matches other boundaries.

Also, I can simply add new members of the workspace in the future.
They will be included by default.

```shell
cargo new --lib rust/my_lib
```

---

## Development

[just](https://just.systems), [prek](https://github.com/j178/prek) and a Rust toolchain are needed.

```shell
just dev-hooks         # install the git hooks
just q-check           # the gate: all hooks, then the smoke and golden tests
just q-golden-update   # rewrite tests/golden/*.txt after an intended change; review the diff
```

Tests: `tests/smoke.sh` covers every refusal and the command line; `tests/golden.sh` runs the script (dry run, then
for real) on each crate in `tests/fixtures/` (a single binary, a library with binaries, features with profiles and
edition 2024, a build script, tests/examples/benches, path dependencies with a `[patch]`), compares the result with
`tests/golden/<fixture>.txt` and runs `cargo check --workspace --all-targets` on it. CI runs them on Linux, macOS
(system bash 3.2) and Windows (Git Bash), plus every hook (shellcheck, shfmt, zizmor, gitleaks and more).

### Releases

The version lives only in `CHANGELOG.md`. To release:

```shell
just rel-cut 0.3.0     # the Unreleased section becomes [0.3.0] - <today>
git commit -am "chore(release): v0.3.0" && git push
```

The `release` workflow sees a changelog version without a tag, runs the tests, stamps the version into the script,
writes `SHA256SUMS`, attests the build provenance, and creates the tag and the GitHub release with both files.
Push-triggered releases need the repository variable `AUTO_RELEASE=true`; a manual run of the workflow always works.

## Use with AI agents

The repo ships one agent skill,
[skills/rust-crate-to-workspace/SKILL.md](skills/rust-crate-to-workspace/SKILL.md): how to download, read and run the
script, and how to check the staged result. It runs no scripts and fetches nothing by itself. Copy the
`skills/rust-crate-to-workspace` folder into your agent's skills directory (for Claude Code, `.claude/skills/`) to use
it. The rules for agents that change this repo are in [AGENTS.md](AGENTS.md); the design is in
[ARCHITECTURE.md](ARCHITECTURE.md).

## License

[MIT](LICENSE.txt). The brand artwork in `brand/` is CC-BY-4.0 ([brand book](docs/brand.md)).

## Alternatives

Cargo has no command for this: [cargo#7713](https://github.com/rust-lang/cargo/issues/7713) asked for
`cargo workspace promote` and was closed in 2020 (new commands have a high bar; prototype it as a plugin). The scripts
in that issue's comments move the files and write a `[workspace]`, but leave out what this tool handles: the resolver
from the edition, `[profile.*]`/`[patch.*]`/`[replace]` moved to the root, relative path dependencies rewritten,
Cargo's automatic README copied, refusal of paths outside the crate, and a dry run.

Related tools solve other steps (checked 2026-11-28):

| Tool | What it does | Converts a crate into a workspace? |
| --- | --- | --- |
| [cargo-workspaces](https://crates.io/crates/cargo-workspaces) | Versions and publishes the members of an existing workspace | No |
| [cargo-generate](https://crates.io/crates/cargo-generate) | Creates a new project from a template | No, new projects only |
| [cargo-wsinit](https://crates.io/crates/cargo-wsinit) | Writes or updates a workspace `Cargo.toml` from the crates found below it | No, nothing moves |
| [cargo-autoinherit](https://crates.io/crates/cargo-autoinherit) | Moves shared dependencies to `[workspace.dependencies]` | No; a good next step after this tool |

## Read more

- [Rust book: Cargo workspaces](https://doc.rust-lang.org/book/ch14-03-cargo-workspaces.html)
- [Cargo book: Workspaces](https://doc.rust-lang.org/cargo/reference/workspaces.html)

## Needs

Generated from `needs.yaml` (`scripts/needs.py render`).

<!-- prettier-ignore-start -->
<!-- needs:begin (generated by scripts/needs.py render; do not edit) -->
| Need | Contexts | Level | Why |
| --- | --- | --- | --- |
| `bash` (tool) | run, develop, test, ci | required | the script is bash 3.2 (macOS), downloaded and run with `bash` |
| `git` (tool) | run, develop, test, ci, release | required | the script moves files with `git mv` and stages the result; releases are tags |
| `awk` (tool) | run, test | required | the script reads Cargo.toml with awk (BSD or GNU) |
| `curl` (tool) | run | optional | the README downloads the script with curl |
| `cargo` (tool) | test, ci | required | tests/smoke.sh runs `cargo new` and `cargo check` on the converted crates |
| `just` (tool) | develop, ci | required | every command is a recipe; rust-just is installed with uv tool in CI |
| `prek` (tool) | develop, ci | required | runs the quality gate hooks |
| `uv` (tool) | develop, ci | required | installs prek and rust-just |
| `node` (tool) | develop, ci | required | the markdownlint and prettier hooks need Node.js on PATH |
| `gh` (tool) | develop, release | optional | `gh release create` makes the GitHub release from the changelog |
| `raw.githubusercontent.com,github.com` (network) | run, develop, test, ci | required | the script is fetched from GitHub; prek fetches hook repos |
<!-- needs:end -->
<!-- prettier-ignore-end -->
