#!/usr/bin/env bash
# Offline tests for update-changelog.sh and create-release.sh.
#
# Each case builds a scratch repo with a bare "origin" and a stub `gh` that
# answers the few API calls the scripts make from files. The remote's
# pre-receive hook can reject the first push to main, to exercise the retry
# on a fresh main.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
readonly CHANGELOG_SCRIPT="${here}/update-changelog.sh"
readonly RELEASE_SCRIPT="${here}/create-release.sh"
readonly AMD=4b43724a787d24f01fb09bde8e6b2374a42b167eb9a79208acd32b44977039b7
readonly ARM=fc0dd172ac19de782aadfea04cae08cc3079e7127ca786990184f2f408ee88b5
readonly AMD2=1111111111111111111111111111111111111111111111111111111111111111
readonly ARM2=2222222222222222222222222222222222222222222222222222222222222222

work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
fail=0

export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
# Keep LF on every platform; ignore the user's and the system's git config.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GITHUB_REPOSITORY=owner/app GH_TOKEN=dummy

# Stub gh. State lives in $GH_STATE:
#   pulls        output of commits/<sha>/pulls (PR number or empty)
#   files        output of pulls/<n>/files (one filename per line)
#   releases/<tag>  exists when that release exists
#   created      args of `gh release create`; notes copied to created-notes
mkdir -p "${work}/bin"
cat > "${work}/bin/gh" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
s="${GH_STATE:?}"
if [[ "$1" == api ]]; then
    shift
    [[ "$1" == --paginate ]] && shift
    case "$1" in
        repos/*/commits/*/pulls) cat "${s}/pulls" ;;
        repos/*/pulls/*/files) cat "${s}/files" ;;
        repos/*/releases/tags/*) [[ -e "${s}/releases/${1##*/}" ]] || { echo "Not Found" >&2; exit 1; } ;;
        *) echo "stub gh: unexpected api call $*" >&2; exit 2 ;;
    esac
elif [[ "$1 $2" == "release create" ]]; then
    printf '%s\n' "$@" > "${s}/created"
    while [[ $# -gt 0 ]]; do
        if [[ "$1" == --notes-file ]]; then cp "$2" "${s}/created-notes"; fi
        shift
    done
else
    echo "stub gh: unexpected call $*" >&2; exit 2
fi
STUB
chmod +x "${work}/bin/gh"
export PATH="${work}/bin:${PATH}"

# write_app DIR VERSION TAG AMD_SHA ARM_SHA
write_app() {
    mkdir -p "$1/cliproxyapi"
    printf 'name: CLIProxyAPI\n# renovate: datasource=github-releases depName=router-for-me/CLIProxyAPI\nversion: "%s"\nslug: cliproxyapi\narch:\n  - aarch64\n  - amd64\n' \
        "$2" > "$1/cliproxyapi/config.yaml"
    printf 'FROM base\nARG CLIPROXYAPI_AMD64=%s@sha256:%s\nARG CLIPROXYAPI_AARCH64=%s@sha256:%s\n' \
        "$3" "$4" "$3" "$5" > "$1/cliproxyapi/Dockerfile"
}

# setup NAME: origin with main at 8.1.8 (with changelog entry), a clone in
# $repo, gh state in $GH_STATE. Sets $repo, $origin.
setup() {
    local dir="${work}/$1"
    origin="${dir}/origin.git" repo="${dir}/repo"
    export GH_STATE="${dir}/gh"
    mkdir -p "${GH_STATE}/releases"
    : > "${GH_STATE}/pulls"
    : > "${GH_STATE}/files"
    git init --quiet --bare --initial-branch=main "${origin}"
    git clone --quiet "${origin}" "${repo}" 2> /dev/null
    write_app "${repo}" 8.1.8 v8.1.8 "${AMD}" "${ARM}"
    printf '# Changelog\n\n## 8.1.8\n\n- Ship v8.1.8.\n' > "${repo}/cliproxyapi/CHANGELOG.md"
    git -C "${repo}" add -A
    git -C "${repo}" commit --quiet -m "8.1.8"
    git -C "${repo}" push --quiet origin HEAD:main
}

# A Renovate-style commit on origin's main: bump to 8.1.9. Sets $bump_sha.
push_bump() {
    write_app "${repo}" 8.1.9 v8.1.9 "${AMD2}" "${ARM2}"
    git -C "${repo}" commit --quiet -am "Update CLIProxyAPI to v8.1.9 (#42)"
    git -C "${repo}" push --quiet origin HEAD:main
    bump_sha="$(git -C "${repo}" rev-parse HEAD)"
}

# Rejects the first push it sees, accepts the rest.
reject_first_push() {
    cat > "${origin}/hooks/pre-receive" <<'HOOK'
#!/usr/bin/env bash
marker="$(dirname "$0")/rejected-once"
if [[ ! -e "${marker}" ]]; then
    touch "${marker}"
    echo "hook: rejecting the first push" >&2
    exit 1
fi
HOOK
    chmod +x "${origin}/hooks/pre-receive"
}

run_changelog() {
    (cd "${repo}" && COMMIT_SHA="$1" bash "${CHANGELOG_SCRIPT}") > "${work}/log" 2>&1
}

origin_changelog() {
    git -C "${origin}" show main:cliproxyapi/CHANGELOG.md
}

ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; sed 's/^/    /' "${work}/log"; fail=1; }

# --- update-changelog.sh ------------------------------------------------------

setup renovate-bump
push_bump
echo 42 > "${GH_STATE}/pulls"
printf 'cliproxyapi/Dockerfile\ncliproxyapi/config.yaml\n' > "${GH_STATE}/files"
# main moves after the merge: an unrelated commit lands first.
echo "x" > "${repo}/other.txt"
git -C "${repo}" add other.txt
git -C "${repo}" commit --quiet -m "Unrelated"
git -C "${repo}" push --quiet origin HEAD:main
git -C "${repo}" reset --quiet --hard "${bump_sha}"
reject_first_push
if run_changelog "${bump_sha}" &&
    grep -q "Push rejected (attempt 1/3)" "${work}/log" &&
    origin_changelog | grep -qxF "## 8.1.9" &&
    origin_changelog | grep -qxF -- "- Update CLIProxyAPI to [v8.1.9](https://github.com/router-for-me/CLIProxyAPI/releases/tag/v8.1.9) ([changes since v8.1.8](https://github.com/router-for-me/CLIProxyAPI/compare/v8.1.8...v8.1.9)) ([#42](https://github.com/owner/app/pull/42))." &&
    [[ "$(origin_changelog | grep -n '^## ' | head -n1)" == *"## 8.1.9" ]] &&
    git -C "${origin}" show main:other.txt > /dev/null &&
    [[ "$(git -C "${origin}" log -1 --format=%s main)" == "Add changelog entry for 8.1.9" ]]; then
    ok "renovate bump: entry added on top, pushed after a rejected push, on the moved main"
else
    bad "renovate bump"
fi

# Running again finds the entry and does nothing.
before="$(git -C "${origin}" rev-parse main)"
if run_changelog "${bump_sha}" && grep -q "already has an entry" "${work}/log" &&
    [[ "$(git -C "${origin}" rev-parse main)" == "${before}" ]]; then
    ok "rerun: entry exists, nothing pushed"
else
    bad "rerun"
fi

setup not-renovate
push_bump
: > "${GH_STATE}/pulls"
if run_changelog "${bump_sha}" && grep -q "not from a Renovate PR" "${work}/log" &&
    [[ "$(git -C "${origin}" rev-parse main)" == "${bump_sha}" ]]; then
    ok "not a Renovate PR: nothing pushed"
else
    bad "not a Renovate PR"
fi

setup pr-edited-changelog
push_bump
echo 42 > "${GH_STATE}/pulls"
printf 'cliproxyapi/CHANGELOG.md\ncliproxyapi/config.yaml\n' > "${GH_STATE}/files"
if run_changelog "${bump_sha}" && grep -q "already edited" "${work}/log" &&
    [[ "$(git -C "${origin}" rev-parse main)" == "${bump_sha}" ]]; then
    ok "PR edited CHANGELOG.md: nothing pushed"
else
    bad "PR edited CHANGELOG.md"
fi

setup no-version-change
echo "# base image bump" >> "${repo}/cliproxyapi/Dockerfile"
git -C "${repo}" commit --quiet -am "Update base image"
git -C "${repo}" push --quiet origin HEAD:main
sha="$(git -C "${repo}" rev-parse HEAD)"
echo 43 > "${GH_STATE}/pulls"
echo cliproxyapi/Dockerfile > "${GH_STATE}/files"
if run_changelog "${sha}" && grep -q "did not change the app version" "${work}/log" &&
    [[ "$(git -C "${origin}" rev-parse main)" == "${sha}" ]]; then
    ok "Renovate PR without a version change: nothing pushed"
else
    bad "Renovate PR without a version change"
fi

setup always-rejected
push_bump
echo 42 > "${GH_STATE}/pulls"
echo cliproxyapi/config.yaml > "${GH_STATE}/files"
printf '#!/usr/bin/env bash\nexit 1\n' > "${origin}/hooks/pre-receive"
chmod +x "${origin}/hooks/pre-receive"
if ! run_changelog "${bump_sha}" && grep -q "after 3 attempts" "${work}/log"; then
    ok "push always rejected: fails after 3 attempts"
else
    bad "push always rejected"
fi

# --- create-release.sh ---------------------------------------------------------

run_release() {
    (cd "${repo}" && git fetch --quiet origin && git checkout --quiet --detach origin/main &&
        TARGET="$1" bash "${RELEASE_SCRIPT}") > "${work}/log" 2>&1
}

setup release
push_bump
# The changelog entry lands after the bump commit, like update-changelog.sh.
sed -i 's/^## 8.1.8$/## 8.1.9\n\n- Update CLIProxyAPI to v8.1.9.\n\n## 8.1.8/' "${repo}/cliproxyapi/CHANGELOG.md"
git -C "${repo}" commit --quiet -am "Add changelog entry for 8.1.9"
git -C "${repo}" push --quiet origin HEAD:main
if run_release "${bump_sha}" &&
    grep -qxF "v8.1.9" "${GH_STATE}/created" &&
    grep -qxF "${bump_sha}" "${GH_STATE}/created" &&
    grep -qxF -- "--latest" "${GH_STATE}/created" &&
    grep -qxF -- "- Update CLIProxyAPI to v8.1.9." "${GH_STATE}/created-notes" &&
    ! grep -qF "8.1.8" <(grep -v "^Ships" "${GH_STATE}/created-notes") &&
    grep -qF "Ships CLIProxyAPI v8.1.9. Upstream release notes: https://github.com/router-for-me/CLIProxyAPI/releases/tag/v8.1.9" "${GH_STATE}/created-notes"; then
    ok "release: v8.1.9 on the bump commit, notes from the entry, marked latest"
else
    bad "release"
fi

rm -f "${GH_STATE}/created"
touch "${GH_STATE}/releases/v8.1.9"
if run_release "${bump_sha}" && grep -q "Release v8.1.9 already exists" "${work}/log" &&
    [[ ! -e "${GH_STATE}/created" ]]; then
    ok "release exists: nothing created"
else
    bad "release exists"
fi

rm -f "${GH_STATE}/releases/v8.1.9"
git -C "${repo}" tag v8.1.9 "${bump_sha}"
git -C "${repo}" push --quiet origin v8.1.9
if run_release HEAD && grep -q "Tag v8.1.9 already exists" "${work}/log" &&
    [[ ! -e "${GH_STATE}/created" ]]; then
    ok "tag exists: nothing created"
else
    bad "tag exists"
fi

# A hand bump without a changelog entry still gets a release, with a warning.
setup release-no-entry
push_bump
if run_release HEAD && grep -qxF "v8.1.9" "${GH_STATE}/created" &&
    grep -q "No changelog entry for 8.1.9" "${work}/log" &&
    grep -qxF "No changelog entry for this version." "${GH_STATE}/created-notes"; then
    ok "no changelog entry: release created with a placeholder and a warning"
else
    bad "no changelog entry"
fi

exit "${fail}"
