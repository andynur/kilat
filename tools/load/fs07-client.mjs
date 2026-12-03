// Run on the load generator with Node 24. The target is an authorized disposable sale.
import { readFile, writeFile } from 'node:fs/promises';
import { setTimeout as sleep } from 'node:timers/promises';

const [, , mode, configPath] = process.argv;
const config = JSON.parse(await readFile(configPath, 'utf8'));
const { http, ws, round, clients = 0, hold = 300, expect = 10, connectBatch = 50, sessionFile } = config;
if (!Number.isInteger(connectBatch) || connectBatch < 1 || connectBatch > 50) {
    throw new Error('connectBatch must be an integer from 1 to 50');
}
const channel = mode === 'fanout' ? `benchmark.fs07.${round}` : `sales.${round}`;
const sale = `/sales/${round}`;
const retryable = new Set(['contention', 'timeout', 'network']);
const emit = (value) => console.log(JSON.stringify(value));

async function request(path, { cookies, form, post = false } = {}) {
    const headers = { Accept: path === '/login' && !post ? 'text/html' : 'application/json' };
    if (cookies) {
        headers.Cookie = Object.entries(cookies)
            .map(([name, value]) => `${name}=${value}`)
            .join('; ');
        headers['X-XSRF-TOKEN'] = decodeURIComponent(cookies['XSRF-TOKEN']);
    }
    return fetch(new URL(path, http), {
        method: post ? 'POST' : 'GET',
        redirect: 'manual',
        headers,
        body: form && new URLSearchParams(form),
        signal: AbortSignal.timeout(25_000),
    });
}

async function signIn(account) {
    const password = process.env.KILAT_FIXTURE_PASSWORD;
    if (!password) throw new Error('Set KILAT_FIXTURE_PASSWORD for the fixture accounts');
    const cookies = (response) =>
        Object.fromEntries(response.headers.getSetCookie().map((header) => header.split(';', 1)[0].split(/=(.*)/s, 2)));
    const guest = await request('/login');
    await guest.body.cancel();
    if (guest.status !== 200) throw new Error(`Login page returned ${guest.status}`);
    const response = await request('/login', {
        post: true,
        cookies: cookies(guest),
        form: { email: `demo-${account}@example.test`, password },
    });
    await response.body.cancel();
    if (response.status !== 302) throw new Error(`Sign-in ${account} returned ${response.status}`);
    const session = cookies(response);
    if (!session['XSRF-TOKEN']) throw new Error('Missing signed-in CSRF cookie');
    return session;
}

async function snapshot() {
    const response = await request(`${sale}/snapshot`);
    const result = await response.json();
    if (
        response.status !== 200 ||
        !response.headers.get('cache-control')?.includes('no-store') ||
        result.roundId !== String(round) ||
        !Number.isInteger(result.stockVersion) ||
        !Number.isInteger(result.remainingStock)
    ) {
        throw new Error(`Invalid snapshot response (${response.status})`);
    }
    return result;
}

async function claim(cookies) {
    const attempts = [];
    for (let attempt = 0; attempt < 3; attempt++) {
        const start = performance.now();
        let status;
        let outcome;
        let claimId;
        try {
            const response = await request(`${sale}/claims`, { post: true, cookies });
            status = response.status;
            const body = await response.text().then((raw) => {
                try {
                    return JSON.parse(raw);
                } catch {
                    return {};
                }
            });
            if ([200, 201].includes(status) && typeof body.claimId === 'string') {
                outcome = status === 201 ? 'created' : 'repeat';
                claimId = body.claimId;
            } else if (status === 409 && ['scheduled', 'ended', 'sold_out'].includes(body.reason)) {
                outcome = body.reason;
            } else if (status === 503 && body.reason === 'contention') {
                outcome = 'contention';
            } else {
                outcome = status === 429 ? 'rate_limited' : 'unexpected';
            }
        } catch (error) {
            outcome = error.name === 'TimeoutError' ? 'timeout' : 'network';
        }
        attempts.push({ status, outcome, claimId, ms: performance.now() - start, at: Date.now() });
        if (!retryable.has(outcome) || attempt === 2) break;
        await sleep(100 * (attempt + 1));
    }
    return attempts;
}

function subscribe() {
    const records = Array.from({ length: clients }, () => ({
        subscriptions: 0,
        disconnects: 0,
        errors: 0,
        invalid: 0,
        duplicates: 0,
        events: {},
        view: [],
    }));
    const sockets = new Map();
    let poll;
    let stopping = false;

    function update(record, stock, source) {
        if (stock.stockVersion > (record.view.at(-1)?.[1] ?? -1)) {
            record.view.push([source, stock.stockVersion, stock.remainingStock, Date.now()]);
        }
    }

    function refresh(record, source) {
        const reconnect = source === 'subscription_snapshot' && record.subscriptions > 1;
        snapshot()
            .then((stock) => {
                if (reconnect) {
                    record.reconnectSnapshots ??= [];
                    record.reconnectSnapshots.push([stock.stockVersion, stock.remainingStock]);
                }
                update(record, stock, source);
            })
            .catch(() => record.errors++);
    }

    function connect(record) {
        if (stopping) return;
        // Node's WebSocket accepts an Origin header in its init object.
        const socket = new WebSocket(ws, { headers: { Origin: new URL(http).origin } });
        sockets.set(record, socket);
        const deadline = setTimeout(() => {
            record.errors++;
            socket.close();
        }, 15_000);
        let subscribed = false;
        socket.addEventListener('message', ({ data }) => {
            const at = Date.now();
            try {
                const message = JSON.parse(data);
                const send = (event, data = {}) => socket.send(JSON.stringify({ event, data }));
                if (message.event === 'pusher:connection_established') {
                    send('pusher:subscribe', { channel });
                } else if (message.event === 'pusher:ping') {
                    send('pusher:pong');
                } else if (message.event === 'pusher:error') {
                    record.errors++;
                } else if (
                    message.event === 'pusher_internal:subscription_succeeded' &&
                    message.channel === channel &&
                    !subscribed
                ) {
                    clearTimeout(deadline);
                    subscribed = true;
                    record.subscriptions++;
                    if (mode === 'recovery') {
                        refresh(record, 'subscription_snapshot');
                    }
                } else if (
                    subscribed &&
                    message.channel === channel &&
                    message.event === (mode === 'fanout' ? 'fs07.sample' : 'stock.updated')
                ) {
                    const payload = typeof message.data === 'string' ? JSON.parse(message.data) : message.data;
                    const sequence = mode === 'fanout' ? payload.sequence : payload.stockVersion;
                    if (
                        !Number.isInteger(sequence) ||
                        sequence < 1 ||
                        sequence > expect ||
                        (mode !== 'fanout' &&
                            (Object.keys(payload).sort().join() !== 'remainingStock,roundId,stockVersion' ||
                                payload.roundId !== String(round) ||
                                payload.remainingStock !== 100 - sequence))
                    ) {
                        record.invalid++;
                    } else if (Object.hasOwn(record.events, sequence)) {
                        record.duplicates++;
                    } else {
                        record.events[sequence] = at;
                        if (mode === 'recovery') update(record, payload, 'event');
                    }
                }
            } catch {
                record.invalid++;
            }
        });
        socket.addEventListener('error', () => {
            if (!stopping) record.errors++;
        });
        socket.addEventListener('close', ({ code }) => {
            clearTimeout(deadline);
            if (stopping) return;
            record.closeCodes ??= {};
            record.closeCodes[code] = (record.closeCodes[code] ?? 0) + 1;
            if (subscribed) record.disconnects++;
            if (mode === 'recovery') setTimeout(() => connect(record), 1000);
        });
    }

    return {
        records,
        async start() {
            for (let offset = 0; offset < clients; offset += connectBatch) {
                for (const record of records.slice(offset, offset + connectBatch)) connect(record);
                await sleep(100);
            }
            if (mode === 'recovery') {
                poll = setInterval(() => {
                    for (const record of records) refresh(record, 'poll');
                }, 12_000);
            }
            const deadline = performance.now() + 15_000;
            while (records.some((record) => !record.subscriptions) && performance.now() < deadline) {
                await sleep(100);
            }
        },
        stop() {
            stopping = true;
            clearInterval(poll);
            for (const socket of sockets.values()) socket.close();
        },
    };
}

if (mode === 'sessions') {
    const sessions = [];
    for (let account = 1; account <= 200; account++) {
        if (account > 1 && account % 5 === 1) await sleep(61_000);
        sessions.push(await signIn(account));
    }
    await writeFile(sessionFile, JSON.stringify(sessions), { mode: 0o600, flag: 'wx' });
    emit({ sessions: sessions.length });
} else if (mode === 'one') {
    const account = Number(process.argv[4]);
    if (!Number.isInteger(account) || account < 1 || account > 200) {
        throw new Error('Supply an account number from 1 through 200');
    }
    const sessions = JSON.parse(await readFile(sessionFile, 'utf8'));
    emit({ round, attempts: await claim(sessions[account - 1]) });
} else {
    if (!['http', 'fanout', 'combined', 'recovery'].includes(mode)) throw new Error('Unknown workload');
    const burst = mode === 'http' || mode === 'combined';
    const sessions = burst ? JSON.parse(await readFile(sessionFile, 'utf8')) : [];
    if (burst && (sessions.length !== 200 || new Set(sessions.map(JSON.stringify)).size !== 200)) {
        throw new Error('Provide 200 distinct sign-in sessions');
    }
    const group = subscribe();
    try {
        await group.start();
        const started = performance.now();
        const start = Date.now();
        const initiallySubscribed = group.records.filter((r) => r.subscriptions).length;
        emit({
            ready: true,
            mode,
            round,
            start,
            clients,
            subscribed: initiallySubscribed,
        });
        if (burst) {
            const initial = await snapshot();
            if (initial.stockVersion !== 0 || initial.remainingStock !== 100) throw new Error('Use a fresh round');
            const delay = Date.parse(initial.opensAt) - Date.parse(initial.serverTime);
            if (delay > 45_000 || Date.parse(initial.closesAt) - Date.parse(initial.serverTime) < 30_000) {
                throw new Error('Schedule a fresh round close to the burst');
            }
            if (delay > 0) await sleep(delay + 250);
        }
        const burstStarted = performance.now();
        const burstStart = burst ? Date.now() : null;
        const claims = burst ? await Promise.all(sessions.map(claim)) : [];
        if (clients) {
            const deadline = (mode === 'combined' ? burstStarted : started) + hold * 1000;
            while (performance.now() < deadline) {
                await sleep(Math.ceil(deadline - performance.now()));
            }
        }
        const final = mode === 'fanout' ? null : await snapshot();
        const report = {
            mode,
            round,
            node: process.version,
            start,
            end: Date.now(),
            observedSeconds: (performance.now() - started) / 1000,
            hold,
            expect,
            claims,
            burstStart,
            initiallySubscribed,
            clients: group.records,
            snapshot: final,
        };
        await new Promise((resolve, reject) => {
            process.stdout.write(JSON.stringify(report) + '\n', (error) => (error ? reject(error) : resolve()));
        });
    } finally {
        group.stop();
    }
    // The observation window ends before closing-handshake and HTTP keepalive timers.
    process.exit(0);
}
