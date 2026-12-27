# parasite

Docker Compose stack for running **soju** (private over Tailscale), **tuwunel** (public Matrix homeserver via **cloudflared**), and **watchtower** (scoped auto-updater) as a non-root user on a Nix server.

```mermaid
flowchart LR
  IRC["IRC client (Tailscale)"] -->|"plain over WireGuard"| Soju["soju (:6667 on Tailscale IP)"]
  Matrix["Matrix clients / Federation"] -->|HTTPS :443| CF["Cloudflare"]
  CF <-->|outbound tunnel| CFD["cloudflared"]
  WT["watchtower (daily 04:00)"] -.->|"scoped updates"| Soju
  WT -.->|"30m grace period"| Tuwunel["tuwunel (:8008 internal)"]
  WT -.-> CFD
  CFD -->|"http://tuwunel:8008"| Tuwunel
```

## Connect directly to tuwunel?

Yes. Point any Matrix client (Element, Element X, Cinny, Fluffychat) directly at `https://<MATRIX_SERVER_NAME>` — no extra web client is required.

## Quick start (about 10 minutes)

1. Create `.env` from `.env.example` and fill in `SOJU_BIND_IP` (`tailscale ip -4`), `MATRIX_SERVER_NAME`, and `CLOUDFLARE_TUNNEL_TOKEN`:

   ```fish
   cp .env.example .env
   ```

   > **Warning:** `MATRIX_SERVER_NAME` cannot be changed after first start without wiping the `tuwunel-data` volume.

2. In Cloudflare Zero Trust -> **Networks** -> **Tunnels**, add one Public Hostname route:
   - Hostname: `<MATRIX_SERVER_NAME>`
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

## Verify

Replace `matrix.example.com` with your `MATRIX_SERVER_NAME`:

```fish
curl -fsS https://matrix.example.com/_tuwunel/server_version
curl -fsS https://matrix.example.com/.well-known/matrix/client
curl -fsS https://matrix.example.com/.well-known/matrix/server
```

## Notes

- **Rootless Docker:** If Docker runs rootless for your non-root user, set `DOCKER_SOCK` in `.env` to your user socket (typically `/run/user/<uid>/docker.sock`).
- **Auto-updates (Watchtower):** Runs `ghcr.io/nicholas-fedor/watchtower:latest` (maintained fork compatible with modern Docker APIs). It is locked to `scope=parasite` + `WATCHTOWER_LABEL_ENABLE=true`, so it only updates this stack's four containers. Check logs with:

  ```fish
  docker compose logs -f watchtower
  ```

- **Database migrations:** Both `tuwunel` (`stop_grace_period: 30m`, healthcheck `start_period: 30m`) and `watchtower` (`WATCHTOWER_TIMEOUT: 30m`) wait up to 30 minutes so RocksDB migrations after an upgrade are never killed mid-flight.
- **Matrix federation:** Enabled by default (`MATRIX_ALLOW_FEDERATION=true`) and delegated to `<MATRIX_SERVER_NAME>:443` via `/.well-known/matrix/server`, so port `8448` is not needed with Cloudflare Tunnel.
- **soju backups / persistence:** SQLite database and IRCv3 chat history live in the `soju-data` volume (`/var/lib/soju/main.db`). `/run/soju` uses `tmpfs` so stale admin sockets cannot block restarts.
