- 2026-12-12 **3.5.13**
    - The transport warning shows again with SnappyMail 3.3.1. The plugin asked the mail client whether it was logged in, a method SnappyMail 3 has moved to the IMAP client, so every request ended with an error and the message view showed no warning; the plugin now asks the IMAP client.

- 2026-12-11 **3.5.12**
    - The admin login of the webmail works again with SnappyMail 3.3.1. Its GnuPG factory stores the backend under a new name, so the build patch swapped only the conditions and built the CLI backend where the php-gnupg backend belonged; that backend calls `shell_exec`, which the PHP image disables, and every admin login ended with «Call to undefined function shell_exec()». The patch now swaps the constructors whatever they are assigned to, the build fails when a branch builds the wrong backend, and the gnupg contract test reads the factory in the image.

- 2026-12-10 **3.5.11**
    - The guide separates webmail use, administration and development, with a password-file command supported by the headless PHP image.
    - Transport warnings distinguish an unencrypted receiving connection from missing metadata and describe obsolete TLS in plain language.
    - The transport plugin displays imported header metadata as literal text and ignores responses for a message that has been closed or replaced.
    - The plugin init runs as the unprivileged user of the webmail and changes no owner. It refuses to start with `SM_DATA_UID` 0, with a running uid that differs from `SM_DATA_UID`, and with data of another owner, each with a message that names the correction.
    - `php-gnupg` is compiled in the build stage of `mwaeckerlin/php-fpm` (PHP 8.6); where the release does not compile, its default branch is built.
    - The tests build and remove the image through one script, and a push cancels the running pipeline of an earlier commit of the same branch.

- 2026-11-01 **3.5.10**
    - The README names the admin password the way SnappyMail sets it: generated on the first call of the admin panel, written to `admin_password.txt` in the data volume, with `SNAPPYMAIL_ADMIN_PASSWORD` as the way to set one of your own. There is no default `12345` any more, so an operator following the old text could not log in
    - The comment of the build workflow names what the version line 1 publishes today: `rainloop:php-fpm` and `nginx` without a suffix beside `php-fpm-1` and `nginx-1`

- 2026-10-30 **3.5.9**
    - The init container configures ManageSieve for the mail domain from `SIEVE_HOST`, `SIEVE_PORT` (default 4190) and `SIEVE_SECURE`, and the host alone allows sieve scripts for that domain. A domain without it offers no filter settings in the webmail, so a user can write no filter at all

- 2026-10-23 **3.5.8**
    - The build takes the newest SnappyMail release that carries its tarball: v2.38.2.1 was published without any file, `releases/latest` pointed at it and every build failed with 404; a release whose files are still missing is skipped until they are there
    - The test of the settings from the environment no longer fails at random: it piped the stored file into `grep -q`, which failed whenever `grep` stopped reading first and `cat` died on the closed pipe

- 2026-10-22 **3.5.7**
    - The version line 3 is published as `mwaeckerlin/snappymail:php-fpm-3` and `nginx-3` from the branch `3`, which the weekly run rebuilds like the lines 1 and 2; before, the line 3 had no tag of its own

- 2026-10-22 **3.5.6**
    - The weekly run also rebuilds the version line 2, `mwaeckerlin/snappymail:php-fpm-2` and `nginx-2`, so it gets the security fixes of its base images like the line 1

- 2026-10-22 **3.5.5**
    - The init container sets the admin password from `SNAPPYMAIL_ADMIN_PASSWORD`, stored as a bcrypt hash
    - With `DOMAIN`, it writes the IMAP and SMTP server of that mail domain from `IMAP_HOST`, `IMAP_PORT`, `IMAP_SECURE`, `SMTP_HOST`, `SMTP_PORT` and `SMTP_SECURE`, so a new deployment no longer needs the admin interface for it
    - Every variable is applied only while it is set: an unset one leaves what the admin interface stored, and a test checks both cases in the data volume

- 2026-10-21 **3.5.4**
    - php-gnupg comes in its latest release through `install-php-extensions` instead of a fixed version 1.5.4

- 2026-10-21 **3.5.3**
    - php-gnupg is compiled against the official PHP of `mwaeckerlin/php-fpm` 1.2.6 instead of the Alpine PHP packages, so server-side OpenPGP in the webmail keeps working on the new base; a test measures that php-fpm loads the module

- 2026-10-21 **3.5.2**
    - The weekly rebuild also starts the version line 1, published as `mwaeckerlin/rainloop:php-fpm-1` and `nginx-1`, which until now got no rebuild and so no security fix of its base image

- 2026-10-02 **3.5.1**
    - The webmail images build again. Every build had stopped at the release-signature check, because the shipped file held a placeholder instead of the signing key. The key is in place now, taken from a keyserver that is independent of the download site and present there since February 2022, more than two years before the signature it verifies. One point stays open and is written into the file itself: the fingerprint is not yet confirmed against a statement of the SnappyMail project, so the check protects against a tampered or damaged download and does not prove who owns the key.
    - The PHP version is no longer written into the build. It is read from the system while building, so a new PHP in the base image no longer breaks the build, which is what had happened.
- 2026-07-20 **server-side OpenPGP fixed in the headless image**
    - Server-side OpenPGP actually works now. SnappyMail prefers its CLI GnuPG backend, which needs a shell the hardened image deliberately does not ship — every key operation failed silently while the bundled php-gnupg extension sat unused (upstream even hard-disables it over passphrase issues of pre-1.5 extension versions; this image pins 1.5.4). The image now re-enables the extension backend and prefers it at build time; the whole webmail flow — import, sign, encrypt, decrypt, verify — is pinned by the mailservice end-to-end suite. This also removes the shell-related PHP warnings and lingering per-user gpg-agent processes of the CLI attempts.

- 2026-07-20 **transport-security plugin**
    - Ships a SnappyMail plugin that marks how securely each incoming mail was transported: it reads the `X-Transport-Security` header (stamped by the mailservice MX) for the opened message and shows a red «UNENCRYPTED» banner for a cleartext hop, orange for an obsolete TLS version, and nothing for TLS 1.2+. The plugin is bundled in the image and installed into the data volume + enabled by an init container (`Dockerfile.plugin-init` / `install-plugins.sh`). Pinned by e2e tests (`test_webui.py`): the red banner appears for a plaintext-delivered mail and is absent for a TLS-submitted one.

- 2026-07-18 **security hardening**
    - Release-signature verification now covers BOTH images: the nginx image serves the complete static tree — all JavaScript the browser executes — and previously downloaded the tarball without any check. Both builds now verify the OpenPGP signature against the pinned key and refuse the placeholder without the documented test escape hatch. Pinned by the new build-verification test suite (`npm test`).
    - The release-tag discovery aborts the build on an HTTP error or an empty tag instead of downloading from a half-built URL.
    - The standalone compose example persisted the data volume at the wrong path (`/app/snappymail/data` instead of `/app/data`) — configuration and accounts were lost on recreate; corrected.
    - `npm start` / `npm test` work as documented (the package scripts were missing).

- 2026-07-18 **build escape hatch**
    - The build now accepts an optional `SKIP_GPG_VERIFY` build argument. It is empty by default, so release-signature verification stays fully enforced; only automated test harnesses set it to bypass the check when they ship a placeholder signing key.

- 2026-07-17 **OpenPGP**
    - New: OpenPGP in webmail — the php-gnupg extension together with the gpg program is included in the image; verifying signed mail, signing/encrypting your own mail now works out of the box without any extra installation.
    - New: verification of the OpenPGP signature of the downloaded SnappyMail release tarball during the Docker build. The public key is pinned in the repo as `snappymail-signing-key.asc`; the build aborts as soon as either of the two checks fails (placeholder still active, gpg import broken, signature does not match the tarball).
    - README explains how to fetch the real key, verify it against the project fingerprint and commit it — including rotation and a note that reverting to the placeholder is a security incident.

- 2026-06-12 **fixes**
    - PHP error output disabled in the FPM pool, so deprecation warnings no longer corrupt the JSON interface of the administration area and no longer prevent login.
    - Environment variables are passed through to the FPM worker.
    - Data directory volume corrected to the proper path, so configuration and accounts are retained permanently.
