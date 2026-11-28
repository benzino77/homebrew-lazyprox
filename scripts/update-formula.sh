#!/usr/bin/env bash
#
# Update Formula/lazyprox.rb to the latest (or specified) LazyProx release on PyPI.
#
# What it does:
#   1. Finds the latest version of lazyprox on PyPI (or uses --version).
#   2. Updates the formula's url and sha256 and clears any revision.
#   3. Regenerates the Python resource stanzas with brew update-python-resources.
#   4. Runs brew style on the result.
#
# Usage:
#   ./scripts/update-formula.sh [--version X.Y.Z] [--skip-resources] [--skip-checks]
#
# Requires Homebrew and python3 (used to parse PyPI's JSON API). Works directly
# on this checkout; the tap does not need to be tapped.

set -euo pipefail

PYPI_NAME="lazyprox"
FORMULA_NAME="lazyprox"

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(dirname "${script_dir}")"
formula_file="${repo_root}/Formula/${FORMULA_NAME}.rb"

version=""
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

while [[ $# -gt 0 ]]
do
  case "$1" in
    --version | --tag)
      [[ $# -ge 2 ]] || die "$1 requires a value"
      version="$2"
      shift 2
      ;;
    --version=* | --tag=*)
      version="${1#--version=}"
      version="${version#--tag=}"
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
    -h | --help)
      usage
      exit 0
      ;;
    *)
      die "unknown option: $1 (see --help)"
      ;;
  esac
done

[[ -f "${formula_file}" ]] || die "formula not found at ${formula_file}"
command -v python3 >/dev/null 2>&1 || die "python3 is required to parse the PyPI JSON API"

if ! command -v brew >/dev/null 2>&1
then
  if [[ ${skip_resources} -eq 0 || ${skip_checks} -eq 0 ]]
  then
    die "Homebrew is required to regenerate resources and run checks; install it or pass --skip-resources --skip-checks"
  fi
fi

# ---------------------------------------------------------------------------
# 1. Determine the target version
# ---------------------------------------------------------------------------
version="${version#v}"
if [[ -z "${version}" ]]
then
  info "Looking up the latest version of ${PYPI_NAME} on PyPI"
  version="$(curl -fsSL "https://pypi.org/pypi/${PYPI_NAME}/json" |
    python3 -c 'import json, sys; print(json.load(sys.stdin)["info"]["version"])')"
fi
[[ -n "${version}" ]] || die "could not determine a version"

info "Target release: ${PYPI_NAME} ${version}"

# ---------------------------------------------------------------------------
# 2. Ask PyPI for the sdist URL and its checksum
# ---------------------------------------------------------------------------
sdist_metadata="$(curl -fsSL "https://pypi.org/pypi/${PYPI_NAME}/${version}/json" |
  python3 -c '
import json, sys

data = json.load(sys.stdin)
sdists = [u for u in data["urls"] if u["packagetype"] == "sdist"]
len(sdists) == 1 or sys.exit("expected exactly one sdist for %s, found %d" % (data["info"]["version"], len(sdists)))
sdist = sdists[0]
print(sdist["url"])
print(sdist["digests"]["sha256"])
print(data["info"]["version"])
')"

{
  read -r sdist_url
  read -r sha
  read -r _version
} <<<"${sdist_metadata}"

[[ -n "${sdist_url:-}" && -n "${sha:-}" ]] || die "could not find an sdist for ${PYPI_NAME} ${version}"

# Download the sdist and verify the checksum PyPI reports for it.
tmp_dir="$(mktemp -d "${TMPDIR:-/tmp}/lazyprox-bump.XXXXXX")"
trap 'rm -rf "${tmp_dir}"' EXIT

info "Downloading ${sdist_url}"
curl -fsSL -o "${tmp_dir}/lazyprox.tar.gz" "${sdist_url}"

if command -v sha256sum >/dev/null 2>&1
then
  computed="$(sha256sum "${tmp_dir}/lazyprox.tar.gz" | awk '{print $1}')"
elif command -v shasum >/dev/null 2>&1
then
  computed="$(shasum -a 256 "${tmp_dir}/lazyprox.tar.gz" | awk '{print $1}')"
else
  die "need sha256sum or shasum to verify the download"
fi
[[ "${computed}" == "${sha}" ]] || die "checksum mismatch: PyPI reports ${sha}, download is ${computed}"
info "sha256: ${sha}"

# ---------------------------------------------------------------------------
# 3. Rewrite url/sha256 (and drop a stale revision) in the formula
# ---------------------------------------------------------------------------
info "Updating $(basename "${formula_file}")"
sed -E \
  -e "s|^  url \"[^\"]*\"$|  url \"${sdist_url}\"|" \
  -e "s|^  sha256 \"[0-9a-f]*\"$|  sha256 \"${sha}\"|" \
  -e "/^  revision [0-9]+$/d" \
  "${formula_file}" >"${tmp_dir}/formula.rb"
mv "${tmp_dir}/formula.rb" "${formula_file}"

grep -qF "url \"${sdist_url}\"" "${formula_file}" || die "failed to update url in formula"
grep -qF "sha256 \"${sha}\"" "${formula_file}" || die "failed to update sha256 in formula"

# ---------------------------------------------------------------------------
# 4. Regenerate resources and check style with Homebrew
# ---------------------------------------------------------------------------
if [[ ${skip_resources} -eq 0 ]]
then
  info "Regenerating Python resources with brew update-python-resources"
  # The main package itself may be newer than Homebrew's release cooldown
  # (e.g. right after a release); update it by URL while dependencies still
  # respect the cooldown.
  HOMEBREW_DEVELOPER=1 brew update-python-resources --ignore-main-package-cooldown "${formula_file}"

  if [[ ${skip_checks} -eq 0 ]]
  then
    info "Running brew style"
    HOMEBREW_DEVELOPER=1 brew style "${formula_file}"
  fi
fi

# ---------------------------------------------------------------------------
# 5. Show the result and next steps
# ---------------------------------------------------------------------------
if git -C "${repo_root}" rev-parse --is-inside-work-tree >/dev/null 2>&1
then
  echo
  git -C "${repo_root}" --no-pager diff -- "Formula/${FORMULA_NAME}.rb" || true
fi

cat <<EOF

Update complete for LazyProx ${version}.

Next steps:
  1. Review the change:   git diff Formula/${FORMULA_NAME}.rb
  2. Smoke test locally:  brew install --build-from-source ./Formula/${FORMULA_NAME}.rb
  3. Commit and push. The push triggers .github/workflows/tests.yml, which runs
     brew test-bot (audit + build + test) on macOS and Linux.
EOF
