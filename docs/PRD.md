# Kilat Engine product requirements

Status: Proposed. Implementation and capacity measurements are pending.

## Goal

Ship a portfolio demo that shows how Laravel Rust handles a burst of competing stock claims while pushing live updates to spectators. Measure claim throughput, broadcast delivery, and resource use independently on the same 2 GB Ubuntu VPS.

## First release

- One simulated product per round. Seed a reproducible round with 100 units and a 60-second window.
- Guests can see the countdown, stock, and connection state. Signed-in participants can claim one unit per round.
- An operator command creates and lists rounds and provisions demo accounts. Each run gets a fresh round ID. Load-test accounts and rounds are restricted to staging.
- The sale page displays scheduled, active, sold-out, and ended states. Participants can recover their confirmed claim after refresh or retry.
- Payments, shipping, carts, open registration, auctions, and voting are outside the first release.

## Claim and broadcast guarantees

- Store initial and remaining stock, UTC opening and closing timestamps, and a monotonically increasing stock version per round. Enforce unique claims per round and account in the database.
- Use authenticated session identity. Enforce an inclusive opening time and exclusive closing time on the server. A previously confirmed claim remains retrievable after the round closes or sells out.
- Use a short transaction to conditionally decrement stock, increment the version, and insert the claim. Enforce stock and time predicates in the write path. Roll back the decrement if the insert fails. Concurrent duplicates resolve to the existing claim after rollback. Distinguish transient lock errors from sold out.
- Dispatch a versioned stock snapshot after commit through the database queue. Publish only round ID, remaining quantity, and version on the public sale channel. The browser derives the countdown from server timestamps.
- Keep a committed claim recoverable if dispatch fails after commit. Log the failure and reconcile from snapshots. The browser accepts newer versions for the current round and refreshes on initial subscription, reconnect, page focus, and at a bounded, jittered interval. Stale events and retries must preserve a confirmed claim.

## Browser interface and HTTP routes

Use same-origin web routes and Inertia with React. Apply session and CSRF protections to browser writes. Use the following route contracts.

| Route | Access | Contract |
| --- | --- | --- |
| `GET /sales/{sale}` | Public | Render the sale with timestamps, stock/version, and the current viewer's confirmation when available. |
| `GET /sales/{sale}/snapshot` | Public | Return round ID, opening and closing times, server time, stock, and version as JSON. Exclude viewer identity and claims. Disable shared caching of live state. |
| `POST /sales/{sale}/claims` | Signed in | Return JSON with 201 for a new claim, 200 with the same confirmation for a repeat, and 409 with a stable reason for scheduled, ended, or sold-out rounds. Use 401 for unauthenticated access, 404 for an unknown round, 429 for throttling, and 503 for exhausted transient contention. |
| `GET /login`, `POST /login`, `POST /logout` | Guest or signed in as appropriate | Sign in with provisioned credentials and end the session using the framework's session flow. |
| `GET /up` | Public | Preserve the framework health endpoint. |

Set the JSON Accept header explicitly for snapshot and claim requests. Confirm status codes and CSRF behavior through real HTTP tests. Public stock subscriptions need no custom channel-auth endpoint. Apply account-based claim throttling and sign-in throttling. Set and verify the limits before staging tests. Keep viewer-specific responses out of shared caches.

## Runtime and release

- Use the locked Laravel Rust version, SQLite, and the existing local release build and Caddy deploy path. Keep web and queue services separate, with one worker for the baseline. Run a loopback Reverb process behind Caddy TLS for staging benchmarks.
- Laravel Rust 0.1.4 documents bundled Reverb for development. A public portfolio release with live broadcasting requires a production-supported transport, such as managed Reverb, and its own smoke test. Record capacity results against the transport tested.
- Keep secrets on the server and expose only the browser-safe Reverb app key. Verify origins, HTTPS/WSS, session cookies, authenticated claims, and public event contents. Keep operator actions out of public routes and run services as unprivileged users.
- Record claim outcomes and latency, dispatch failures, queue lag, failed jobs, WebSocket disconnects, and CPU/RAM per process. Correlate metrics by round and omit credentials and personal data.
- Verify backup and restore with a consistent SQLite snapshot and rehearse service and release rollback. Record schema compatibility or a tested database recovery procedure before deployment.

## Acceptance and evidence

1. Run a controlled burst of 200 distinct authenticated accounts for 100 units inside the window. Expect exactly 100 unique confirmations including any bounded retries, zero stock, and no oversell. Report contention, rate limits, timeouts, and unexpected responses separately. Exercise duplicate claims, rollback, and both time boundaries.
2. From an external machine, test 100, 500, then 1,000 subscribed WebSocket clients. Hold each tier for five minutes and publish a known sequence of events. Record subscription success, disconnects, delivery fraction, p95 delivery latency, and resource use. Count successful subscriptions and received events.
3. Run HTTP-only contention, WebSocket fan-out, and combined workloads independently. Repeat the 200-claim burst at the highest stable WebSocket tier. Record p95 HTTP and commit-to-client latency, queue lag, SQLite lock errors, peak memory, swap growth, and restarts. Record hardware, versions, transport, and the exact workload with each result.
4. Interrupt Reverb and the worker independently and test client reconnect. Confirm committed claims remain accurate and the sale view converges to the database snapshot. Report the measured operating envelope and the first observed bottleneck. The 1,000-socket tier is an experiment target. A production-ready label requires verified integrity, security, recovery, and public transport evidence.

## References

- [Project deployment](../README.md#staging-vps)
- [Laravel Rust 0.1.4 broadcasting](https://docs.rs/crate/laravel-rust/0.1.4/source/docs/broadcasting.md)
- [Laravel Rust 0.1.4 WebSockets](https://docs.rs/crate/laravel-rust/0.1.4/source/docs/websockets.md)
- [SQLite write concurrency](https://www.sqlite.org/wal.html#concurrency)
