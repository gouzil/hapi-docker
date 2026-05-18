# HAPI Hub Docker 部署

[English](README.md)

本仓库用于将当前 [tiann/hapi](https://github.com/tiann/hapi) Self-hosted Hub 构建并运行为 Docker 容器。

默认部署只包含 Hub。HAPI CLI 和 Runner 建议运行在宿主机上，也就是实际拥有工作区、Git 配置、SSH 密钥和 agent 凭据的机器。

## 快速开始

要求：

- Docker Engine，并启用 Compose v2
- 构建镜像时可以访问网络，用于下载固定版本的上游 npm 包

创建本地环境文件：

```bash
cp .env.example .env
openssl rand -base64 32
```

把生成的密钥写入 `.env` 的 `CLI_API_TOKEN`。

启动 Hub：

```bash
docker compose up -d --build
docker compose ps
```

在宿主机打开 Web UI：

```text
http://localhost:3006
```

使用 `CLI_API_TOKEN` 登录。需要 namespace 时，可以在浏览器或 CLI 中写成 `CLI_API_TOKEN:namespace`；Hub 侧的 `CLI_API_TOKEN` 保持为不带 namespace 后缀的基础密钥。

## 配置

Compose 文件设置了适合容器环境的默认值：

```text
HAPI_HOME=/data
DB_PATH=/data/hapi.db
HAPI_LISTEN_HOST=0.0.0.0
HAPI_LISTEN_PORT=3006
```

重要的 `.env` 配置：

- `CLI_API_TOKEN`：必填。用于 Web 登录、CLI 认证和 Runner 认证的共享密钥。请生成足够长的随机值，不要提交到仓库。
- `HAPI_PUBLIC_URL`：客户端访问 Hub 使用的 URL。本地使用 `http://localhost:3006`，生产环境使用公开 HTTPS URL。
- `CORS_ORIGINS`：可选的逗号分隔 origin 列表。默认同源 Web UI 使用场景下可以留空。
- `HAPI_VERSION`：要安装的上游 HAPI release tag 或 npm 版本，默认 `v0.18.0`。
- `HAPI_HOST_PORT`：Docker Compose 暴露到宿主机的端口。容器内 Hub 仍监听 `3006`。

`.env.example` 里还提供了 Telegram、ServerChan、ElevenLabs、Web Push `VAPID_SUBJECT` 和 `TZ` 等可选集成配置。

## 数据持久化

Compose 会把完整的 HAPI home 目录保存到名为 `hapi-data` 的 volume：

```text
/data/settings.json
/data/hapi.db
/data/hapi.db-wal
/data/hapi.db-shm
/data/jwt-secret.json
/data/logs/
```

持久化整个目录很重要。SQLite 以 WAL 模式运行，备份时必须包含 WAL/SHM 状态，或者在 Hub 停止后再备份。

停机备份示例：

```bash
docker compose stop hapi-hub
docker run --rm -v hapi-docker_hapi-data:/data -v "$PWD":/backup debian:bookworm-slim \
  tar czf /backup/hapi-data-backup.tgz -C /data .
docker compose up -d hapi-hub
```

避免把 SQLite volume 放在不可靠的网络文件系统上。

## 在宿主机运行 CLI 和 Runner

请在能访问源码工作区和 agent CLI 的机器上安装并运行 HAPI CLI/Runner：

```bash
npm install -g @twsxtd/hapi
export HAPI_API_URL="https://hapi.example.com"
export CLI_API_TOKEN="same-secret-as-the-hub"
hapi auth status
hapi runner start --workspace-root /path/to/workspace
```

本地使用 Compose 测试时：

```bash
export HAPI_API_URL="http://localhost:3006"
export CLI_API_TOKEN="same-secret-as-the-hub"
hapi runner start --workspace-root "$HOME/code"
```

默认 Compose 文件不会把 Claude、Codex、Gemini、OpenCode、Git 或 SSH 凭据挂载进容器。这样可以让 Hub 部署更小，也避免给长期运行的容器授予过大的开发者凭据访问权限。

## 反向代理

生产环境建议在 Hub 前面放置 HTTPS 反向代理，并设置：

```env
HAPI_PUBLIC_URL=https://hapi.example.com
```

反向代理必须支持：

- `/socket.io/` 的 WebSocket upgrade
- `/api/events` 的 Server-Sent Events
- 为 SSE 关闭 buffering，并允许长连接请求
- 足够大的请求体大小，以支持正常的 HAPI 文件和消息负载

最小 Nginx 示例：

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

Cloudflare Quick Tunnel / TryCloudflare 不适合作为 HAPI 的可靠生产路径，因为 Hub 使用 SSE。更推荐使用 Named Tunnel，并把它配置为到 edge 使用 HTTP/2。`HAPI_PUBLIC_URL` 应保持为最终的 HTTPS URL。

## 健康检查和冒烟测试

镜像内置 `/usr/local/bin/hapi-healthcheck`，它会检查：

```text
http://127.0.0.1:3006/health
```

手动检查：

```bash
docker compose up -d --build
docker compose exec hapi-hub /usr/local/bin/hapi-healthcheck
curl http://localhost:3006/health
```

CI 风格冒烟测试：

```bash
cp .env.example .env
sed -i 's/replace-with-a-long-random-secret/test-token-for-ci-only/' .env
./scripts/smoke-test
```

## 构建指定的上游版本

Docker 构建会安装固定版本的上游 `@twsxtd/hapi` release 及其 Linux 平台包，然后把 all-in-one 二进制复制进更小的 runtime 镜像：

```bash
docker build --build-arg HAPI_VERSION=v0.18.0 -t hapi-hub:v0.18.0 .
```

支持的镜像平台是 `linux/amd64` 和 `linux/arm64`。请使用上游 HAPI release tag，例如 `v0.18.0`。

```bash
docker buildx build --platform linux/amd64,linux/arm64 \
  --build-arg HAPI_VERSION=v0.18.0 \
  -t ghcr.io/your-org/hapi-hub:v0.18.0 .
```
