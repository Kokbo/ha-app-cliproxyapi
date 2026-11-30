#!/usr/bin/env bash
# Starts the built app image the way Supervisor does and checks that:
#   - s6-overlay (s6-svscan) runs as PID 1 (config.yaml has `init: false`);
#   - CLIProxyAPI becomes healthy (/healthz and the Docker HEALTHCHECK);
#   - the first boot seeds config.yaml with a generated API key, keeps the
#     config private, and never writes the key to the log;
#   - the API rejects requests without a key and accepts the generated one;
#   - the ingress port only admits the Home Assistant ingress proxy;
#   - the API key survives recreating the container, as it does across
#     app updates;
#   - data from 8.1.8 and earlier, in Home Assistant's config folder
#     (/homeassistant, read-only), is copied into the app's folder once.
#
# Supervisor writes the app options to /data/options.json (this app has none,
# so it is `{}`), mounts the app's own config folder (`map: app_config`) at
# /config and Home Assistant's config folder (`homeassistant_config`,
# read-only) at /homeassistant.
#
# Usage: smoke-test.sh <image> [platform]
set -euo pipefail

readonly IMAGE="${1:?usage: smoke-test.sh <image> [platform]}"
readonly PLATFORM="${2:-}"
readonly NAME="cliproxyapi-smoke"
readonly API_PORT=18317
readonly INGRESS_PORT=17681
readonly HEALTH_TIMEOUT=240
readonly CONFIG_FILE=/config/cliproxyapi/config.yaml
readonly AUTH_DIR=/config/cliproxyapi/.cli-proxy-api

work="$(mktemp -d)"
mkdir -p "${work}/data" "${work}/config" "${work}/homeassistant"
echo '{}' > "${work}/data/options.json"

cleanup() {
    docker rm --force "${NAME}" > /dev/null 2>&1 || true
    # Files in the config folder are owned by root inside the container.
    docker run --rm --volume "${work}:/work" --entrypoint /bin/sh "${IMAGE}" \
        -c 'rm -rf /work/config /work/data /work/homeassistant' > /dev/null 2>&1 || true
    rm -rf "${work}"
}
trap cleanup EXIT

fail() {
    echo "::error::$*"
    echo "--- container log ---"
    docker logs "${NAME}" 2>&1 | tail -n 100 || true
    exit 1
}

start() {
    local platform_args=()
    if [[ -n "${PLATFORM}" ]]; then platform_args=(--platform "${PLATFORM}"); fi
    docker run --detach --name "${NAME}" "${platform_args[@]}" \
        --publish "127.0.0.1:${API_PORT}:8317" \
        --publish "127.0.0.1:${INGRESS_PORT}:7681" \
        --volume "${work}/data:/data" \
        --volume "${work}/config:/config" \
        --volume "${work}/homeassistant:/homeassistant:ro" \
        "${IMAGE}" > /dev/null
}

wait_healthy() {
    local deadline=$((SECONDS + HEALTH_TIMEOUT)) health=""
    while true; do
        if [[ "$(docker inspect --format '{{.State.Running}}' "${NAME}")" != "true" ]]; then
            fail "Container exited before becoming healthy"
        fi
        health="$(docker inspect --format '{{.State.Health.Status}}' "${NAME}")"
        if [[ "${health}" == "unhealthy" ]]; then
            docker inspect --format '{{json .State.Health}}' "${NAME}"
            fail "HEALTHCHECK reports unhealthy"
        fi
        if [[ "${health}" == "healthy" ]] &&
            curl --silent --fail --max-time 5 --output /dev/null "http://127.0.0.1:${API_PORT}/healthz"; then
            return 0
        fi
        if ((SECONDS > deadline)); then
            fail "Not healthy after ${HEALTH_TIMEOUT}s (health=${health})"
        fi
        sleep 2
    done
}

# The first entry under `api-keys:` in the runtime config.
read_key() {
    docker exec "${NAME}" cat "${CONFIG_FILE}" | awk '
        /^api-keys:/ { in_keys = 1; next }
        in_keys && /^[[:space:]]+-[[:space:]]/ { gsub(/^[[:space:]]+-[[:space:]]+|"/, ""); print; exit }
        in_keys && /^[^[:space:]#]/ { exit }
    '
}

# True if the container log contains $1. The log is read into a variable
# first: in `docker logs | grep -q` under pipefail, grep exits on the first
# match, docker logs dies of SIGPIPE, and the pipeline reports "not found".
log_has() {
    local log
    log="$(docker logs "${NAME}" 2>&1)"
    grep -qF -- "$1" <<< "${log}"
}

http_status() {
    curl --silent --max-time 10 --output /dev/null --write-out '%{http_code}' "$@"
}

echo "Starting ${IMAGE}${PLATFORM:+ (${PLATFORM})}"
start
wait_healthy
echo "Healthy after ${SECONDS}s"

# s6-overlay v3's /init execs into s6-svscan, which then stays PID 1. With
# Docker's init (`init: true`) PID 1 would be docker-init/tini instead.
pid1="$(docker exec "${NAME}" cat /proc/1/cmdline | tr '\0' ' ')"
if [[ "${pid1}" != */s6-svscan\ * ]]; then
    fail "PID 1 is '${pid1}', expected s6-overlay's s6-svscan"
fi
echo "PID 1 is s6-overlay: ${pid1}"

key="$(read_key)"
if ! [[ "${key}" =~ ^[0-9a-f]{72}$ ]]; then
    fail "config.yaml was not seeded with a generated API key"
fi
if docker exec "${NAME}" grep -qE 'your-api-key-[123]' "${CONFIG_FILE}"; then
    fail "config.yaml still lists an example API key"
fi
modes="$(docker exec "${NAME}" stat -c '%a' "${CONFIG_FILE}" "${AUTH_DIR}" | tr '\n' ' ')"
if [[ "${modes}" != "600 700 " ]]; then
    fail "Expected config.yaml 600 and auth dir 700, got: ${modes}"
fi
echo "Config seeded with a generated API key; permissions ${modes}"

if log_has "${key}"; then
    fail "The API key was written to the log"
fi
echo "API key not in the log"

status="$(http_status "http://127.0.0.1:${API_PORT}/v1/models")"
if [[ "${status}" != "401" ]]; then
    fail "/v1/models without a key returned ${status}, expected 401"
fi
status="$(http_status --header "Authorization: Bearer ${key}" "http://127.0.0.1:${API_PORT}/v1/models")"
if [[ "${status}" != "200" ]]; then
    fail "/v1/models with the generated key returned ${status}, expected 200"
fi
echo "API rejects requests without a key and accepts the generated one"

# Requests reach the container from the Docker bridge gateway, not from the
# ingress proxy (172.30.32.2), so nginx must refuse them.
status="$(http_status "http://127.0.0.1:${INGRESS_PORT}/")"
if [[ "${status}" != "403" ]]; then
    fail "Ingress port answered ${status} to a non-ingress client, expected 403"
fi
if ! docker exec "${NAME}" curl --silent --fail --max-time 5 --output /dev/null http://127.0.0.1:7682/; then
    fail "ttyd does not answer on 127.0.0.1:7682"
fi
echo "Ingress gate refuses non-ingress clients; ttyd answers on loopback"

echo "Recreating the container to check the API key persists"
docker rm --force "${NAME}" > /dev/null
start
wait_healthy
second_key="$(read_key)"
if [[ "${second_key}" != "${key}" ]]; then
    fail "API key changed after recreating the container"
fi
if log_has "seeding from example"; then
    fail "config.yaml was seeded again after recreating the container"
fi
status="$(http_status --header "Authorization: Bearer ${key}" "http://127.0.0.1:${API_PORT}/v1/models")"
if [[ "${status}" != "200" ]]; then
    fail "/v1/models with the persisted key returned ${status}, expected 200"
fi
echo "API key persisted"

echo "Checking that data from 8.1.8 and earlier is copied from Home Assistant's config folder"
readonly LEGACY_KEY=legacy-key-0123456789abcdef0123456789abcdef
docker rm --force "${NAME}" > /dev/null
# Root-owned files: prepare both folders from inside a throwaway container.
docker run --rm --volume "${work}:/work" --env "LEGACY_KEY=${LEGACY_KEY}" \
    --entrypoint /bin/sh "${IMAGE}" -c '
        set -e
        rm -rf /work/config && mkdir /work/config
        mkdir -p /work/homeassistant/cliproxyapi/.cli-proxy-api
        sed -e "s/your-api-key-1/${LEGACY_KEY}/" -e "/your-api-key-[23]/d" \
            /usr/share/cliproxyapi/config.example.yaml > /work/homeassistant/cliproxyapi/config.yaml
        echo "{}" > /work/homeassistant/cliproxyapi/.cli-proxy-api/smoke.json
    '
legacy_sums() {
    docker run --rm --volume "${work}/homeassistant:/ha:ro" --entrypoint /bin/sh "${IMAGE}" \
        -c 'find /ha -exec stat -c "%n %a %s" {} + | sort; find /ha -type f -exec sha256sum {} + | sort'
}
legacy_before="$(legacy_sums)"
start
wait_healthy
if [[ "$(read_key)" != "${LEGACY_KEY}" ]]; then
    fail "The legacy config.yaml was not copied into the app's folder"
fi
if ! docker exec "${NAME}" test -f "${AUTH_DIR}/smoke.json"; then
    fail "The legacy auth dir was not copied into the app's folder"
fi
if ! docker logs "${NAME}" 2>&1 | grep -qF "Copying the data from Home Assistant's config folder"; then
    fail "The copy was not logged"
fi
if docker logs "${NAME}" 2>&1 | grep -qF "${LEGACY_KEY}"; then
    fail "The copied API key was written to the log"
fi
if [[ "$(legacy_sums)" != "${legacy_before}" ]]; then
    fail "The legacy folder was changed"
fi
status="$(http_status --header "Authorization: Bearer ${LEGACY_KEY}" "http://127.0.0.1:${API_PORT}/v1/models")"
if [[ "${status}" != "200" ]]; then
    fail "/v1/models with the copied key returned ${status}, expected 200"
fi
docker rm --force "${NAME}" > /dev/null
start
wait_healthy
if docker logs "${NAME}" 2>&1 | grep -qF "Copying the data"; then
    fail "The legacy data was copied again on the next start"
fi
echo "Legacy data copied once, legacy folder unchanged, copied key works"
