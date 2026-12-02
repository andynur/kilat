---
name: vps-deployment
description: Deploy this Laravel Rust application to its Ubuntu staging VPS with a local musl cross-build, SSH, and rsync. Use for releases, service operations, rollback, and VPS troubleshooting.
---

# VPS Deployment

## Architecture

- Build the `kilat` binary locally for the VPS musl target. The deploy script installs it as `app` in the release directory so existing systemd units can launch it.
- Upload only the binary, `public/`, and `resources/views/` to a new release directory.
- Keep `.env` in `/var/www/laravel-rust/shared/` and persistent files in `/var/www/laravel-rust/storage/`.
- Run migrations before changing the `current` symlink.
- Run the web server and queue worker as separate systemd services.
- Let Caddy terminate HTTPS and proxy to `127.0.0.1:8080`.

## Build and deploy

1. Install Rust, Zig, `cargo-zigbuild`, and the `x86_64-unknown-linux-musl` Rust target on the local build machine.
2. Configure `.env.deploy` with `VPS_HOST` and `VPS_USER`. Use `VPS_ARCH` only for one of the supported musl targets.
3. Set `APP_DIR` only when the VPS uses a non-default install path.
4. Build and deploy with `./deploy.sh`.
5. Keep the active release until the remote `/up` health check passes. The script rolls back on failure and prunes releases only after success.

## Service operations

```sh
sudo systemctl status laravel-rust.service
sudo systemctl restart laravel-rust.service
sudo systemctl status laravel-rust-queue.service
sudo systemctl restart laravel-rust-queue.service
sudo systemctl reload caddy
```

## Logs and troubleshooting

```sh
sudo journalctl -u laravel-rust.service -n 100 --no-pager
sudo journalctl -u laravel-rust.service -f
sudo journalctl -u laravel-rust-queue.service -n 100 --no-pager
sudo journalctl -u caddy.service -n 100 --no-pager
```

- Check `systemctl status` first for a failed unit and its exit code.
- Check that `shared/.env` has a valid `APP_KEY`, `APP_ENV=staging`, and the correct SQLite path.
- Check that `/var/www/laravel-rust/storage/` is writable by the `laravel-rust` user.
- Check that `HOST=127.0.0.1` and `PORT=8080` match the Caddy upstream.
- Check that DNS points to the VPS and that ports 80 and 443 are open.
- Validate Caddy with `sudo caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile`.
- Run migrations with `/var/www/laravel-rust/current/app migrate --force` only after reviewing the database target.
