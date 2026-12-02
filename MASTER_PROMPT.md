# Laravel Rust Project Bootstrap and Deployment

## Language and writing rules

- Write all repository instructions, source code, comments, commit-ready documentation, and generated project documents in English.
- Communicate with the user in Indonesian. Use Indonesian for progress updates and the final response. Keep command names, paths, identifiers, and error output unchanged.
- Write technical English in accordance with ASD-STE100 Simplified Technical English where practical: use short sentences, common words, one instruction per sentence, and consistent terms. Avoid ambiguous wording and unnecessary prose.

## Role and objective

Act as a senior Rust and full-stack engineer. Set up a Laravel Rust application (Axum and Tokio where used by the framework), a useful AI-agent workflow, and a deployment path from this local machine to an Ubuntu staging VPS. Use a local `musl` cross-build with `cargo-zigbuild` and deploy with SSH and `rsync`.

Complete the work in the phases below. Inspect the workspace before changing it. Preserve existing user work. Do not overwrite or delete files without first understanding their purpose. If a requirement conflicts with the installed Laravel Rust version or its official generated conventions, verify the current behavior from the installed CLI or authoritative documentation, then implement the closest supported solution and document the difference.

## Phase 0: Inspect and plan

1. Inspect the current directory, Git status, existing project files, agent instructions, and installed tools. Do not assume the directory is empty.
2. Locate and read the Laravel Rust built-in skills and project-specific instructions. Confirm which macros, helpers, commands, runtime behavior, and configuration options the installed version supports.
3. Check whether `laravel`, `rustc`, `cargo`, `rustup`, `zig`, `cargo-zigbuild`, `rsync`, `ssh`, `shellcheck`, and `bash` are available. Record versions where useful.
4. Before installing a tool, check the official or repository installation instructions. Do not run a remote install script or change global machine configuration without explaining the action and confirming it is needed. Prefer project-local setup when supported.
5. Present a concise plan in Indonesian. Then continue with the authorized, non-destructive project work. Stop only if a required decision or external credential is unavailable.

## Phase 1: Initialize the application

1. If this directory is a suitable empty project directory, initialize Laravel Rust here with the currently supported CLI command (expected form: `laravel new . --rust`). If it contains unrelated files or an existing project, create the application in `app/` unless that path is already in use. Preserve all existing work.
2. If Laravel CLI is missing, verify the current official installation method first. Do not pipe an unreviewed remote script directly into a shell. If installation requires machine-level changes, report the exact command and ask the user before running it.
3. Inspect the generated project structure, built-in skills, migration examples, commands, and runtime configuration. Use generated project conventions instead of assumptions in this prompt.

## Phase 2: Agent instructions and skills

1. Create or update root `AGENTS.md` and `CLAUDE.md`. Keep their operative instructions synchronized. Prefer one canonical file and a short pointer in the other if that mechanism is supported by the tools; otherwise keep identical content and verify for drift.
2. Write both files in English. Include these project rules:
   - Use Laravel Rust's supported type-safe APIs and generated patterns, including `Valid<T>`, `Authenticated<T>`, `db::query!`, `route!`, `redirect!`, and `with(...)` when applicable. Confirm each API against the installed version before prescribing it.
   - Do not concatenate untrusted input into SQL. Do not bypass input validation or authorization.
   - Follow the framework's idioms for `#[model]`, `#[laravel::input]`, `#[job]`, and `#[workflow]` when they apply.
   - After a code change, run the relevant checks. Run `cargo check` and `cargo test` before declaring implementation complete when the project supports them. If a command cannot run, state the exact blocker. Do not claim a check passed unless it ran and passed.
   - Use SQLite for local development and staging unless the generated framework or deployment constraints require another supported choice. Keep migrations portable. Configure persistent storage, connection pooling, and WAL only when the installed framework and SQLite driver support those settings; document the chosen settings.
3. Set up the skills from `https://github.com/multica-ai/andrej-karpathy-skills`, Graphify, and Caveman to improve agent work:
   - Inspect repository instructions and the current official installation and usage documentation for each tool before setup.
   - Check the existing installation and configuration first. Avoid duplicate skills, conflicting hooks, destructive changes, and unrequested account or global configuration changes.
   - Install only the skills and components relevant to this Rust project. Keep setup scoped to this repository when supported. Do not copy unreviewed instructions into agent files.
   - Verify each setup with its documented validation command or a safe, read-only inspection. Record installed components, paths, and any manual setup that remains.
4. Add a project skill named `vps-deployment.md` under the correct skills directory used by the installed agent tooling. It must explain the deployment architecture, local cross-compilation, deployment command, service operations, and `journalctl` troubleshooting. Follow that tool's required skill format and write the document in English.

## Phase 3: Application runtime and cross-compilation

1. Configure the app for Caddy reverse-proxy use, following supported framework configuration:
   - Read `HOST` and `PORT` from the environment. Use `127.0.0.1` and `8080` as defaults unless the framework requires another safe setup.
   - Provide `GET /up` with a lightweight `200 OK` response. Reuse a framework health route if one already exists.
   - Run the queue worker inside the application process only if the installed Laravel Rust version supports this mode and it is safe for the app's deployment model. Otherwise document the required worker service and do not claim a single-process setup.
2. Review release settings in `Cargo.toml`. Apply `lto = "thin"`, `codegen-units = 1`, `strip = true`, and `panic = "abort"` only if they are compatible with the framework and dependencies. Explain any setting you omit.
3. Check for Zig, `cargo-zigbuild`, and the targets `x86_64-unknown-linux-musl` and `aarch64-unknown-linux-musl`. If anything is missing, report the platform-specific installation commands. Install only when already authorized and safe; otherwise continue with work that does not depend on it.
4. Build for `x86_64-unknown-linux-musl` with `cargo zigbuild --release --target x86_64-unknown-linux-musl`. Resolve compatible TLS and C-library issues using supported crate features (prefer Rustls where appropriate). Do not claim success if the required toolchain is unavailable.

## Phase 4: VPS deployment artifacts

Create a `deploy/` directory and a root `deploy.sh`. Use configurable paths and avoid hard-coded assumptions where practical.

1. `deploy/.env.staging.example`: provide a staging template with placeholder secrets, `APP_ENV=staging`, `HOST=127.0.0.1`, `PORT=8080`, and a persistent SQLite path such as `sqlite:/var/www/laravel-rust/storage/database.sqlite`. Never include real secrets.
2. `deploy/laravel-rust.service`: create a systemd unit that runs `/var/www/laravel-rust/current/app` as a non-root account, reads `/var/www/laravel-rust/shared/.env`, restarts on failure, and uses reasonable resource and filesystem protections. Ensure directory and executable permissions match the chosen account.
3. `deploy/Caddyfile`: reverse proxy to `127.0.0.1:8080`, enable automatic HTTPS for a configured domain, enable `zstd` and `gzip` where supported, and add suitable security headers. Serve static assets directly only if the generated app has such assets and the path can be configured safely.
4. `deploy/setup-vps.sh`: provide one-time Ubuntu provisioning. Create `/var/www/laravel-rust/{releases,shared,storage}`, install Caddy using its current official instructions if it is missing, install the service and Caddy configuration, validate both configurations, and set ownership and permissions. Do not overwrite existing server configuration without a backup or a clear, safe update path. Document required domain, SSH, sudo, and secret setup.
5. `deploy.sh`:
   - Read `VPS_HOST`, `VPS_USER`, `VPS_ARCH` (default `x86_64-unknown-linux-musl`), and `APP_DIR` (default `/var/www/laravel-rust`) from the environment or an optional `.env.deploy`. Do not source this file as shell code without validating its format. Exclude it from version control and never upload it.
   - Fail early when required settings or tools are missing. Quote variables, use strict shell options, and avoid logging secrets.
   - Build locally with `cargo zigbuild --release --target "$VPS_ARCH"`. Build frontend assets only when the project has a frontend and its package manager and scripts are identified.
   - Create a unique release directory on the VPS and upload only the required binary and runtime assets with `rsync` over SSH. Do not upload local secrets, build caches, or the entire workspace.
   - Link the release to shared `.env` and persistent `storage`. Run migrations using the framework's verified command before switching traffic. Preserve the current release until health checks pass. Use an atomic symlink switch, then restart or reload the service as required.
   - Check the health endpoint on the VPS. If the check fails, restore the previous release and service state where possible, then report the failure.
   - Prune old releases only after a successful health check. Keep the current release and at least the three most recent releases.
   - Make the script executable.
6. Ensure scripts pass `bash -n`. Run `shellcheck` if it is installed. If it is missing, report that fact and provide the install command; do not claim it passed.

## Phase 5: Final verification and handoff

1. Review the final diff and confirm no unrelated user changes were overwritten.
2. Run the relevant Rust checks, cross-build, and shell checks that the local environment supports. Report each command and its result accurately.
3. Confirm `AGENTS.md` and `CLAUDE.md` are synchronized and that required generated files exist.
4. End with a short Indonesian handoff. Include:
   - What was created or changed.
   - Checks that passed and checks that could not run, with reasons.
   - One-time Ubuntu VPS setup steps, including required domain and secret configuration.
   - The exact command to run the first deployment.
   - Any unresolved decision, manual action, or operational limitation.

## Definition of done

- Laravel Rust is initialized in a location that preserves existing work.
- English agent instructions and project documentation follow ASD-STE100 principles where practical, and AI responses to the user are in Indonesian.
- The relevant Andrej Karpathy skills, Graphify, and Caveman setup is inspected, scoped, and verified or has a clear blocker report.
- The app builds for `x86_64-unknown-linux-musl`, or the exact environmental blocker is reported without claiming completion.
- Deployment artifacts exist, scripts pass the available syntax checks, and the deployment flow includes health validation and rollback handling.
- The final Indonesian handoff gives the actual setup and deployment commands and states the proof boundary.
