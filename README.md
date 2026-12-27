# parasite

Docker Compose stack for running **soju** (private over Tailscale), **tuwunel** (public Matrix homeserver via **cloudflared**), **Miniflux** + **RSSHub** (private RSS reader and feed generator over Tailscale), **Dozzle** (container monitor over Tailscale), and **watchtower** (scoped auto-updater) as a non-root user on a Nix server.

```mermaid
flowchart LR
  IRC["IRC client (Tailscale)"] -->|"plain over WireGuard"| Soju["soju (:6667 on Tailscale IP)"]
  Matrix["Matrix clients / Federation"] -->|HTTPS :443| CF["Cloudflare"]
  CF <-->|outbound tunnel| CFD["cloudflared"]
  WT["watchtower (daily 04:00)"] -.->|"scoped updates"| Soju
  WT -.->|"30m grace period"| Tuwunel["tuwunel (:8008 internal)"]
  WT -.-> CFD
  CFD -->|"http://tuwunel:8008"| Tuwunel
  Reader["Browser / RSS app (Tailscale)"] -->|":8080"| Miniflux["miniflux"]
  Miniflux -->|"http://rsshub:1200"| RSSHub["rsshub"]
  Miniflux --> DB[("postgres")]
  RSSHub --> Redis[("redis")]
```

## Connect directly to tuwunel?

Yes. Point any Matrix client (Element, Element X, Cinny, Fluffychat) directly at `<MATRIX_SERVER_NAME>` (or `https://<MATRIX_PUBLIC_HOST>`) — no extra web client is required.

## Quick start (about 10 minutes)

1. Create `.env` from `.env.example` and fill in `SOJU_BIND_IP` (`tailscale ip -4`), `MATRIX_SERVER_NAME`, `MATRIX_PUBLIC_HOST`, `CLOUDFLARE_TUNNEL_TOKEN`, `MINIFLUX_DB_PASSWORD`, and `MINIFLUX_ADMIN_PASSWORD`:

   ```fish
   cp .env.example .env
   ```

   > **Warning:** `MATRIX_SERVER_NAME` cannot be changed after first start without wiping the `tuwunel-data` volume.
   > For `@you:zurat.dev` hosted at `matrix.zurat.dev`, set `MATRIX_SERVER_NAME=zurat.dev` and `MATRIX_PUBLIC_HOST=matrix.zurat.dev`. For a non-delegated setup, set both to the same hostname.

2. In Cloudflare Zero Trust -> **Networks** -> **Tunnels**, add one Public Hostname route:
   - Hostname: `<MATRIX_PUBLIC_HOST>`
   - Service: `HTTP` -> `tuwunel:8008`

3. Start the stack:

   ```fish
   docker compose up -d
   ```

4. Create your `soju` admin user and connect your IRC client to `<SOJU_BIND_IP>:6667` (TLS **off** — Tailscale WireGuard encrypts traffic):

   ```fish
   ./scripts/soju-add-user.sh youruser -admin
   ```

5. Open temporary token-gated Matrix registration, sign up in your Matrix client (the first account becomes admin in `#admins`), then close registration:

   ```fish
   ./scripts/tuwunel-registration.sh on
   ```

   ```fish
   ./scripts/tuwunel-registration.sh off
   ```

## RSS (Miniflux + RSSHub)

Open Miniflux at `http://<SOJU_BIND_IP>:8080` and sign in with `MINIFLUX_ADMIN_USERNAME` / `MINIFLUX_ADMIN_PASSWORD`.

To subscribe to an RSSHub route, use the internal hostname as the feed URL. For example:

```text
http://rsshub:1200/github/release/DIYgod/RSSHub
```

Find routes at [docs.rsshub.app](https://docs.rsshub.app/routes/). RSSHub is also at `http://<SOJU_BIND_IP>:1200` for trying routes in a browser. It has no access key, so anyone on your tailnet can use it.

- Changing `MINIFLUX_ADMIN_PASSWORD` after first start does not change the existing account. Change it in Miniflux settings.
- `MINIFLUX_DB_PASSWORD` is stored in the database on first start. Changing it in `.env` alone breaks the connection.
- Miniflux may fetch private network addresses (needed to reach `rsshub`), so only give accounts to people you trust.
- Feeds, users and read state live in the `miniflux-db` volume. Back it up with:

  ```fish
  docker compose exec -T miniflux-db pg_dump -U miniflux miniflux > miniflux.sql
  ```

## Monitoring (Dozzle)

Open `http://<SOJU_BIND_IP>:8081` to see live CPU, memory, network use and logs for this stack's containers.

On first open, choose **Turn on login** and create a **Dozzle account**. It is saved in the `dozzle-data` volume. Dozzle holds the Docker socket, which amounts to root on the host if Dozzle is compromised. Keep it on your tailnet only.

## Root-domain delegation (Cloudflare Pages)

If `MATRIX_SERVER_NAME` (for example `zurat.dev`) hosts a site on Cloudflare Pages while Tuwunel runs at `MATRIX_PUBLIC_HOST` (`matrix.zurat.dev`), add these three files to your site output folder (`public/` or root) and deploy:

1. `.well-known/matrix/server`:

   ```json
   {"m.server": "matrix.zurat.dev:443"}
   ```

2. `.well-known/matrix/client`:

   ```json
   {"m.homeserver": {"base_url": "https://matrix.zurat.dev"}}
   ```

3. `_headers` (create or append):

   ```text
   /.well-known/matrix/*
     Content-Type: application/json
     Access-Control-Allow-Origin: *
   ```

## Verify

Replace `zurat.dev` / `matrix.zurat.dev` with your `MATRIX_SERVER_NAME` / `MATRIX_PUBLIC_HOST`:

```fish
curl -fsS https://matrix.zurat.dev/_tuwunel/server_version
curl -i https://zurat.dev/.well-known/matrix/client
curl -i https://zurat.dev/.well-known/matrix/server
```

## Notes

- **Rootless Docker:** If Docker runs rootless for your non-root user, set `DOCKER_SOCK` in `.env` to your user socket (typically `/run/user/<uid>/docker.sock`).
- **Auto-updates (Watchtower):** Runs `ghcr.io/nicholas-fedor/watchtower:latest` (maintained fork compatible with modern Docker APIs). It is locked to `scope=parasite` + `WATCHTOWER_LABEL_ENABLE=true`, so it only updates this stack's containers. Check logs with:

  ```fish
  docker compose logs -f watchtower
  ```

- **Database migrations:** Both `tuwunel` (`stop_grace_period: 30m`, healthcheck `start_period: 30m`) and `watchtower` (`WATCHTOWER_TIMEOUT: 30m`) wait up to 30 minutes so RocksDB migrations after an upgrade are never killed mid-flight.
- **Matrix federation:** Enabled by default (`MATRIX_ALLOW_FEDERATION=true`) and delegated to `<MATRIX_PUBLIC_HOST>:443` via `/.well-known/matrix/server`, so port `8448` is not needed with Cloudflare Tunnel.
- **soju backups / persistence:** SQLite database and IRCv3 chat history live in the `soju-data` volume (`/var/lib/soju/main.db`). `/run/soju` uses `tmpfs` so stale admin sockets cannot block restarts.
