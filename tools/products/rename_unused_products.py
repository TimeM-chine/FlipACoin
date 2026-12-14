"""Rename unallocated Developer Products in the Studio-authoritative universe."""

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

from create_product import BASE, list_developer_products, load_api_key

TOOLS_DIR = Path(__file__).resolve().parent
DEFAULT_CATALOG = TOOLS_DIR / "product_catalog.json"
DEFAULT_RESULT = TOOLS_DIR / "unused_product_rename_results.json"


def patch_name(session, universe_id: int, product_id: int, name: str):
    url = (
        f"{BASE}/developer-products/v2/universes/{universe_id}"
        f"/developer-products/{product_id}"
    )
    files = {"name": (None, name)}
    return session.patch(
        url,
        headers={"x-api-key": session.api_key},
        files=files,
        timeout=60,
    )


def main() -> int:
    parser = argparse.ArgumentParser(description="Rename unallocated Roblox products")
    parser.add_argument("--universe-id", type=int, required=True)
    parser.add_argument("--only-key", action="append", default=[])
    parser.add_argument("--name-prefix", default="Unused Product")
    parser.add_argument("--catalog", type=Path, default=DEFAULT_CATALOG)
    parser.add_argument("--result", type=Path, default=DEFAULT_RESULT)
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--sleep", type=float, default=0.35)
    args = parser.parse_args()

    if args.universe_id <= 0:
        parser.error("--universe-id must be positive")
    if args.sleep < 0 or not args.name_prefix.strip():
        parser.error("--sleep must not be negative and --name-prefix must not be empty")

    catalog = json.loads(args.catalog.read_text(encoding="utf-8"))
    if not isinstance(catalog, list):
        raise SystemExit("Catalog must be a list of product rows")
    for row in catalog:
        if not isinstance(row, dict) or not isinstance(row.get("key"), str) or not row["key"].strip():
            raise SystemExit("Every catalog row must have a non-empty string key")
    if args.only_key:
        wanted = set(args.only_key)
        catalog = [row for row in catalog if row["key"] in wanted]
    candidates = [row for row in catalog if row.get("allocated") is False]
    for row in candidates:
        if row.get("kind") not in {"DeveloperProduct", "GamePass"}:
            raise SystemExit(f"Invalid product kind for {row['key']}: {row.get('kind')}")
    unused = [row for row in candidates if row["kind"] == "DeveloperProduct"]
    if args.only_key:
        missing = wanted.difference(row["key"] for row in unused)
        if missing:
            raise SystemExit(f"No unallocated Developer Product rows matched: {sorted(missing)}")
    if not unused:
        print("SKIP: no unallocated Developer Products selected; no credentials or network used")
        return 0

    identities = set()
    for target in unused:
        product_id = target["newId"]
        if type(product_id) is not int or product_id <= 0:
            raise SystemExit(f"Invalid product ID for {target['key']}")
        if product_id in identities:
            raise SystemExit(f"Duplicate product ID: {product_id}")
        identities.add(product_id)

    api_key = load_api_key()
    session = requests.Session() if requests is not None else _CompatSession()
    session.api_key = api_key
    listed = list_developer_products(session, args.universe_id)
    if listed["status"] >= 400:
        raise SystemExit(f"List failed: {listed['status']} {listed['text'][:500]}")
    live = {row["productId"]: row for row in listed["body"].get("developerProducts", [])}

    results = []
    for index, target in enumerate(unused, start=1):
        product_id = target["newId"]
        new_name = f"{args.name_prefix} {index:02d}"
        current = live.get(product_id)
        if current is None:
            results.append({**target, "newName": new_name, "status": "missing-live-item"})
            continue
        if current.get("name") == new_name or args.dry_run:
            results.append(
                {
                    **target,
                    "newName": new_name,
                    "liveName": current.get("name"),
                    "status": "already-ok" if current.get("name") == new_name else "dry-run",
                }
            )
            continue
        response = patch_name(session, args.universe_id, product_id, new_name)
        results.append(
            {
                **target,
                "newName": new_name,
                "from": current.get("name"),
                "status": response.status_code,
                "response": response.text[:500],
            }
        )
        time.sleep(args.sleep)

    args.result.write_text(json.dumps(results, indent=2, ensure_ascii=False), encoding="utf-8")
    failures = [
        row for row in results if row["status"] not in {"already-ok", "dry-run", 200, 204}
    ]
    print(f"unallocated={len(unused)} results={len(results)} failures={len(failures)}")
    for row in failures:
        print(row)
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
