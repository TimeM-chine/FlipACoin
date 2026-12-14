#!/usr/bin/env python3
"""Reusable Roblox Analytics queries; target, dates, and funnels are explicit.

Use --help for arguments and --dry-run to inspect requests without credentials.
Auth: ROBLOX_ANALYTICS_KEY or tools/keys/roblox_analytics_key.txt (gitignored).
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import time
import urllib.error
import urllib.request
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
KEY_PATH = ROOT / "tools" / "keys" / "roblox_analytics_key.txt"
BASE = "https://apis.roblox.com/analytics-query-api/v1/universes"
DEFAULT_METRICS = (
    "Visits",
    "AverageSessionLengthMinutes",
    "AveragePlayTimeMinutesPerDAU",
    "ForwardD1Retention",
    "ForwardD7Retention",
    "AverageRevenuePerUser",
)


def endpoint(universe_id: int, suffix: str) -> str:
    return f"{BASE}/{universe_id}/{suffix}"


def api_key() -> str:
    key = os.environ.get("ROBLOX_ANALYTICS_KEY", "").strip()
    return key or KEY_PATH.read_text(encoding="utf-8").strip()


def post(url: str, body: dict) -> dict:
    data = json.dumps(body).encode()
    req = urllib.request.Request(
        url,
        data=data,
        headers={
            "x-api-key": api_key(),
            "Content-Type": "application/json",
        },
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=60) as resp:
        return json.loads(resp.read().decode())


def get(url: str) -> dict:
    req = urllib.request.Request(url, headers={"x-api-key": api_key()})
    with urllib.request.urlopen(req, timeout=60) as resp:
        return json.loads(resp.read().decode())


def poll(operation_path: str, ops_base: str, timeout_s: float = 90.0) -> dict:
    # operation_path like "operations/metrics/<id>"; resolve full GET url.
    op_id = operation_path.rstrip("/").split("/")[-1]
    url = f"{ops_base}/{op_id}"
    deadline = time.time() + timeout_s
    while time.time() < deadline:
        result = get(url)
        if result.get("done"):
            return result
        time.sleep(2)
    raise TimeoutError(f"operation not done after {timeout_s}s: {url}")


def query_metrics(body: dict, universe_id: int) -> dict:
    try:
        submit = post(endpoint(universe_id, "metrics"), body)
    except urllib.error.HTTPError as e:
        return {"error": f"{e.code}: {e.read().decode()[:500]}", "request": body}
    if submit.get("done") and "response" in submit:
        return {"request": body, "result": submit}
    path = submit.get("path") or submit.get("name") or ""
    try:
        result = poll(path, endpoint(universe_id, "operations/metrics"))
    except Exception as e:  # noqa: BLE001
        return {"error": f"poll failed: {e}", "request": body, "submit": submit}
    return {"request": body, "result": result}


def query_dimension_values(body: dict, universe_id: int) -> dict:
    try:
        submit = post(endpoint(universe_id, "dimension-values"), body)
    except urllib.error.HTTPError as e:
        return {"error": f"{e.code}: {e.read().decode()[:500]}", "request": body}
    if submit.get("done") and "response" in submit:
        return {"request": body, "result": submit}
    path = submit.get("path") or submit.get("name") or ""
    try:
        result = poll(path, endpoint(universe_id, "operations/dimension-values"))
    except Exception as e:  # noqa: BLE001
        return {"error": f"poll failed: {e}", "request": body, "submit": submit}
    return {"request": body, "result": result}


def flat_points(entry: dict) -> list:
    """Flatten response.values[].dataPoints into a list of dicts.

    API shape: values[] = {breakdowns: [{dimension, value}], dataPoints: [{time, value}]}.
    """
    out = []
    resp = entry.get("result", {}).get("response", {})
    for v in resp.get("values", []):
        dims = {}
        for b in v.get("breakdowns") or []:
            if isinstance(b, dict) and "dimension" in b:
                dims[b["dimension"]] = b.get("value")
        for dp in v.get("dataPoints", []):
            row = {
                "time": dp.get("time") or dp.get("startTime"),
                "value": dp.get("value"),
            }
            row.update(dims)
            out.append(row)
    return out


def build_queries(start: str, end: str, metrics: list[str], funnels: list[str]) -> list[dict]:
    queries = []
    for metric in metrics:
        queries.append({
            "label": f"engagement_{metric}_day",
            "kind": "metrics",
            "body": {"metric": metric, "granularity": "OneDay", "startTime": start, "endTime": end},
        })
        if metric in ("Visits", "AverageSessionLengthMinutes"):
            queries.append({
                "label": f"platform_{metric}_day",
                "kind": "metrics",
                "body": {
                    "metric": metric, "granularity": "OneDay", "startTime": start,
                    "endTime": end, "breakdown": ["Platform"],
                },
            })
    for funnel in funnels:
        filters = [{"dimension": "FunnelName", "values": [funnel], "operation": "IN"}]
        for metric in ("FunnelCohortCompletionRate", "FunnelCohortSessionCompletionRate"):
            queries.append({
                "label": f"{funnel}_{metric}_day",
                "kind": "metrics",
                "body": {
                    "metric": metric, "granularity": "OneDay", "startTime": start,
                    "endTime": end, "breakdown": ["FunnelStep"], "filter": filters,
                },
            })
        queries.append({
            "label": f"dimsteps_{funnel}",
            "kind": "dims",
            "body": {
                "metric": "FunnelCohortCompletionRate", "dimensions": ["FunnelStep"],
                "startTime": start, "endTime": end, "filter": filters,
            },
        })
    return queries


def main() -> int:
    parser = argparse.ArgumentParser(description="Query Roblox Analytics for an explicit Universe and time window")
    parser.add_argument("--universe-id", type=int, required=True)
    parser.add_argument("--start", required=True, help="ISO 8601 timestamp with timezone")
    parser.add_argument("--end", required=True, help="ISO 8601 timestamp with timezone")
    parser.add_argument("--funnel", action="append", default=[], help="project funnel name; repeat as needed")
    parser.add_argument("--metric", action="append", default=[], help="override default metrics; repeat as needed")
    parser.add_argument("--output", type=Path)
    parser.add_argument("--dry-run", action="store_true", help="print requests without credentials, network, or output files")
    args = parser.parse_args()
    if args.universe_id <= 0:
        parser.error("--universe-id must be positive")
    try:
        start = datetime.fromisoformat(args.start.replace("Z", "+00:00"))
        end = datetime.fromisoformat(args.end.replace("Z", "+00:00"))
        if start.tzinfo is None or end.tzinfo is None or start >= end:
            raise ValueError("use timezone-aware timestamps with start before end")
    except ValueError as error:
        parser.error(f"invalid query window: {error}")
    if any(not value.strip() for value in args.metric + args.funnel):
        parser.error("metric and funnel names must not be empty")
    queries = build_queries(args.start, args.end, args.metric or list(DEFAULT_METRICS), args.funnel)
    if args.dry_run:
        print(json.dumps({"universeId": args.universe_id, "queries": queries}, indent=2))
        return 0
    if not os.environ.get("ROBLOX_ANALYTICS_KEY", "").strip() and not KEY_PATH.exists():
        print(f"missing key: set ROBLOX_ANALYTICS_KEY or create {KEY_PATH}", file=sys.stderr)
        return 1
    output = args.output or ROOT / "tools" / "analytics" / f"raw_{time.strftime('%Y%m%d_%H%M%S')}.json"

    results = []
    for i, q in enumerate(queries, 1):
        print(f"[{i}/{len(queries)}] {q['label']} ...", flush=True)
        if q["kind"] == "metrics":
            entry = query_metrics(q["body"], args.universe_id)
        else:
            entry = query_dimension_values(q["body"], args.universe_id)
        entry["label"] = q["label"]
        entry["points"] = flat_points(entry) if q["kind"] == "metrics" else []
        if q["kind"] == "dims":
            entry["dim_values"] = entry.get("result", {}).get("response", {})
        results.append(entry)
        if "error" in entry:
            print(f"    ERROR: {entry['error'][:200]}", flush=True)
        else:
            print(f"    ok, {len(entry['points'])} points" if q["kind"] == "metrics" else "    ok", flush=True)

    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps({"universeId": args.universe_id, "window": [args.start, args.end], "results": results}, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"\nwrote {output}")

    # --- compact stdout digest ---
    for entry in results:
        label = entry["label"]
        if "error" in entry:
            print(f"\n## {label}\n  ERROR {entry['error'][:180]}")
            continue
        pts = entry.get("points") or []
        if not pts:
            dims = entry.get("dim_values")
            if dims:
                print(f"\n## {label}\n  dims: {json.dumps(dims, ensure_ascii=False)[:400]}")
            continue
        # group by date
        by_date: dict[str, list] = {}
        for p in pts:
            d = (p.get("time") or "")[:10]
            by_date.setdefault(d, []).append(p)
        print(f"\n## {label}")
        for d in sorted(by_date):
            rows = by_date[d]
            # keep dimension labels short
            parts = []
            for p in sorted(rows, key=lambda x: str(x.get("FunnelStep") or x.get("Platform") or "")):
                tag = p.get("FunnelStep") or p.get("Platform") or "all"
                val = p.get("value")
                if val is None:
                    continue
                if isinstance(val, float):
                    parts.append(f"{tag}={val:.4g}")
                else:
                    parts.append(f"{tag}={val}")
            if parts:
                print(f"  {d}  " + "  ".join(parts))
    return 1 if any("error" in entry for entry in results) else 0


if __name__ == "__main__":
    raise SystemExit(main())
