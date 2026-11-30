#!/usr/bin/env bash
# Adds a CHANGELOG.md entry after a Renovate PR that changed the app version
# has merged, so the Home Assistant update dialog shows what changed.
#
# Runs on pushes to main (release.yaml). The PR is found through the commit,
# so a Renovate PR merged by hand counts too. Nothing happens when:
#   - the commit does not come from a renovate/* branch;
#   - the commit did not change `version` in config.yaml;
#   - the PR already edited CHANGELOG.md, or the entry already exists.
#
# The entry is committed on the newest main and pushed with the workflow's
# GITHUB_TOKEN. If the push is rejected (main moved), it is redone on the new
# main, up to MAX_ATTEMPTS times.
#
# Required environment: GITHUB_REPOSITORY, COMMIT_SHA, GH_TOKEN (for gh).
# Optional: APP_DIR (default cliproxyapi), UPSTREAM_REPO (default
# router-for-me/CLIProxyAPI), REMOTE (default origin), PUSH (default true).
set -euo pipefail

readonly APP_DIR="${APP_DIR:-cliproxyapi}"
readonly UPSTREAM_REPO="${UPSTREAM_REPO:-router-for-me/CLIProxyAPI}"
readonly REMOTE="${REMOTE:-origin}"
readonly PUSH="${PUSH:-true}"
readonly CONFIG="${APP_DIR}/config.yaml"
readonly CHANGELOG="${APP_DIR}/CHANGELOG.md"
readonly DOCKERFILE="${APP_DIR}/Dockerfile"
readonly MAX_ATTEMPTS=3

: "${GITHUB_REPOSITORY:?}" "${COMMIT_SHA:?}"

read_version() {
    sed -nE 's/^version: "?([^"[:space:]]+)"?$/\1/p'
}

# The CLIProxyAPI tag pinned in a Dockerfile (all arches pin the same one;
# check-version.sh enforces that).
read_upstream_tag() {
    sed -nE 's/^ARG CLIPROXYAPI_[A-Z0-9]+=(v[^@[:space:]]+)@.*/\1/p' | head -n1
}

pr_number="$(gh api "repos/${GITHUB_REPOSITORY}/commits/${COMMIT_SHA}/pulls" \
    --jq '[.[] | select(.head.ref | startswith("renovate/"))][0].number // empty')"
if [[ -z "${pr_number}" ]]; then
    echo "Commit ${COMMIT_SHA} is not from a Renovate PR; nothing to do"
    exit 0
fi
echo "Commit ${COMMIT_SHA} comes from Renovate PR #${pr_number}"

pr_files="$(gh api --paginate "repos/${GITHUB_REPOSITORY}/pulls/${pr_number}/files" --jq '.[].filename')"
if grep -qxF "${CHANGELOG}" <<< "${pr_files}"; then
    echo "PR #${pr_number} already edited ${CHANGELOG}; nothing to do"
    exit 0
fi

new_version="$(git show "${COMMIT_SHA}:${CONFIG}" | read_version)"
old_version="$(git show "${COMMIT_SHA}^:${CONFIG}" | read_version)"
if [[ -z "${new_version}" || "${new_version}" == "${old_version}" ]]; then
    echo "PR #${pr_number} did not change the app version; nothing to do"
    exit 0
fi
echo "App version changed from ${old_version} to ${new_version}"

new_tag="$(git show "${COMMIT_SHA}:${DOCKERFILE}" | read_upstream_tag)"
old_tag="$(git show "${COMMIT_SHA}^:${DOCKERFILE}" | read_upstream_tag)"
if [[ -z "${new_tag}" ]]; then
    echo "::error file=${DOCKERFILE}::No CLIProxyAPI pin found at ${COMMIT_SHA}"
    exit 1
fi

readonly upstream_url="https://github.com/${UPSTREAM_REPO}"
readonly pr_url="https://github.com/${GITHUB_REPOSITORY}/pull/${pr_number}"
entry_line="- Update CLIProxyAPI to [${new_tag}](${upstream_url}/releases/tag/${new_tag})"
if [[ -n "${old_tag}" && "${old_tag}" != "${new_tag}" ]]; then
    entry_line+=" ([changes since ${old_tag}](${upstream_url}/compare/${old_tag}...${new_tag}))"
fi
entry_line+=" ([#${pr_number}](${pr_url}))."
readonly entry_line

has_entry() {
    grep -qE "^## ${1//./\\.}([[:space:]]|$)" "${CHANGELOG}"
}

# Inserts the entry before the first existing "## " heading and commits it.
add_entry() {
    local entry="## ${new_version}"$'\n\n'"${entry_line}"
    awk -v entry="${entry}" '
        !done && /^## / { print entry; print ""; done = 1 }
        { print }
        END { if (!done) { print ""; print entry } }
    ' "${CHANGELOG}" > "${CHANGELOG}.new"
    mv "${CHANGELOG}.new" "${CHANGELOG}"
    git add "${CHANGELOG}"
    git commit --quiet --message "Add changelog entry for ${new_version}" \
        --message "Follows Renovate PR #${pr_number}."
}

git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"

for ((attempt = 1; attempt <= MAX_ATTEMPTS; attempt++)); do
    # Work on the newest main so the push is a fast-forward.
    git fetch --quiet "${REMOTE}" main
    git checkout --quiet --detach FETCH_HEAD
    if has_entry "${new_version}"; then
        echo "Changelog already has an entry for ${new_version}; nothing to do"
        exit 0
    fi
    add_entry
    if [[ "${PUSH}" != "true" ]]; then
        echo "PUSH=${PUSH}; not pushing"
        git --no-pager show --stat HEAD
        exit 0
    fi
    if git push --quiet "${REMOTE}" HEAD:refs/heads/main; then
        echo "Pushed changelog entry for ${new_version}"
        exit 0
    fi
    echo "Push rejected (attempt ${attempt}/${MAX_ATTEMPTS}); retrying on the newest main"
done

echo "::error::Could not push the changelog entry after ${MAX_ATTEMPTS} attempts"
exit 1
