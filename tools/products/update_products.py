"""Synchronize assigned commerce metadata with the Studio universe."""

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

from create_product import BASE, load_api_key, list_developer_products, list_game_passes

TOOLS_DIR = Path(__file__).resolve().parent
DEFAULT_CATALOG = TOOLS_DIR / "product_catalog.json"
DEFAULT_RESULT = TOOLS_DIR / "product_update_results.json"


def patch_multipart(
    session,
    url: str,
    *,
    file_part: tuple[str, str, bytes, str] | None = None,
    **fields: str,
):
    files: dict = {key: (None, value) for key, value in fields.items()}
    if file_part is not None:
        field_name, filename, data, content_type = file_part
        files[field_name] = (filename, data, content_type)
    return session.patch(url, headers={"x-api-key": session.api_key}, files=files, timeout=60)


def resolve_icon_path(icon_dir: Path | None, key: str) -> Path | None:
    if icon_dir is None:
        return None
    for ext in (".png", ".jpg", ".jpeg", ".bmp"):
        candidate = icon_dir / f"{key}{ext}"
        if candidate.is_file():
            return candidate
    return None


def icon_content_type(path: Path) -> str:
    ext = path.suffix.lower()
    if ext in {".jpg", ".jpeg"}:
        return "image/jpeg"
    if ext == ".bmp":
        return "image/bmp"
    return "image/png"


def main() -> int:
    parser = argparse.ArgumentParser(description="Update assigned Roblox commerce metadata")
    parser.add_argument("--universe-id", type=int, required=True)
    parser.add_argument("--catalog", type=Path, default=DEFAULT_CATALOG)
    parser.add_argument("--result", type=Path, default=DEFAULT_RESULT)
    parser.add_argument("--icon-dir", type=Path, default=None)
    parser.add_argument("--only-key", action="append", default=[])
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--sleep", type=float, default=0.35)
    args = parser.parse_args()

    if args.universe_id <= 0:
        parser.error("--universe-id must be positive")
    if args.sleep < 0:
        parser.error("--sleep must not be negative")
    if args.icon_dir is not None and not args.icon_dir.is_dir():
        parser.error(f"--icon-dir does not exist or is not a directory: {args.icon_dir}")

    catalog = json.loads(args.catalog.read_text(encoding="utf-8"))
    assigned = [row for row in catalog if row.get("allocated") is True]
    if args.only_key:
        wanted = set(args.only_key)
        assigned = [row for row in assigned if row["key"] in wanted]
        missing = wanted.difference(row["key"] for row in assigned)
        if missing:
            raise SystemExit(f"No allocated catalog rows matched: {sorted(missing)}")
    identities = set()
    for target in assigned:
        if target["kind"] not in {"DeveloperProduct", "GamePass"}:
            raise SystemExit(f"Invalid product kind: {target['kind']}")
        if type(target["newId"]) is not int or target["newId"] <= 0:
            raise SystemExit(f"Invalid product ID for {target['key']}")
        if type(target["price"]) is not int or target["price"] < 0:
            raise SystemExit(f"Invalid price for {target['key']}")
        identity = (target["kind"], target["newId"])
        if identity in identities:
            raise SystemExit(f"Duplicate catalog identity: {identity}")
        identities.add(identity)
    api_key = load_api_key()
    session = requests.Session() if requests is not None else _CompatSession()
    session.api_key = api_key

    products_response = list_developer_products(session, args.universe_id)
    passes_response = list_game_passes(session, args.universe_id)
    for listed in (products_response, passes_response):
        if listed["status"] >= 400:
            raise SystemExit(f"List failed: {listed['status']}")
    products_body = products_response["body"]
    passes_body = passes_response["body"]
    products = {row["productId"]: row for row in products_body.get("developerProducts", [])}
    passes = {row["gamePassId"]: row for row in passes_body.get("gamePasses", [])}

    results = []
    for target in assigned:
        item_id = target["newId"]
        live = products.get(item_id) if target["kind"] == "DeveloperProduct" else passes.get(item_id)
        if live is None:
            results.append({**target, "status": "missing-live-item"})
            continue

        live_price = (live.get("priceInformation") or {}).get("defaultPriceInRobux")
        icon_path = resolve_icon_path(args.icon_dir, target["key"])
        changed = {
            "name": target["name"],
            "description": target["description"],
            "price": str(target["price"]),
            "isForSale": "true",
        }
        metadata_same = (
            live.get("name") == target["name"]
            and live.get("description") == target["description"]
            and live_price == target["price"]
            and live.get("isForSale") is True
        )
        same = metadata_same and icon_path is None
        if same or args.dry_run:
            row = {
                **target,
                "status": "already-ok" if same else "dry-run",
                "liveName": live.get("name"),
                "liveDescription": live.get("description"),
                "livePrice": live_price,
            }
            if icon_path is not None:
                row["iconFile"] = str(icon_path)
            results.append(row)
            continue

        if target["kind"] == "DeveloperProduct":
            url = f"{BASE}/developer-products/v2/universes/{args.universe_id}/developer-products/{item_id}"
            icon_field = "imageFile"
        else:
            url = f"{BASE}/game-passes/v1/universes/{args.universe_id}/game-passes/{item_id}"
            icon_field = "file"
        patch_fields = {} if metadata_same else changed
        file_part = (
            (icon_field, icon_path.name, icon_path.read_bytes(), icon_content_type(icon_path))
            if icon_path is not None
            else None
        )
        response = patch_multipart(session, url, file_part=file_part, **patch_fields)
        row = {
            **target,
            "status": response.status_code,
            "from": {"name": live.get("name"), "description": live.get("description"), "price": live_price},
            "response": response.text[:500],
        }
        if icon_path is not None:
            row["iconFile"] = str(icon_path)
        results.append(row)
        time.sleep(args.sleep)

    args.result.write_text(json.dumps(results, indent=2, ensure_ascii=False), encoding="utf-8")
    failures = [row for row in results if row["status"] not in {"already-ok", "dry-run", 200, 204}]
    print(f"assigned={len(assigned)} results={len(results)} failures={len(failures)}")
    for row in failures:
        print(row)
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
