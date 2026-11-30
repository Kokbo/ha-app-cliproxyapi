#!/usr/bin/env bash
# Publishes a GitHub release for an app version, tagged v<version> on the
# commit that set it, unless that tag or release already exists.
#
# The version is read from config.yaml at TARGET (default HEAD). The notes
# are that version's CHANGELOG.md entry from the checked-out tree (the newest
# main, which includes an entry update-changelog.sh just pushed) plus a link
# to the CLIProxyAPI release the app ships. Home Assistant does not use
# releases; they give watchers a notification and every app version a fixed
# tag.
#
# Required environment: GITHUB_REPOSITORY, GH_TOKEN (for gh).
# Optional: TARGET (commit, default HEAD), APP_DIR (default cliproxyapi),
# UPSTREAM_REPO (default router-for-me/CLIProxyAPI), REMOTE (default origin),
# DRY_RUN (default false).
set -euo pipefail

readonly APP_DIR="${APP_DIR:-cliproxyapi}"
readonly UPSTREAM_REPO="${UPSTREAM_REPO:-router-for-me/CLIProxyAPI}"
readonly REMOTE="${REMOTE:-origin}"
readonly DRY_RUN="${DRY_RUN:-false}"
readonly CONFIG="${APP_DIR}/config.yaml"
readonly CHANGELOG="${APP_DIR}/CHANGELOG.md"
readonly DOCKERFILE="${APP_DIR}/Dockerfile"

: "${GITHUB_REPOSITORY:?}"

target="$(git rev-parse --verify "${TARGET:-HEAD}^{commit}")"
readonly target

version="$(git show "${target}:${CONFIG}" | sed -nE 's/^version: "?([^"[:space:]]+)"?$/\1/p')"
if [[ -z "${version}" ]]; then
    echo "::error file=${CONFIG}::No version found at ${target}"
    exit 1
fi
readonly tag="v${version}"

if [[ -n "$(git ls-remote --tags "${REMOTE}" "refs/tags/${tag}")" ]]; then
    echo "Tag ${tag} already exists; nothing to do"
    exit 0
fi
if gh api "repos/${GITHUB_REPOSITORY}/releases/tags/${tag}" --silent > /dev/null 2>&1; then
    echo "Release ${tag} already exists; nothing to do"
    exit 0
fi

upstream_tag="$(git show "${target}:${DOCKERFILE}" |
    sed -nE 's/^ARG CLIPROXYAPI_[A-Z0-9]+=(v[^@[:space:]]+)@.*/\1/p' | head -n1)"

# The changelog section for this version: from its "## " heading up to, but
# not including, the next one, without leading blank lines.
entry="$(awk -v heading="## ${version}" '
    $0 == heading { found = 1; next }
    found && /^## / { exit }
    found { print }
' "${CHANGELOG}" | sed -e '/./,$!d')"

notes="$(mktemp)"
trap 'rm -f "${notes}"' EXIT
{
    if [[ -n "${entry}" ]]; then
        printf '%s\n' "${entry}"
    else
        echo "::warning file=${CHANGELOG}::No changelog entry for ${version}" >&2
        echo "No changelog entry for this version."
    fi
    if [[ -n "${upstream_tag}" ]]; then
        printf '\nShips CLIProxyAPI %s. Upstream release notes: https://github.com/%s/releases/tag/%s\n' \
            "${upstream_tag}" "${UPSTREAM_REPO}" "${upstream_tag}"
    fi
} > "${notes}"

echo "Creating release ${tag} on ${target}"
cat "${notes}"
if [[ "${DRY_RUN}" == "true" ]]; then
    echo "DRY_RUN=true; not creating the release"
    exit 0
fi

gh release create "${tag}" \
    --repo "${GITHUB_REPOSITORY}" \
    --target "${target}" \
    --title "${version}" \
    --notes-file "${notes}" \
    --latest
