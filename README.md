# SnappyMail

**Read, send and encrypt email in a browser.**

SnappyMail is a PHP 8-compatible fork of RainLoop. These images run its web interface with nginx and PHP-FPM, including server-side OpenPGP support and MailService's transport-security indicator. [MailService](https://github.com/mwaeckerlin/mailservice) provides the corresponding mail server and account management.

## Usage

Open the address supplied by the administrator and sign in with your full email address and mailbox password.

### OpenPGP

Enable OpenPGP under *Settings → OpenPGP* to import keys, sign outgoing mail, encrypt messages and verify signatures. The PHP-FPM image includes the `php-gnupg` extension and `gpg` for operations with keys stored on the server. Client-side OpenPGP.js remains available independently.

## Administration

The Dockerfiles build `mwaeckerlin/snappymail:nginx` for static files and PHP forwarding, and `mwaeckerlin/snappymail:php-fpm` for the application. `docker-compose.yml` shows how they connect.

### Local testing

```bash
npm start
```

Open <http://localhost:8080/>.


### Persistence

Store permanently:
- `data`: `/app/data` — all configuration, accounts, cached state


### Configuration

Open the admin panel at http://localhost:8080/?admin

The admin user is `admin`. SnappyMail generates the password on the first call of the admin panel, writes it to `_data_/_default_/admin_password.txt` in the data volume and stores its hash in `application.ini` (`ActionsAdmin.php`: twelve characters from `random_bytes(16)`). Read it there:

```sh
docker compose exec snappymail php -r 'readfile("/app/data/_data_/_default_/admin_password.txt");'
```

`SNAPPYMAIL_ADMIN_PASSWORD` sets a password of your own before the first start (see [Environment variables](#environment-variables)). The admin panel keeps warning about a weak password as long as that file exists; changing the password in the panel removes it.


#### Mail servers

In the admin panel → *Domains* → *Add domain*:
- IMAP host: your dovecot hostname, port 143 (or 993 for TLS)
- SMTP host: your postfix hostname, port 25 (or 587 for submission)
- SIEVE tab → *Allow sieve scripts*, host: your dovecot hostname, port 4190 — the filter settings of the webmail stay hidden until this is on


#### Environment variables

The init container built from `Dockerfile.plugin-init` (see [Transport indicator](#transport-indicator)) also writes these settings into the data volume on every start. Each one is written only while its variable is set; an unset variable leaves what the admin panel stored, and the panel stays usable for everything else.

| Variable | Default | Description |
|----------|---------|-------------|
| `SNAPPYMAIL_ADMIN_PASSWORD` | — (unchanged) | Password of the admin panel, stored as a bcrypt hash in `application.ini`. |
| `DOMAIN` | — | Mail domain whose servers the variables below set, in `domains/<DOMAIN>.ini`. Without it every variable below is ignored. |
| `IMAP_HOST` / `IMAP_PORT` | — (unchanged) | IMAP server of `DOMAIN`, for example `dovecot` and `143`. |
| `IMAP_SECURE` | — (unchanged) | `None`, `SSL` (implicit TLS, port 993) or `TLS` (STARTTLS). |
| `SMTP_HOST` / `SMTP_PORT` | — (unchanged) | SMTP server of `DOMAIN`, for example `postfix` and `587`. |
| `SMTP_SECURE` | — (unchanged) | `None`, `SSL` or `TLS`, as for IMAP. |
| `SIEVE_HOST` / `SIEVE_PORT` | — (unchanged) / `4190` | ManageSieve server of `DOMAIN`, for example `dovecot` and `4190`. Setting the host also allows sieve scripts for the domain: without that the webmail shows no filter screen, so a user can write no filter at all. |
| `SIEVE_SECURE` | — (unchanged) | `None`, `SSL` or `TLS`, as for IMAP. |

A value that is set wins over a change in the admin panel at the next start. Pinned by `tests/env-config.sh` (`npm test`), which runs the init container against a fresh volume with and without the variables and verifies the stored password with PHP's `password_verify()`.


### Transport indicator

The bundled plugin in `plugins/transport-security/` reads the stored `X-Transport-Security` header. At the top of the opened message, it shows a red warning for an unencrypted connection to this mail server, an orange warning for obsolete TLS or unavailable metadata, and no banner for TLS 1.2+. The header describes the last connection to the receiving server, not the message's full route. Imported messages can lack this metadata.

SnappyMail loads plugins from the data volume, and the php-fpm image is headless, so the plugin ships staged at `/opt/snappymail-plugins/` and is installed into the data volume and enabled by the init container built from `Dockerfile.plugin-init` (`install-plugins.sh`) — run it against the same `snappymail-data` volume before starting the app (see `mwaeckerlin/mailservice`'s `docker-compose.local.yml` for the wiring). Pinned by the mailservice e2e suite (`test_webui.py`): the red banner appears for a plaintext-delivered mail and is absent for a TLS-submitted one.


### Contacts database

Admin panel → *Contacts* → configure:
- Type: `MySQL`
- DSN: `mysql:host=mysql;port=3306;dbname=snappymail`
- User: `snappymail`
- Password: the password configured for that database user


### RainLoop migration

SnappyMail is a direct fork of RainLoop and reads the same configuration and account storage format. Copy the old `/etc/rainloop` volume contents into the new `/app/data` volume to carry over all settings.


## Development

```bash
npm run build
npm test
```

The tests check documentation, release-signature verification, the GnuPG runtime and environment configuration. MailService's end-to-end suite tests the complete webmail and OpenPGP user paths.

### OpenPGP backend

**Headless deviation — the extension is preferred over upstream's CLI backend (`WORKAROUND` in `Dockerfile.php-fpm`):** SnappyMail's GnuPG factory prefers its CLI backend, which spawns the `gpg` binary through a string `proc_open()` — PHP runs those via `/bin/sh`, and the hardened image deliberately ships no shell. Unpatched, the CLI backend looks available (the `gpg` binary exists for gpgme) but every operation fails, so server-side OpenPGP would be silently dead while the shipped extension sits unused. On top of that, upstream hard-disables its php-gnupg backend (over passphrase-handling issues of pre-1.5 extension versions; this image builds the latest release, which has loopback-pinentry support). The image therefore patches both at build time: the php-gnupg extension (gpgme execs `gpg` directly, no shell involved) is re-enabled and preferred, the CLI stays as fallback for shell-ful setups. The whole user path — key import, signing, encrypting, decrypting, verifying in the webmail — is pinned by the mailservice end-to-end suite (`tests/e2e/test_openpgp.py`). Remove the patch when upstream's CLI backend works without a shell or the order becomes configurable (anchor-greps fail the build loudly on any upstream change to the factory). The build checks that the php-gnupg branch of the patched factory constructs the php-gnupg backend, and `tests/gnupg-contract.sh` reads the factory in the built image: a branch that constructs the CLI backend calls `shell_exec`, which `mwaeckerlin/php-fpm` disables, and the admin login of the webmail then fails with «Call to undefined function shell_exec()».


### Release verification

The build verifies each downloaded release archive against its detached OpenPGP signature, `snappymail-<version>.tar.gz.asc`, using the pinned key in `snappymail-signing-key.asc`. Both `Dockerfile.php-fpm` and `Dockerfile.nginx` enforce this check, covering the PHP application and the JavaScript delivered to browsers. `tests/build-verification.sh` tests the check. The build selects the newest release in the project's feed with a downloadable archive; a release without its files is skipped until they become available.

Before the first build, check that `snappymail-signing-key.asc` contains the verified release-signing key. If it is a placeholder, replace it through these steps:

1. Download the SnappyMail release-signing key from [https://snappymail.eu/](https://snappymail.eu/) (the project website — GitHub's own «Verified» badge relies on a different key and does not cover release tarballs).

2. Import into a local keyring and read the fingerprint:

   ```bash
   gpg --import /path/to/downloaded-key.asc
   gpg --list-keys --with-fingerprint
   ```

3. Cross-check the fingerprint against the value published on the project website and on the maintainer's other public channels (Mastodon, GitHub profile, release notes). Only proceed if two independent sources match.

4. Export ASCII-armoured and commit:

   ```bash
   gpg --armor --export <fingerprint> > snappymail-signing-key.asc
   git add snappymail-signing-key.asc
   git commit -m "Pin SnappyMail signing key <fingerprint>"
   ```

5. Rebuild: `docker compose build snappymail`. The build stage prints `**** SnappyMail v<version> tarball: OpenPGP signature verified` on success and aborts on any mismatch.

Rotate a signing key through the same verification and replacement steps. With verification enabled, a placeholder or invalid key stops the build.

The build accepts an optional `SKIP_GPG_VERIFY` build argument that disables this check. It is empty by default (verification enforced) and exists solely for automated test harnesses that build against the placeholder key — never set it for a production image.
