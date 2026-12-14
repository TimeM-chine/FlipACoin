"""
Create Roblox Developer Products / Game Passes via Open Cloud.

Auth:
  set ROBLOX_API_KEY env var, or put the key in tools/keys/roblox_api_key.txt
  (do not commit the key)

Required API key scopes:
  - developer-product:write  (and preferably :read)
  - game-pass:write          (and preferably :read)
  Target: the destination universe

Docs:
  POST /developer-products/v2/universes/{universeId}/developer-products
  POST /game-passes/v1/universes/{universeId}/game-passes
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import time
from typing import Any
from pathlib import Path

try:
    import requests
except ImportError:
    requests = None
    import uuid
    from urllib.error import HTTPError
    from urllib.request import Request, urlopen

    class _CompatResponse:
        def __init__(self, status_code: int, body: bytes):
            self.status_code = status_code
            self.text = body.decode("utf-8", errors="replace")

        def json(self):
            return json.loads(self.text)

    class _CompatSession:
        api_key = ""

        @staticmethod
        def _multipart_body(fields: dict) -> tuple[bytes, str]:
            boundary = f"----Codex{uuid.uuid4().hex}"
            chunks: list[bytes] = []
            for key, value in fields.items():
                filename = None
                content_type = None
                if isinstance(value, tuple):
                    filename = value[0]
                    content = value[1]
                    if len(value) >= 3:
                        content_type = value[2]
                else:
                    content = value
                disposition = f'Content-Disposition: form-data; name="{key}"'
                if filename is not None:
                    disposition += f'; filename="{filename}"'
                chunks.append(f"--{boundary}\r\n".encode())
                chunks.append(f"{disposition}\r\n".encode())
                if content_type is not None:
                    chunks.append(f"Content-Type: {content_type}\r\n".encode())
                chunks.append(b"\r\n")
                if isinstance(content, (bytes, bytearray)):
                    chunks.append(bytes(content))
                else:
                    chunks.append(str(content).encode())
                chunks.append(b"\r\n")
            chunks.append(f"--{boundary}--\r\n".encode())
            return b"".join(chunks), f"multipart/form-data; boundary={boundary}"

        def _request(self, method: str, url: str, files=None):
            payload = None
            request_headers = {"x-api-key": self.api_key}
            if files is not None:
                payload, content_type = self._multipart_body(files)
                request_headers["Content-Type"] = content_type
            request = Request(url, data=payload, headers=request_headers, method=method)
            try:
                with urlopen(request, timeout=60) as response:
                    return _CompatResponse(response.status, response.read())
            except HTTPError as error:
                return _CompatResponse(error.code, error.read())

        def get(self, url, headers=None, timeout=60):
            return self._request("GET", url)

        def post(self, url, headers=None, files=None, timeout=60):
            return self._request("POST", url, files)

        def patch(self, url, headers=None, files=None, timeout=60):
            return self._request("PATCH", url, files)

TOOLS_DIR = Path(__file__).resolve().parent
DEFAULT_CATALOG = TOOLS_DIR / "product_catalog.json"
DEFAULT_RESULT = TOOLS_DIR / "created_products.json"
DEFAULT_KEY_FILE = TOOLS_DIR.parent / "keys" / "roblox_api_key.txt"

BASE = "https://apis.roblox.com"


def load_api_key() -> str:
    env = os.environ.get("ROBLOX_API_KEY", "").strip()
    if env:
        return env
    if DEFAULT_KEY_FILE.exists():
        return DEFAULT_KEY_FILE.read_text(encoding="utf-8").strip()
    raise SystemExit(
        "Missing API key. Set ROBLOX_API_KEY or write tools/keys/roblox_api_key.txt"
    )


def headers(api_key: str) -> dict:
    return {"x-api-key": api_key}


def _multipart_fields(**fields: str) -> dict:
    # requests encodes (None, value) as a normal multipart form field.
    return {key: (None, value) for key, value in fields.items()}


def create_developer_product(
    session: Any,
    universe_id: int,
    name: str,
    price: int,
    description: str = "",
) -> dict:
    url = f"{BASE}/developer-products/v2/universes/{universe_id}/developer-products"
    files = _multipart_fields(
        name=name,
        description=description or name,
        isForSale="true",
        price=str(price),
    )
    response = session.post(
        url, headers=headers(session.api_key), files=files, timeout=60
    )
    return {
        "status": response.status_code,
        "body": _safe_json(response),
        "text": response.text,
    }


def create_game_pass(
    session: Any,
    universe_id: int,
    name: str,
    price: int,
    description: str = "",
) -> dict:
    url = f"{BASE}/game-passes/v1/universes/{universe_id}/game-passes"
    files = _multipart_fields(
        name=name,
        description=description or name,
        isForSale="true",
        price=str(price),
    )
    response = session.post(
        url, headers=headers(session.api_key), files=files, timeout=60
    )
    return {
        "status": response.status_code,
        "body": _safe_json(response),
        "text": response.text,
    }


def list_developer_products(session: Any, universe_id: int) -> dict:
    url = f"{BASE}/developer-products/v2/universes/{universe_id}/developer-products/creator"
    response = session.get(url, headers=headers(session.api_key), timeout=60)
    return {
        "status": response.status_code,
        "body": _safe_json(response),
        "text": response.text,
    }


def list_game_passes(session: Any, universe_id: int) -> dict:
    url = f"{BASE}/game-passes/v1/universes/{universe_id}/game-passes/creator"
    response = session.get(url, headers=headers(session.api_key), timeout=60)
    return {
        "status": response.status_code,
        "body": _safe_json(response),
        "text": response.text,
    }


def _safe_json(response: Any):
    try:
        return response.json()
    except Exception:
        return None


def extract_new_id(kind: str, body) -> int | None:
    if not isinstance(body, dict):
        return None
    if kind == "GamePass":
        for field in ("gamePassId", "id", "gamepassId"):
            value = body.get(field)
            if isinstance(value, int) and value > 0:
                return value
            if isinstance(value, str) and value.isdigit():
                return int(value)
    else:
        for field in ("productId", "developerProductId", "id"):
            value = body.get(field)
            if isinstance(value, int) and value > 0:
                return value
            if isinstance(value, str) and value.isdigit():
                return int(value)
    return None


def load_catalog(path: Path, only_keys: list[str]) -> list[dict]:
    catalog = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(catalog, list):
        raise SystemExit("Catalog must be a list of product rows")
    for row in catalog:
        if not isinstance(row, dict) or not isinstance(row.get("key"), str) or not row["key"].strip():
            raise SystemExit("Every catalog row must have a non-empty string key")
    if only_keys:
        wanted = set(only_keys)
        catalog = [row for row in catalog if row["key"] in wanted]
        missing = wanted.difference(row["key"] for row in catalog)
        if missing:
            raise SystemExit(f"No catalog rows matched --only-key {sorted(missing)}")
    if not catalog:
        raise SystemExit("No catalog rows selected for creation")
    seen = set()
    for row in catalog:
        if row["key"] in seen:
            raise SystemExit(f"Duplicate catalog key: {row['key']}")
        seen.add(row["key"])
        if row.get("kind") not in {"DeveloperProduct", "GamePass"}:
            raise SystemExit(f"Invalid product kind for {row['key']}: {row.get('kind')}")
        if not isinstance(row.get("name"), str) or not row["name"].strip():
            raise SystemExit(f"Invalid product name for {row['key']}")
        if type(row.get("price")) is not int or row["price"] < 0:
            raise SystemExit(f"Invalid product price for {row['key']}")
    return catalog


def main() -> int:
    parser = argparse.ArgumentParser(description="Create Roblox commerce products")
    parser.add_argument("--universe-id", type=int, required=True)
    parser.add_argument("--catalog", type=Path, default=DEFAULT_CATALOG)
    parser.add_argument("--result", type=Path, default=DEFAULT_RESULT)
    parser.add_argument("--only-key", action="append", default=[])
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--list-only", action="store_true")
    parser.add_argument("--sleep", type=float, default=0.4, help="delay between creates")
    args = parser.parse_args()

    if args.universe_id <= 0:
        parser.error("--universe-id must be a positive ID selected from the target Studio Place")
    if args.sleep < 0:
        parser.error("--sleep must not be negative")

    catalog = None if args.list_only else load_catalog(args.catalog, args.only_key)
    session = None
    if args.list_only or not args.dry_run:
        api_key = load_api_key()
        session = requests.Session() if requests is not None else _CompatSession()
        session.api_key = api_key

    if args.list_only:
        print(f"Listing products for universe {args.universe_id} ...")
        products = list_developer_products(session, args.universe_id)
        passes = list_game_passes(session, args.universe_id)
        print("DeveloperProducts status:", products["status"])
        print(json.dumps(products["body"], indent=2, ensure_ascii=False)[:4000])
        print("GamePasses status:", passes["status"])
        print(json.dumps(passes["body"], indent=2, ensure_ascii=False)[:4000])
        return 0 if products["status"] < 400 and passes["status"] < 400 else 1

    print(f"Universe: {args.universe_id}")
    print(f"Items: {len(catalog)}  dry_run={args.dry_run}")

    results = []
    for row in catalog:
        key = row["key"]
        name = row["name"].strip()
        price = row["price"]
        kind = row["kind"]
        print(f"-> {key} | {name} | {price} | {kind}")

        if args.dry_run:
            results.append({**row, "newId": None, "status": "dry-run"})
            continue

        if kind == "GamePass":
            raw = create_game_pass(session, args.universe_id, name, price)
        elif kind == "DeveloperProduct":
            raw = create_developer_product(session, args.universe_id, name, price)

        new_id = extract_new_id(kind, raw["body"])
        ok = raw["status"] in (200, 201) and new_id is not None
        print(f"   status={raw['status']} newId={new_id}")
        if not ok:
            print(f"   body={raw['text'][:500]}")

        results.append(
            {
                **row,
                "newId": new_id,
                "status": raw["status"],
                "response": raw["body"],
                "ok": ok,
            }
        )
        time.sleep(args.sleep)

    args.result.write_text(
        json.dumps(results, indent=2, ensure_ascii=False), encoding="utf-8"
    )
    ok_count = sum(1 for r in results if r.get("ok") or r.get("status") == "dry-run")
    print(f"Wrote {args.result}  ok={ok_count}/{len(results)}")
    return 0 if ok_count == len(results) else 2


if __name__ == "__main__":
    sys.exit(main())
