# syntax=docker/dockerfile:1.7

ARG HAPI_VERSION=v0.18.0

FROM --platform=$BUILDPLATFORM node:22-bookworm-slim AS binary

ARG HAPI_VERSION
ARG TARGETARCH

RUN case "${HAPI_VERSION}" in \
        v*) export HAPI_NPM_VERSION="${HAPI_VERSION#v}" ;; \
        *) export HAPI_NPM_VERSION="${HAPI_VERSION}" ;; \
    esac \
    && case "${TARGETARCH:-amd64}" in \
        amd64) export HAPI_PLATFORM_PACKAGE="@twsxtd/hapi-linux-x64" ;; \
        arm64) export HAPI_PLATFORM_PACKAGE="@twsxtd/hapi-linux-arm64" ;; \
        *) echo "Unsupported TARGETARCH: ${TARGETARCH}" >&2; exit 1 ;; \
    esac \
    && npm install --global --omit=dev --omit=optional --registry=https://registry.npmjs.org \
        "@twsxtd/hapi@${HAPI_NPM_VERSION}" \
        "${HAPI_PLATFORM_PACKAGE}@${HAPI_NPM_VERSION}" \
    && cp "/usr/local/lib/node_modules/${HAPI_PLATFORM_PACKAGE}/bin/hapi" /tmp/hapi \
    && mkdir -p /tmp/licenses \
    && cp /usr/local/lib/node_modules/@twsxtd/hapi/NOTICE /tmp/licenses/NOTICE

FROM debian:bookworm-slim AS runtime

LABEL org.opencontainers.image.title="HAPI Hub" \
      org.opencontainers.image.description="Production-oriented Docker image for the tiann/hapi Self-hosted Hub" \
      org.opencontainers.image.source="https://github.com/gouzil/hapi-docker" \
      org.opencontainers.image.licenses="AGPL-3.0-only"

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates wget \
    && rm -rf /var/lib/apt/lists/* \
    && useradd --system --home-dir /data --shell /usr/sbin/nologin hapi \
    && mkdir -p /data \
    && chown hapi:hapi /data

COPY --from=binary /tmp/hapi /usr/local/bin/hapi
COPY --from=binary /tmp/licenses/NOTICE /usr/local/share/doc/hapi/NOTICE
COPY scripts/hapi-healthcheck /usr/local/bin/hapi-healthcheck

RUN chmod 0755 /usr/local/bin/hapi /usr/local/bin/hapi-healthcheck

ENV HAPI_HOME=/data \
    DB_PATH=/data/hapi.db \
    HAPI_LISTEN_HOST=0.0.0.0 \
    HAPI_LISTEN_PORT=3006 \
    HAPI_PUBLIC_URL=http://localhost:3006

USER hapi
WORKDIR /data
VOLUME ["/data"]
EXPOSE 3006

HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=5 \
    CMD ["/usr/local/bin/hapi-healthcheck"]

CMD ["hapi", "hub"]
