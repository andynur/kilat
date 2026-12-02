# Project Instructions

## Scope and language

- Write repository instructions, source code, comments, and project documents in English.
- Communicate with the user in Indonesian.
- Keep changes within the requested task. Preserve generated Laravel Rust conventions and existing user files.
- Read `app/AGENTS.md` before changing application code. Read the relevant skill in `app/.agents/skills/` before using a Laravel Rust API.

## Laravel Rust

- Use the installed crate documentation for `laravel-rust` 0.1.4. Do not infer APIs from Laravel PHP or another Rust framework.
- Use supported typed APIs and generated patterns, including `Valid<T>`, `Authenticated<T>`, `db::query!`, `route!`, `redirect!`, and `with(...)` when they apply.
- Follow the installed documentation for `#[model]`, `#[laravel::input]`, `#[job]`, and `#[workflow]` when they apply.
- Bind untrusted SQL values. Never concatenate untrusted input into SQL. Never bypass validation or authorization.
- Use SQLite for local development and staging. Keep migrations portable across SQLite and any later supported database.
- The framework reads `SERVER_HOST` and `SERVER_PORT`. Deployment maps `HOST` and `PORT` to those settings.
- The framework serves `/up`. Keep the health response lightweight.
- Run queue workers as the separate `laravel-rust-queue.service`. Do not assume the web process runs queued jobs.
- Keep `panic = "unwind"`, the Rust default. Laravel Rust catches and reports panics. Do not change it to `abort` without proving compatibility.

## Checks

- After a code change, run the relevant checks. Run `cargo check` and `cargo test` before declaring application work complete when the installed toolchain supports them.
- Run `bash -n` for shell scripts. Run ShellCheck when it is installed.
- Report the exact command and result. Do not claim a check passed unless it ran and passed.
- Do not upload `.env`, `.env.deploy`, build caches, or the full workspace during deployment.

## Agent workflow

- Think through assumptions before editing. Keep the solution simple and scoped.
- Make surgical changes. Do not clean up unrelated code.
- Define observable success conditions and verify them.
- Use the `karpathy-guidelines`, `graphify`, and `caveman` skills when they fit the task. Skills do not override these project rules or the user's language preference.

## Flash Sale Engine UI

- Read [DESIGN.md](DESIGN.md) for storefront direction and the [PRD](docs/PRD.md) for product behavior.
- For storefront design, implementation, or review, load the [Anti Slop core](.agents/skills/antislop/SKILL.md), [UI skill](.agents/skills/antislop-ui/SKILL.md), and [mobile layout skill](.agents/skills/antislop-layoutmobile/SKILL.md).
