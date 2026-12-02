# ⚡ Kilat Engine

**A flash-sale engine for the moment everyone clicks at once.**

Kilat means “lightning” in Indonesian. The project takes its name from *flash sales* and its inspiration from Indonesian marketplaces. The experiment is simple. When 200 shoppers race for 100 units, can every confirmed claim stay accurate while spectators see stock update live?

[Quick start](#quick-start) · [Roadmap](docs/TASKS.md) · [Storefront design](DESIGN.md) · [Contributing](#contributing) · [MIT License](LICENSE.md)

## Project status

**Early development.** The runnable foundation uses Laravel for Rust, SQLite, Inertia, React, and TypeScript. It includes a starter page, a separate queue worker, and a staging deployment workflow.

<details>
<summary><strong>Explore the planned sale flow</strong></summary>

1. An operator opens a 60-second round for one simulated product.
2. Signed-in shoppers claim one unit each. A database transaction keeps stock and claims consistent, and retries return the same confirmation.
3. Spectators see versioned stock updates through the queue and WebSockets. Reconnecting clients recover from a fresh snapshot.

The [product requirements](docs/PRD.md) define the route contracts, integrity checks, and benchmark targets. The [task list](docs/TASKS.md) tracks implementation and the evidence needed for release.

</details>

## Quick start

Install Rust 1.99 or newer and Node.js 24 LTS (24.11 or newer). Other supported Node.js versions are listed in [package.json](package.json).

From the root of your checkout, create `.env` and generate an application key for a fresh setup. Reuse your existing `.env` and key if you already have a local environment.

```sh
cp .env.example .env
cargo run -- key:generate
cargo run -- migrate
npm ci
npm run dev
```

Open [http://localhost:8080](http://localhost:8080) for the portfolio landing page or [http://localhost:8080/up](http://localhost:8080/up) for the health check. The dev command starts the web server, queue worker, and Vite. SQLite data lives at `storage/app/database.sqlite`. If you change the local bind address or port, update `APP_URL` and keep `HOST` and `PORT` in sync with `SERVER_HOST` and `SERVER_PORT`.

## Contributing

Use the [task list](docs/TASKS.md) to find a scoped change. For a bug report, include reproduction steps, expected behavior, and your Rust and Node.js versions. Run the checks that cover your change before opening a pull request. The [CI workflow](.github/workflows/ci.yml) lists the full set.

```sh
cargo fmt --check
cargo check
cargo test
npm run types:check
npm run check
npm run build
```

<details>
<summary><strong>Agent setup</strong></summary>

- `AGENTS.md` is the project-wide instruction file. `CLAUDE.md` imports it.
- `.agents/skills/` contains both project skills and the Laravel Rust skills generated for the installed framework version.
- `.agents/skills/karpathy-guidelines/` adapts [the upstream skill](https://github.com/forrestchang/andrej-karpathy-skills) for this project.
- `.agents/skills/graphify/` is installed for this repository by `graphify install --project --platform agents`.
- `.agents/skills/caveman/` contains the [upstream Caveman skill](https://github.com/JuliusBrussee/caveman). Invoke it when concise response style is useful.
- `.agents/skills/antislop/`, `.agents/skills/antislop-ui/`, and `.agents/skills/antislop-layoutmobile/` contain the [Anti Slop skills](https://github.com/miqdadbadjuber/anti-slop/tree/6437589dbe16b664f2f4e09ec93d66ab3452b3b5) pinned to upstream commit `6437589`. The upstream MIT license is in the core skill directory.

</details>

## Staging VPS

The deployment uses a local musl build, SSH, and `rsync`. It installs the `kilat` binary as `app` in each release directory alongside the built assets and views. The server stores `.env` in `/var/www/laravel-rust/shared/` and SQLite data in `/var/www/laravel-rust/storage/`. The `current` symlink changes only after migrations succeed. A failed health check restores the previous release and service state.

The web process, single queue worker, and staging Reverb server run as the `laravel-rust` user in separate systemd services. Caddy terminates HTTPS, proxies web requests to the loopback web port, and routes `/app/*` WebSocket upgrades to the loopback Reverb port. The defaults are 8080 and 8081. The staging web app trusts forwarding headers from `127.0.0.1` so its redirects use the public HTTPS scheme. The queue worker posts signed broadcasts directly to Reverb over loopback. The SQLite file uses the framework's default connection pool and journal settings.

<details>
<summary><strong>Set up and deploy to an Ubuntu VPS</strong></summary>

### One-time VPS setup

1. Create an Ubuntu VPS and point a DNS A/AAAA record for the staging domain to it. Allow inbound ports 80 and 443.
2. Create a non-root SSH deploy account with SSH key access and `sudo` rights to run the setup script.
3. Copy the deploy directory to the VPS:

   ```sh
   scp -r deploy VPS_USER@VPS_HOST:/tmp/laravel-rust-deploy
   ```

4. Run the setup script. Replace the account and domain values:

   ```sh
   ssh VPS_USER@VPS_HOST 'sudo env DOMAIN=staging.example.com bash /tmp/laravel-rust-deploy/setup-vps.sh'
   ```

   On a shared Caddy host whose main Caddyfile already imports `/etc/caddy/sites-enabled/*.caddy`, use free loopback ports and install only the Kilat site file:

   ```sh
   ssh VPS_USER@VPS_HOST 'sudo env DOMAIN=staging.example.com CADDY_MODE=import WEB_PORT=18080 REVERB_PORT=18081 bash /tmp/laravel-rust-deploy/setup-vps.sh'
   ```

   The script installs Caddy from its official Ubuntu repository when needed. It backs up existing Caddy and systemd files before it replaces them. It enables the app units and starts them on the first deployment. Run setup again when upgrading an existing staging server, then open a new SSH session to pick up the deploy account's group membership.

5. Edit `/var/www/laravel-rust/shared/.env` on the VPS. Set `APP_NAME="Kilat Engine"`, `APP_ENV=staging`, `APP_DEBUG=false`, `APP_URL=https://staging.example.com`, and a unique `APP_KEY`. Keep the persistent SQLite path under the configured application directory. On upgrade, merge the Reverb and secure cookie settings from [the staging template](deploy/.env.staging.example) into the existing file and match the loopback ports configured in Caddy. Keep secrets out of the repository.

   Generate an app key with the local binary and set the result in the shared environment file:

   ```sh
   cargo run -- key:generate --show
   ```

   Generate separate random values for `REVERB_APP_KEY` and `REVERB_APP_SECRET`. Set `REVERB_APP_ALLOWED_ORIGINS` to the staging hostname without its scheme. Use the loopback worker settings from the template. Store the secret on the VPS. The deploy script retrieves the public app key and hostname for the browser build.

   The setup script grants the deploy account group read access to the runtime environment. Use a trusted deploy account. It writes and validates a sudoers rule for restart and stop operations on the three units and for executing release migrations as `laravel-rust`.

### First deployment

Create `.env.deploy` in the repository root. Do not commit it:

```ini
VPS_HOST=staging.example.com
VPS_USER=deploy
VPS_ARCH=x86_64-unknown-linux-musl
APP_DIR=/var/www/laravel-rust
```

Then run:

```sh
./deploy.sh
```

The script runs `cargo zigbuild --locked --release`, builds the frontend with `npm ci` and `npm run build`, creates a unique release, normalizes the uploaded asset and view permissions, links shared state, and runs migrations as `laravel-rust`. It switches `current`, restarts the three services, and checks web health, the frontend assets referenced by the home and sign-in pages, and the WebSocket handshake on loopback. It also verifies that the queue worker is active. Activation failures restore the previous release and service state before pruning.

### Public portfolio demo

To enable the demo on staging, set `KILAT_PORTFOLIO_DEMO_PASSWORD` in `shared/.env` to a dedicated password intended for public display. Run `sales:portfolio:provision` from the active release on the VPS as the application user:

```sh
cd /var/www/laravel-rust/current
sudo -u laravel-rust ./app sales:portfolio:provision
```

Set `KILAT_PORTFOLIO_ROUND_ID` to the printed round ID and restart `laravel-rust.service`. The landing page displays the shared portfolio credentials and links to that round. The command provisions the account once and creates a fresh 30-day round on every run. To offer a fresh claim when the shared account has already claimed or the round expires, run the command again and update the configured round ID. The 60-second benchmark fixtures use separate rounds and accounts.

Install these tools on the local build machine before deployment:

- Rust and the target `x86_64-unknown-linux-musl` (or `aarch64-unknown-linux-musl`).
- Zig and `cargo-zigbuild`.
- Node.js and npm.
- OpenSSH and rsync.

On macOS, install the missing build tools with:

```sh
export PATH="$HOME/.cargo/bin:$PATH"
rustup target add x86_64-unknown-linux-musl
brew install zig cargo-zigbuild shellcheck
```

For an ARM64 VPS, add `aarch64-unknown-linux-musl` with `rustup target add aarch64-unknown-linux-musl` and set `VPS_ARCH=aarch64-unknown-linux-musl`.

Database migrations run before the symlink switch. Laravel Rust migrations are forward-only. Keep migrations compatible with the active release; a release rollback does not reverse a migration that has already succeeded.

Check service logs with:

```sh
sudo journalctl -u laravel-rust.service -n 100 --no-pager
sudo journalctl -u laravel-rust-queue.service -n 100 --no-pager
sudo journalctl -u laravel-rust-reverb.service -n 100 --no-pager
sudo journalctl -u caddy.service -n 100 --no-pager
```

### Staging smoke test and recovery

1. From outside the VPS, check `https://staging.example.com/up` and open the sale page in a browser. Verify that the session cookie is secure, the WebSocket connects over WSS, and the browser subscribes to the fresh round. Check that an unlisted origin is rejected and that Caddy returns 404 for `/apps/*`.
2. Provision disposable accounts and a fresh round with `sales:accounts:provision` and `sales:round:create` from the active release as `laravel-rust`. Sign in and claim from one browser while a second browser watches the same round. Check the confirmation after reload, the live stock decrement, and the matching stock and version in SQLite.
3. On the VPS, use `sudo systemctl show -p User -p MainPID -p LimitNOFILE` for each app unit and check listeners with `sudo ss -ltnp`. Verify one queue worker, Reverb on loopback, and the baseline Reverb limits of 1,200 connections, four channels per connection, and 10,000 bytes per message. Record the web, queue, and Reverb journals. Restart Reverb and the worker separately and repeat the disposable claim check after the browser reconnects.
4. To rehearse release rollback, deploy a second compatible release and record both release directory names. As the deploy user, point `current` back to the previous directory with `ln -s "$previous_release" "$app_dir/.rollback"` followed by `mv -Tf "$app_dir/.rollback" "$app_dir/current"`. Restart the web, Reverb, and queue units, then repeat the HTTPS, WSS, and claim checks.
5. Rehearse database recovery using only disposable staging data. Run this on the VPS as `laravel-rust`, using the actual SQLite path:

   ```sh
   db=/var/www/laravel-rust/storage/database.sqlite
   state=$(mktemp -d /var/www/laravel-rust/storage/rehearsal.XXXXXX)
   sqlite3 "$db" ".backup '$state/snapshot.sqlite'"
   sqlite3 "$state/snapshot.sqlite" 'PRAGMA integrity_check; PRAGMA foreign_key_check;'
   sqlite3 "$state/restored.sqlite" ".restore '$state/snapshot.sqlite'"
   sqlite3 "$state/restored.sqlite" 'PRAGMA integrity_check; PRAGMA foreign_key_check;'
   ```

   Both integrity checks should report `ok` with no foreign-key violations. Compare round, stock version, and claim totals in the restored copy with the snapshot. To exercise app recovery, stop the three units, point `DATABASE_URL` in the disposable environment at the restored copy, then restart the units. Verify the restored round and its claims over HTTPS before switching back. Keep the original SQLite file and its sidecars together throughout the rehearsal.

</details>

## License

Kilat Engine is available under the [MIT License](LICENSE.md). The application is built on [Laravel for Rust](https://laravel.com/rust/docs).
