#!/bin/bash
# Run inside a disposable target container with the release checkout at /repo.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive LC_ALL=C
# shellcheck disable=SC1091
. /etc/os-release
target=$ID$VERSION_ID
revision=$(cat /repo/REVISION)
test "$1" = "v7.4.33-$revision"
version=$(awk -F'[_+]' '/\.dsc$/ {print $2}' /repo/sources.sha256)
expected="1:$version+php7.$revision~$target.1"

options=(-o Acquire::Retries=3)
if [ "$target" = debian11 ]; then
  options+=(-o Acquire::Check-Valid-Until=false)
  printf '%s\n' 'deb http://archive.debian.org/debian bullseye main' \
    'deb http://archive.debian.org/debian-security bullseye-security main' > /etc/apt/sources.list
fi
apt-get "${options[@]}" update
apt-get install -y --no-install-recommends ca-certificates apt-transport-https
install -m 0644 /repo/apt/php7.gpg /usr/share/keyrings/php7.gpg
echo "deb [arch=amd64 signed-by=/usr/share/keyrings/php7.gpg] https://github.com/Niek/php7/ raw/apt/$target/" > /etc/apt/sources.list

# A cached InRelease can still point to the previous tag just after publication.
for delay in 0 5 15 30 60 120 120; do
  sleep "$delay"
  if apt-get update && [ "$(apt-cache policy php7.4-fpm | awk '/Candidate:/ {print $2}')" = "$expected" ]; then
    break
  fi
done
apt-cache policy php7.4-fpm
test "$(apt-cache policy php7.4-fpm | awk '/Candidate:/ {print $2}')" = "$expected"
package="php7.4-fpm=$expected"
hash=$(apt-cache show "$package" | awk '/^SHA256:/ {print $2}')
[[ "$hash" =~ ^[0-9a-f]{64}$ ]]

work=$(mktemp -d)
chown _apt "$work"
cd "$work"
# APT errors can include the entire temporary GitHub redirect URL.
if ! apt-get download "$package" >download.log 2>&1; then
  sed -E 's#https?://.*#<url>#g' download.log >&2
  exit 1
fi
files=(php7.4-fpm_*.deb)
test "${#files[@]}" = 1
echo "$hash  ${files[0]}" | sha256sum -c -
test "$(dpkg-deb -f "${files[0]}" Version)" = "$expected"
