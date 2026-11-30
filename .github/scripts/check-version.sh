#!/usr/bin/env bash
# Fails unless the app version in config.yaml matches the CLIProxyAPI release
# pinned in the Dockerfile, and every arch is pinned to that same release by
# SHA-256. An app-only release may add a suffix: 8.1.8-1.
#
# Renovate updates the pins and the version in one PR, but the version comes
# from a different datasource; this check keeps a half-updated PR from
# merging.
#
# Usage: check-version.sh [app dir] (default: cliproxyapi)
set -euo pipefail

readonly APP_DIR="${1:-cliproxyapi}"
readonly DOCKERFILE="${APP_DIR}/Dockerfile"
readonly CONFIG="${APP_DIR}/config.yaml"
readonly CHANGELOG="${APP_DIR}/CHANGELOG.md"

fail() {
    echo "::error file=$1::$2"
    exit 1
}

app_version="$(sed -nE 's/^version: "?([^"[:space:]]+)"?$/\1/p' "${CONFIG}")"
[[ -n "${app_version}" ]] || fail "${CONFIG}" "No version found"

# Arches from config.yaml's `arch:` list.
mapfile -t arches < <(awk '
    /^arch:/ { in_arch = 1; next }
    in_arch && /^[[:space:]]+-[[:space:]]/ { sub(/^[[:space:]]+-[[:space:]]+/, ""); gsub(/["'\'']/, ""); print; next }
    in_arch { exit }
' "${CONFIG}")
[[ "${#arches[@]}" -gt 0 ]] || fail "${CONFIG}" "Empty or missing arch list"

upstream=""
for arch in "${arches[@]}"; do
    var="CLIPROXYAPI_${arch^^}"
    pin="$(sed -nE "s/^ARG ${var}=(.*)$/\1/p" "${DOCKERFILE}")"
    [[ -n "${pin}" ]] || fail "${DOCKERFILE}" "No 'ARG ${var}=' pin for arch ${arch}"
    if ! [[ "${pin}" =~ ^v([0-9]+\.[0-9]+\.[0-9]+)@sha256:[0-9a-f]{64}$ ]]; then
        fail "${DOCKERFILE}" "${var}=${pin} is not pinned as v<X.Y.Z>@sha256:<64 hex>"
    fi
    tag="${BASH_REMATCH[1]}"
    if [[ -z "${upstream}" ]]; then
        upstream="${tag}"
    elif [[ "${tag}" != "${upstream}" ]]; then
        fail "${DOCKERFILE}" "Arches pin different releases: ${upstream} and ${tag} (${var})"
    fi
    echo "${arch}: CLIProxyAPI v${tag}"
done

# Every pin in the Dockerfile must belong to an arch in config.yaml.
pins="$(grep -cE '^ARG CLIPROXYAPI_[A-Z0-9]+=' "${DOCKERFILE}")"
[[ "${pins}" -eq "${#arches[@]}" ]] ||
    fail "${DOCKERFILE}" "${pins} CLIPROXYAPI_* pins for ${#arches[@]} arches in ${CONFIG}"

if [[ "${app_version}" == "${upstream}" || "${app_version}" =~ ^${upstream//./\\.}-[0-9]+$ ]]; then
    echo "App version ${app_version} matches CLIProxyAPI v${upstream}"
else
    fail "${CONFIG}" "App version ${app_version} does not match CLIProxyAPI v${upstream}"
fi

if ! grep -qE "^## ${app_version//./\\.}([[:space:]]|$)" "${CHANGELOG}"; then
    echo "::warning file=${CHANGELOG}::No changelog entry for ${app_version} yet"
fi
