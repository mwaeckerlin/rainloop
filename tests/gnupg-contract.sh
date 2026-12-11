#!/usr/bin/env bash
# gnupg contract: php-fpm of the image loads the php-gnupg module, and the module
# does a GnuPG operation: it asks gpgme for the keys of an empty keyring, which
# runs the gpg binary of the image.
#
# Usage: tests/gnupg-contract.sh IMAGE

set -uo pipefail

IMAGE="${1:?usage: tests/gnupg-contract.sh IMAGE}"
STATUS=0

echo "==> gnupg contract: ${IMAGE}"
modules=$(docker run --rm --pull=never --entrypoint /usr/sbin/php-fpm "${IMAGE}" -m 2>&1)
if grep -qx gnupg <<< "${modules}"; then
    echo "  PASS  gnupg_loaded"
else
    echo "  FAIL  gnupg_loaded: $(echo ${modules})"
    STATUS=1
fi

operation=$(docker run --rm --pull=never --network none --entrypoint /usr/bin/php "${IMAGE}" -r \
    'mkdir("/tmp/gnupg-contract", 0700); putenv("GNUPGHOME=/tmp/gnupg-contract"); $keys = (new gnupg())->keyinfo(""); echo is_array($keys) ? "keys:" . count($keys) : "no array";' 2>&1)
if [[ "${operation}" == "keys:0" ]]; then
    echo "  PASS  gnupg_operation_works"
else
    echo "  FAIL  gnupg_operation_works: $(echo ${operation})"
    STATUS=1
fi

# SnappyMail's factory builds the php-gnupg backend when the extension is there;
# its CLI backend calls shell_exec, which mwaeckerlin/php-fpm disables
factory=$(docker run --rm --pull=never --network none --entrypoint /usr/bin/php "${IMAGE}" -r \
    'echo file_get_contents(glob("/app/snappymail/v/*/app/libraries/snappymail/pgp/gnupg.php")[0]);' 2>&1)
if grep -A1 'if (PECL::isSupported()) {' <<< "${factory}" | grep -q 'new PECL(\$homedir)'; then
    echo "  PASS  pecl_backend_preferred"
else
    echo "  FAIL  pecl_backend_preferred: $(grep -A1 'isSupported()) {' <<< "${factory}")"
    STATUS=1
fi

exit "${STATUS}"
