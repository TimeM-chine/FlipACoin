"""Compare and update allocated catalog prices for an explicit Universe.

Only the price field is patched. --dry-run reads live listings without patches.
"""

from __future__ import annotations

import argparse
import json
import time
from pathlib import Path

try:
    import requests
except ImportError:
    requests = None
    from create_product import _CompatSession

from create_product import BASE, list_developer_products, list_game_passes, load_api_key

TOOLS_DIR = Path(__file__).resolve().parent
DEFAULT_CATALOG = TOOLS_DIR / "product_catalog.json"
DEFAULT_RESULT = TOOLS_DIR / "price_update_results.json"


def load_targets(catalog_path: Path, only_keys: list[str]) -> list[dict]:
    catalog = json.loads(catalog_path.read_text(encoding="utf-8"))
    targets = [row for row in catalog if row.get("allocated") is True]
    if only_keys:
        wanted = set(only_keys)
        targets = [row for row in targets if row["key"] in wanted]
        missing = wanted.difference(row["key"] for row in targets)
        if missing:
            raise SystemExit(f"No allocated catalog rows matched: {sorted(missing)}")
    identities = set()
    for row in targets:
        identity = (row["kind"], row["newId"])
        if row["kind"] not in {"DeveloperProduct", "GamePass"}:
            raise SystemExit(f"Invalid product kind: {row['kind']}")
        if type(row["newId"]) is not int or row["newId"] <= 0:
            raise SystemExit(f"Invalid product ID for {row['key']}")
        if type(row["price"]) is not int or row["price"] < 0:
            raise SystemExit(f"Invalid price for {row['key']}")
        if identity in identities:
            raise SystemExit(f"Duplicate catalog identity: {identity}")
        identities.add(identity)
    return targets


def patch_multipart(session, url: str, **fields: str):
    files = {key: (None, value) for key, value in fields.items()}
    return session.patch(url, headers={"x-api-key": session.api_key}, files=files, timeout=60)


def main() -> int:
    parser = argparse.ArgumentParser(description="Update allocated Roblox commerce prices only")
    parser.add_argument("--universe-id", type=int, required=True)
    parser.add_argument("--catalog", type=Path, default=DEFAULT_CATALOG)
    parser.add_argument("--result", type=Path, default=DEFAULT_RESULT)
    parser.add_argument("--only-key", action="append", default=[])
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--sleep", type=float, default=0.35)
    args = parser.parse_args()
    if args.universe_id <= 0:
        parser.error("--universe-id must be positive")
    if args.sleep < 0:
        parser.error("--sleep must not be negative")
    targets = load_targets(args.catalog, args.only_key)
    api_key = load_api_key()
    session = requests.Session() if requests is not None else _CompatSession()
    session.api_key = api_key
    products = list_developer_products(session, args.universe_id)
    passes = list_game_passes(session, args.universe_id)
    for listed in (products, passes):
        if listed["status"] >= 400:
            raise SystemExit(f"List failed: {listed['status']}")
    live_items = {
        ("DeveloperProduct", row["productId"]): row
        for row in products["body"].get("developerProducts", [])
    }
    live_items.update({
        ("GamePass", row["gamePassId"]): row
        for row in passes["body"].get("gamePasses", [])
    })
    results = []
    for target in targets:
        kind, item_id = target["kind"], target["newId"]
        live = live_items.get((kind, item_id))
        if live is None:
            results.append({**target, "status": "missing-live-item"})
            continue
        current = (live.get("priceInformation") or {}).get("defaultPriceInRobux")
        if current == target["price"] or args.dry_run:
            results.append({
                **target, "from": current,
                "status": "already-ok" if current == target["price"] else "dry-run",
            })
            continue
        if kind == "DeveloperProduct":
            url = f"{BASE}/developer-products/v2/universes/{args.universe_id}/developer-products/{item_id}"
        else:
            url = f"{BASE}/game-passes/v1/universes/{args.universe_id}/game-passes/{item_id}"
        response = patch_multipart(session, url, price=str(target["price"]))
        results.append({**target, "from": current, "status": response.status_code, "text": response.text[:300]})
        time.sleep(args.sleep)
    args.result.write_text(json.dumps(results, indent=2, ensure_ascii=False), encoding="utf-8")
    failures = [row for row in results if row["status"] not in {"already-ok", "dry-run", 200, 204}]
    print(f"targets={len(targets)} results={len(results)} failures={len(failures)}")
    for row in failures:
        print(row)
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
