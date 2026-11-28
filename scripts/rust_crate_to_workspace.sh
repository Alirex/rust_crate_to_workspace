#!/usr/bin/env bash
# Convert a single Rust crate (git repository) into a cargo workspace.
#
# Usage: rust_crate_to_workspace.sh [options] [path_to_repo] [folder_for_members]   (--help for the details)
#
# Moves src/ and Cargo.toml to <folder>/<crate_name>/ with `git mv`, together with tests/, benches/, examples/ and
# build.rs when they exist. The file named by `readme =` is copied (the original stays, it is usually the repo README);
# without that key, the README Cargo would pick by itself. Relative `path` dependencies get a `../` per added level.
# The root-only tables ([profile.*], [patch.*], [replace]) move into the new workspace Cargo.toml unchanged, because
# Cargo ignores them in a member. Writes the workspace Cargo.toml (resolver from the crate's edition) and stages it.
# Everything else (Cargo.lock, .git*, CI, .cargo/, target/) stays.
# Refuses on a dirty git tree, a missing Cargo.toml, an existing [workspace], an existing target folder, or a
# readme/build/target path (`path = ...` of [lib], [[bin]], [[example]], [[test]], [[bench]]) that points outside
# the moved set.
# Works with bash 3.2 (macOS), GNU tools and Git for Windows.

set -o errexit
set -o pipefail
set -o nounset

# Stamped by the release workflow (`just rel-dist`); a checkout of main reports the dev version.
version="0.0.0-dev"
program="rust_crate_to_workspace.sh"

usage() {
  cat <<USAGE
${program} ${version}
Turn a git repository that holds one Rust crate into a cargo workspace.

Usage: ${program} [options] [path_to_repo] [folder_for_members]

Arguments:
  path_to_repo        root of the crate's git repository (default: the current directory)
  folder_for_members  folder that gets the crate and holds future members (default: rust)

Options:
  -n, --dry-run  check everything and print the plan, change nothing
  -h, --help     print this help
  -V, --version  print the version

The crate moves to <folder_for_members>/<crate_name>/ with git mv; a workspace Cargo.toml is written and
everything is staged, never committed: review with 'git diff --cached', then commit.
It refuses (exit 1) on a dirty git tree, a missing Cargo.toml, an existing [workspace], an existing target
folder, or a manifest path that points outside the moved files. Wrong usage exits 2.
USAGE
}

die() {
  echo "error: $1 Nothing was changed." >&2
  exit 1
}

usage_error() {
  echo "error: $1" >&2
  echo "Try '${program} --help'." >&2
  exit 2
}

dry_run=0
positional=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    -n | --dry-run) dry_run=1 ;;
    -h | --help)
      usage
      exit 0
      ;;
    -V | --version)
      echo "${program} ${version}"
      exit 0
      ;;
    --)
      shift
      positional+=("$@")
      break
      ;;
    -*) usage_error "unknown option '$1'." ;;
    *) positional+=("$1") ;;
  esac
  shift
done
[[ ${#positional[@]} -le 2 ]] || usage_error "expected at most 2 arguments, got ${#positional[@]}."

path_to_main_repo="${positional[0]:-$(pwd)}"
parent_folder_name="${positional[1]:-rust}"
parent_folder_name="${parent_folder_name%/}"
[[ -n ${parent_folder_name} ]] || usage_error "the members folder must not be empty."
[[ ${parent_folder_name} != /* ]] || usage_error "the members folder must be relative to the repository root."
case "/${parent_folder_name}/" in
  */../* | */./*) usage_error "the members folder must not contain '.' or '..' parts." ;;
  *) ;;
esac

# In a dry run, print the step instead of running it.
run() {
  if [[ ${dry_run} -eq 1 ]]; then
    echo "would run: $*"
  else
    "$@"
  fi
}

[[ -d ${path_to_main_repo} ]] || die "'${path_to_main_repo}' is not a directory."
path_to_main_repo="$(cd "${path_to_main_repo}" && pwd -P)"
cd "${path_to_main_repo}"

if [[ ${dry_run} -eq 1 ]]; then
  echo "Dry run: checking ${path_to_main_repo}, nothing will change"
else
  echo "Creating workspace in ${path_to_main_repo}"
fi

git rev-parse --is-inside-work-tree >/dev/null 2>&1 || die "Not a git repository."
# --show-cdup is empty at the top level; comparing paths breaks on Git for Windows (C:/ versus /c/).
[[ -z "$(git rev-parse --show-cdup)" ]] || die "Not the root of the git repository."

if [[ -n "$(git status --porcelain)" ]]; then
  die "Git repository is dirty (commit or stash first)."
fi

[[ -f Cargo.toml ]] || die "Cargo.toml not found."

if grep -Eq '^[[:space:]]*\[workspace\]' Cargo.toml; then
  die "Workspace already exists."
fi

# The first `name = "..."` inside the [package] table.
crate_name="$(awk '
  /^[[:space:]]*\[/ { in_package = ($0 ~ /^[[:space:]]*\[package\]/) }
  in_package && /^[[:space:]]*name[[:space:]]*=/ {
    sub(/^[^"]*"/, "")
    sub(/".*$/, "")
    print
    exit
  }
' Cargo.toml)"
[[ -n ${crate_name} ]] || die "No [package] name in Cargo.toml."

echo "Name of the crate is: '${crate_name}'"

new_folder_for_crate="${parent_folder_name}/${crate_name}"
[[ ! -e ${new_folder_for_crate} ]] || die "'${new_folder_for_crate}' already exists."
[[ -d src ]] || die "src folder not found."

# The workspace resolver that keeps the crate's feature resolution: edition 2021 means "2", 2024 means "3",
# older editions (or none) mean "1".
edition="$(awk '
  /^[[:space:]]*\[/ { in_package = ($0 ~ /^[[:space:]]*\[package\]/) }
  in_package && /^[[:space:]]*edition[[:space:]]*=[[:space:]]*"/ {
    sub(/^[^"]*"/, "")
    sub(/".*$/, "")
    print
    exit
  }
' Cargo.toml)"
case "${edition}" in
  2015 | 2018 | "") resolver="1" ;;
  2021) resolver="2" ;;
  *) resolver="3" ;;
esac

# Manifest paths as "kind<TAB>value" lines (single-line string values only): `build` and `readme` of [package],
# `path` of [lib], [[bin]], [[example]], [[test]] and [[bench]].
manifest_paths="$(awk '
  /^[[:space:]]*\[/ {
    section = ""
    if ($0 ~ /^[[:space:]]*\[package\]/) { section = "package" }
    else if ($0 ~ /^[[:space:]]*\[(lib|\[bin|\[example|\[test|\[bench)\]+/) { section = "target" }
    next
  }
  section != "" && /^[[:space:]]*(build|readme|path)[[:space:]]*=[[:space:]]*"/ {
    key = $0
    sub(/^[[:space:]]*/, "", key)
    sub(/[[:space:]]*=.*$/, "", key)
    value = $0
    sub(/^[^"]*"/, "", value)
    sub(/".*$/, "", value)
    if ((section == "package" && key != "path") || (section == "target" && key == "path")) {
      print key "\t" value
    }
  }
' Cargo.toml)"

# The package-owned paths that move with Cargo.toml (when they exist).
moved_paths=""
for candidate in src tests benches examples build.rs; do
  if [[ -e ${candidate} ]]; then
    moved_paths="${moved_paths}${candidate} "
  fi
done

readme_to_copy=""
while IFS=$'\t' read -r kind value; do
  [[ -n ${kind} ]] || continue
  value="${value#./}"
  case "/${value}/" in
    */../*) die "${kind} = '${value}' points outside the crate." ;;
    *) ;;
  esac
  [[ ${value} != /* ]] || die "${kind} = '${value}' is an absolute path."
  top="${value%%/*}"
  case "${top}" in
    src | tests | benches | examples | build.rs) continue ;;
    *) ;;
  esac
  if [[ ${kind} == readme ]]; then
    readme_to_copy="${value}"
  else
    die "${kind} = '${value}' is not in src, tests, benches, examples or build.rs, so it would not move."
  fi
done <<<"${manifest_paths}"

# Without a `readme` key Cargo picks README.md, README.txt or README next to the manifest: copy that one too.
if ! awk '
  /^[[:space:]]*\[/ { in_package = ($0 ~ /^[[:space:]]*\[package\]/) }
  in_package && /^[[:space:]]*readme[[:space:]]*=/ { found = 1 }
  END { exit !found }
' Cargo.toml; then
  for candidate in README.md README.txt README; do
    if [[ -f ${candidate} ]]; then
      readme_to_copy="${candidate}"
      break
    fi
  done
fi
if [[ -n ${readme_to_copy} && ! -f ${readme_to_copy} ]]; then
  readme_to_copy=""
fi

# Split the manifest: root-only tables ([profile.*], [patch.*], [replace]) go to the workspace manifest, the rest
# stays with the member. `want` is "root" or "member".
split_manifest() {
  awk -v want="$1" '
    /^[[:space:]]*\[/ {
      root_only = ($0 ~ /^[[:space:]]*\[(profile|patch)[].]/ || $0 ~ /^[[:space:]]*\[replace\]/)
    }
    (want == "root") == (root_only == 1) { print }
  ' Cargo.toml
}

# Relative `path` dependencies now resolve from the member folder: prefix them with one `../` per added level.
depth_prefix=""
rest="${new_folder_for_crate}"
while [[ -n ${rest} ]]; do
  depth_prefix="../${depth_prefix}"
  [[ ${rest} == */* ]] || break
  rest="${rest#*/}"
done
rewrite_path_dependencies() {
  awk -v prefix="${depth_prefix}" '
    /^[[:space:]]*\[/ {
      in_deps = ($0 ~ /^[[:space:]]*\[(.*\.)?(dependencies|dev-dependencies|dev_dependencies|build-dependencies|build_dependencies)(\..*)?\]/)
    }
    in_deps && !/^[[:space:]]*\[/ {
      out = ""
      rest = $0
      while (match(rest, /(^|[[:space:]{,])path[[:space:]]*=[[:space:]]*"/)) {
        out = out substr(rest, 1, RSTART + RLENGTH - 1)
        rest = substr(rest, RSTART + RLENGTH)
        if (rest !~ /^\// && rest !~ /^[A-Za-z]:/) {
          out = out prefix
          rewritten++
        }
      }
      $0 = out rest
    }
    { print }
    END { if (rewritten) { printf "Rewrote %d path dependencies (prefix %s)\n", rewritten, prefix > "/dev/stderr" } }
  '
}

root_only_tables="$(split_manifest root)"
member_manifest="$(split_manifest member | rewrite_path_dependencies)"
# Drop blank lines left at the end by the tables that moved out.
member_manifest="$(printf '%s\n' "${member_manifest}" | awk 'NF { for (; blank > 0; blank--) print ""; print; next } { blank++ }')"

workspace_manifest="$(
  cat <<TOML
[workspace]
resolver = "${resolver}"

members = [
    "${parent_folder_name}/*",
]
TOML
  if [[ -n ${root_only_tables} ]]; then
    printf '\n%s\n' "${root_only_tables}"
  fi
)"

if printf '%s\n' "${member_manifest}" | grep -Eq '^[[:space:]]*(include|exclude)[[:space:]]*='; then
  echo "Warning: Cargo.toml has include/exclude; its globs now match from ${new_folder_for_crate}/, check them." >&2
fi
if [[ -n ${root_only_tables} ]]; then
  echo "Moving the root-only tables ([profile.*], [patch.*], [replace]) to the workspace Cargo.toml"
fi

echo "Moving crate to ${new_folder_for_crate}"
run mkdir -p "${new_folder_for_crate}"
for moved in ${moved_paths}; do
  run git mv -- "${moved}" "${new_folder_for_crate}/"
done
run git mv -- Cargo.toml "${new_folder_for_crate}/"

if [[ -n ${readme_to_copy} ]]; then
  echo "Copying ${readme_to_copy} (readme) into the crate; the original stays"
  run mkdir -p "$(dirname "${new_folder_for_crate}/${readme_to_copy}")"
  run cp -- "${readme_to_copy}" "${new_folder_for_crate}/${readme_to_copy}"
fi

if [[ ${dry_run} -eq 1 ]]; then
  echo "would write ${new_folder_for_crate}/Cargo.toml:"
  printf '%s\n' "${member_manifest}" | awk 'NF { $0 = "    " $0 } { print }'
  echo "would write Cargo.toml:"
  printf '%s\n' "${workspace_manifest}" | awk 'NF { $0 = "    " $0 } { print }'
  echo "Dry run done: nothing was changed."
  exit 0
fi

printf '%s\n' "${member_manifest}" >"${new_folder_for_crate}/Cargo.toml"
printf '%s\n' "${workspace_manifest}" >Cargo.toml
if [[ -n ${readme_to_copy} ]]; then
  git add -- "${new_folder_for_crate}/${readme_to_copy}"
fi
git add -- "${new_folder_for_crate}/Cargo.toml" Cargo.toml
echo "Done. Review with 'git diff --cached', run 'cargo check --workspace', then commit."
