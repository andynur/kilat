# Laravel Rust Staging App

This repository contains a Laravel Rust application with Inertia, React, TypeScript, and Tailwind CSS. It includes a deployment path for an Ubuntu staging VPS.

## Flash Sale Engine

- [Product requirements and release gates](docs/PRD.md)
- [Implementation tasks](docs/TASKS.md)
- [Storefront design](DESIGN.md)

## Local development

Install Rust and the Node.js version specified in `package.json`. From the repository root, create a local environment and key on first setup.

```sh
cp .env.example .env
cargo run -- key:generate
```

Then apply migrations, install frontend dependencies, and start the development processes.

```sh
cargo run -- migrate
npm ci
npm run dev
```

The app uses SQLite at `storage/app/database.sqlite`. The generated `/up` route is the health endpoint. Laravel Rust reads `SERVER_HOST` and `SERVER_PORT`; keep the `HOST` and `PORT` aliases in sync when running locally. The systemd service maps those aliases to the framework settings.

## Agent setup

- `AGENTS.md` is the project-wide instruction file. `CLAUDE.md` imports it.
- `.agents/skills/` contains both project skills and the Laravel Rust skills generated for the installed framework version.
- `.agents/skills/karpathy-guidelines/` adapts [the upstream skill](https://github.com/forrestchang/andrej-karpathy-skills) for this project.
- `.agents/skills/graphify/` is installed for this repository by `graphify install --project --platform agents`.
- `.agents/skills/caveman/` contains the [upstream Caveman skill](https://github.com/JuliusBrussee/caveman). Invoke it when concise response style is useful.
- `.agents/skills/antislop/`, `.agents/skills/antislop-ui/`, and `.agents/skills/antislop-layoutmobile/` contain the [Anti Slop skills](https://github.com/miqdadbadjuber/anti-slop/tree/6437589dbe16b664f2f4e09ec93d66ab3452b3b5) pinned to upstream commit `6437589`. The upstream MIT license is in the core skill directory.

## Staging VPS

The deployment uses a local musl build, SSH, and `rsync`. It uploads the binary, built assets, and views. The server stores `.env` in `/var/www/laravel-rust/shared/` and SQLite data in `/var/www/laravel-rust/storage/`. The `current` symlink changes only after migrations succeed. A failed health check restores the previous release and service state.

The web process and queue worker run as the `laravel-rust` user in separate systemd services. Caddy terminates HTTPS and proxies to `127.0.0.1:8080`. The SQLite file uses the framework's default connection pool and journal settings; WAL is not enabled explicitly.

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

5. Edit `/var/www/laravel-rust/shared/.env` on the VPS. Set `APP_ENV=staging`, `APP_DEBUG=false`, `APP_URL=https://staging.example.com`, a unique `APP_KEY`, and the provided persistent SQLite URL. Keep `HOST=127.0.0.1` and `PORT=8080` unless you also change the Caddy upstream. If you set a custom `APP_DIR`, update `DATABASE_URL` to `<APP_DIR>/storage/database.sqlite`. Do not put secrets in this repository.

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

## Laravel Rust resources

- [Framework documentation](https://laravel.com/rust/docs) and [installation guide](https://laravel.com/rust/docs/installation)
- [Laravel community code of conduct](https://laravel.com/docs/contributions#code-of-conduct)
- [License](LICENSE.md)
