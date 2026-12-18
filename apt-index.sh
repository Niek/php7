#!/bin/bash
# Build flat APT indexes from the same artifacts used for the GitHub release.
set -euo pipefail
export LC_ALL=C
tag=$1
revision=$(cat REVISION)
test "$tag" = "v7.4.33-$revision"
version=$(awk -F'[_+]' '/\.dsc$/ {print $2}' sources.sha256)
mkdir metadata

# A missing target must not leave a stale suite on the published branch.
for previous in apt/*/InRelease; do
  target=$(basename "$(dirname "$previous")")
  test -d "artifacts/php7.4-$target-amd64"
done

for dir in artifacts/php7.4-*-amd64; do
  target=${dir#artifacts/php7.4-}
  target=${target%-amd64}
  out=metadata/$target
  mkdir "$out"

  # GitHub changes ~ to . in asset names. Keep the actual Debian Version intact.
  apt-ftparchive packages "$dir" |
    sed "/^Filename: / { s|$dir/|releases/download/$tag/|; s/~/./g; }" > "$out/Packages"
  grep -qx 'Package: php7.4-common' "$out/Packages"
  test "$(sed -n 's/^Version: //p' "$out/Packages" | sort -u)" = "1:$version+php7.$revision~$target.1"

  (
    cd "$out"
    gzip -n -c Packages > Packages.gz
    apt-ftparchive --no-md5 --no-sha1 --no-sha512 \
      -o APT::FTPArchive::Release::Origin=Niek-php7 \
      -o APT::FTPArchive::Release::Suite="$target" \
      -o APT::FTPArchive::Release::Codename="raw/apt/$target/" \
      -o APT::FTPArchive::Release::Acquire-By-Hash=yes \
      release . > ../"$target.release"
    # GitHub can cache InRelease and Packages.gz independently during updates.
    mkdir -p by-hash/SHA256
    cp Packages.gz "by-hash/SHA256/$(sha256sum Packages.gz | cut -d' ' -f1)"
  )
done

# Only sign indexes that match every published .deb, including its exact filename.
awk '/^Filename: / {n=$2; sub(/^.*\//, "./", n)} /^SHA256: / {print $2 "  " n}' \
  metadata/*/Packages | sort > indexed
grep '\.deb$' digests | sort | diff -u - indexed
