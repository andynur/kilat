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

Open [http://localhost:8080](http://localhost:8080) for the starter page or [http://localhost:8080/up](http://localhost:8080/up) for the health check. The dev command starts the web server, queue worker, and Vite. SQLite data lives at `storage/app/database.sqlite`. If you change the local bind address or port, update `APP_URL` and keep `HOST` and `PORT` in sync with `SERVER_HOST` and `SERVER_PORT`.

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

The web process and queue worker run as the `laravel-rust` user in separate systemd services. Caddy terminates HTTPS and proxies to `127.0.0.1:8080`. The SQLite file uses the framework's default connection pool and journal settings; WAL is not enabled explicitly.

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

   The script installs Caddy from its official Ubuntu repository when needed. It backs up existing Caddy and systemd files before it replaces them. It enables the app units but waits for the first deployment before starting them.

5. Edit `/var/www/laravel-rust/shared/.env` on the VPS. Set `APP_NAME="Kilat Engine"`, `APP_ENV=staging`, `APP_DEBUG=false`, `APP_URL=https://staging.example.com`, and a unique `APP_KEY`. Keep the provided persistent SQLite URL. If you set a custom `APP_DIR`, update the path in `DATABASE_URL` to point to the database under that directory. Keep `HOST=127.0.0.1` and `PORT=8080` unless you also change the Caddy upstream. Keep secrets out of the repository.

   Generate an app key with the local binary and set the result in the shared environment file:

   ```sh
   cargo run -- key:generate --show
   ```

   The deploy account needs passwordless `sudo` only for restart and stop operations on `laravel-rust.service` and `laravel-rust-queue.service`. The setup script writes and validates that restricted sudoers rule.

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

The script runs `cargo zigbuild --release`, builds the frontend with `npm ci` and `npm run build`, creates a unique release, links shared state, runs `./app migrate --force`, changes `current`, restarts both services, and checks `/up` from the VPS.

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
sudo journalctl -u caddy.service -n 100 --no-pager
```

</details>

## License

Kilat Engine is available under the [MIT License](LICENSE.md). The application is built on [Laravel for Rust](https://laravel.com/rust/docs).
