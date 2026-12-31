#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="$REPO_ROOT/scripts/run_pinned_hugo.sh"
TMP_DIR=$(mktemp -d)
trap 'rm -rf "$TMP_DIR"' EXIT
touch "$TMP_DIR/start"

fail() {
  printf '%s\n' "$@" >&2
  exit 1
}

# Fake gh and pkgutil on PATH. gh "downloads" the files in FAKE_DIR, and
# pkgutil "expands" a hugo that reports FAKE_HUGO_VERSION and records how it
# was run.
export FAKE_DIR="$TMP_DIR/fake"
mkdir -p "$FAKE_DIR/bin"
cat > "$FAKE_DIR/bin/gh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
[[ "$1 $2" == "release download" ]] || exit 64
version=${3#v}
dest=""
while (( $# > 0 )); do
  if [[ "$1" == -D ]]; then dest=$2; fi
  shift
done
[[ -n "$dest" ]] || exit 64
cp "$FAKE_DIR/pkg" "$dest/hugo_${version}_darwin-universal.pkg"
cp "$FAKE_DIR/checksums.txt" "$dest/hugo_${version}_checksums.txt"
EOF
cat > "$FAKE_DIR/bin/pkgutil" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
[[ "$1" == --expand-full ]] || exit 64
mkdir -p "$3/Payload"
cat > "$3/Payload/hugo" <<'HUGO'
#!/usr/bin/env bash
if [[ "$1" == version ]]; then
  echo "hugo v$FAKE_HUGO_VERSION darwin/universal"
else
  echo "ran: $* $(pwd -P)" > "$FAKE_DIR/ran.txt"
fi
HUGO
chmod +x "$3/Payload/hugo"
EOF
# The runner is macOS-only; report Darwin so the test also runs on Linux.
cat > "$FAKE_DIR/bin/uname" <<'EOF'
#!/usr/bin/env bash
echo Darwin
EOF
chmod +x "$FAKE_DIR/bin/gh" "$FAKE_DIR/bin/pkgutil" "$FAKE_DIR/bin/uname"
export PATH="$FAKE_DIR/bin:$PATH"

printf 'fake pkg\n' > "$FAKE_DIR/pkg"
printf '%s  hugo_0.171.0_darwin-universal.pkg\n' "$(shasum -a 256 "$FAKE_DIR/pkg" | awk '{ print $1 }')" \
  > "$FAKE_DIR/checksums.good"
cp "$FAKE_DIR/checksums.good" "$FAKE_DIR/checksums.txt"

mkdir -p "$TMP_DIR/site/scripts"
SITE=$(cd "$TMP_DIR/site" && pwd -P)
cp "$SCRIPT" "$SITE/scripts/run_pinned_hugo.sh"
printf 'env:\n  variables:\n    HUGO_VERSION: 0.171.0\n' > "$SITE/amplify.yml"

# Matching checksum and version: hugo runs with the arguments in the repo root.
(cd "$TMP_DIR" && FAKE_HUGO_VERSION=0.171.0 "$SITE/scripts/run_pinned_hugo.sh" --gc --minify)
[[ $(cat "$FAKE_DIR/ran.txt") == "ran: --gc --minify $SITE" ]] || fail "Unexpected run:" "$(cat "$FAKE_DIR/ran.txt")"

# Wrong checksum: fails and hugo does not run.
rm -f "$FAKE_DIR/ran.txt"
printf '%064d  hugo_0.171.0_darwin-universal.pkg\n' 0 > "$FAKE_DIR/checksums.txt"
if FAKE_HUGO_VERSION=0.171.0 "$SITE/scripts/run_pinned_hugo.sh" --gc 2>"$TMP_DIR/err"; then
  fail 'Ran with a wrong checksum'
fi
grep -q 'Checksum mismatch for hugo_0.171.0_darwin-universal.pkg' "$TMP_DIR/err" ||
  fail "Unexpected error:" "$(cat "$TMP_DIR/err")"
[[ ! -e "$FAKE_DIR/ran.txt" ]] || fail 'hugo ran after a checksum mismatch'

# No checksum line for the pkg: fails and hugo does not run.
printf '%064d  hugo_0.171.0_linux-amd64.tar.gz\n' 0 > "$FAKE_DIR/checksums.txt"
if FAKE_HUGO_VERSION=0.171.0 "$SITE/scripts/run_pinned_hugo.sh" --gc 2>"$TMP_DIR/err"; then
  fail 'Ran without a checksum'
fi
grep -q 'No checksum for hugo_0.171.0_darwin-universal.pkg' "$TMP_DIR/err" ||
  fail "Unexpected error:" "$(cat "$TMP_DIR/err")"
[[ ! -e "$FAKE_DIR/ran.txt" ]] || fail 'hugo ran without a checksum'

# Expanded binary of another version: fails and hugo does not run.
cp "$FAKE_DIR/checksums.good" "$FAKE_DIR/checksums.txt"
if FAKE_HUGO_VERSION=0.170.0 "$SITE/scripts/run_pinned_hugo.sh" --gc 2>"$TMP_DIR/err"; then
  fail 'Ran another version'
fi
grep -q 'Expanded hugo is not v0.171.0' "$TMP_DIR/err" || fail "Unexpected error:" "$(cat "$TMP_DIR/err")"
[[ ! -e "$FAKE_DIR/ran.txt" ]] || fail 'hugo of another version ran'

# The temporary download directories are removed.
[[ -z $(find /tmp/ -maxdepth 1 -name 'pinned-hugo.*' -newer "$TMP_DIR/start" 2>/dev/null) ]] ||
  fail 'Temporary directory left behind'

printf 'PASS: pinned Hugo is verified before it runs\n'
