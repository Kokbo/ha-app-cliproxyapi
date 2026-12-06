# syntax=docker/dockerfile:1.29@sha256:572cebbc2b15e6f84c077742952674889cb63cd5e9b80abdffcbe587b6f19183

# The multi-platform Home Assistant base image (Alpine, s6-overlay, bashio),
# pinned by its index digest; Renovate updates tag and digest. Supervisor
# builds this FROM as is: without build.yaml it passes no BUILD_FROM.
FROM ghcr.io/home-assistant/base:3.24@sha256:5021aac8a4b7f2a1397e23a9749dfe9f736463ffa471df6b200216c68d530fe6

# amd64 / aarch64, passed by the Supervisor and by CI.
ARG BUILD_ARCH

# CLIProxyAPI is upstream's static `linux_<arch>_no-plugin` release build
# (CGO off, no dynamic library plugins), pinned per arch as
# <tag>@sha256:<SHA-256 of the release tarball>. Upstream's GitHub releases
# are not immutable, so the checksum keeps the build reproducible and fails it
# if a tarball is re-uploaded. Renovate updates both lines and `version` in
# config.yaml in one PR; CI checks that they agree
# (.github/scripts/check-version.sh).
# renovate: datasource=github-release-attachments depName=router-for-me/CLIProxyAPI
ARG CLIPROXYAPI_AMD64=v8.1.12@sha256:aa6e47585f4ebfad936adebc96cccab8667d55e441ce87198224abc3343b238f
# renovate: datasource=github-release-attachments depName=router-for-me/CLIProxyAPI
ARG CLIPROXYAPI_AARCH64=v8.1.12@sha256:017d151bb9e55b057a5bb35413f6304f266e2b14b8333151d5a4027c73cacff9

LABEL \
    org.opencontainers.image.title="Home Assistant App: CLIProxyAPI" \
    org.opencontainers.image.description="OpenAI/Claude-compatible API proxy for OAuth subscriptions, with an ingress auth shell" \
    org.opencontainers.image.source="https://github.com/Kokbo/ha-app-cliproxyapi"

# apk upgrade: the base image's packages are as old as the base image release;
# upgrading pulls Alpine's security fixes (openssl, krb5, ...) at build time.
# ttyd: in-app web terminal for OAuth bootstrap (exposed via HA ingress).
# bash:  cliproxy-shell entrypoint.
# nginx: fronts ttyd so only the HA ingress proxy (172.30.32.2) can reach it.
RUN apk upgrade --no-cache \
    && apk add --no-cache ttyd bash nginx

RUN case "${BUILD_ARCH}" in \
      amd64)   pin="${CLIPROXYAPI_AMD64}" ;; \
      aarch64) pin="${CLIPROXYAPI_AARCH64}" ;; \
      *) echo "Unsupported BUILD_ARCH: '${BUILD_ARCH}'" >&2; exit 1 ;; \
    esac \
    && tag="${pin%@sha256:*}" \
    && sha256="${pin#*@sha256:}" \
    && curl -fsSL --proto '=https' --retry 3 -o /tmp/cliproxyapi.tar.gz \
      "https://github.com/router-for-me/CLIProxyAPI/releases/download/${tag}/CLIProxyAPI_${tag#v}_linux_${BUILD_ARCH}_no-plugin.tar.gz" \
    && printf '%s  %s\n' "${sha256}" /tmp/cliproxyapi.tar.gz > /tmp/cliproxyapi.sha256 \
    && sha256sum -c /tmp/cliproxyapi.sha256 \
    && tar -xzf /tmp/cliproxyapi.tar.gz -C /tmp cli-proxy-api \
    && install -m 0755 /tmp/cli-proxy-api /usr/bin/CLIProxyAPI \
    && rm -f /tmp/cliproxyapi.tar.gz /tmp/cliproxyapi.sha256 /tmp/cli-proxy-api

COPY cliproxyapi.example.yaml /usr/share/cliproxyapi/config.example.yaml
COPY rootfs/ /

RUN chmod +x \
        /usr/local/bin/* \
        /etc/cont-init.d/* \
        /etc/services.d/*/run

# API on the LAN, ttyd auth shell behind HA ingress on 7681.
EXPOSE 8317 7681

# Supervisor's watchdog restarts the app when this turns unhealthy.
# Shell form on purpose: `|| exit 1` maps any curl failure to 1 (2 is reserved).
# hadolint ignore=DL3025
HEALTHCHECK --interval=30s --timeout=5s --start-period=60s --retries=3 \
    CMD curl -fsS -o /dev/null http://127.0.0.1:8317/healthz || exit 1

# No CMD — HA base image's s6-overlay init runs /etc/cont-init.d/* once,
# then supervises every service in /etc/services.d/.
