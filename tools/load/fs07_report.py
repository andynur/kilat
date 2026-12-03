"""Reconcile client, server, publication, and recovery artifacts for one FS-07 workload."""

import argparse
from collections import Counter
import json
import math
from pathlib import Path
import sys


def read(directory, name, default=None):
    path = directory / f"{name}.json"
    return json.loads(path.read_text()) if path.is_file() else default


def p95(samples):
    if not samples:
        return None
    values = sorted(samples)
    return round(values[math.ceil(len(values) * 0.95) - 1], 2)


def claim_report(client, database):
    claims = client["claims"]
    if not claims:
        return None
    attempts = [attempt for account in claims for attempt in account]
    final = [account[-1] for account in claims]
    outcomes = Counter(attempt["outcome"] for attempt in final)
    confirmed = [attempt["claimId"] for attempt in final if attempt.get("claimId")]
    db_stock = database["stock"]
    view = client["snapshot"]
    reconciled = (
        len(claims) == 200 and len(confirmed) == len(set(confirmed)) == database["distinct_accounts"] == 100
        and set(confirmed) == set(database["claim_ids"]) and db_stock == [100, 0, 100]
        and [view["remainingStock"], view["stockVersion"]] == db_stock[1:]
    )
    return dict(
        reconciled=reconciled, final_outcomes=outcomes, attempt_outcomes=Counter(a["outcome"] for a in attempts),
        http_statuses=Counter(str(a.get("status", "no_response")) for a in attempts),
        p95_http_ms=p95([a["ms"] for a in attempts]),
        p95_first_http_ms=p95([account[0]["ms"] for account in claims]),
        burst_ms=max(a["at"] for a in final) - client["burstStart"] if client.get("burstStart") else None,
        expected_terminal_outcomes=outcomes["created"] + outcomes["repeat"] == 100 and outcomes["sold_out"] == 100,
    )


def latency_report(client, database, publications, clock_error):
    clients = client["clients"]
    if not clients:
        return None
    received = sum(len(row["events"]) for row in clients)
    planned = len(clients) * client["expect"]
    expected = len(clients) * database["stock"][2] if client["mode"] == "combined" else planned
    starts = {int(sequence): (data["at"], data["at"]) for sequence, data in publications.items()
              if data["status"] in (200, 202)}
    if client["mode"] != "fanout":
        starts = {version: (before, after) for version, before, after, _ in database["timing"]
                  if before is not None and after is not None}
    lower = []
    upper = []
    clock_violations = 0
    for row in clients:
        for sequence, arrival in row["events"].items():
            if int(sequence) not in starts:
                continue
            before, after = starts[int(sequence)]
            if arrival + clock_error < after or before > after:
                clock_violations += 1
                continue
            lower.append(max(0, arrival - after - clock_error))
            upper.append(arrival - before + clock_error)

    initial = client.get("initiallySubscribed", sum(bool(row["subscriptions"]) for row in clients))
    totals = {key: sum(row[key] for row in clients) for key in ("subscriptions", "disconnects", "errors",
                                                               "invalid", "duplicates")}
    statuses = Counter(str(row["status"]) for row in publications.values())
    observed = client.get("observedSeconds", (client["end"] - client["start"]) / 1000)
    stable = (
        initial == len(clients) and totals["subscriptions"] == len(clients)
        and not any(totals[key] for key in ("disconnects", "errors", "invalid", "duplicates"))
        and planned == expected == received == len(lower) and not clock_violations
        and (client["mode"] != "fanout" or statuses["200"] + statuses["202"] == client["expect"])
        and observed >= client["hold"]
    )
    close_codes = Counter()
    for row in clients:
        close_codes.update(row.get("closeCodes", {}))
    return dict(target=len(clients), initially_subscribed=initial, **totals, close_codes=close_codes, stable=stable,
                observed_seconds=observed, expected=expected, planned_expected=planned, received=received,
                delivery_fraction=received / expected if expected else None, publish_statuses=statuses,
                latency_basis="publish request start" if client["mode"] == "fanout" else "commit bounds",
                latency_samples=len(lower), no_timing_match=received - len(lower) - clock_violations,
                clock_violations=clock_violations, clock_error_ms=clock_error,
                p95_delivery_lower_ms=p95(lower), p95_delivery_upper_ms=p95(upper))


def recovery_report(client, database, recovery, clock_error):
    if not recovery:
        return None
    outage = recovery["interrupted"]
    snapshot = client["snapshot"]
    views = [row["view"] for row in client["clients"]]
    final = [database["stock"][2], database["stock"][1]]
    if outage == "reverb":
        outage_seen = all(
            row["disconnects"] >= 1 and row["subscriptions"] >= 2 and "1" not in row["events"]
            and [1, 99] in row.get("reconnectSnapshots", [])
            for row in client["clients"]
        )
    elif outage == "worker":
        outage_seen = all(
            row["disconnects"] == 0 and row["subscriptions"] == 1 and "1" in row["events"]
            and any(source == "poll" and version == 1 and at + clock_error < recovery["restarted_at"]
                    for source, version, _, at in row["view"])
            for row in client["clients"]
        )
    else:
        raise ValueError("Unknown interrupted service")
    converged = (
        len(views) == 2 and all(view and view[-1][1:3] == final for view in views)
        and [snapshot["stockVersion"], snapshot["remainingStock"]] == final
        and final == [2, 98] and database["distinct_accounts"] == 2
        and set(database["claim_ids"]) == set(recovery["confirmations"]) and recovery["repeated"] == [200, 200]
        and database["jobs"] == 0 and database["failed_jobs"] == int(outage == "reverb")
        and all("2" in row["events"] and row["invalid"] == 0 for row in client["clients"])
    )
    return dict(interrupted=outage, observed_outage=outage_seen, converged=converged, client_views=views)


def report(directory, clock_error):
    client = read(directory, "client")
    database = read(directory, "database")
    if not client or (client["mode"] != "fanout" and not database):
        raise ValueError("Missing client or database artifact")
    if database and database["round"] != client["round"]:
        raise ValueError("The client and database artifacts describe different rounds")
    publications = read(directory, "publish", {})
    resources = read(directory, "resources")
    if resources:
        resources.pop("samples_raw", None)
    logs = read(directory, "logs")
    recovery = read(directory, "recovery")
    missing = [name for name, value in (("resources", resources), ("logs", logs)) if value is None]
    if client["mode"] == "recovery" and recovery is None:
        missing.append("recovery")
    timing = database["timing"] if database else []
    queue_lag = [reserved - enqueued for _, _, enqueued, reserved in timing
                 if enqueued is not None and reserved is not None]
    return dict(
        mode=client["mode"], round=client["round"], node=client["node"], hold=client["hold"],
        start=client["start"], end=client["end"], http=claim_report(client, database),
        websocket=latency_report(client, database, publications, clock_error),
        database={key: value for key, value in database.items() if key not in ("claim_ids", "timing")} if database else None,
        queue=dict(observed_claims=len(timing), enqueued=sum(enqueued is not None for _, _, enqueued, _ in timing),
                   first_reservations=len(queue_lag), p95_enqueue_to_first_reservation_ms=p95(queue_lag)),
        logs=logs, resources=resources, recovery=recovery_report(client, database, recovery, clock_error),
        missing_artifacts=missing,
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--clock-error-ms", type=float, default=0)
    args = parser.parse_args()
    if not math.isfinite(args.clock_error_ms) or args.clock_error_ms < 0:
        parser.error("Clock error must be finite and nonnegative")
    results = report(args.directory, args.clock_error_ms)
    print(json.dumps(results, indent=2))
    http = results["http"]
    ws = results["websocket"]
    recovery = results["recovery"]
    mode = results["mode"]
    if mode in {"http", "combined"}:
        database = results["database"]
        if not http or not http["reconciled"] or not http["expected_terminal_outcomes"]:
            sys.exit(1)
        if database["jobs"] or database["failed_jobs"] or results["queue"]["first_reservations"] != 100:
            sys.exit(1)
    if (results["missing_artifacts"]
            or (mode in {"fanout", "combined"} and (not ws or not ws["stable"]))
            or (mode == "recovery" and not (recovery and recovery["observed_outage"] and recovery["converged"]))):
        sys.exit(1)


if __name__ == "__main__":
    main()
