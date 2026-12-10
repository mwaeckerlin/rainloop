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

exit "${STATUS}"
