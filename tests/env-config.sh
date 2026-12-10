#!/usr/bin/env bash
# Environment contract: the operator settings of the webmail reach the
# SnappyMail configuration in the data volume — nothing is written while
# a variable is unset, the operator's value when it is set.
#
# The plugin-init image (Dockerfile.plugin-init) runs against a fresh
# named volume, exactly as the compose stacks run it before the webmail
# starts. The test then reads application.ini and the domain file from
# the volume and checks the stored admin password with PHP's
# password_verify() in the php-fpm image, the way SnappyMail checks it.
#
# Usage: tests/env-config.sh

set -uo pipefail

cd "$(dirname "$0")/.."

# the php-fpm image comes from the caller (tests/with-image.sh builds it under
# a tag of this checkout); the init image is built here under a tag of this
# checkout, and that tag is removed at the end
OWNER="$(printf '%s' "$(pwd)" | sha256sum | cut -c1-8)"
INIT_IMAGE="snappymail-plugin-init-test:${OWNER}"
UID_IMAGE="snappymail-uid-test:${OWNER}"
PHP_IMAGE="${1:-mwaeckerlin/snappymail:php-fpm}"
DEFAULT_DIR="/app/data/_data_/_default_"

PASS=0
FAIL=0
declare -a FAILED_NAMES
declare -a VOLUMES

_pass() { PASS=$((PASS + 1)); echo "  PASS  $1"; }
_fail() { FAIL=$((FAIL + 1)); FAILED_NAMES+=("$1"); echo "  FAIL  $1: $2"; }

_cleanup() {
    local status=$?
    trap - EXIT
    # only a volume this run created (VOLUMES) is removed, one by one; a run that
    # passed fails when one stays, and its name is printed
    local volume output
    for volume in "${VOLUMES[@]}"; do
        if ! output=$(docker volume rm "${volume}" 2>&1); then
            echo "FAIL  the volume ${volume} could not be removed: ${output}" >&2
            [[ ${status} -eq 0 ]] && status=1
        fi
    done
    # a run that passed fails when an image of this checkout stays
    local image listing
    for image in "${INIT_IMAGE}" "${UID_IMAGE}"; do
        if ! listing=$(docker image ls --quiet --filter "reference=${image}" 2>&1); then
            echo "FAIL  the image ${image} could not be looked up: ${listing}" >&2
            [[ ${status} -eq 0 ]] && status=1
        elif [[ -n "${listing}" ]] && ! docker image rm "${image}" > /dev/null; then
            echo "FAIL  ${image} could not be removed" >&2
            [[ ${status} -eq 0 ]] && status=1
        fi
    done
    exit "${status}"
}
trap _cleanup EXIT

# a volume becomes removable only after a successful create that printed one name;
# a failed create ends the run, and nothing is recorded for it
_new_volume() {
    local output
    if ! output=$(docker volume create 2>&1) || [[ -z "${output}" || "${output}" == *$'\n'* ]]; then
        echo "FAIL  docker volume create did not create a volume: ${output}" >&2
        exit 1
    fi
    VOLUME="${output}"
    VOLUMES+=("${VOLUME}")
}

# Run the init container against VOLUME with the given docker arguments.
_init() {
    INIT_OUT=$(docker run --rm --pull=never --network none \
                   -v "${VOLUME}:/app/data" "$@" "${INIT_IMAGE}" 2>&1)
}

_read() {
    docker run --rm --pull=never --network none -v "${VOLUME}:/app/data:ro" \
        --entrypoint cat "${INIT_IMAGE}" "${DEFAULT_DIR}/$1" 2>/dev/null
}

_expect_line() {
    local name="$1" file="$2" want="$3"
    # grep reads the whole file: grep -q stops at the first match, cat then dies on SIGPIPE and pipefail fails the check
    local content
    content=$(_read "${file}")
    if grep -qxF "${want}" <<<"${content}"; then
        _pass "${name}"
    else
        _fail "${name}" "no line '${want}' in ${file}: $(_read "${file}")"
    fi
}

_expect_count() {
    local name="$1" file="$2" pattern="$3" want="$4" got
    got=$(_read "${file}" | grep -cE "${pattern}")
    if [[ "${got}" == "${want}" ]]; then
        _pass "${name}"
    else
        _fail "${name}" "${got} lines /${pattern}/ in ${file}, expected ${want}: $(_read "${file}")"
    fi
}

_expect_password() {
    local name="$1" password="$2"
    if docker run --rm --pull=never --network none -v "${VOLUME}:/app/data:ro" \
           -e CHECK_PASSWORD="${password}" --entrypoint /usr/bin/php "${PHP_IMAGE}" \
           -r '$ini = parse_ini_file("/app/data/_data_/_default_/configs/application.ini", true);
               exit(password_verify(getenv("CHECK_PASSWORD"), $ini["security"]["admin_password"] ?? "") ? 0 : 1);'; then
        _pass "${name}"
    else
        _fail "${name}" "admin_password does not verify: $(_read configs/application.ini)"
    fi
}

_reject() {
    local name="$1" var="$2" value="$3"
    _new_volume
    _init -e "${var}=${value}"
    if [[ "${INIT_OUT}" == *"invalid ${var}"* ]]; then
        _pass "reject_${name}"
    else
        _fail "reject_${name}" "value not rejected: ${INIT_OUT}"
    fi
}

echo "==> Environment contract: webmail settings reach the data volume"

if ! out=$(docker build -q -f Dockerfile.plugin-init -t "${INIT_IMAGE}" . 2>&1); then
    _fail "init_image_builds" "${out}"
    echo ""; echo "==> Environment contract results: ${PASS} passed, ${FAIL} failed"; exit 1
fi
if ! docker image inspect "${PHP_IMAGE}" > /dev/null 2>&1; then
    _fail "php_image_exists" "image not built — run 'npm run build' first"
    echo ""; echo "==> Environment contract results: ${PASS} passed, ${FAIL} failed"; exit 1
fi

# Unset: the plugin is enabled as before, and nothing else is written.
_new_volume
_init
_expect_count default_no_admin_password configs/application.ini '^admin_password' 0
_expect_line  default_plugin_enabled    configs/application.ini 'enabled_list = "transport-security"'
if docker run --rm --pull=never --network none -v "${VOLUME}:/app/data:ro" \
       --entrypoint test "${INIT_IMAGE}" -e "${DEFAULT_DIR}/domains"; then
    _fail "default_no_domain" "a domains directory was written without DOMAIN"
else
    _pass "default_no_domain"
fi

# Set: password and domain servers are written; a second start with a
# new password replaces the first instead of adding a line.
_new_volume
_init -e SNAPPYMAIL_ADMIN_PASSWORD='first Pw!' -e DOMAIN=example.com
_init -e SNAPPYMAIL_ADMIN_PASSWORD='s3cret Pw!' \
      -e DOMAIN=example.com \
      -e IMAP_HOST=dovecot -e IMAP_PORT=993 -e IMAP_SECURE=SSL \
      -e SMTP_HOST=postfix -e SMTP_PORT=587 -e SMTP_SECURE=TLS \
      -e SIEVE_HOST=dovecot -e SIEVE_PORT=4190 -e SIEVE_SECURE=None
_expect_password override_admin_password 's3cret Pw!'
_expect_count override_one_admin_password configs/application.ini '^admin_password' 1
_expect_count override_plugin_kept configs/application.ini '^enabled_list = "transport-security"$' 1
_expect_line override_imap_host   domains/example.com.ini 'imap_host = "dovecot"'
_expect_line override_imap_port   domains/example.com.ini 'imap_port = "993"'
_expect_line override_imap_secure domains/example.com.ini 'imap_secure = "SSL"'
_expect_line override_smtp_host   domains/example.com.ini 'smtp_host = "postfix"'
_expect_line override_smtp_port   domains/example.com.ini 'smtp_port = "587"'
_expect_line override_smtp_secure domains/example.com.ini 'smtp_secure = "TLS"'
_expect_line override_sieve_host   domains/example.com.ini 'sieve_host = "dovecot"'
_expect_line override_sieve_port   domains/example.com.ini 'sieve_port = "4190"'
_expect_line override_sieve_secure domains/example.com.ini 'sieve_secure = "None"'
# The host alone allows sieve scripts — without that the user sees no
# filter screen in the webmail at all.
_expect_line override_sieve_use    domains/example.com.ini 'sieve_use = "On"'

# A key that is not set stays as the admin interface left it.
_init -e DOMAIN=example.com -e IMAP_PORT=143
_expect_line partial_imap_port_replaced domains/example.com.ini 'imap_port = "143"'
_expect_line partial_smtp_host_kept     domains/example.com.ini 'smtp_host = "postfix"'
_expect_password partial_password_kept 's3cret Pw!'

# SIEVE_HOST without a port: the port falls back to dovecot's 4190.
_new_volume
_init -e DOMAIN=example.com -e IMAP_HOST=dovecot -e SIEVE_HOST=dovecot
_expect_line sieve_default_port domains/example.com.ini 'sieve_port = "4190"'
_expect_line sieve_default_use  domains/example.com.ini 'sieve_use = "On"'

# No SIEVE_HOST: nothing about sieve is written, the admin panel decides.
_new_volume
_init -e DOMAIN=example.com -e IMAP_HOST=dovecot
_expect_count default_no_sieve domains/example.com.ini '^sieve_' 0

_reject domain_traversal DOMAIN      "../../etc"
_reject imap_host_quote  IMAP_HOST   'dovecot"; x = "y'
_reject smtp_port_range  SMTP_PORT   "70000"
_reject imap_secure_bad  IMAP_SECURE "STARTTLS"
_reject sieve_host_quote SIEVE_HOST  'dovecot"; x = "y'
_reject sieve_port_range SIEVE_PORT  "70000"
_reject sieve_secure_bad SIEVE_SECURE "STARTTLS"
_reject password_newline SNAPPYMAIL_ADMIN_PASSWORD $'pw\nadmin_login = "evil"'
_reject data_uid_text    SM_DATA_UID  "somebody"

# The owner of the data: the init never runs as root and changes no owner.
# The default uid 100 is the user of the image and of a fresh volume.
_new_volume
_init
if [[ "${INIT_OUT}" == *"SnappyMail plugin init done"* ]]; then
    _pass "default_uid_100_works"
else
    _fail "default_uid_100_works" "${INIT_OUT}"
fi

# A custom uid works with a matching user and a volume that belongs to it. The
# volume takes its owner from the directory of a test image built for that uid
# (tests/uid-owner/Dockerfile), mounted once as that unprivileged user.
_new_volume
if ! out=$(docker build -q -t "${UID_IMAGE}" tests/uid-owner 2>&1); then
    _fail "uid_image_builds" "${out}"
fi
PREPARED=$(docker run --rm --pull=never --network none -v "${VOLUME}:/app/data" \
    --entrypoint stat "${UID_IMAGE}" -c %u:%g /app/data 2>&1)
_init --user 1234 -e SM_DATA_UID=1234
OWNER_SEEN=$(docker run --rm --pull=never --network none -v "${VOLUME}:/app/data:ro" \
    --entrypoint stat "${INIT_IMAGE}" -c %u "${DEFAULT_DIR}/configs/application.ini" 2>&1)
if [[ "${INIT_OUT}" == *"SnappyMail plugin init done"* && "${OWNER_SEEN}" == "1234" ]]; then
    _pass "custom_uid_with_a_matching_user_and_volume_works"
else
    _fail "custom_uid_with_a_matching_user_and_volume_works" "volume owner after the preparation «${PREPARED}», file owner ${OWNER_SEEN}: ${INIT_OUT}"
fi

# The user is not SM_DATA_UID: stop, naming the variable and the running uid
_new_volume
_init -e SM_DATA_UID=1234
if [[ "${INIT_OUT}" == *"SM_DATA_UID is 1234, but this container runs as uid 100"* && "${INIT_OUT}" == *'user: "1234"'* ]]; then
    _pass "running_uid_differs_from_sm_data_uid_stops_with_the_fix"
else
    _fail "running_uid_differs_from_sm_data_uid_stops_with_the_fix" "${INIT_OUT}"
fi

# root never takes over
_new_volume
_init --user 0
if [[ "${INIT_OUT}" == *"SM_DATA_UID is 100, but this container runs as uid 0"* ]]; then
    _pass "root_is_refused"
else
    _fail "root_is_refused" "${INIT_OUT}"
fi

# SM_DATA_UID=0 together with a process of uid 0 would match: root is refused by
# name before anything is written. The container runs as root only to prove the
# refusal, it is removed by docker (--rm) when it ends, and the volume stays empty.
_new_volume
_init --user 0 -e SM_DATA_UID=0
INIT_STATUS=$?
WRITTEN=$(docker run --rm --pull=never --network none -v "${VOLUME}:/app/data:ro" \
    --entrypoint ls "${INIT_IMAGE}" -A /app/data 2>&1)
LIST_STATUS=$?
# an empty listing counts as «nothing written» only when the listing itself succeeded
if [[ ${INIT_STATUS} -ne 0 && ${LIST_STATUS} -eq 0 \
        && "${INIT_OUT}" == *"SM_DATA_UID is 0, which is root"* && "${INIT_OUT}" == *"running as root is refused"* \
        && "${INIT_OUT}" != *"init done"* && -z "${WRITTEN}" ]]; then
    _pass "sm_data_uid_zero_is_refused_before_any_write"
else
    _fail "sm_data_uid_zero_is_refused_before_any_write" "init exit ${INIT_STATUS}, listing exit ${LIST_STATUS}, volume holds «${WRITTEN}»: ${INIT_OUT}"
fi

# the user matches SM_DATA_UID, but the volume belongs to another uid: stop,
# naming the owner found and the one-time fix
_new_volume
_init --user 1234 -e SM_DATA_UID=1234
if [[ "${INIT_OUT}" == *"belongs to uid:gid 100:1000, but SM_DATA_UID is 1234"* && "${INIT_OUT}" == *"chown -R 1234:<gid>"* ]]; then
    _pass "data_of_another_owner_stops_with_the_fix"
else
    _fail "data_of_another_owner_stops_with_the_fix" "${INIT_OUT}"
fi

echo ""
echo "==> Environment contract results: ${PASS} passed, ${FAIL} failed"
if [[ ${FAIL} -gt 0 ]]; then
    echo "==> Failed checks: ${FAILED_NAMES[*]}"
    exit 1
fi
