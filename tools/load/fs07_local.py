"""Run the FS-07 workloads against a fresh loopback-only Kilat fixture."""

import argparse
from contextlib import ExitStack, closing
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import secrets
import platform
import socket
import sqlite3
import subprocess
import sys
import tempfile
import threading
import time

from fs07_report import report
from fs07_server import database_report, instrument, log_report, publish, sample, summarize_resources

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "tests"))
from fs03_http import ACCOUNTS, BINARY, Fixture


HERE = Path(__file__).resolve().parent


def wait_until(probe, timeout=20):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        result = probe()
        if result:
            return result
        time.sleep(0.1)
    raise TimeoutError("Local service or workload did not reach the expected state")


def write(path, value):
    path.write_text(json.dumps(value, separators=(",", ":")) + "\n")


class Local:
    def __init__(self, fixture, stack, output, hold):
        self.fixture = fixture
        self.stack = stack
        self.output = output
        self.hold = hold
        self.processes = {}
        self.logs = {}
        self.generation = {}
        with socket.socket() as listener:
            listener.bind(("127.0.0.1", 0))
            self.port = listener.getsockname()[1]
        fixture.env.update(
            CACHE_STORE="database", SESSION_DRIVER="database", QUEUE_CONNECTION="database",
            BROADCAST_CONNECTION="reverb", REVERB_APP_ID="fs07", REVERB_APP_KEY="fs07-local",
            REVERB_APP_SECRET=secrets.token_hex(32), REVERB_HOST="127.0.0.1", REVERB_SCHEME="http",
            REVERB_PORT=str(self.port), REVERB_SERVER_PORT=str(self.port), REVERB_SERVER_HOST="127.0.0.1",
            REVERB_APP_ALLOWED_ORIGINS="127.0.0.1", REVERB_APP_MAX_CONNECTIONS="1200",
            LOG_CHANNEL="stderr", LOG_LEVEL="info",
        )
        self.publisher = f"http://127.0.0.1:{self.port}"

    def start(self, name, *args):
        version = self.generation[name] = self.generation.get(name, 0) + 1
        path = self.fixture.directory / f"{name}-{version}.log"
        with path.open("w") as log:
            process = subprocess.Popen([BINARY, *args], cwd=self.fixture.directory, env=self.fixture.env,
                                       stdout=log, stderr=log)
        self.stack.callback(self.stop_process, process)
        self.processes[name] = process
        self.logs[name, version] = path

    @staticmethod
    def stop_process(process):
        if process.poll() is None:
            process.terminate()
            try:
                process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait()

    def reverb(self):
        self.start("reverb", "reverb:start", "--host=127.0.0.1")

        def listening():
            if self.processes["reverb"].poll() is not None:
                raise RuntimeError(self.logs["reverb", self.generation["reverb"]].read_text()[-1500:])
            try:
                with socket.create_connection(("127.0.0.1", self.port), timeout=0.2):
                    return True
            except OSError:
                return False
        wait_until(listening)

    def worker(self):
        self.start("worker", "queue:work", "database", "--concurrency=1")

    def sessions(self):
        def healthy():
            try:
                return self.fixture.request("GET", "/up")[0] == 200
            except ConnectionRefusedError:
                return False
        wait_until(healthy)
        sessions = []
        for account in range(1, ACCOUNTS + 1):
            if account % 5 == 1:
                with sqlite3.connect(self.fixture.database) as db:
                    db.execute("DELETE FROM cache")
            sessions.append(self.fixture.sign_in(account))
        path = self.fixture.directory / "sessions.json"
        write(path, sessions)
        return sessions, path

    def drain(self, round_id, version, failed=None):
        def drained():
            evidence = database_report(self.fixture.database, round_id)
            return (len(evidence["timing"]) == version and not evidence["jobs"]
                    and (failed is None or evidence["failed_jobs"] == failed))
        wait_until(drained, 35)

    def run(self, label, mode, clients, sessions, session_file, outage=None):
        round_id = self.fixture.round()
        expect = {"fanout": 10, "combined": 100, "recovery": 2}.get(mode, 0)
        hold = self.hold if mode == "fanout" else 40 if mode == "combined" else 30 if mode == "recovery" else 0
        config = self.fixture.directory / "client.json"
        write(config, dict(http=self.fixture.env["APP_URL"], round=round_id, clients=clients,
                           ws=f"ws://127.0.0.1:{self.port}/app/fs07-local?protocol=7",
                           expect=expect, hold=hold, sessionFile=str(session_file)))
        path = self.output / label
        path.mkdir()
        offsets = {key: file.stat().st_size for key, file in self.logs.items()}
        generations = self.generation.copy()
        observations = []
        stopped = threading.Event()

        def monitor():
            sample_at = time.monotonic()
            while True:
                observations.append(sample({name: p.pid for name, p in self.processes.copy().items()}))
                sample_at += 1
                if stopped.wait(max(0, sample_at - time.monotonic())):
                    break

        with ThreadPoolExecutor(2) as pool, subprocess.Popen(
            ["node", HERE / "fs07-client.mjs", mode, config], stdout=subprocess.PIPE, text=True,
        ) as client:
            monitoring = pool.submit(monitor)
            try:
                ready = json.loads(client.stdout.readline())
                print(f"{label}: {ready['subscribed']}/{clients} subscriptions, round {round_id}", flush=True)
                publication = None
                if mode == "fanout":
                    publication = pool.submit(publish, self.publisher, "fs07", "fs07-local",
                                              self.fixture.env["REVERB_APP_SECRET"], round_id, expect,
                                              hold / 10, time.time() + hold / 20)
                recovery = self.interrupt(round_id, sessions, outage) if outage else None
                raw, _ = client.communicate(timeout=hold + 85)
                if client.returncode:
                    raise RuntimeError(f"Client failed for {label}")
                write(path / "client.json", json.loads(raw))
                if publication:
                    write(path / "publish.json", publication.result())
                if mode in ("http", "combined"):
                    version = database_report(self.fixture.database, round_id)["stock"][2]
                    try:
                        self.drain(round_id, version)
                    except TimeoutError:
                        print(f"{label}: queue did not drain", flush=True)
                write(path / "database.json", database_report(self.fixture.database, round_id))
                if recovery:
                    write(path / "recovery.json", recovery)
            finally:
                stopped.set()
                monitoring.result()
                self.stop_process(client)
        write(path / "logs.json", log_report(
            {f"{name}:{version}": file for (name, version), file in self.logs.items()},
            {f"{name}:{version}": offset for (name, version), offset in offsets.items()},
        ))
        write(path / "resources.json", summarize_resources(observations) | {
            "explicit_restarts": {name: value - generations.get(name, 0) for name, value in self.generation.items()},
            "samples_raw": observations,
        })

    def interrupt(self, round_id, sessions, outage):
        before = self.processes[outage]
        self.stop_process(before)
        stopped_at = time.time_ns() // 1_000_000
        status, confirmation = self.fixture.claim(round_id, sessions[0])
        if status != 201:
            raise RuntimeError(f"Claim during {outage} outage returned {status}")
        if outage == "reverb":
            self.drain(round_id, 1, failed=1)
            self.reverb()
            # Allow the external client to reconnect and recover version 1 via the snapshot.
            time.sleep(3)
        else:
            pending = database_report(self.fixture.database, round_id)
            if pending["jobs"] != 1 or pending["timing"][0][3] is not None:
                raise RuntimeError("A job must wait while the worker is stopped")
            time.sleep(13)
            self.worker()
        restarted_at = time.time_ns() // 1_000_000
        status, second = self.fixture.claim(round_id, sessions[1])
        if status != 201:
            raise RuntimeError(f"Claim after {outage} restart returned {status}")
        self.drain(round_id, 2, failed=int(outage == "reverb"))
        repeats = [self.fixture.claim(round_id, cookies) for cookies in sessions[:2]]
        if repeats != [(200, confirmation), (200, second)]:
            raise RuntimeError("Confirmation changed after service restart")
        return dict(interrupted=outage, confirmations=[confirmation["claimId"], second["claimId"]],
                    repeated=[response[0] for response in repeats], stopped_at=stopped_at, restarted_at=restarted_at)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--hold", type=int, default=300)
    parser.add_argument("--tiers", type=int, nargs="+", default=[100, 500, 1000])
    parser.add_argument("--journal", choices=["delete", "wal"], default="delete")
    args = parser.parse_args()
    if args.hold < 5 or any(tier < 1 or tier > 1000 for tier in args.tiers):
        parser.error("Hold must be at least 5 seconds and tiers must be between 1 and 1000")
    args.output.mkdir(mode=0o700)
    root = HERE.parents[1]
    write(args.output / "environment.json", {
        "worktree_head": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=root, text=True).strip(),
        "rustc": subprocess.check_output(["rustc", "--version"], text=True).strip(),
        "platform": platform.platform(), "logical_cpus": os.cpu_count(),
        "python": platform.python_version(), "framework": "Laravel Rust 0.1.4",
        "build": "target/debug/kilat", "transport": "bundled Reverb, loopback WS",
        "queue_concurrency": 1, "session_store": "database", "cache_store": "database",
        "journal_requested": args.journal,
    })
    with tempfile.TemporaryDirectory(prefix="kilat-fs07-") as directory, ExitStack() as stack:
        fixture = Fixture(directory)
        if args.journal == "wal":
            with closing(sqlite3.connect(fixture.database)) as db:
                db.execute("PRAGMA journal_mode=WAL")
        instrument(fixture.database)
        run = Local(fixture, stack, args.output, args.hold)
        run.start("web")
        run.reverb()
        run.worker()
        sessions, session_file = run.sessions()
        run.run("http", "http", 0, sessions, session_file)
        stable = []
        for tier in args.tiers:
            label = f"fanout-{tier}"
            run.run(label, "fanout", tier, sessions, session_file)
            if report(args.output / label, clock_error=0)["websocket"]["stable"]:
                stable.append(tier)
        write(args.output / "tiers.json", dict(requested=args.tiers, stable=stable, hold_seconds=args.hold))
        if stable:
            run.run("combined", "combined", max(stable), sessions, session_file)
        for name in ("reverb", "worker"):
            run.run(f"recovery-{name}", "recovery", 2, sessions, session_file, outage=name)


if __name__ == "__main__":
    main()
