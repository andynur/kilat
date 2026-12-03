"""Collect server-side FS-07 evidence from a disposable database and services."""

import argparse
from contextlib import closing
import ctypes
from functools import cache
import hashlib
import hmac
import json
import os
from pathlib import Path
import platform
import re
import sqlite3
import subprocess
import time
from urllib.error import HTTPError
from urllib.parse import quote, urlencode, urlsplit
from urllib.request import Request, urlopen


MILLIS = "CAST(ROUND((julianday('now') - 2440587.5) * 86400000) AS INTEGER)"
JOB_STOCK = "json_extract(NEW.payload, '$.data.message.data')"
PRAGMAS = """
    SELECT journal_mode, synchronous, timeout, sqlite_version()
    FROM pragma_journal_mode, pragma_synchronous, pragma_busy_timeout
"""


def connect(path):
    return sqlite3.connect(f"file:{quote(str(Path(path).resolve()))}?mode=rw", uri=True, timeout=5)


def instrument(path):
    with closing(connect(path)) as db:
        db.executescript(f"""
            BEGIN;
            CREATE TABLE fs07_claim_clock (
                round_id INTEGER, version INTEGER, at_ms INTEGER,
                PRIMARY KEY (round_id, version)
            );
            CREATE TABLE fs07_queue_clock (
                job_id INTEGER PRIMARY KEY, round_id INTEGER, version INTEGER,
                enqueue_ms INTEGER, reserve_ms INTEGER
            );
            CREATE TABLE fs07_connection_settings (
                round_id INTEGER, role TEXT, journal_mode TEXT, synchronous INTEGER,
                busy_timeout INTEGER, sqlite TEXT, PRIMARY KEY (round_id, role)
            );
            CREATE TRIGGER fs07_claim AFTER INSERT ON claims BEGIN
                INSERT INTO fs07_claim_clock SELECT NEW.sale_round_id, stock_version, {MILLIS}
                FROM sale_rounds WHERE id = NEW.sale_round_id;
                INSERT INTO fs07_connection_settings
                SELECT NEW.sale_round_id, 'web', p.* FROM ({PRAGMAS}) p
                WHERE NOT EXISTS (SELECT 1 FROM fs07_connection_settings
                    WHERE round_id = NEW.sale_round_id AND role = 'web');
            END;
            CREATE TRIGGER fs07_enqueue AFTER INSERT ON jobs
            WHEN json_extract(NEW.payload, '$.data.message.name') = 'stock.updated' BEGIN
                INSERT INTO fs07_queue_clock VALUES (
                    NEW.id, json_extract({JOB_STOCK}, '$.roundId'),
                    json_extract({JOB_STOCK}, '$.stockVersion'), {MILLIS}, NULL
                );
            END;
            CREATE TRIGGER fs07_reserve AFTER UPDATE OF attempts ON jobs
            WHEN NEW.attempts = 1 AND OLD.attempts = 0 BEGIN
                UPDATE fs07_queue_clock SET reserve_ms = {MILLIS} WHERE job_id = NEW.id;
                INSERT INTO fs07_connection_settings
                SELECT q.round_id, 'worker', p.* FROM fs07_queue_clock q, ({PRAGMAS}) p
                WHERE q.job_id = NEW.id AND NOT EXISTS (SELECT 1 FROM fs07_connection_settings
                    WHERE round_id = q.round_id AND role = 'worker');
            END;
            COMMIT;
        """)


def database_report(path, round_id):
    with closing(connect(path)) as db:
        db.execute("BEGIN")
        stock = db.execute(
            "SELECT initial_stock, remaining_stock, stock_version FROM sale_rounds WHERE id = ?", (round_id,)
        ).fetchone()
        claims = db.execute(
            "SELECT id FROM claims WHERE sale_round_id = ? ORDER BY id", (round_id,)
        ).fetchall()
        unique_users = db.execute(
            "SELECT count(DISTINCT user_id) FROM claims WHERE sale_round_id = ?", (round_id,)
        ).fetchone()[0]
        timing = db.execute("""
            SELECT c.version, c.at_ms, q.enqueue_ms, q.reserve_ms
            FROM fs07_claim_clock c LEFT JOIN fs07_queue_clock q
            ON q.round_id = c.round_id AND q.version = c.version
            WHERE c.round_id = ? ORDER BY c.version
        """, (round_id,)).fetchall()
        counts = {}
        for table in ("jobs", "failed_jobs"):
            query = f"""SELECT count(*) FROM {table}
                WHERE json_extract(payload, '$.data.message.name') = 'stock.updated'
                AND json_extract(json_extract(payload, '$.data.message.data'), '$.roundId') = ?"""
            counts[table] = db.execute(query, (str(round_id),)).fetchone()[0]
        settings = {name: db.execute(f"PRAGMA {name}").fetchone()[0]
                    for name in ("journal_mode", "synchronous", "busy_timeout", "wal_autocheckpoint")}
        settings_rows = db.execute(
            "SELECT role, journal_mode, synchronous, busy_timeout, sqlite "
            "FROM fs07_connection_settings WHERE round_id = ?", (round_id,)
        ).fetchall()
        active_settings = {role: dict(journal_mode=mode, synchronous=sync, busy_timeout=timeout, sqlite=version)
                           for role, mode, sync, timeout, version in settings_rows}
    return dict(round=round_id, sqlite=sqlite3.sqlite_version, sqlite_settings=settings,
                sqlite_active_settings=active_settings,
                stock=stock, claim_ids=[str(row[0]) for row in claims], distinct_accounts=unique_users,
                timing=timing, **counts)


def publish(endpoint, app_id, key, secret, round_id, count, interval, start):
    url = urlsplit(endpoint)
    if url.scheme != "http" or url.hostname not in {"127.0.0.1", "::1", "localhost"} or url.path or url.query:
        raise ValueError("The publisher requires a loopback Reverb HTTP origin")
    path = f"/apps/{quote(app_id, safe='')}/events"
    results = {}
    for sequence in range(1, count + 1):
        time.sleep(max(0, start + (sequence - 1) * interval - time.time()))
        body = json.dumps(dict(name="fs07.sample", channels=[f"benchmark.fs07.{round_id}"],
                               data=json.dumps({"sequence": sequence}))).encode()
        params = dict(auth_key=key, auth_timestamp=int(time.time()), auth_version="1.0",
                      body_md5=hashlib.md5(body).hexdigest())
        canonical = "&".join(f"{name}={value}" for name, value in params.items())
        params["auth_signature"] = hmac.digest(
            secret.encode(), f"POST\n{path}\n{canonical}".encode(), "sha256"
        ).hex()
        request = Request(f"{endpoint}{path}?{urlencode(params)}",
                          body, {"Content-Type": "application/json"})
        at = time.time_ns() // 1_000_000
        try:
            with urlopen(request, timeout=10) as response:
                results[sequence] = {"at": at, "status": response.status}
        except HTTPError as error:
            results[sequence] = {"at": at, "status": error.code}
        except OSError:
            results[sequence] = {"at": at, "status": None}
    return results


def disk_swap():
    if platform.system() == "Linux":
        fields = dict(line.split(":", 1) for line in Path("/proc/meminfo").read_text().splitlines())
        return int(fields["SwapTotal"].split()[0]) - int(fields["SwapFree"].split()[0])
    try:
        output = subprocess.check_output(["sysctl", "-n", "vm.swapusage"], text=True, stderr=subprocess.DEVNULL)
        amount, unit = re.search(r"used = ([\d.]+)([KMG])", output).groups()
        return round(float(amount) * {"K": 1, "M": 1024, "G": 1048576}[unit])
    except (OSError, subprocess.CalledProcessError, AttributeError):
        return None


@cache
def darwin_process_api():
    lib = ctypes.CDLL("/usr/lib/libSystem.B.dylib")
    lib.proc_pidinfo.argtypes = [ctypes.c_int, ctypes.c_int, ctypes.c_uint64, ctypes.c_void_p, ctypes.c_int]
    scale = (ctypes.c_uint32 * 2)()
    lib.mach_timebase_info(ctypes.byref(scale))
    return lib.proc_pidinfo, scale[0] / scale[1] / 1_000_000_000


def process_sample(pid):
    try:
        if platform.system() == "Linux":
            stat = Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()
            fields = dict(line.split(":", 1) for line in Path(f"/proc/{pid}/status").read_text().splitlines())
            if "VmRSS" not in fields:
                return None
            return {"pid": pid, "identity": stat[19],
                    "cpu_seconds": (int(stat[11]) + int(stat[12])) / os.sysconf("SC_CLK_TCK"),
                    "rss_kib": int(fields["VmRSS"].split()[0]), "hwm_kib": int(fields["VmHWM"].split()[0])}
        if platform.system() == "Darwin":
            proc_pidinfo, scale = darwin_process_api()
            # PROC_PIDTASKINFO starts with virtual size, RSS, user ticks and system ticks.
            task = (ctypes.c_uint64 * 12)()
            if proc_pidinfo(pid, 4, 0, task, ctypes.sizeof(task)) != ctypes.sizeof(task):
                return None
            return {"pid": pid, "identity": str(pid),
                    "cpu_seconds": (task[2] + task[3]) * scale, "rss_kib": task[1] // 1024}
        output = subprocess.check_output(["ps", "-p", str(pid), "-o", "%cpu=,rss="],
                                         text=True, stderr=subprocess.DEVNULL)
        cpu, rss = output.split()
        return {"pid": pid, "identity": str(pid), "cpu_percent": float(cpu), "rss_kib": int(rss)}
    except (OSError, subprocess.CalledProcessError, ValueError):
        return None


def systemd_sample(unit):
    output = subprocess.check_output(
        ["systemctl", "show", unit, "-p", "MainPID", "-p", "NRestarts"], text=True
    )
    fields = dict(line.split("=", 1) for line in output.splitlines())
    return int(fields["MainPID"]), int(fields["NRestarts"])


def sample(processes):
    metrics = {}
    for service, source in processes.items():
        pid, restarts = systemd_sample(source) if isinstance(source, str) else (source, None)
        metrics[service] = {"process": process_sample(pid) if pid else None, "systemd_restarts": restarts}
    return {"at": time.time_ns() // 1_000_000, "swap_kib": disk_swap(), "services": metrics}


def summarize_resources(samples):
    swaps = [point["swap_kib"] for point in samples if point["swap_kib"] is not None]
    report = {}
    for name in samples[0]["services"]:
        rows = [(point["at"], point["services"][name]) for point in samples]
        processes = [row["process"] for _, row in rows if row["process"] is not None]
        cpus = [p["cpu_percent"] for p in processes if "cpu_percent" in p]
        for (before, previous), (after, current) in zip(rows, rows[1:]):
            old, new = previous["process"], current["process"]
            if (after > before and old and new and old["pid"] == new["pid"] and
                    old["identity"] == new["identity"] and "cpu_seconds" in old):
                cpus.append(100_000 * (new["cpu_seconds"] - old["cpu_seconds"]) / (after - before))
        restarts = [row["systemd_restarts"] for _, row in rows if row["systemd_restarts"] is not None]
        observed = [(p["pid"], p["identity"]) for p in processes]
        report[name] = dict(samples=len(processes), peak_sampled_cpu_percent=max(cpus, default=None),
                            peak_sampled_rss_kib=max((p["rss_kib"] for p in processes), default=None),
                            peak_process_rss_kib=max((p["hwm_kib"] for p in processes if "hwm_kib" in p), default=None),
                            pid_changes=sum(a != b for a, b in zip(observed, observed[1:])),
                            systemd_restart_delta=restarts[-1] - restarts[0] if restarts else None)
    return dict(samples=len(samples), services=report, swap_start_kib=swaps[0] if swaps else None,
                peak_swap_growth_kib=max(swaps) - swaps[0] if swaps else None)


def log_report(paths, offsets=None):
    counts = {}
    for name, path in paths.items():
        with Path(path).open("rb") as log:
            log.seek((offsets or {}).get(name, 0))
            text = log.read().decode(errors="replace").lower()
        counts[name] = dict(dispatch_failures=text.count("could not enqueue committed stock update"),
                            sqlite_lock_lines=sum(any(marker in line for marker in
                                ("database is locked", "database table is locked", "sqlite_busy", "sqlite_locked"))
                                                  for line in text.splitlines()))
    return counts


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    init = sub.add_parser("instrument")
    init.add_argument("database")
    db = sub.add_parser("database")
    db.add_argument("database")
    db.add_argument("round", type=int)
    pub = sub.add_parser("publish")
    pub.add_argument("endpoint")
    pub.add_argument("round", type=int)
    pub.add_argument("--start", type=float, required=True, help="First publication Unix time in seconds")
    pub.add_argument("--count", type=int, default=10)
    pub.add_argument("--interval", type=float, default=30)
    mon = sub.add_parser("monitor")
    mon.add_argument("seconds", type=int)
    mon.add_argument("units", nargs="+", help="label=systemd.service")
    logs = sub.add_parser("logs")
    logs.add_argument("files", nargs="+", help="label=file for workload-scoped logs")
    args = parser.parse_args()
    if args.command == "instrument":
        instrument(args.database)
        return
    if args.command == "database":
        result = database_report(args.database, args.round)
    elif args.command == "publish":
        result = publish(args.endpoint, os.environ["REVERB_APP_ID"], os.environ["REVERB_APP_KEY"],
                         os.environ["REVERB_APP_SECRET"], args.round, args.count, args.interval, args.start)
    elif args.command == "monitor":
        units = dict(item.split("=", 1) for item in args.units)
        start = time.monotonic()
        samples = []
        for offset in range(args.seconds + 1):
            time.sleep(max(0, start + offset - time.monotonic()))
            samples.append(sample(units))
        result = summarize_resources(samples) | {"platform": platform.platform(),
            "logical_cpus": os.cpu_count(), "memory_kib": os.sysconf("SC_PHYS_PAGES") * os.sysconf("SC_PAGE_SIZE") // 1024,
            "samples_raw": samples}
    else:
        result = log_report(dict(item.split("=", 1) for item in args.files))
    print(json.dumps(result))


if __name__ == "__main__":
    main()
