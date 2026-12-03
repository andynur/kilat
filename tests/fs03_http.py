"""Exercise the built Kilat binary over loopback with disposable file-backed SQLite."""

import base64
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager
from datetime import datetime, timedelta, timezone
from http.client import HTTPConnection
from http.cookies import SimpleCookie
import json
import os
from pathlib import Path
import secrets
import socket
import sqlite3
import subprocess
import tempfile
from threading import Barrier
import time
from urllib.parse import unquote, urlencode


ROOT = Path(__file__).resolve().parent.parent
BINARY = ROOT / "target/debug/kilat"
PASSWORD = "local-fs03-fixture"
ACCOUNTS = 200


class Fixture:
    def __init__(self, directory):
        self.directory = Path(directory)
        self.database = self.directory / "sale.sqlite"
        for name in ("resources", "public"):
            (self.directory / name).symlink_to(ROOT / name, target_is_directory=True)
        with socket.socket() as listener:
            listener.bind(("127.0.0.1", 0))
            self.port = listener.getsockname()[1]
        self.env = {
            "PATH": os.environ["PATH"],
            "APP_ENV": "staging",
            "APP_KEY": "base64:" + base64.b64encode(secrets.token_bytes(32)).decode(),
            "APP_URL": f"http://127.0.0.1:{self.port}",
            "SERVER_HOST": "127.0.0.1",
            "SERVER_PORT": str(self.port),
            "DATABASE_URL": f"sqlite://{self.database}?mode=rwc",
            "SESSION_COOKIE": "kilat_fs03_session",
            "BCRYPT_ROUNDS": "4",
            "KILAT_FIXTURE_PASSWORD": PASSWORD,
            "OTEL_SDK_DISABLED": "true",
            "INERTIA_SSR": "false",
        }
        self.command("migrate", "--no-interaction")
        self.command("sales:accounts:provision", f"--count={ACCOUNTS}", "--no-interaction")

    def command(self, *args):
        result = subprocess.run(
            [BINARY, *args], cwd=self.directory, env=self.env,
            check=True, stdout=subprocess.PIPE, text=True, timeout=30,
        )
        return result.stdout.strip()

    @contextmanager
    def server(self, driver):
        env = self.env | {"CACHE_STORE": driver, "SESSION_DRIVER": driver}
        with (self.directory / "server.log").open("w+") as log:
            server = subprocess.Popen([BINARY], cwd=self.directory, env=env, stdout=log, stderr=log)
            try:
                for _ in range(100):
                    try:
                        if self.request("GET", "/up")[0] == 200:
                            break
                    except ConnectionRefusedError:
                        if server.poll() is not None:
                            break
                    time.sleep(0.02)
                else:
                    raise RuntimeError("Loopback health check timed out")
                assert server.poll() is None, "Kilat exited before serving requests"
                yield
            except Exception:
                log.seek(0)
                print(log.read()[-2400:])
                raise
            finally:
                if server.poll() is None:
                    server.terminate()
                    server.wait(timeout=5)

    def request(self, method, path, cookies=None, *, csrf=True, form=None):
        headers = {"Accept": "text/html" if path == "/login" and method == "GET" else "application/json"}
        if cookies:
            headers["Cookie"] = "; ".join(f"{key}={value}" for key, value in cookies.items())
            if csrf:
                headers["X-XSRF-TOKEN"] = unquote(cookies["XSRF-TOKEN"])
        if form is not None:
            headers["Content-Type"] = "application/x-www-form-urlencoded"
        connection = HTTPConnection("127.0.0.1", self.port, timeout=25)
        try:
            connection.request(method, path, urlencode(form) if form is not None else None, headers)
            response = connection.getresponse()
            body = response.read().decode()
            jar = SimpleCookie()
            for key, value in response.getheaders():
                if key.lower() == "set-cookie":
                    jar.load(value)
            return response.status, body, {key: item.value for key, item in jar.items()}, dict(response.getheaders())
        finally:
            connection.close()

    def sign_in(self, account):
        status, _, guest, _ = self.request("GET", "/login")
        assert status == 200, status
        status, body, session, _ = self.request(
            "POST", "/login", guest,
            form={"email": f"demo-{account}@example.test", "password": PASSWORD},
        )
        assert status == 302, (status, body[:200])
        return session

    def round(self, *, seconds_since_open=0):
        opens = datetime.now(timezone.utc) - timedelta(seconds=seconds_since_open)
        return int(self.command("sales:round:create", f"--opens-at={opens.isoformat()}").splitlines()[-1])

    def claim(self, round_id, cookies, *, csrf=True):
        status, body, _, _ = self.request("POST", f"/sales/{round_id}/claims", cookies, csrf=csrf)
        try:
            return status, json.loads(body)
        except json.JSONDecodeError:
            return status, body[:200]

    def reconcile(self, round_id, confirmations):
        with sqlite3.connect(self.database) as db:
            stock = db.execute(
                "SELECT initial_stock, remaining_stock, stock_version FROM sale_rounds WHERE id = ?", (round_id,)
            ).fetchone()
            claims = db.execute("SELECT id, user_id FROM claims WHERE sale_round_id = ?", (round_id,)).fetchall()
        assert stock == (100, 100 - len(claims), len(claims)), (stock, len(claims))
        assert {str(claim_id) for claim_id, _ in claims} == confirmations
        assert len({user_id for _, user_id in claims}) == len(confirmations)
        return stock


def burst(fixture, round_id, sessions):
    ready = Barrier(len(sessions))

    def claim(cookies):
        ready.wait(timeout=15)
        return fixture.claim(round_id, cookies)

    with ThreadPoolExecutor(max_workers=len(sessions)) as pool:
        return list(pool.map(claim, sessions))


def verify_lock(fixture):
    # Isolate the stock transaction from the session and throttle store writes.
    with fixture.server("memory"):
        session = fixture.sign_in(1)
        round_id = fixture.round()
        with sqlite3.connect(fixture.database) as writer:
            writer.execute("BEGIN IMMEDIATE")
            response = fixture.claim(round_id, session)
            assert response == (503, {"reason": "contention"}), response
        assert fixture.reconcile(round_id, set()) == (100, 100, 0)
        status, body = fixture.claim(round_id, session)
        assert status == 201, (status, body)
        assert fixture.reconcile(round_id, {body["claimId"]}) == (100, 99, 1)
        print("Held SQLite writer lock returned 503; retry committed one claim.")

        expiring = fixture.round(seconds_since_open=57)
        with sqlite3.connect(fixture.database) as writer, ThreadPoolExecutor(1) as pool:
            writer.execute("BEGIN IMMEDIATE")
            pending = pool.submit(fixture.claim, expiring, session)
            time.sleep(3.2)
            assert not pending.done(), "Claim did not wait for the writer lock"
            writer.rollback()
            response = pending.result()
            assert response == (409, {"reason": "ended"}), response
        assert fixture.reconcile(expiring, set()) == (100, 100, 0)
        print("Claim waiting across closing time returned ended with stock intact.")


def verify_concurrency(fixture):
    with fixture.server("database"):
        sessions = []
        for account in range(1, ACCOUNTS + 1):
            # Setup uses one loopback IP. Reset its sign-in quota between batches.
            if account % 5 == 1:
                with sqlite3.connect(fixture.database) as db:
                    db.execute("DELETE FROM cache")
            sessions.append(fixture.sign_in(account))

        duplicate_round = fixture.round()
        assert fixture.claim(duplicate_round, sessions[0], csrf=False)[0] == 419
        assert fixture.claim(duplicate_round, None, csrf=False)[0] == 419
        _, _, guest, _ = fixture.request("GET", "/login")
        assert fixture.claim(duplicate_round, guest)[0] == 401
        assert fixture.claim(99999, sessions[0])[0] == 404

        duplicates = burst(fixture, duplicate_round, [sessions[0]] * 8)
        statuses = Counter(status for status, _ in duplicates)
        assert statuses == {201: 1, 200: 7}, duplicates
        confirmations = {body["claimId"] for _, body in duplicates}
        assert fixture.reconcile(duplicate_round, confirmations) == (100, 99, 1)
        assert fixture.claim(duplicate_round, sessions[0])[0] == 200
        assert fixture.claim(duplicate_round, sessions[0])[0] == 429
        print("HTTP 419, 401, 404 and 429 verified. Eight concurrent duplicates shared one confirmation.")

        # Account 1 used up its quota in the duplicate test. Reset the local fixture's cache.
        with sqlite3.connect(fixture.database) as db:
            db.execute("DELETE FROM cache")
            journal = db.execute("PRAGMA journal_mode").fetchone()[0]
        round_id = fixture.round()
        responses = burst(fixture, round_id, sessions)
        statuses = Counter(status for status, _ in responses)
        print(f"SQLite journal={journal}; {ACCOUNTS} simultaneous claims: {dict(sorted(statuses.items()))}")
        assert statuses == {201: 100, 409: 100}, responses[:20]
        assert all(body == {"reason": "sold_out"} for status, body in responses if status == 409)
        confirmations = {body["claimId"] for status, body in responses if status == 201}
        assert fixture.reconcile(round_id, confirmations) == (100, 0, 100)
        status, body, _, headers = fixture.request("GET", f"/sales/{round_id}/snapshot")
        snapshot = json.loads(body)
        assert status == 200 and "no-store" in headers["cache-control"]
        assert set(snapshot) == {"roundId", "opensAt", "closesAt", "serverTime", "remainingStock", "stockVersion"}
        assert (snapshot["remainingStock"], snapshot["stockVersion"]) == (0, 100)
        print("Reconciled 100 unique confirmations, stock 0 and version 100.")

        with sqlite3.connect(fixture.database) as writer:
            writer.execute("BEGIN IMMEDIATE")
            response = fixture.claim(round_id, sessions[0])
            assert response == (503, {"reason": "contention"}), response
        assert fixture.reconcile(round_id, confirmations) == (100, 0, 100)
        print("Database-backed session and throttle request returned 503 under a held writer lock.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="kilat-fs03-") as directory:
        fixture = Fixture(directory)
        verify_concurrency(fixture)
        verify_lock(fixture)
