# Flash Sale Engine task list

Close each task when its acceptance evidence is recorded.

- [x] **FS-00 — Repository layout.** Move the Laravel Rust application to the repository root and consolidate agent skills. Verified Rust and frontend checks, SQLite CI tests from a clean snapshot, fresh SQLite migrations, and deployment script syntax.
- [ ] **FS-01 — Round schema and fixtures.** Add round and claim models, migrations, and operator commands for fresh rounds and test accounts. Migrate a fresh SQLite DB and an existing starter DB. Verify a reproducible round with 100 units and a 60-second window, stock bounds, foreign keys, and a unique round/account pair.
- [ ] **FS-02 — Sessions and access.** After FS-01, add sign-in and sign-out for provisioned demo accounts. Verify session rotation, CSRF, throttling, rejected guest writes, and access limited to the signed-in viewer's claim.
- [ ] **FS-03 — Claims and snapshots.** After FS-02, implement the web route contracts in the [PRD](PRD.md). Use framework extractors where applicable and bind SQL values. Test new and repeat claims, exact time boundaries, sold out, lock handling, and rollback. Run concurrent claims against a shared file-backed SQLite database and reconcile stock and claim totals.
- [ ] **FS-04 — Broadcasting and Reverb.** After FS-03, publish versioned stock events through the queue after commit. Verify commit/rollback behavior and payload scope with a broadcast fake. Use a real worker and Reverb to prove delivery to two clients. Confirm a publish failure leaves the committed claim recoverable and records an actionable error.
- [ ] **FS-05 — Sale and sign-in UI.** After FS-03 and FS-04, build the storefront from [DESIGN.md](../DESIGN.md). Verify initial subscription races, stale events, reconnect, expired countdown, network retry, and claim recovery after refresh. Capture mobile and desktop screenshots and record keyboard, contrast, reduced-motion, and anti-slop review results.
- [ ] **FS-06 — Staging deployment and recovery.** After FS-05, extend the existing deploy path with a Reverb service, Caddy WSS routing, and operational instructions. Verify HTTPS/WSS, app health, authenticated claims, worker delivery, unprivileged services, and runtime limits. Rehearse service restart, release rollback, and SQLite backup/restore with disposable staging data.
- [ ] **FS-07 — Capacity benchmark.** After FS-06, build a reproducible external load harness for Pusher subscriptions and claim bursts. Exercise all workloads in the PRD. Record stock reconciliation, latency, errors, disconnects, delivery fraction, and VPS resource usage. Record the active SQLite journal settings and report any tuned run separately.
- [ ] **FS-08 — Public portfolio release.** After FS-07, verify the production-supported realtime transport, document demo access and operating limits, review dependency advisories, and publish a case study with measured staging results. Record security, recovery, and public smoke evidence before calling the release production-ready.

## File layout

Keep the generated application and deploy structure. Put sale and claim models in src/models/, routes in src/routes/web.rs, and sale, claim, and snapshot handlers under src/http/handlers/. Keep the transaction with the claim handler while it has one caller. Put broadcast events in src/events/ and sale pages and screen-local components under resources/js/pages/Sales/. Use tests/ for feature tests, deploy/ for operations, and add tools/load/ when the harness lands.

## Verification commands

From the repository root, run `cargo check`, `cargo test`, and `cargo fmt --check` for Rust changes. Use `cargo clippy --all-targets` during release verification. Run `npm run types:check`, `npm run check`, and `npm run build` for frontend changes. Run `bash -n` and ShellCheck when installed for changed deployment scripts. Record the exact commands, results, and staging evidence.
