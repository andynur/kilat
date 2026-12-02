# Project Instructions

## Scope and language

- Write repository instructions, source code, comments, and project documents in English.
- Communicate with the user in Indonesian.
- Keep changes within the requested task. Preserve generated Laravel Rust conventions and existing user files.
- Read the relevant framework skill in `.agents/skills/` before using a Laravel Rust API.

## Project layout

- `src/app.rs` — Application configuration (`Application::configure()`), migrations, auth, routing, and middleware.
- `src/routes/` — Route definitions (`web.rs`, `api.rs`, `channels.rs`).
- `src/http/handlers/` — Request handlers organized by resource.
- `src/http/middleware/` — Application middleware (including `HandleInertiaRequests`).
- `src/models/` — Database models and factories.
- `src/config/` — Application configuration structs.
- `src/console/` — Console commands.
- `src/events/` & `src/listeners/` — Application events and listeners.
- `database/migrations/` — SQL migrations.
- `resources/js/pages/` — Inertia React page components.
- `tests/` — Feature and direct component tests (`#[laravel::test]`).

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

- Check sibling files before adding new code and match the application's existing patterns. Be disciplined about creating new folders—organize cleanly by domain, keep a model's factory and policy in the same file as the model, and group small sets of events or listeners together rather than splitting every type into its own file.
- Keep handlers lean and resource-oriented, using standard CRUD actions (`index`, `show`, `create`, `store`, `edit`, `update`, `destroy`). When an operation doesn't fit those verbs, create a focused sub-resource handler module rather than adding custom verb functions to an existing resource.
- Write expressive, direct, idiomatic Rust. Favor clear domain names, short cohesive functions, and shallow structure over layers of indirection (no speculative repositories or abstract wrappers). Use comments sparingly—only for a non-obvious *why*, never to narrate what the code does.
- Keep tests straightforward and focused on app behavior. Write HTTP feature tests (`app.get`, `app.post`, etc.) with subsystem fakes (`queue::fake`, `mail::fake`, etc.), and test jobs, listeners, and scheduled logic directly in their own test files. Verify changes with real tests rather than throwaway scripts, and do not test framework behavior itself.

## Checks

- After a code change, run the relevant checks. Run `cargo check` and `cargo test` before declaring application work complete when the installed toolchain supports them.
- Run `bash -n` for shell scripts. Run ShellCheck when it is installed.
- Report the exact command and result. Do not claim a check passed unless it ran and passed.
- Do not upload `.env`, `.env.deploy`, build caches, or the full workspace during deployment.

## Local commands

- Run tests: `cargo test` (filter by name, e.g. `cargo test posts`)
- Run app commands: `laravel <command>` (e.g. `laravel route:list`, `laravel list`, `laravel migrate`), or `cargo run -- <command>` if the `laravel` CLI is not installed
- Lint Rust: `cargo clippy --all-targets`
- Format Rust: `cargo fmt`
- Typecheck frontend: `npm run types:check`
- Lint/format frontend: `npm run check` / `npm run check:fix`
- Build frontend assets: `npm run build` (or `npm run build:ssr` for SSR)

## Framework skills

Load the relevant skill under `.agents/skills/` when working on these areas:

- `writing-laravel-rust-apps` — Locating version-matched framework docs, application structure, resource handlers, action functions, and Rust style.
- `database-and-models` — Models, typed queries, relationships, forward-only migrations, schema builder, and factories.
- `validation-and-input` — Typed request bodies (`Valid<T>`), query structs (`Query<T>`), authorization hooks, and custom rules.
- `auth-and-authorization` — Session/request authentication, auth pages, `#[policy]` structs, and permission checks.
- `queues-and-workflows` — Queued jobs, durable workflows, events, listeners, and scheduled tasks.
- `testing-laravel-rust-apps` — Writing feature tests, database/factory/seeder setup, faking subsystems, and testing jobs and scheduled code directly.
- `inertia-frontend` — Building Inertia v3 + React + TypeScript pages, forms, shared props, and Vite Plus assets.

## Agent workflow

- Think through assumptions before editing. Keep the solution simple and scoped.
- Make surgical changes. Do not clean up unrelated code.
- Define observable success conditions and verify them.
- Use the `karpathy-guidelines`, `graphify`, and `caveman` skills when they fit the task. Skills do not override these project rules or the user's language preference.

## Kilat Engine storefront

- Read [DESIGN.md](DESIGN.md) for storefront direction and the [PRD](docs/PRD.md) for product behavior.
- For storefront design, implementation, or review, load the [Anti Slop core](.agents/skills/antislop/SKILL.md), [UI skill](.agents/skills/antislop-ui/SKILL.md), and [mobile layout skill](.agents/skills/antislop-layoutmobile/SKILL.md).
