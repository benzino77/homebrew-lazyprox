#!/usr/bin/env bash
#
# Update Formula/lazyprox.rb to the latest (or specified) LazyProx release.
#
# What it does:
#   1. Finds the latest release tag of benzino77/lazyprox (or uses --tag).
#   2. Updates the formula's url and sha256 and clears any revision.
#   3. Regenerates the Python resource stanzas with brew update-python-resources.
#   4. Runs brew style on the result.
#
# Usage:
#   ./scripts/update-formula.sh [--tag vX.Y.Z] [--skip-resources] [--skip-checks]
#
# Requires Homebrew and works directly on this checkout; the tap does not need
# to be tapped. Run `brew style ./Formula/lazyprox.rb` and
# `brew update-python-resources ./Formula/lazyprox.rb` by hand if you prefer.

set -euo pipefail

UPSTREAM_REPO="benzino77/lazyprox"
FORMULA_NAME="lazyprox"

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(dirname "$script_dir")"
formula_file="${repo_root}/Formula/${FORMULA_NAME}.rb"

tag=""
skip_resources=0
skip_checks=0

usage() {
  sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'
}

die() {
  echo "error: $*" >&2
  exit 1
}

info() {
  echo "==> $*"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --tag)
      [[ $# -ge 2 ]] || die "--tag requires a value"
      tag="$2"
      shift 2
      ;;
    --tag=*)
      tag="${1#--tag=}"
      shift
      ;;
    --skip-resources)
      skip_resources=1
      shift
      ;;
    --skip-checks)
      skip_checks=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      die "unknown option: $1 (see --help)"
      ;;
  esac
done

[[ -f "$formula_file" ]] || die "formula not found at $formula_file"

if ! command -v brew >/dev/null 2>&1; then
  if [[ $skip_resources -eq 0 || $skip_checks -eq 0 ]]; then
    die "Homebrew is required to regenerate resources and run checks; install it or pass --skip-resources --skip-checks"
  fi
fi

# ---------------------------------------------------------------------------
# 1. Determine the target tag
# ---------------------------------------------------------------------------
if [[ -z "$tag" ]]; then
  info "Looking up the latest release of ${UPSTREAM_REPO}"
  tag="$(curl -fsSL "https://api.github.com/repos/${UPSTREAM_REPO}/releases/latest" |
    grep -o '"tag_name": *"[^"]*"' | head -n 1 | cut -d'"' -f4)"
fi
[[ -n "$tag" ]] || die "could not determine a release tag"
[[ "$tag" == v* ]] || tag="v${tag}"

version="${tag#v}"
tarball_url="https://github.com/${UPSTREAM_REPO}/archive/refs/tags/${tag}.tar.gz"

info "Target release: ${tag} (version ${version})"

# ---------------------------------------------------------------------------
# 2. Download the release tarball and compute its checksum
# ---------------------------------------------------------------------------
tmp_dir="$(mktemp -d "${TMPDIR:-/tmp}/lazyprox-bump.XXXXXX")"
trap 'rm -rf "$tmp_dir"' EXIT

info "Downloading ${tarball_url}"
curl -fsSL -o "$tmp_dir/lazyprox.tar.gz" "$tarball_url"

if command -v sha256sum >/dev/null 2>&1; then
  sha="$(sha256sum "$tmp_dir/lazyprox.tar.gz" | awk '{print $1}')"
elif command -v shasum >/dev/null 2>&1; then
  sha="$(shasum -a 256 "$tmp_dir/lazyprox.tar.gz" | awk '{print $1}')"
else
  die "need sha256sum or shasum to compute the tarball checksum"
fi
info "sha256: ${sha}"

# ---------------------------------------------------------------------------
# 3. Rewrite url/sha256 (and drop a stale revision) in the formula
# ---------------------------------------------------------------------------
info "Updating $(basename "$formula_file")"
sed -E \
  -e "s|^  url \"https://github.com/${UPSTREAM_REPO}/archive/refs/tags/[^\"]*\"$|  url \"${tarball_url}\"|" \
  -e "s|^  sha256 \"[0-9a-f]*\"$|  sha256 \"${sha}\"|" \
  -e "/^  revision [0-9]+$/d" \
  "$formula_file" > "$tmp_dir/formula.rb"
mv "$tmp_dir/formula.rb" "$formula_file"

grep -q "archive/refs/tags/${tag}.tar.gz" "$formula_file" || die "failed to update url in formula"
grep -q "\"${sha}\"" "$formula_file" || die "failed to update sha256 in formula"

# ---------------------------------------------------------------------------
# 4. Regenerate resources and check style with Homebrew
# ---------------------------------------------------------------------------
if [[ $skip_resources -eq 0 ]]; then
  info "Regenerating Python resources with brew update-python-resources"
  HOMEBREW_DEVELOPER=1 brew update-python-resources "$formula_file"

  if [[ $skip_checks -eq 0 ]]; then
    info "Running brew style"
    HOMEBREW_DEVELOPER=1 brew style "$formula_file"
  fi
fi

# ---------------------------------------------------------------------------
# 5. Show the result and next steps
# ---------------------------------------------------------------------------
if git -C "$repo_root" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo
  git -C "$repo_root" --no-pager diff -- "Formula/${FORMULA_NAME}.rb" || true
fi

cat <<EOF

Update complete for LazyProx ${version}.

Next steps:
  1. Review the change:   git diff Formula/${FORMULA_NAME}.rb
  2. Smoke test locally:  brew install --build-from-source ./Formula/${FORMULA_NAME}.rb
  3. Commit and push. The push triggers .github/workflows/tests.yml, which runs
     brew test-bot (audit + build + test) on macOS and Linux.
EOF
