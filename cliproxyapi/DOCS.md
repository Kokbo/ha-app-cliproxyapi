# Home Assistant App: CLIProxyAPI

A Home Assistant app (called an app before Home Assistant 2026.2) that wraps
[router-for-me/CLIProxyAPI](https://github.com/router-for-me/CLIProxyAPI),
exposing your Claude Code, Codex, Gemini, Grok/xAI, and other OAuth providers
as an OpenAI- and Claude-compatible HTTP API on `http://<ha-ip>:8317`.

Tested target: Home Assistant Yellow (CM4, aarch64). Also builds for `amd64`.
`armv7` was dropped in 0.3.4: Home Assistant no longer supports it.

## What this app does

CLIProxyAPI lets local clients (Open WebUI, Cline, Continue, LibreChat, custom
scripts, etc.) talk to your Claude Code / Codex / Gemini / Antigravity / xAI
OAuth sessions through standard OpenAI- or Anthropic-shaped HTTP endpoints. The
app runs the server alongside Home Assistant, persisting OAuth tokens and
config in the app's own config folder, which the app sees as
`/config/cliproxyapi/`.

### Where the data lives

The app keeps its data in its own config folder. On the host that is
`<id>_cliproxyapi/cliproxyapi/` in the app configs folder, which the SSH and
Samba apps show as `/addon_configs/` (or `/app_configs/` in versions that use
the Supervisor 2026.07 folder names); `<id>` depends on the repository. The
folder is part of the app's backups.

Up to app version 8.1.8 the data lived in Home Assistant's own config folder,
in `cliproxyapi/`. The first start of 8.1.8-1 copies it into the app's folder
and logs that it did; your keys, tokens and settings carry over. The old
folder is left in place: delete `cliproxyapi/` from Home Assistant's config
folder once everything works, because it still holds copies of your API keys
and OAuth tokens. 8.1.8-1 still mounts Home Assistant's config folder
read-only for this copy; a later release drops that mount.

There are two ways to log in to providers, neither needing SSH, Samba or a
local CLIProxyAPI install:

- **Web management panel (recommended)** — upstream's browser UI at
  `http://<ha-ip>:8317/management.html`. Click a provider, sign in, done.
- **Web terminal (fallback)** — a `ttyd` shell behind HA ingress
  (**Open Web UI**) with `*-login` helpers. Needed for Gemini, and handy for
  `edit-config` and troubleshooting.

## Installation

1. In Home Assistant, **Settings → Apps → App store**, three-dot menu →
   **Repositories**. Add `https://github.com/Kokbo/ha-app-cliproxyapi`, or
   copy the parent directory into the local apps folder (`/addons/`, or
   `/local_apps/` in newer SSH and Samba apps) and use **Check for updates**.
2. Open **CLIProxyAPI** and click **Install**. Home Assistant builds the app
   on your device: it downloads upstream's release build of CLIProxyAPI for
   your architecture and checks it against a pinned SHA-256.
3. Start the app. On first boot it creates `/config/cliproxyapi/` with a
   default config (including one randomly generated API key) and an empty
   auth dir.

The app version is the CLIProxyAPI release it ships: app `8.1.8` runs
CLIProxyAPI `v8.1.8`. A change to the app alone gets a suffix, such as
`8.1.8-1`.

## First-time setup

### 1. Enable the web management panel (once)

1. With the app running, click **Open Web UI** and run `edit-config`.
2. Under `remote-management:` set:
   ```yaml
   remote-management:
     allow-remote: true
     secret-key: "a-long-random-password"
   ```
   The plaintext key is hashed in place on the next start. Keep your own copy.
3. Save, exit, and run `restart-api`. The app log now shows
   `Web panel: http://<ha-ip>:8317/management.html`.

### 2. Log in to your providers

1. Open `http://<ha-ip>:8317/management.html` and log in with the management
   `secret-key`. If it asks for the server address, use `http://<ha-ip>:8317`.
2. Go to the OAuth login section and pick a provider (Claude, Codex,
   Antigravity, Kimi, xAI, ...). Sign in on the page that opens.
3. If the provider finishes on a `localhost` URL that fails to load, that is
   expected: copy the full URL from the browser's address bar and paste it
   into the panel's callback field. No port forwarding needed.
4. The new credential appears under the panel's auth files. CLIProxyAPI picks
   it up automatically — no restart needed.

Gemini CLI login isn't offered in the panel; use `gemini-login` in the
terminal (see below).

### 3. Get the API key for your clients

In the terminal run `edit-config` and copy the key under `api-keys:`
(generated on first boot). Add more keys or replace it with your own long,
random secret if you like, then `restart-api`.

## Alternative: log in via the web terminal

1. With the app running, click **Open Web UI**. A terminal opens in your
   browser, authenticated via HA ingress. A banner lists the available
   commands.

2. Run the login command for the provider you want:

   | Command             | Provider / flow                                  |
   |---------------------|--------------------------------------------------|
   | `claude-login`      | Claude (Anthropic) — paste-back code, no callback|
   | `codex-login`       | Codex — **device code flow** (recommended)       |
   | `codex-oauth-login` | Codex — OAuth web flow (needs reachable callback)|
   | `gemini-login`      | Google / Gemini — OAuth (see Gemini caveat)      |
   | `antigravity-login` | Antigravity (Google) — OAuth                     |
   | `kimi-login`        | Kimi (Moonshot) — OAuth                          |
   | `xai-login`         | xAI / Grok — OAuth                               |

3. The CLI prints a URL. Open it on any device with a browser, sign in,
   complete the consent prompt, then either copy the displayed code back into
   the terminal (Claude, device-code flows) or wait for the callback
   (OAuth-callback flows — see Gemini caveat below).

4. `list-auths` should now show `*.json` files in
   `/config/cliproxyapi/.cli-proxy-api/`.

5. `restart-api`. The CLIProxyAPI service bounces and picks up the new tokens
   and config. The API is now live on `http://<ha-ip>:8317`.

### Gemini OAuth caveat

`gemini-login` (Google OAuth) wants to redirect back to a `localhost:<port>`
URL on the machine that opened the browser. If you run it from the HA
terminal, that callback will hit the app container — not your laptop — and
likely fail. Two workarounds:

- **SSH local-forward** the callback port from your workstation to the app
  before clicking the OAuth URL, e.g.
  `ssh -L 8085:127.0.0.1:8085 <ha-host>`. Use
  `--oauth-callback-port 8085` if you need to pin the port.
- **Do the auth on a workstation**, then copy the resulting
  `~/.cli-proxy-api/*.json` files into `cliproxyapi/.cli-proxy-api/` in the
  app's config folder (see [Where the data lives](#where-the-data-lives)),
  using the SSH or Samba app.

`codex-oauth-login` has the same problem; prefer `codex-login` (device code
flow) or the web panel, neither of which needs a callback.

## Configuration

Runtime config lives at `/config/cliproxyapi/config.yaml`. The example seeded
on first boot has only the obvious fields enabled; everything else is
commented out. The fields you almost certainly need to touch:

- **`api-keys`** — long, random secrets. Clients send one of these as
  `Authorization: Bearer <key>` (OpenAI-shaped) or `x-api-key: <key>`
  (Anthropic-shaped). **Never leave `your-api-key-1/2/3` in this list:**
  CLIProxyAPI then disables every proxy endpoint (HTTP 403, logged as
  `unsafe example API key configured`), which clients such as Open WebUI
  report as a network error. The app logs an error at startup if it
  finds them.
- **`auth-dir`** — already preset to `/config/cliproxyapi/.cli-proxy-api`.
  Leave it alone unless you have a reason.

Optional sections (Gemini/Codex/Claude/Vertex API keys, OpenAI compatibility
providers, payload rewriting, model aliases, etc.) are all commented out in
the example. Uncomment and fill in only what you need, then `restart-api`.

## Usage

Point any OpenAI- or Anthropic-compatible client at the app:

- Base URL: `http://<home-assistant-ip>:8317`
- OpenAI-style endpoints: `/v1/chat/completions`, `/v1/models`, ...
- Anthropic-style endpoints: `/v1/messages`, ...
- Auth: bearer token / `x-api-key` set to one of your `api-keys`.

Smoke test from any LAN client:

```
curl -H "Authorization: Bearer <your-api-key>" \
     http://<ha-ip>:8317/v1/models
```

Known-good clients: Open WebUI, Cline (VS Code), Continue, LibreChat, plain
`curl` / SDK calls.

## Token refresh and maintenance

OAuth tokens expire; CLIProxyAPI refreshes them silently while their refresh
tokens remain valid. If a refresh token is revoked or expires you'll see auth
errors in the app log. To recover:

- **Web panel:** log in to the provider again from the OAuth login section
  (no restart needed), or
- **Terminal:** **Open Web UI**, re-run the relevant `*-login` command, then
  `restart-api`.

The app's backups include its config folder; keep them — losing the auth
directory means re-doing the OAuth dance for every provider.

## Security notes

- The web terminal is a root shell with access to your OAuth tokens. It is
  only reachable through Home Assistant ingress: ttyd listens on loopback and
  an nginx gate on the ingress port admits only the HA ingress proxy
  (`172.30.32.2`), so other apps on the internal network can't reach it.
- The app only writes to its own config folder. Up to 8.1.8 it had read-write
  access to Home Assistant's whole config folder (including `secrets.yaml`);
  8.1.8-1 has read-only access, only to copy the old data, and a later
  release removes it.
- The auth dir is `chmod 700` and `config.yaml` is `chmod 600` on every boot.
- Port 8317 is exposed on your LAN and protected only by `api-keys`; don't
  forward it to the internet.
- With `allow-remote: true` the management API and panel on 8317 are also
  reachable from your LAN, guarded by the management `secret-key` (full admin
  rights, including your credentials). Use a long random key; upstream bans
  an IP for 30 minutes after repeated wrong keys. If you only log in rarely,
  you can set `allow-remote: false` again afterwards.
- The panel page itself is downloaded from GitHub
  (`panel-github-repository`) on first use and auto-updated; set
  `remote-management.disable-control-panel: true` to turn it off entirely.

## Updating CLIProxyAPI

Home Assistant offers an update whenever `version` in
[config.yaml](config.yaml) changes; updating rebuilds the app on your device.
The app version is the CLIProxyAPI release it ships, so an update to
CLIProxyAPI `v8.1.9` shows up as app `8.1.9`. Its entry in
[CHANGELOG.md](CHANGELOG.md), shown in the update dialog, links upstream's
release notes.

### How new releases arrive

The [Dockerfile](Dockerfile) pins upstream's `linux_<arch>_no-plugin` release
tarball for each architecture as `<tag>@sha256:<checksum>`. Upstream's GitHub
releases can be edited after publishing, so the checksum makes the build fail
rather than install a re-uploaded file.

[Renovate](https://docs.renovatebot.com/) ([renovate.json](../renovate.json))
watches upstream's releases:

1. Once a release is **three days old**, Renovate opens one PR that updates
   both pins and `version` together. Upstream often releases several times a
   week; Renovate takes the newest release that has waited three days.
2. CI checks that `version` and both pins name the same release
   ([check-version.sh](../.github/scripts/check-version.sh)), then builds the
   app for aarch64 and amd64 and starts it the way Supervisor does
   ([smoke-test.sh](../.github/scripts/smoke-test.sh)): it must become
   healthy, generate and keep its API key without logging it, serve the API
   only with that key, and keep the web terminal reachable only through
   ingress.
3. **Patch releases** (`8.1.8` → `8.1.9`) merge automatically once CI passes.
   Minor and major releases wait for a maintainer to review and merge them.
4. After the merge, a workflow
   ([release.yaml](../.github/workflows/release.yaml)) adds the CHANGELOG
   entry and publishes a GitHub release tagged `v<version>`.

If CI fails, the PR stays open and nothing reaches your device.

### Other dependencies

Renovate also keeps the Home Assistant base image, the Dockerfile syntax and
the GitHub Actions current (weekly, three days after their release). Patch and
digest updates merge on their own once CI passes. They don't change `version`,
so they reach your device with the next app version.

The built image is scanned daily with Trivy
([image-scan.yaml](../.github/workflows/image-scan.yaml)) for known
vulnerabilities in its Alpine packages and in the Go modules compiled into
CLIProxyAPI. Findings with a fix available show up under **Security → Code
scanning**; they don't fail any build.

The workflows themselves are checked with
[zizmor](https://docs.zizmor.sh/) ([zizmor.yaml](../.github/workflows/zizmor.yaml))
and actionlint, and the Dockerfile with hadolint (both in CI). Every action is
pinned to a commit SHA; Renovate keeps the pins current.

### By hand

To ship a release before Renovate does, change both `ARG CLIPROXYAPI_*` lines
in the Dockerfile to the new tag and the SHA-256 of
`CLIProxyAPI_<version>_linux_<arch>_no-plugin.tar.gz` (listed in the release's
`checksums.txt`), set `version` in config.yaml to the version without the `v`,
and add a CHANGELOG entry. For a change to the app alone, add or raise the
suffix (`8.1.8-1`). CI rejects a version that doesn't match the pins; the
release workflow tags and publishes it after the merge.
