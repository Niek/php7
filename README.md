# PHP 7.4 security backports for old Ubuntu and Debian

[![Build](https://github.com/Niek/php7/actions/workflows/build.yml/badge.svg)](https://github.com/Niek/php7/actions/workflows/build.yml)

**Still running PHP 7.4 on an old Ubuntu or Debian server?** These drop-in `.deb`
packages bring in the latest PHP 7.4 security fixes from
[Sury's packages](https://packages.sury.org/php/), including critical remote
code execution bugs such as **CVE-2026-109618**, **CVE-2026-109619** and
**CVE-2026-129496**, on Ubuntu and Debian releases outside standard support.

| Distribution | Supported releases (amd64) |
| ------------ | -------------------------------------------------------------- |
| Ubuntu       | 16.04, 16.10, 17.04, 17.10, 18.04, 18.10, 19.04, 19.10, 20.04 |
| Debian       | 9 (Stretch), 10 (Buster), 11 (Bullseye)                         |

> [!WARNING]
> PHP 7.4 is end-of-life; these OS releases are outside standard support.
> Use this to buy time for an upgrade, not as ongoing security support.

## Upgrade

Back up your PHP config, then add the signed APT repository once.
You need working APT sources, `curl`, `ca-certificates` and HTTPS support
(`apt-transport-https` on older systems).

```bash
. /etc/os-release
sudo curl -fsSL https://github.com/Niek/php7/raw/apt/php7.gpg -o /usr/share/keyrings/php7.gpg &&
echo "deb [arch=amd64 signed-by=/usr/share/keyrings/php7.gpg] https://github.com/Niek/php7/ raw/apt/$ID$VERSION_ID/" |
  sudo tee /etc/apt/sources.list.d/php7.list &&
sudo apt update && sudo apt upgrade
```

Future PHP updates come with your normal system upgrades. Review the full
package list before accepting.

<details>
<summary>Enable automatic updates</summary>

If you already use `unattended-upgrades`, allow this repository and check the dry run.

```bash
echo 'Unattended-Upgrade::Origins-Pattern { "origin=Niek-php7,site=github.com"; };' |
  sudo tee /etc/apt/apt.conf.d/52php7
sudo unattended-upgrade --dry-run --debug
```

</details>

<details>
<summary>Ubuntu 16.10 certificate errors</summary>

Ubuntu 16.10's CA bundle lacks [ISRG Root X1](https://letsencrypt.org/certificates/).
If the repository key download fails with a certificate error, run this on
the server, then retry the upgrade. This one download skips TLS verification,
so the SHA-256 check must pass before the certificate is installed.

```bash
(
  set -e
  cert=$(mktemp)
  trap 'rm -f "$cert"' EXIT
  wget --no-check-certificate -O "$cert" https://letsencrypt.org/certs/isrgrootx1.pem
  echo "22b557a27055b33606b6559f37703928d3e4ad79f110b407d04986e1843543d1  $cert" | sha256sum -c -
  sudo install -m 0644 "$cert" /usr/local/share/ca-certificates/ISRG_Root_X1.crt
  sudo update-ca-certificates
)
```

</details>

<details>
<summary>One-time upgrade without a repository or after HTTP 403</summary>

With Bash, `curl` and `xz-utils` installed, upgrade only the PHP 7.4 packages
you already have. APT may install required dependencies.

```bash
target=$(. /etc/os-release; echo "$ID$VERSION_ID")
cd "$(mktemp -d)" &&
curl -fL "https://github.com/Niek/php7/releases/latest/download/php7.4-$target-amd64.tar.xz" -o php7.4.tar.xz &&
tar -xJf php7.4.tar.xz && sha256sum -c SHA256SUMS &&
sudo apt install --only-upgrade ./*.deb
```

Older APT clients can hit HTTP 403 on GitHub redirects, as seen on Ubuntu
18.10 and 20.04. If that happens, replace the last command
with `sudo apt -o Dir::Etc::sourceparts=- install --only-upgrade ./*.deb`.
This ignores all entries in `sources.list.d` for one run so APT uses the local
PHP packages instead of fetching them again.

Restart PHP-FPM, Apache or any other long-running PHP processes afterwards.

</details>

## What changes

- **Fixed:** every security backport in Sury's PHP 7.4.33 revision 44, including
  these 13 fixes from [PHP 8.2.37](https://www.php.net/ChangeLog-8.php#8.2.37):
  - CVE-2026-151113 and CVE-2026-150630 (Apache module memory corruption)
  - CVE-2024-8928 (temporary files left behind by aborted requests)
  - CVE-2026-150387 (XSS in the sample PHP-FPM status page)
  - CVE-2026-151070 and CVE-2026-151083 (MySQL escaping bypass with GB18030
    and mysqlnd packet over-reads)
  - CVE-2026-150690 (OPcache type confusion)
  - CVE-2026-151112 (uninitialized memory in PDO Firebird BLOB results)
  - CVE-2026-150728 (disclosure of whether a path exists in strict session mode)
  - CVE-2026-151055 and CVE-2026-151056 (SOAP WSDL schema crashes)
  - CVE-2026-128988 and CVE-2026-150185 (command injection and hangs when
    escaping shell arguments with multibyte character sets)
- **Earlier fixes include:**
  - CVE-2026-109618 and CVE-2026-109619 (remote code execution), using the
    [official upstream backports](https://github.com/php/php-src/archive/refs/heads/PHP-7.4-CVE-2026-109618-109619.zip)
  - CVE-2026-129496, CVE-2026-126714 and CVE-2026-115560 (remote code execution
    via the timezone cache and sessions)
  - CVE-2026-129538 (PHP-CGI out-of-bounds write) and CVE-2026-128090 (PHAR
    signature bypass)
  - CVE-2026-129289, CVE-2026-129291 and CVE-2026-129292 (PHP-FPM request
    smuggling, use-after-free and status page XSS)
  - CVE-2026-15353, CVE-2026-129506, CVE-2026-128064, CVE-2026-127960 and
    CVE-2024-11235 (SOAP, HTTP streams and request shutdown)
- **Disabled:** session upload-progress tracking, as part of the fix. Regular
  file uploads still work.
- **On releases with older libraries:** PCRE2 is bundled instead of using the
  system copy, and Argon2 password hashing may be unavailable.
- **Not included:** third-party extensions, such as those from PECL.

## How it's built

GitHub Actions downloads the pinned
[Sury PHP 7.4.33 source](https://github.com/Niek/php7/releases/latest/download/php7.4-source.tar.xz),
verifies it against `sources.sha256`, then builds it in Docker for each release
using that release's own libraries. Sury's packaging (extensions, FPM config and
services) is kept as-is. `build.sh` only adjusts what older toolchains need.
The PHP test suite is not run.

### Releasing

A daily workflow checks Sury's signed repository for a newer PHP 7.4 source
package. When there is one, it runs `update-sources.sh` and opens a pull request
with the new changelog entries, then starts the builds for it.

Pull requests build all targets unless the only change is to `README.md`.
Pushes to `main` skip the build. You can run it manually from Actions.
To publish, set the number in `REVISION` and push the
matching tag, for example `v7.4.33-1`. The packages, build logs, checksums
and source are attached to the GitHub release once all builds succeed.

After publication, the `apt` job checks the package names and SHA-256 digests
against the latest public release. It signs each distribution's index with
the `APT_SIGNING_KEY` Actions secret and verifies the signatures against
`php7.gpg` before updating the [orphan apt branch](https://github.com/Niek/php7/tree/apt).
That branch holds the public key and metadata. APT downloads the actual
`.deb` files from the versioned GitHub release. After publication, separate
jobs download `php7.4-fpm` with APT on Ubuntu 16.04, Ubuntu 20.04 and Debian 11
and check its version and SHA-256 against the signed index.
