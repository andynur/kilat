import { useCallback, useEffect, useRef, useState } from 'react';

export interface Stock {
    roundId: string;
    remainingStock: number;
    stockVersion: number;
}

export interface Snapshot extends Stock {
    opensAt: string;
    closesAt: string;
    serverTime: string;
}

const reverbKey = import.meta.env.VITE_REVERB_APP_KEY;

export function useSale(initial: Snapshot) {
    const { roundId } = initial;
    const [stock, setStock] = useState<Stock>(initial);
    const [schedule, setSchedule] = useState(() => ({
        opensAt: Date.parse(initial.opensAt),
        closesAt: Date.parse(initial.closesAt),
    }));
    const [now, setNow] = useState(() => Date.parse(initial.serverTime));
    const [connected, setConnected] = useState(false);
    const [stale, setStale] = useState(false);
    const clock = useRef({ server: now, local: 0 });
    const refresh = useRef<() => void>(() => {});
    const reconcile = useCallback(() => refresh.current(), []);

    useEffect(() => {
        const lifetime = new AbortController();
        const tick = () => {
            setNow(clock.current.server + performance.now() - clock.current.local);
        };
        clock.current.local = performance.now();
        const timer = globalThis.setInterval(tick, 250);
        let poll: ReturnType<typeof setTimeout>;
        let reading = false;
        let readAgain = false;

        function accept(update: Stock) {
            if (update.roundId === roundId) {
                setStock((previous) => (update.stockVersion > previous.stockVersion ? update : previous));
            }
        }

        async function readSnapshot() {
            if (reading) {
                readAgain = true;
                return;
            }
            reading = true;
            try {
                const response = await fetch(`/sales/${roundId}/snapshot`, {
                    headers: { Accept: 'application/json' },
                    cache: 'no-store',
                    signal: AbortSignal.any([lifetime.signal, AbortSignal.timeout(5000)]),
                });
                if (!response.ok) throw new Error('Snapshot request failed');
                const snapshot = (await response.json()) as Snapshot;
                if (snapshot.roundId !== roundId || lifetime.signal.aborted) return;

                const server = Date.parse(snapshot.serverTime);
                const opensAt = Date.parse(snapshot.opensAt);
                const closesAt = Date.parse(snapshot.closesAt);
                if (![server, opensAt, closesAt].every(Number.isFinite)) throw new Error('Invalid sale times');
                const received = performance.now();
                clock.current = {
                    server: Math.max(server, clock.current.server + received - clock.current.local),
                    local: received,
                };
                setSchedule({ opensAt, closesAt });
                tick();
                accept(snapshot);
                setStale(false);
            } catch {
                if (!lifetime.signal.aborted) setStale(true);
            } finally {
                reading = false;
                // A subscription acknowledgment can arrive during a pre-subscription read.
                if (readAgain && !lifetime.signal.aborted) {
                    readAgain = false;
                    void readSnapshot();
                }
            }
        }

        const read = () => void readSnapshot();
        function schedulePoll() {
            poll = setTimeout(
                () => {
                    if (!document.hidden) read();
                    schedulePoll();
                },
                12_000 + Math.random() * 6000,
            );
        }
        const onVisible = () => {
            if (!document.hidden) {
                tick();
                read();
            }
        };

        refresh.current = read;
        const disconnect = subscribe(roundId, accept, (subscribed) => {
            setConnected(subscribed);
            read();
        });
        read();
        schedulePoll();
        globalThis.addEventListener('focus', onVisible);
        globalThis.addEventListener('online', onVisible);
        document.addEventListener('visibilitychange', onVisible);

        return () => {
            lifetime.abort();
            disconnect();
            clearInterval(timer);
            clearTimeout(poll);
            globalThis.removeEventListener('focus', onVisible);
            globalThis.removeEventListener('online', onVisible);
            document.removeEventListener('visibilitychange', onVisible);
        };
    }, [roundId]);

    return { stock, ...schedule, now, connected, stale, reconcile, hasLiveTransport: Boolean(reverbKey) };
}

interface Envelope {
    event: string;
    channel?: string;
    data: string | Stock;
}

function subscribe(roundId: string, update: (stock: Stock) => void, status: (subscribed: boolean) => void) {
    if (!reverbKey) return () => {};

    const scheme = location.protocol === 'https:' || import.meta.env.VITE_REVERB_SCHEME === 'https' ? 'wss' : 'ws';
    const host = import.meta.env.VITE_REVERB_HOST || location.hostname;
    const configuredPort = import.meta.env.VITE_REVERB_PORT;
    const port = configuredPort ?? (host === location.hostname ? location.port : '');
    const url = `${scheme}://${host}${port ? `:${port}` : ''}/app/${encodeURIComponent(reverbKey)}?protocol=7`;
    const channel = `sales.${roundId}`;
    let socket: WebSocket | undefined;
    let retry: ReturnType<typeof setTimeout>;
    let idle: ReturnType<typeof setTimeout>;
    let stopped = false;
    let delay = 1000;

    function connect() {
        const connection = new WebSocket(url);
        socket = connection;
        const send = (event: string, data: object = {}) => connection.send(JSON.stringify({ event, data }));
        let activityMilliseconds = 30_000;
        let subscribed = false;
        const watch = () => {
            clearTimeout(idle);
            idle = setTimeout(() => {
                if (connection.readyState === WebSocket.OPEN) send('pusher:ping');
                idle = setTimeout(() => connection.close(), 8000);
            }, activityMilliseconds);
        };
        idle = setTimeout(() => connection.close(), 8000);

        connection.onmessage = ({ data }: MessageEvent<string>) => {
            if (stopped) return;
            try {
                const message = JSON.parse(data) as Envelope;
                if (subscribed) watch();
                if (message.event === 'pusher:connection_established') {
                    const { activity_timeout: timeout } = JSON.parse(message.data as string) as {
                        activity_timeout?: number;
                    };
                    if (timeout && timeout > 0) activityMilliseconds = Math.min(timeout * 1000, 30_000);
                    send('pusher:subscribe', { channel });
                } else if (message.event === 'pusher_internal:subscription_succeeded' && message.channel === channel) {
                    subscribed = true;
                    watch();
                    delay = 1000;
                    status(true);
                } else if (message.event === 'pusher:ping') {
                    send('pusher:pong');
                } else if (message.event === 'pusher:error') {
                    connection.close();
                } else if (subscribed && message.event === 'stock.updated' && message.channel === channel) {
                    const payload =
                        typeof message.data === 'string' ? (JSON.parse(message.data) as Stock) : message.data;
                    if (
                        payload &&
                        Number.isSafeInteger(payload.stockVersion) &&
                        Number.isSafeInteger(payload.remainingStock) &&
                        payload.remainingStock >= 0
                    ) {
                        update(payload);
                    }
                }
            } catch {
                // Ignore invalid messages without discarding the last known stock.
            }
        };
        connection.onclose = () => {
            clearTimeout(idle);
            if (stopped) return;
            status(false);
            retry = setTimeout(connect, delay + Math.random() * 250);
            delay = Math.min(delay * 2, 15_000);
        };
    }

    connect();
    return () => {
        stopped = true;
        clearTimeout(retry);
        clearTimeout(idle);
        socket?.close();
    };
}
