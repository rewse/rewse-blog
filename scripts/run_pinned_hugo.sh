#!/usr/bin/env bash
set -euo pipefail

# Runs the Hugo version pinned in amplify.yml, the one Amplify builds with,
# instead of whichever hugo is on PATH. It downloads the macOS package of that
# release, verifies it against the release's checksums file, and passes every
# argument to it from the repository root.

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd -P)"
AMPLIFY_FILE="$REPO_ROOT/amplify.yml"
HUGO_REPO="gohugoio/hugo"

die() {
  printf '%s\n' "$@" >&2
  exit 1
}

main() {
  local version pkg checksums expected actual hugo status=0

  [[ $(uname -s) == Darwin ]] || die "run_pinned_hugo.sh supports only macOS"

  version=$(awk '$1 == "HUGO_VERSION:" && !found { print $2; found = 1 }' "$AMPLIFY_FILE")
  [[ -n "$version" ]] || die "HUGO_VERSION not found in $AMPLIFY_FILE"

  WORK_DIR=$(mktemp -d /tmp/pinned-hugo.XXXXXX)
  trap 'rm -rf "$WORK_DIR"' EXIT

  pkg="hugo_${version}_darwin-universal.pkg"
  checksums="hugo_${version}_checksums.txt"
  gh release download "v$version" -R "$HUGO_REPO" -p "$pkg" -p "$checksums" -D "$WORK_DIR" ||
    die "Could not download Hugo $version"

  expected=$(awk -v asset="$pkg" '$2 == asset && !found { print $1; found = 1 }' "$WORK_DIR/$checksums")
  [[ -n "$expected" ]] || die "No checksum for $pkg"
  actual=$(shasum -a 256 "$WORK_DIR/$pkg" | awk '{ print $1 }')
  [[ "$actual" == "$expected" ]] || die "Checksum mismatch for $pkg"

  pkgutil --expand-full "$WORK_DIR/$pkg" "$WORK_DIR/expanded" >/dev/null
  hugo="$WORK_DIR/expanded/Payload/hugo"
  [[ $("$hugo" version) == *"v$version"* ]] || die "Expanded hugo is not v$version"

  cd "$REPO_ROOT"
  "$hugo" "$@" || status=$?
  return "$status"
}

main "$@"
