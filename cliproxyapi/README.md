# Home Assistant App: CLIProxyAPI

![Supports aarch64 Architecture][aarch64-shield]
![Supports amd64 Architecture][amd64-shield]
[![App version][version-shield]](CHANGELOG.md)

Runs [router-for-me/CLIProxyAPI](https://github.com/router-for-me/CLIProxyAPI)
on Home Assistant: an OpenAI- and Claude-compatible HTTP API on port `8317`
for your Claude Code, Codex, Gemini, Grok/xAI and other OAuth subscriptions,
with a web terminal in the sidebar for logging in to providers.

The app version is the CLIProxyAPI release it ships, and new releases arrive
automatically after CI has tested them. Home Assistant builds the app on your
device from upstream's release build, checked against a pinned SHA-256. See the
**Documentation** tab for setup and security.

The icon and logo use the CLIProxyAPI logo by
[Router-For.ME](https://github.com/router-for-me) (from
[EasyCLIProxyAPI](https://github.com/router-for-me/EasyCLIProxyAPI), MIT).

[aarch64-shield]: https://img.shields.io/badge/aarch64-yes-green.svg
[amd64-shield]: https://img.shields.io/badge/amd64-yes-green.svg
[version-shield]: https://img.shields.io/badge/dynamic/yaml?url=https%3A%2F%2Fraw.githubusercontent.com%2FKokbo%2Fha-app-cliproxyapi%2Fmain%2Fcliproxyapi%2Fconfig.yaml&query=%24.version&label=app
