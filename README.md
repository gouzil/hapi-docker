# HAPI Hub Docker Deployment

[中文文档](README.zh-CN.md)

This repository builds and runs the current [tiann/hapi](https://github.com/tiann/hapi)
Self-hosted Hub as a Docker container.

The default deployment is intentionally Hub-only. Run the HAPI CLI and Runner on
the host machines that own your workspaces, Git configuration, SSH keys, and
agent credentials.

## Quick Start

Requirements:

- Docker Engine with Compose v2
- Network access during image build to download pinned upstream npm packages

Create your local environment file:

```bash
cp .env.example .env
openssl rand -base64 32
```

Put the generated secret in `.env` as `CLI_API_TOKEN`.

Start the Hub:

```bash
docker compose up -d --build
docker compose ps
```

Open the web UI from the host:

```text
http://localhost:3006
```

Log in with `CLI_API_TOKEN`. For a namespace, append it in the browser or CLI as
`CLI_API_TOKEN:namespace`; keep the Hub-side `CLI_API_TOKEN` as the base secret
without a namespace suffix.

## Configuration

The compose file sets container-safe defaults:

```text
HAPI_HOME=/data
DB_PATH=/data/hapi.db
HAPI_LISTEN_HOST=0.0.0.0
HAPI_LISTEN_PORT=3006
```

Important `.env` values:

- `CLI_API_TOKEN`: required shared secret for web login, CLI auth, and Runner auth.
  Generate a long random value and do not commit it.
- `HAPI_PUBLIC_URL`: the URL clients use to reach the Hub. Use
  `http://localhost:3006` locally and the public HTTPS URL in production.
- `CORS_ORIGINS`: optional comma-separated origins. Leave it empty for the
  default same-origin web UI.
- `HAPI_VERSION`: upstream HAPI release tag or npm version to install, default
  `v0.18.0`.
- `HAPI_HOST_PORT`: host port published by Docker Compose. The Hub still listens
  on port `3006` inside the container.

Optional integrations in `.env.example` include Telegram, ServerChan,
ElevenLabs, Web Push `VAPID_SUBJECT`, and `TZ`.

## Data Persistence

Compose stores the full HAPI home directory in the named volume `hapi-data`:

```text
/data/settings.json
/data/hapi.db
/data/hapi.db-wal
/data/hapi.db-shm
/data/jwt-secret.json
/data/logs/
```

Persisting the whole directory matters. SQLite runs with WAL enabled, and
backups must include WAL/SHM state or be taken while the Hub is stopped.

Stop-the-world backup example:

```bash
docker compose stop hapi-hub
docker run --rm -v hapi-docker_hapi-data:/data -v "$PWD":/backup debian:bookworm-slim \
  tar czf /backup/hapi-data-backup.tgz -C /data .
docker compose up -d hapi-hub
```

Avoid running the SQLite volume on unreliable network filesystems.

## CLI and Runner on the Host

Install and run HAPI CLI/Runner on the machine that has access to your source
workspaces and agent CLIs:

```bash
npm install -g @twsxtd/hapi
export HAPI_API_URL="https://hapi.example.com"
export CLI_API_TOKEN="same-secret-as-the-hub"
hapi auth status
hapi runner start --workspace-root /path/to/workspace
```

For local testing against compose:

```bash
export HAPI_API_URL="http://localhost:3006"
export CLI_API_TOKEN="same-secret-as-the-hub"
hapi runner start --workspace-root "$HOME/code"
```

The default compose file does not mount Claude, Codex, Gemini, OpenCode, Git, or
SSH credentials into a container. That keeps the Hub deployment smaller and
avoids granting a long-running container broad access to developer credentials.

## Reverse Proxy

Production deployments should put HTTPS in front of the Hub and set:

```env
HAPI_PUBLIC_URL=https://hapi.example.com
```

The reverse proxy must support:

- WebSocket upgrade for `/socket.io/`
- Server-Sent Events for `/api/events`
- Long-lived requests with buffering disabled for SSE
- Request bodies large enough for normal HAPI file/message payloads

Minimal Nginx example:

```nginx
server {
    listen 443 ssl http2;
    server_name hapi.example.com;

    client_max_body_size 64m;

    location /socket.io/ {
        proxy_pass http://127.0.0.1:3006;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host $host;
        proxy_read_timeout 3600s;
        proxy_send_timeout 3600s;
    }

    location /api/events {
        proxy_pass http://127.0.0.1:3006;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_buffering off;
        proxy_cache off;
        proxy_read_timeout 3600s;
    }

    location / {
        proxy_pass http://127.0.0.1:3006;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    }
}
```

Cloudflare Quick Tunnel / TryCloudflare is not a reliable production path for
HAPI because the Hub uses SSE. Prefer a Named Tunnel and configure it for HTTP/2
to the edge. Keep `HAPI_PUBLIC_URL` set to the final HTTPS URL.

## Health and Smoke Testing

The image includes `/usr/local/bin/hapi-healthcheck`, which checks:

```text
http://127.0.0.1:3006/health
```

Manual check:

```bash
docker compose up -d --build
docker compose exec hapi-hub /usr/local/bin/hapi-healthcheck
curl http://localhost:3006/health
```

CI-style smoke test:

```bash
cp .env.example .env
sed -i 's/replace-with-a-long-random-secret/test-token-for-ci-only/' .env
./scripts/smoke-test
```

## Building a Specific Upstream Version

The Docker build installs the pinned upstream `@twsxtd/hapi` release and its
Linux platform package, then copies the all-in-one binary into a small runtime
image:

```bash
docker build --build-arg HAPI_VERSION=v0.18.0 -t hapi-hub:v0.18.0 .
```

Supported image platforms are `linux/amd64` and `linux/arm64`. Use upstream HAPI
release tags such as `v0.18.0`.

```bash
docker buildx build --platform linux/amd64,linux/arm64 \
  --build-arg HAPI_VERSION=v0.18.0 \
  -t ghcr.io/your-org/hapi-hub:v0.18.0 .
```
