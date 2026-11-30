# Home Assistant App Repository: CLIProxyAPI

[![CI][ci-badge]][ci-url]
[![App version][version-badge]](cliproxyapi/CHANGELOG.md)
![Supports aarch64 Architecture][aarch64-shield]
![Supports amd64 Architecture][amd64-shield]

[![Open your Home Assistant instance and show the add app repository dialog with a specific repository URL pre-filled.](https://my.home-assistant.io/badges/supervisor_add_addon_repository.svg)](https://my.home-assistant.io/redirect/supervisor_add_addon_repository/?repository_url=https%3A%2F%2Fgithub.com%2FKokbo%2Fha-app-cliproxyapi)

A single-app Home Assistant repository that builds and runs
[router-for-me/CLIProxyAPI](https://github.com/router-for-me/CLIProxyAPI)
as a Home Assistant app (called an add-on before Home Assistant 2026.2): an
OpenAI- and Claude-compatible HTTP proxy fronted by your
Claude Code, Codex, Gemini, Grok/xAI, and other OAuth subscriptions.

## Apps in this repository

- **[CLIProxyAPI](cliproxyapi/)** — the proxy server. See
  [cliproxyapi/DOCS.md](cliproxyapi/DOCS.md) for install and OAuth setup.

## Installation

### As a remote repository (recommended)

1. Click the button above, or in Home Assistant go to **Settings → Apps → App
   store**, three-dot menu → **Repositories**.
2. Add `https://github.com/Kokbo/ha-app-cliproxyapi`.
3. The **CLIProxyAPI** app appears in the store list. Open it and click
   **Install**.

### As a local repository

1. Copy or clone this entire repository into the local apps folder on the HA
   host so the layout is `/addons/ha-app-cliproxyapi/cliproxyapi/...`. The
   SSH and Samba apps show that folder as `/addons` (or `/local_apps` in
   versions that use the Supervisor 2026.07 folder names).
2. **Settings → Apps → App store**, three-dot menu → **Check for
   updates**. The app shows up under "Local apps".

## Updates

The app version is the CLIProxyAPI release it ships (app `8.1.8` runs
CLIProxyAPI `v8.1.8`; an app-only change gets a suffix such as `8.1.8-1`), and
Home Assistant offers an update whenever it changes.

New upstream releases are picked up by [Renovate](renovate.json) once they are
three days old, in one PR that moves the pinned release tarballs (tag and
SHA-256 per architecture) and the app version together. CI checks that they
agree, then builds and starts the app on aarch64 and amd64 the way Supervisor
does. Patch releases merge on their own once CI passes; minor and major
releases wait for review. Each new version gets a
[CHANGELOG](cliproxyapi/CHANGELOG.md) entry linking upstream's release notes
and a [GitHub release](https://github.com/Kokbo/ha-app-cliproxyapi/releases).
See [Updating CLIProxyAPI](cliproxyapi/DOCS.md#updating-cliproxyapi) for the
details.

Tested target: Home Assistant Yellow (CM4, `aarch64`). The build also targets
`amd64`.

[ci-badge]: https://github.com/Kokbo/ha-app-cliproxyapi/actions/workflows/ci.yaml/badge.svg
[ci-url]: https://github.com/Kokbo/ha-app-cliproxyapi/actions/workflows/ci.yaml
[version-badge]: https://img.shields.io/badge/dynamic/yaml?url=https%3A%2F%2Fraw.githubusercontent.com%2FKokbo%2Fha-app-cliproxyapi%2Fmain%2Fcliproxyapi%2Fconfig.yaml&query=%24.version&label=app
[aarch64-shield]: https://img.shields.io/badge/aarch64-yes-green.svg
[amd64-shield]: https://img.shields.io/badge/amd64-yes-green.svg
