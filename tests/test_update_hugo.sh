#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="$REPO_ROOT/scripts/update_hugo.sh"
TMP_DIR=$(mktemp -d)
trap 'rm -rf "$TMP_DIR"' EXIT

OLD_DATE='2020-01-01T00:00:00Z'
NOW_DATE=$(date -u +%Y-%m-%dT%H:%M:%SZ)
HASH_1711=1111111111111111111111111111111111111111111111111111111111111111
HASH_1730=3333333333333333333333333333333333333333333333333333333333333333

fail() {
  printf '%s\n' "$@" >&2
  exit 1
}

# A fake gh on PATH serves release metadata and checksums from FAKE_GH_DIR.
STUB_DIR="$TMP_DIR/bin"
mkdir -p "$STUB_DIR"
cat > "$STUB_DIR/gh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
case "$1" in
  api)
    cat "$FAKE_GH_DIR/releases.json"
    ;;
  release)
    tag=$3
    cat "$FAKE_GH_DIR/checksums-$tag.txt"
    ;;
  *)
    exit 64
    ;;
esac
EOF
chmod +x "$STUB_DIR/gh"
export PATH="$STUB_DIR:$PATH"

# Writes releases.json; the argument is the publication date of v0.171.1 and
# v0.171.0, the stable releases inside the range other than the young v0.172.0.
write_releases() {
  cat > "$FAKE_GH_DIR/releases.json" <<EOF
[
  {"tag_name": "v0.173.0", "published_at": "$OLD_DATE", "prerelease": false, "draft": false},
  {"tag_name": "v0.172.0", "published_at": "$NOW_DATE", "prerelease": false, "draft": false},
  {"tag_name": "v0.171.2", "published_at": "$OLD_DATE", "prerelease": true, "draft": false},
  {"tag_name": "v0.171.1", "published_at": "$1", "prerelease": false, "draft": false},
  {"tag_name": "v0.171.0", "published_at": "$1", "prerelease": false, "draft": false}
]
EOF
}

# Creates a site skeleton at $1 pinned to Hugo 0.171.0. $2 is the theme's
# Hugo max (default 0.172.0); an empty value leaves max out.
make_site() {
  local site=$1 max=${2-0.172.0}
  mkdir -p "$site/scripts" "$site/themes/blowfish"
  cp "$SCRIPT" "$site/scripts/update_hugo.sh"
  printf '[module]\n[module.hugoVersion]\nextended = true\nmin = "0.168.0"\n' \
    > "$site/themes/blowfish/config.toml"
  if [[ -n "$max" ]]; then
    printf 'max = "%s"\n' "$max" >> "$site/themes/blowfish/config.toml"
  fi
  cat > "$site/amplify.yml" <<'EOF'
env:
  variables:
    HUGO_VERSION: 0.171.0
    HUGO_SHA256: 0000000000000000000000000000000000000000000000000000000000000000
    TZ: Asia/Tokyo
EOF
  printf '# Site\n\n- Git\n- Hugo 0.168.0 to 0.171.0\n' > "$site/README.md"
}

expect_line() {
  local file=$1 line=$2
  grep -qxF -- "$line" "$file" || fail "Expected '$line' in $file" "$(cat "$file")"
}

export FAKE_GH_DIR="$TMP_DIR/gh"
mkdir -p "$FAKE_GH_DIR"
printf '%s  hugo_0.171.1_linux-amd64.tar.gz\n%s  hugo_0.171.1_darwin-universal.pkg\n' \
  "$HASH_1711" "2222222222222222222222222222222222222222222222222222222222222222" \
  > "$FAKE_GH_DIR/checksums-v0.171.1.txt"
printf '%s  hugo_0.173.0_linux-amd64.tar.gz\n' "$HASH_1730" > "$FAKE_GH_DIR/checksums-v0.173.0.txt"
printf '%s  hugo_0.171.0_darwin-universal.pkg\n' "$HASH_1711" > "$FAKE_GH_DIR/checksums-v0.171.0.txt"

# Default run: newest release in range, older than 96 hours, not a pre-release.
write_releases "$OLD_DATE"
SITE="$TMP_DIR/site"
make_site "$SITE"
OUTPUT=$("$SITE/scripts/update_hugo.sh")
[[ "$OUTPUT" == *"Target Hugo version: 0.171.1"* ]] || fail "Unexpected output:" "$OUTPUT"
expect_line "$SITE/amplify.yml" "    HUGO_VERSION: 0.171.1"
expect_line "$SITE/amplify.yml" "    HUGO_SHA256: $HASH_1711"
expect_line "$SITE/amplify.yml" "    TZ: Asia/Tokyo"
expect_line "$SITE/README.md" "- Hugo 0.168.0 to 0.172.0"

# Second run: nothing to do.
cp "$SITE/amplify.yml" "$TMP_DIR/amplify.before"
OUTPUT=$("$SITE/scripts/update_hugo.sh")
[[ "$OUTPUT" == *"Already up to date."* ]] || fail "Expected up to date:" "$OUTPUT"
cmp -s "$SITE/amplify.yml" "$TMP_DIR/amplify.before" || fail 'amplify.yml changed on a no-op run'

# Same version with a wrong checksum: the checksum is repaired.
STALE="$TMP_DIR/stale"
make_site "$STALE"
sed -i.bak 's/HUGO_VERSION: 0.171.0/HUGO_VERSION: 0.171.1/' "$STALE/amplify.yml"
OUTPUT=$("$STALE/scripts/update_hugo.sh")
[[ "$OUTPUT" != *"Already up to date."* ]] || fail "Stale checksum reported as up to date:" "$OUTPUT"
expect_line "$STALE/amplify.yml" "    HUGO_SHA256: $HASH_1711"

# amplify.yml without a HUGO_SHA256 line must fail without edits.
NOSHA="$TMP_DIR/nosha"
make_site "$NOSHA"
sed -i.bak '/HUGO_SHA256/d' "$NOSHA/amplify.yml"
cp "$NOSHA/amplify.yml" "$TMP_DIR/amplify.nosha"
if "$NOSHA/scripts/update_hugo.sh" >/dev/null 2>&1; then
  fail 'Update succeeded without a HUGO_SHA256 line'
fi
cmp -s "$NOSHA/amplify.yml" "$TMP_DIR/amplify.nosha" || fail 'amplify.yml changed without a HUGO_SHA256 line'

# No release in range is old enough: keep the version and exit 0.
write_releases "$NOW_DATE"
YOUNG="$TMP_DIR/young"
make_site "$YOUNG"
cp "$YOUNG/amplify.yml" "$TMP_DIR/amplify.young"
OUTPUT=$("$YOUNG/scripts/update_hugo.sh")
[[ "$OUTPUT" == *"No Hugo release in 0.168.0 to 0.172.0 is at least 96 hours old."* ]] ||
  fail "Expected no candidate:" "$OUTPUT"
cmp -s "$YOUNG/amplify.yml" "$TMP_DIR/amplify.young" || fail 'amplify.yml changed without a candidate'
expect_line "$YOUNG/README.md" "- Hugo 0.168.0 to 0.172.0"

# A current version newer than every eligible release is never downgraded.
NEWER="$TMP_DIR/newer"
write_releases "$OLD_DATE"
make_site "$NEWER"
sed -i.bak 's/HUGO_VERSION: 0.171.0/HUGO_VERSION: 0.173.0/' "$NEWER/amplify.yml"
cp "$NEWER/amplify.yml" "$TMP_DIR/amplify.newer"
OUTPUT=$("$NEWER/scripts/update_hugo.sh")
[[ "$OUTPUT" == *"Current Hugo 0.173.0 is newer than 0.171.1; no update performed."* ]] ||
  fail "Expected no downgrade:" "$OUTPUT"
cmp -s "$NEWER/amplify.yml" "$TMP_DIR/amplify.newer" || fail 'amplify.yml was downgraded'

# An explicit version outside the range is used with a warning.
EXPLICIT="$TMP_DIR/explicit"
make_site "$EXPLICIT"
OUTPUT=$("$EXPLICIT/scripts/update_hugo.sh" 0.173.0 2>&1)
[[ "$OUTPUT" == *"Warning: Hugo 0.173.0 is outside the Blowfish range 0.168.0 to 0.172.0."* ]] ||
  fail "Expected range warning:" "$OUTPUT"
expect_line "$EXPLICIT/amplify.yml" "    HUGO_VERSION: 0.173.0"
expect_line "$EXPLICIT/amplify.yml" "    HUGO_SHA256: $HASH_1730"

# A checksums file without the linux-amd64 asset must fail without edits.
MISSING="$TMP_DIR/missing"
make_site "$MISSING"
sed -i.bak 's/HUGO_VERSION: 0.171.0/HUGO_VERSION: 0.170.0/' "$MISSING/amplify.yml"
cp "$MISSING/amplify.yml" "$TMP_DIR/amplify.missing"
if "$MISSING/scripts/update_hugo.sh" 0.171.0 >/dev/null 2>&1; then
  fail 'Update succeeded without a linux-amd64 checksum'
fi
cmp -s "$MISSING/amplify.yml" "$TMP_DIR/amplify.missing" || fail 'amplify.yml changed after a checksum failure'

# A config without max has no upper bound.
write_releases "$OLD_DATE"
MINONLY="$TMP_DIR/minonly"
make_site "$MINONLY" ""
OUTPUT=$("$MINONLY/scripts/update_hugo.sh")
[[ "$OUTPUT" == *"Blowfish supports Hugo 0.168.0 or later"* ]] || fail "Unexpected range:" "$OUTPUT"
expect_line "$MINONLY/amplify.yml" "    HUGO_VERSION: 0.173.0"
expect_line "$MINONLY/amplify.yml" "    HUGO_SHA256: $HASH_1730"
expect_line "$MINONLY/README.md" "- Hugo 0.168.0 or later"

# Going back to a bounded range rewrites the "or later" form.
printf 'max = "0.173.0"\n' >> "$MINONLY/themes/blowfish/config.toml"
"$MINONLY/scripts/update_hugo.sh" >/dev/null
expect_line "$MINONLY/README.md" "- Hugo 0.168.0 to 0.173.0"

# A malformed bound in the theme config fails before sed runs or any file
# changes. The explicit version skips the release lookup, which would
# otherwise reject the bound by accident. A sed wrapper on PATH logs each call.
SED_LOG="$TMP_DIR/sed.log"
SED_STUB_DIR="$TMP_DIR/sed-bin"
mkdir -p "$SED_STUB_DIR"
cat > "$SED_STUB_DIR/sed" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$SED_LOG"
exec $(command -v sed) "\$@"
EOF
chmod +x "$SED_STUB_DIR/sed"
for field in min max; do
  BAD="$TMP_DIR/bad-$field"
  make_site "$BAD"
  if [[ "$field" == min ]]; then
    printf '[module]\n[module.hugoVersion]\nmin = "0.170.0/;e echo pwned;#"\nmax = "0.172.0"\n' \
      > "$BAD/themes/blowfish/config.toml"
  else
    printf '[module]\n[module.hugoVersion]\nmin = "0.168.0"\nmax = "0.172.0/;e echo pwned;#"\n' \
      > "$BAD/themes/blowfish/config.toml"
  fi
  cp "$BAD/amplify.yml" "$TMP_DIR/amplify.bad"
  cp "$BAD/README.md" "$TMP_DIR/readme.bad"
  : > "$SED_LOG"
  if OUTPUT=$(PATH="$SED_STUB_DIR:$PATH" "$BAD/scripts/update_hugo.sh" 0.171.1 2>&1); then
    fail "Update succeeded with a malformed $field:" "$OUTPUT"
  fi
  [[ "$OUTPUT" == *"Invalid Hugo $field in "*"/bad-$field/themes/blowfish/config.toml"* ]] ||
    fail "Expected an invalid $field error:" "$OUTPUT"
  [[ "$OUTPUT" != *pwned* ]] || fail "Error output echoes the malformed $field:" "$OUTPUT"
  [[ ! -s "$SED_LOG" ]] || fail "sed ran with a malformed $field:" "$(cat "$SED_LOG")"
  cmp -s "$BAD/amplify.yml" "$TMP_DIR/amplify.bad" || fail "amplify.yml changed with a malformed $field"
  cmp -s "$BAD/README.md" "$TMP_DIR/readme.bad" || fail "README.md changed with a malformed $field"
done

printf 'PASS: Hugo selection, checksum, and file updates work\n'
