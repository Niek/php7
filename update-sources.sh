#!/bin/bash
# Pin sources.sha256 to the newest PHP 7.4 source package in Sury's signed
# repository, bump REVISION and the README, and print the new changelog entries.
# Does nothing if the pinned sources are already the newest.
set -euo pipefail
cd "$(dirname "$0")"

suite=${SURY_SUITE:-bookworm}
base=https://packages.sury.org/php
# DEB.SURY.ORG Automatic Signing Key (primary key fingerprint).
key_fpr=15058500A0235D97F5D10063B188E2B695BD4743

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export GNUPGHOME=$work
fetch() { curl -fsSL --retry 3 "$1" -o "$2"; }
log() { echo "$*" >&2; }
output() { [ -z "${GITHUB_OUTPUT:-}" ] || echo "$1" >> "$GITHUB_OUTPUT"; }

# The CDN can serve a fresh InRelease with a stale Sources.gz, and Sury has no
# by-hash files. A query string bypasses the cache for both index files.
nocache="?$(date +%s)"

# Verify the repository index signature, then only trust the signed content.
fetch "$base/apt.gpg" "$work/sury.gpg"
fetch "$base/dists/$suite/InRelease$nocache" "$work/InRelease"
gpgv --keyring "$work/sury.gpg" --status-fd 3 --output "$work/Release" "$work/InRelease" \
  3>"$work/status" 2>/dev/null || true
awk -v fpr="$key_fpr" '$2 == "VALIDSIG" && $NF == fpr { ok = 1 } END { exit !ok }' "$work/status" ||
  { log "InRelease is not signed by $key_fpr"; exit 1; }

sources_sha=$(awk '/^SHA256:/ { s = 1; next } /^[^ ]/ { s = 0 }
  s && $3 == "main/source/Sources.gz" { print $1 }' "$work/Release")
[ -n "$sources_sha" ] || { log "Sources.gz is missing from the signed index"; exit 1; }
fetch "$base/dists/$suite/main/source/Sources.gz$nocache" "$work/Sources.gz"
echo "$sources_sha  $work/Sources.gz" | sha256sum -c --quiet

# Each php7.4 source stanza as "version<TAB>sha256 filename..." lines.
zcat "$work/Sources.gz" | awk -v RS= -F '\n' '$0 ~ /(^|\n)Package: php7\.4(\n|$)/ {
  version = ""; files = ""; s = 0
  for (i = 1; i <= NF; i++) {
    if ($i ~ /^Version: /) version = substr($i, 10)
    if ($i ~ /^[^ ]/) s = ($i ~ /^Checksums-Sha256:/)
    else if (s) { split($i, f, " "); files = files "\t" f[1] "  " f[3] }
  }
  print version files
}' > "$work/stanzas"
latest=
while IFS=$'\t' read -r version _; do
  if [ -z "$latest" ] || dpkg --compare-versions "$version" gt "$latest"; then latest=$version; fi
done < "$work/stanzas"
[ -n "$latest" ] || { log "php7.4 is missing from Sury's $suite sources"; exit 1; }

# Pinned version, from the .dsc name (which has no epoch): 7.4.33-37+debsuryorg12.1+php+1
current=$(awk '$2 ~ /\.dsc$/ { sub(/^php7\.4_/, "", $2); sub(/\.dsc$/, "", $2); print $2 }' sources.sha256)
latest_noepoch=${latest#*:}
if ! dpkg --compare-versions "$latest_noepoch" gt "$current"; then
  log "Up to date: $current (Sury has $latest_noepoch)"
  output changed=false
  exit 0
fi

upstream=${latest_noepoch%%-*}       # 7.4.33
sury_rev=${latest_noepoch#*-}        # 38+debsuryorg12.1+1
sury_rev=${sury_rev%%+*}             # 38
current_base=${current%%+*}          # 7.4.33-37
log "New Sury source: $latest_noepoch (pinned: $current)"

# Write the new pins and verify them against the signed index.
awk -F '\t' -v v="$latest" '$1 == v { for (i = 2; i <= NF; i++) print $i }' "$work/stanzas" > sources.sha256
debian_tar=$(awk '$2 ~ /\.debian\.tar\.[a-z]+$/ { print $2 }' sources.sha256)
fetch "$base/pool/main/p/php7.4/$debian_tar" "$work/$debian_tar"
(cd "$work" && grep -F "  $debian_tar" "$OLDPWD/sources.sha256" | sha256sum -c --quiet)

revision=$(sed -n "s/^  REVISION: '\([0-9]*\)'$/\1/p" .github/workflows/build.yml)
[ -n "$revision" ] || { log "REVISION not found in build.yml"; exit 1; }
revision=$((revision + 1))
sed -i "s/^  REVISION: '[0-9]*'$/  REVISION: '$revision'/" .github/workflows/build.yml
sed -i -E "s/(Sury's PHP )[0-9.]+( revision )[0-9]+/\1$upstream\2$sury_rev/g" README.md

output changed=true
output version="$latest_noepoch"
output sury_revision="$sury_rev"
output revision="$revision"

# Changelog entries newer than the pinned revision.
tar -xJOf "$work/$debian_tar" debian/changelog > "$work/changelog"
awk -v cur="$current_base" '
  /^php7\.4 \(/ {
    v = $2; gsub(/[()]/, "", v); sub(/^[0-9]+:/, "", v); sub(/\+.*/, "", v)
    if (v == cur) exit
  }
  { print }
  NR >= 300 { exit }' "$work/changelog"
