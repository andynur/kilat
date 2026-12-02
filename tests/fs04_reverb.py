"""Verify the database worker and Reverb over loopback using disposable SQLite."""

import argparse
from contextlib import contextmanager
import json
from pathlib import Path
import select
import socket
import sqlite3
import subprocess
import tempfile

from fs03_http import BINARY, Fixture


CLIENTS = """
const assert = require('node:assert/strict');
const [url, channel, payload] = process.argv.slice(1);
const sockets = new Set();
const deliveries = new Set();
let subscribed = 0;
for (let i = 0; i < 2; i++) {
    const client = new WebSocket(url);
    client.onerror = () => { throw new Error('Reverb connection failed'); };
    client.onmessage = ({ data }) => {
        const message = JSON.parse(data);
        switch (message.event) {
            case 'pusher:connection_established':
                sockets.add(JSON.parse(message.data).socket_id);
                client.send(JSON.stringify({ event: 'pusher:subscribe', data: { channel } }));
                break;
            case 'pusher_internal:subscription_succeeded':
                assert.equal(message.channel, channel);
                if (++subscribed === 2) {
                    assert.equal(sockets.size, 2);
                    console.log('subscribed');
                }
                break;
            case 'stock.updated':
                assert.equal(message.channel, channel);
                assert.deepEqual(JSON.parse(message.data), JSON.parse(payload));
                deliveries.add(client);
                client.close();
                if (deliveries.size === 2) process.exit(0);
                break;
            default:
                throw new Error(data);
        }
    };
}
setTimeout(() => { throw new Error('Timed out waiting for both stock events'); }, 15000);
"""


@contextmanager
def background(*args, **options):
    with subprocess.Popen(args, **options) as process:
        try:
            yield process
        finally:
            if process.poll() is None:
                process.kill()


def assert_recoverable(fixture, round_id, session, confirmation):
    assert fixture.claim(round_id, session) == (200, confirmation)
    assert fixture.reconcile(round_id, {confirmation["claimId"]}) == (100, 99, 1)
    status, body, _, _ = fixture.request("GET", f"/sales/{round_id}/snapshot")
    snapshot = json.loads(body)
    assert status == 200 and (snapshot["remainingStock"], snapshot["stockVersion"]) == (99, 1)


def verify_failures(fixture):
    # Hold a loopback port without a listener so the worker's real Reverb requests fail.
    with socket.socket() as unavailable:
        unavailable.bind(("127.0.0.1", 0))
        fixture.env["REVERB_PORT"] = str(unavailable.getsockname()[1])
        with fixture.server("database"):
            session = fixture.sign_in(1)
            round_id = fixture.round()
            status, confirmation = fixture.claim(round_id, session)
            assert status == 201, (status, confirmation)
            with sqlite3.connect(fixture.database) as db:
                assert db.execute("SELECT COUNT(*) FROM jobs").fetchone() == (1,)

            subprocess.run(
                [BINARY, "queue:work", "database", "--max-jobs=3", "--sleep=1"],
                cwd=fixture.directory, env=fixture.env, check=True, timeout=60,
            )
            with sqlite3.connect(fixture.database) as db:
                assert db.execute("SELECT COUNT(*) FROM jobs").fetchone() == (0,)
                [(payload, error)] = db.execute("SELECT payload, error FROM failed_jobs").fetchall()
                assert f"sales.{round_id}" in payload and "stock.updated" in payload, payload
                assert "couldn't send the broadcast to Reverb" in error, error
                db.execute(
                    "CREATE TRIGGER reject_broadcast_job BEFORE INSERT ON jobs "
                    "BEGIN SELECT RAISE(ABORT, 'forced queue insert failure'); END"
                )
            assert_recoverable(fixture, round_id, session, confirmation)
            print("Reverb outage exhausted worker retries and recorded a recoverable failed broadcast.")

            round_id = fixture.round()
            status, confirmation = fixture.claim(round_id, session)
            assert status == 201, (status, confirmation)
            assert_recoverable(fixture, round_id, session, confirmation)
            log = (fixture.directory / "server.log").read_text()
            assert "Could not enqueue committed stock update" in log and "forced queue insert failure" in log
            print("Queue insert failure logged the cause and preserved the HTTP claim and snapshot.")


def verify_delivery(fixture, reverb_bin):
    with socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        port = listener.getsockname()[1]
    fixture.env.update(REVERB_PORT=str(port), REVERB_SERVER_PORT=str(port))
    round_id = fixture.round()
    channel = f"sales.{round_id}"
    payload = {"roundId": str(round_id), "remainingStock": 99, "stockVersion": 1}
    url = f"ws://127.0.0.1:{port}/app/{fixture.env['REVERB_APP_KEY']}?protocol=7"

    # Wait for Reverb's startup line before dialing its WebSocket endpoint.
    with background(reverb_bin, "reverb:start", cwd=fixture.directory, env=fixture.env,
                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True) as reverb:
        assert select.select([reverb.stdout], [], [], 8)[0], "Reverb startup timed out"
        started = reverb.stdout.readline()
        assert "Reverb running at" in started, started
        with fixture.server("database"), background(
            "node", "-e", CLIENTS, url, channel, json.dumps(payload), stdout=subprocess.PIPE, text=True,
        ) as clients:
            assert select.select([clients.stdout], [], [], 8)[0], "Clients did not subscribe"
            assert clients.stdout.readline().strip() == "subscribed"
            session = fixture.sign_in(1)
            status, confirmation = fixture.claim(round_id, session)
            assert status == 201, (status, confirmation)
            with sqlite3.connect(fixture.database) as db:
                assert db.execute("SELECT COUNT(*) FROM jobs").fetchone() == (1,)
            fixture.command("queue:work", "database", "--stop-when-empty")
            assert clients.wait(timeout=16) == 0, "Both clients must receive the stock update"
            assert_recoverable(fixture, round_id, session, confirmation)
            print("Two distinct public WebSocket clients received the exact queued stock update.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--failure-only", action="store_true")
    parser.add_argument("--reverb-bin", type=Path, default=BINARY)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="kilat-fs04-") as directory:
        fixture = Fixture(directory)
        fixture.env.update(
            QUEUE_CONNECTION="database", BROADCAST_CONNECTION="reverb",
            REVERB_APP_ID="fs04-app", REVERB_APP_KEY="fs04-key", REVERB_APP_SECRET="fs04-local-secret",
            REVERB_HOST="127.0.0.1", REVERB_SERVER_HOST="127.0.0.1", REVERB_SCHEME="http",
            LOG_CHANNEL="stderr", LOG_LEVEL="info",
        )
        if not args.failure_only:
            verify_delivery(fixture, args.reverb_bin.resolve())
        verify_failures(fixture)
