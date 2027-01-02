#!/usr/bin/env bash
set -euo pipefail

# Updates HUGO_VERSION and HUGO_SHA256 in amplify.yml to the newest Hugo
# release inside the Blowfish theme's supported range, and syncs the range
# stated in README.md.

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd -P)"
AMPLIFY_FILE="$REPO_ROOT/amplify.yml"
README_FILE="$REPO_ROOT/README.md"
THEME_CONFIG="$REPO_ROOT/themes/blowfish/config.toml"
HUGO_REPO="gohugoio/hugo"

# Releases younger than this are skipped unless named explicitly, so that a
# broken release has time to be reported or withdrawn before it is adopted.
MIN_AGE_SECONDS=$((96 * 60 * 60))

die() {
  printf '%s\n' "$@" >&2
  exit 1
}

# Prints the value of key $1 in the [module.hugoVersion] table.
theme_hugo_bound() {
  awk -v key="$1" '
    /^\[/ { in_table = ($0 == "[module.hugoVersion]"); next }
    in_table && $1 == key { gsub(/"/, "", $3); print $3; exit }
  ' "$THEME_CONFIG"
}

# Prints the value of key $1 (HUGO_VERSION or HUGO_SHA256) in amplify.yml.
amplify_value() {
  awk -v key="$1:" '$1 == key && !found { print $2; found = 1 }' "$AMPLIFY_FILE"
}

# Prints the newest stable release in [$1, $2] published at least
# MIN_AGE_SECONDS ago, or nothing when there is none. An empty $2 means no
# upper bound.
select_version() {
  local min=$1 max=$2 cutoff
  cutoff=$(( $(date +%s) - MIN_AGE_SECONDS ))
  gh api "repos/$HUGO_REPO/releases?per_page=100" |
    jq -r --arg min "$min" --arg max "$max" --argjson cutoff "$cutoff" '
      def parts: ltrimstr("v") | split(".") | map(tonumber);
      [ .[]
        | select((.draft | not) and (.prerelease | not))
        | select(.tag_name | test("^v[0-9]+\\.[0-9]+\\.[0-9]+$"))
        | select((.published_at | fromdateiso8601) <= $cutoff)
        | select((.tag_name | parts) >= ($min | parts))
        | select($max == "" or (.tag_name | parts) <= ($max | parts))
      ]
      | sort_by(.tag_name | parts)
      | last
      | if . == null then empty else .tag_name | ltrimstr("v") end'
}

# Prints 0 when version $1 lies in [$2, $3], 1 otherwise. An empty $3 means
# no upper bound.
in_range() {
  jq -n -r --arg v "$1" --arg min "$2" --arg max "$3" '
    def parts: split(".") | map(tonumber);
    if ($v | parts) >= ($min | parts) and ($max == "" or ($v | parts) <= ($max | parts))
    then 0 else 1 end'
}

# Prints 0 when version $1 is newer than version $2, 1 otherwise.
is_newer() {
  jq -n -r --arg a "$1" --arg b "$2" '
    def parts: split(".") | map(tonumber);
    if ($a | parts) > ($b | parts) then 0 else 1 end'
}

linux_checksum() {
  local version=$1 asset
  asset="hugo_${version}_linux-amd64.tar.gz"
  gh release download "v$version" -R "$HUGO_REPO" -p "hugo_${version}_checksums.txt" -O - |
    awk -v asset="$asset" '$2 == asset && !found { print $1; found = 1 }'
}

# Applies sed expression $2 to file $1 through a temporary copy.
edit_file() {
  local file=$1 expression=$2 tmp
  tmp=$(mktemp "$file.XXXXXX")
  sed -E "$expression" "$file" > "$tmp"
  # Copy back instead of moving so the file keeps its permissions.
  cat "$tmp" > "$file"
  rm -f "$tmp"
}

# Writes version $1 and checksum $2 to amplify.yml, and fails without editing
# it unless each key appears exactly once with the new value.
write_amplify() {
  local version=$1 sha=$2 tmp
  tmp=$(mktemp "$AMPLIFY_FILE.XXXXXX")
  sed -E "s/^([[:space:]]*HUGO_VERSION:).*/\\1 $version/; s/^([[:space:]]*HUGO_SHA256:).*/\\1 $sha/" \
    "$AMPLIFY_FILE" > "$tmp"
  if [[ $(grep -cE "^[[:space:]]*HUGO_VERSION: $version\$" "$tmp") != 1 ]] ||
      [[ $(grep -cE "^[[:space:]]*HUGO_SHA256: $sha\$" "$tmp") != 1 ]]; then
    rm -f "$tmp"
    die "amplify.yml must contain exactly one HUGO_VERSION and one HUGO_SHA256 line"
  fi
  # Copy back instead of moving so the file keeps its permissions.
  cat "$tmp" > "$AMPLIFY_FILE"
  rm -f "$tmp"
}

# Prints the theme's Hugo range for messages and README.md. Blowfish may
# declare only a minimum.
range_text() {
  if [[ -n "$2" ]]; then
    echo "$1 to $2"
  else
    echo "$1 or later"
  fi
}

sync_readme_range() {
  edit_file "$README_FILE" \
    "s/^- Hugo [0-9.]+( to [0-9.]+| or later)\$/- Hugo $(range_text "$1" "$2")/"
}

main() {
  local min max range current target sha

  if (( $# > 1 )); then
    echo "Usage: $0 [version]" >&2
    exit 2
  fi

  [[ -f "$THEME_CONFIG" ]] || die "Blowfish config not found: $THEME_CONFIG" \
    "Run 'git submodule update --init themes/blowfish' first."
  min=$(theme_hugo_bound min)
  max=$(theme_hugo_bound max)
  [[ -n "$min" ]] || die "No [module.hugoVersion] min in $THEME_CONFIG"
  # The bounds come from a third-party submodule and end up in sed programs,
  # so only plain X.Y.Z versions are accepted. The values are not echoed.
  [[ "$min" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
    die "Invalid Hugo min in $THEME_CONFIG: expected a version like 0.168.0"
  [[ -z "$max" || "$max" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
    die "Invalid Hugo max in $THEME_CONFIG: expected a version like 0.172.0"
  range=$(range_text "$min" "$max")
  echo "Blowfish supports Hugo $range"

  current=$(amplify_value HUGO_VERSION)
  [[ -n "$current" ]] || die "HUGO_VERSION not found in $AMPLIFY_FILE"
  echo "Current Hugo version: $current"

  if (( $# == 1 )); then
    target=${1#v}
    if [[ $(in_range "$target" "$min" "$max") != 0 ]]; then
      echo "Warning: Hugo $target is outside the Blowfish range $range." >&2
    fi
  else
    target=$(select_version "$min" "$max")
    if [[ -z "$target" ]]; then
      sync_readme_range "$min" "$max"
      echo "No Hugo release in $range is at least 96 hours old."
      exit 0
    fi
    if [[ $(is_newer "$current" "$target") == 0 ]]; then
      sync_readme_range "$min" "$max"
      echo "Current Hugo $current is newer than $target; no update performed."
      exit 0
    fi
  fi
  echo "Target Hugo version: $target"

  sha=$(linux_checksum "$target") || die "Could not download the checksums for Hugo $target"
  [[ "$sha" =~ ^[0-9a-f]{64}$ ]] ||
    die "No SHA-256 for hugo_${target}_linux-amd64.tar.gz in the checksums file"

  if [[ "$target" == "$current" && "$sha" == "$(amplify_value HUGO_SHA256)" ]]; then
    sync_readme_range "$min" "$max"
    echo "Already up to date."
    exit 0
  fi

  write_amplify "$target" "$sha"
  sync_readme_range "$min" "$max"
  echo "Updated amplify.yml and README.md. Run 'scripts/run_pinned_hugo.sh --gc --minify' to check the build."
}

main "$@"
