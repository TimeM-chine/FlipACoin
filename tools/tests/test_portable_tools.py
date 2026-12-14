"""Offline regression for portable Analytics and commerce tool boundaries."""

import contextlib
import importlib.util
import io
import json
import subprocess
import sys
import tempfile
import types
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/products"))


def load_tool(name, path):
    spec = importlib.util.spec_from_file_location(name, ROOT / path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


ANALYTICS = load_tool("query_metrics", "tools/analytics/query_metrics.py")
CREATE = load_tool("create_product", "tools/products/create_product.py")
PRICES = load_tool("update_prices", "tools/products/update_prices.py")
PRODUCTS = load_tool("update_products", "tools/products/update_products.py")
RENAME = load_tool("rename_unused_products", "tools/products/rename_unused_products.py")


def invoke(module, args):
    output = io.StringIO()
    with mock.patch.object(sys, "argv", [module.__name__, *args]):
        with contextlib.redirect_stdout(output), contextlib.redirect_stderr(io.StringIO()):
            try:
                code = module.main()
            except SystemExit as error:
                code = error.code
    return code, output.getvalue()


class PortableToolsTests(unittest.TestCase):
    def setUp(self):
        self.no_http = mock.patch("urllib.request.urlopen", side_effect=AssertionError("unexpected real HTTP"))
        self.no_http.start()
        self.addCleanup(self.no_http.stop)

    def test_help_and_invalid_targets_never_read_credentials(self):
        for module in (ANALYTICS, CREATE, PRICES, PRODUCTS, RENAME):
            credential = "api_key" if module is ANALYTICS else "load_api_key"
            extra = ["--start", "2026-10-01T00:00:00Z", "--end", "2026-10-02T00:00:00Z"] if module is ANALYTICS else []
            with mock.patch.object(module, credential, side_effect=AssertionError("unexpected credential read")) as key:
                for args, expected in [(["--help"], 0), (extra, 2), (["--universe-id", "0", *extra], 2), (["--universe-id", "-1", *extra], 2), (["--universe-id", "bad", *extra], 2)]:
                    with self.subTest(tool=module.__name__, args=args):
                        self.assertEqual(invoke(module, args)[0], expected)
                key.assert_not_called()

    def test_analytics_dry_run_is_offline_and_configurable(self):
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory) / "must-not-exist.json"
            with mock.patch.object(ANALYTICS, "api_key", side_effect=AssertionError("unexpected credential read")):
                code, text = invoke(ANALYTICS, ["--universe-id", "123", "--start", "2026-10-01T00:00:00Z", "--end", "2026-10-02T00:00:00Z", "--metric", "Visits", "--funnel", "NewProjectFunnel", "--output", str(output), "--dry-run"])
            self.assertEqual(code, 0)
            plan = json.loads(text)
            self.assertEqual(plan["universeId"], 123)
            self.assertEqual(len(plan["queries"]), 5)
            self.assertFalse(output.exists())
            filters = [q["body"]["filter"] for q in plan["queries"] if "filter" in q["body"]]
            self.assertTrue(all(f[0]["values"] == ["NewProjectFunnel"] for f in filters))
            self.assertNotIn("ProgressionEnemyDefeated", text)

    def test_analytics_rejects_bad_windows_before_credentials(self):
        with mock.patch.object(ANALYTICS, "api_key", side_effect=AssertionError("unexpected credential read")):
            for start, end in [("bad", "2026-10-02T00:00:00Z"), ("2026-10-02", "2026-10-03"), ("2026-10-02T00:00:00Z", "2026-10-01T00:00:00Z")]:
                self.assertEqual(invoke(ANALYTICS, ["--universe-id", "123", "--start", start, "--end", end, "--dry-run"])[0], 2)

    def test_analytics_poll_and_response_flattening(self):
        for function, suffix in [(ANALYTICS.query_metrics, "metrics"), (ANALYTICS.query_dimension_values, "dimension-values")]:
            final = {"done": True, "response": {"values": [{"breakdowns": [{"dimension": "Platform", "value": "Computer"}], "dataPoints": [{"time": "2026-10-01", "value": 12}]}]}}
            with mock.patch.object(ANALYTICS, "post", return_value={"path": f"operations/{suffix}/abc"}) as post:
                with mock.patch.object(ANALYTICS, "get", side_effect=[{"done": False}, final]) as get:
                    with mock.patch.object(ANALYTICS.time, "sleep"):
                        result = function({"metric": "Visits"}, 123)
            self.assertEqual(post.call_args.args[0], f"{ANALYTICS.BASE}/123/{suffix}")
            self.assertEqual(get.call_args.args[0], f"{ANALYTICS.BASE}/123/operations/{suffix}/abc")
            self.assertEqual(ANALYTICS.flat_points(result), [{"time": "2026-10-01", "value": 12, "Platform": "Computer"}])

    def run_commerce(self, module, *, dry_run=False, keys=(), missing=False, unallocated_count=1):
        allocated = [{"key": "alpha", "kind": "DeveloperProduct", "newId": 10, "allocated": True, "name": "Same Name", "description": "new description", "price": 25}, {"key": "beta", "kind": "GamePass", "newId": 20, "allocated": True, "name": "Same Name", "description": "new description", "price": 60}]
        unused = [{"key": f"unused-{i}", "kind": "DeveloperProduct", "newId": 30+i, "allocated": False} for i in range(unallocated_count)]
        patches = []

        def patch(url, **kwargs):
            patches.append((url, kwargs["files"]))
            return types.SimpleNamespace(status_code=200, text="{}")

        session = types.SimpleNamespace(api_key="test-only", patch=patch)
        products = {"status": 200, "body": {"developerProducts": ([] if missing else [{"productId": 10, "name": "Same Name", "description": "old", "isForSale": False, "priceInformation": {"defaultPriceInRobux": 10}}]) + [{"productId": row["newId"], "name": "old"} for row in unused]}, "text": ""}
        passes = {"status": 200, "body": {"gamePasses": [{"gamePassId": 20, "name": "Same Name", "description": "old", "isForSale": False, "priceInformation": {"defaultPriceInRobux": 30}}]}, "text": ""}
        with tempfile.TemporaryDirectory() as directory:
            catalog, output = Path(directory)/"catalog.json", Path(directory)/"result.json"
            catalog.write_text(json.dumps(allocated+unused), encoding="utf-8")
            args = ["--universe-id", "123", "--catalog", str(catalog), "--result", str(output), "--sleep", "0"]
            for key in keys:
                args.extend(["--only-key", key])
            if dry_run:
                args.append("--dry-run")
            with contextlib.ExitStack() as stack:
                stack.enter_context(mock.patch.object(module, "load_api_key", return_value="test-only"))
                stack.enter_context(mock.patch.object(module, "requests", types.SimpleNamespace(Session=lambda: session)))
                listed = stack.enter_context(mock.patch.object(module, "list_developer_products", return_value=products))
                if hasattr(module, "list_game_passes"):
                    stack.enter_context(mock.patch.object(module, "list_game_passes", return_value=passes))
                code, _ = invoke(module, args)
            self.assertEqual(listed.call_args.args[1], 123)
            return code, patches, json.loads(output.read_text(encoding="utf-8"))

    def test_price_updates_only_price_and_matches_by_kind_and_id(self):
        code, patches, _ = self.run_commerce(PRICES)
        self.assertEqual(code, 0)
        self.assertEqual(len(patches), 2)
        self.assertTrue(all(set(fields) == {"price"} for _, fields in patches))
        self.assertTrue(patches[0][0].endswith("/universes/123/developer-products/10"))
        self.assertTrue(patches[1][0].endswith("/universes/123/game-passes/20"))

    def test_metadata_updates_declared_fields_and_respects_selection(self):
        code, patches, _ = self.run_commerce(PRODUCTS, keys=["alpha"])
        self.assertEqual(code, 0)
        self.assertEqual(len(patches), 1)
        self.assertEqual(set(patches[0][1]), {"name", "description", "price", "isForSale"})

    def test_update_products_icon_dir_uploads_icon_only_when_metadata_matches(self):
        catalog_rows = [
            {"key": "beta", "kind": "GamePass", "newId": 20, "allocated": True, "name": "Same Name", "description": "same", "price": 60}
        ]
        patches = []

        def patch(url, **kwargs):
            patches.append((url, kwargs["files"]))
            return types.SimpleNamespace(status_code=204, text="")

        session = types.SimpleNamespace(api_key="test-only", patch=patch)
        products = {"status": 200, "body": {"developerProducts": []}, "text": ""}
        passes = {"status": 200, "body": {"gamePasses": [{"gamePassId": 20, "name": "Same Name", "description": "same", "isForSale": True, "priceInformation": {"defaultPriceInRobux": 60}}]}, "text": ""}
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            catalog = root / "catalog.json"
            output = root / "result.json"
            icons = root / "icons"
            icons.mkdir()
            (icons / "beta.png").write_bytes(b"\x89PNG\r\n\x1a\nfake")
            catalog.write_text(json.dumps(catalog_rows), encoding="utf-8")
            with contextlib.ExitStack() as stack:
                stack.enter_context(mock.patch.object(PRODUCTS, "load_api_key", return_value="test-only"))
                stack.enter_context(mock.patch.object(PRODUCTS, "requests", types.SimpleNamespace(Session=lambda: session)))
                stack.enter_context(mock.patch.object(PRODUCTS, "list_developer_products", return_value=products))
                stack.enter_context(mock.patch.object(PRODUCTS, "list_game_passes", return_value=passes))
                code, _ = invoke(PRODUCTS, ["--universe-id", "123", "--catalog", str(catalog), "--result", str(output), "--icon-dir", str(icons), "--only-key", "beta", "--sleep", "0"])
            self.assertEqual(code, 0)
            self.assertEqual(len(patches), 1)
            self.assertEqual(set(patches[0][1]), {"file"})
            self.assertEqual(patches[0][1]["file"][0], "beta.png")
            self.assertEqual(patches[0][1]["file"][2], "image/png")

    def test_rename_only_changes_names_without_old_fixed_count(self):
        code, patches, _ = self.run_commerce(RENAME, unallocated_count=2)
        self.assertEqual(code, 0)
        self.assertEqual(len(patches), 2)
        self.assertTrue(all(set(fields) == {"name"} for _, fields in patches))
        self.assertEqual(patches[0][1]["name"], (None, "Unused Product 01"))
        self.assertTrue(patches[0][0].endswith("/universes/123/developer-products/30"))

    def test_commerce_dry_runs_never_patch(self):
        for module in (PRICES, PRODUCTS, RENAME):
            with self.subTest(tool=module.__name__):
                code, patches, rows = self.run_commerce(module, dry_run=True)
                self.assertEqual(code, 0)
                self.assertEqual(patches, [])
                self.assertTrue(all(row["status"] == "dry-run" for row in rows))

    def test_missing_live_item_does_not_patch(self):
        for module in (PRICES, PRODUCTS):
            with self.subTest(tool=module.__name__):
                code, patches, rows = self.run_commerce(module, keys=["alpha"], missing=True)
                self.assertEqual(code, 1)
                self.assertEqual(patches, [])
                self.assertEqual(rows[0]["status"], "missing-live-item")

    def test_catalog_identity_errors_fail_before_credentials(self):
        with tempfile.TemporaryDirectory() as directory:
            catalog = Path(directory) / "catalog.json"
            for module in (PRICES, PRODUCTS, RENAME):
                allocated = module is not RENAME
                valid = {"key": "one", "kind": "DeveloperProduct", "newId": 10, "allocated": allocated, "price": 20, "name": "name", "description": "description"}
                cases = [[{**valid, "newId": True}], [{**valid, "newId": -1}], [valid, {**valid, "key": "two"}]]
                if allocated:
                    cases.append([{**valid, "kind": "TypoPass"}])
                for rows in cases:
                    with self.subTest(tool=module.__name__, rows=rows):
                        catalog.write_text(json.dumps(rows), encoding="utf-8")
                        with mock.patch.object(module, "load_api_key", side_effect=AssertionError("unexpected credential read")) as key:
                            code, _ = invoke(module, ["--universe-id", "123", "--catalog", str(catalog)])
                        self.assertNotEqual(code, 0)
                        key.assert_not_called()

    def test_create_validates_entire_selection_before_credentials_or_creation(self):
        valid = {"key": "alpha", "kind": "DeveloperProduct", "name": "Example", "price": 20}
        invalid = {**valid, "key": "bad", "kind": "TypoPass"}
        cases = [[], {}, [None], [{"kind": "DeveloperProduct"}], [invalid],
                 [valid, invalid], [{**valid, "name": " "}], [{**valid, "price": True}],
                 [{**valid, "price": -1}], [{**valid, "price": "20"}], [valid, valid]]
        with tempfile.TemporaryDirectory() as directory:
            catalog, output = Path(directory)/"catalog.json", Path(directory)/"result.json"
            for rows in cases:
                with self.subTest(rows=rows):
                    catalog.write_text(json.dumps(rows), encoding="utf-8")
                    with mock.patch.object(CREATE, "load_api_key", side_effect=AssertionError("unexpected credential read")) as key:
                        with mock.patch.object(CREATE, "create_developer_product", side_effect=AssertionError("unexpected creation")) as create:
                            code, _ = invoke(CREATE, ["--universe-id", "123", "--catalog", str(catalog), "--result", str(output)])
                    self.assertNotEqual(code, 0)
                    key.assert_not_called()
                    create.assert_not_called()
                    self.assertFalse(output.exists())

    def test_create_missing_selection_and_negative_sleep_fail_before_credentials(self):
        rows = [{"key": "alpha", "kind": "GamePass", "name": "Example", "price": 20}]
        with tempfile.TemporaryDirectory() as directory:
            catalog = Path(directory)/"catalog.json"
            catalog.write_text(json.dumps(rows), encoding="utf-8")
            for extra in [["--only-key", "alpha", "--only-key", "missing"], ["--sleep", "-1"]]:
                with self.subTest(extra=extra):
                    with mock.patch.object(CREATE, "load_api_key", side_effect=AssertionError("unexpected credential read")) as key:
                        code, _ = invoke(CREATE, ["--universe-id", "123", "--catalog", str(catalog), *extra])
                    self.assertNotEqual(code, 0)
                    key.assert_not_called()

    def test_create_dry_run_is_offline_and_respects_selection(self):
        rows = [{"key": "alpha", "kind": "GamePass", "name": "Example", "price": 20},
                {"key": "unselected", "kind": "TypoPass", "name": "Unused", "price": 20}]
        with tempfile.TemporaryDirectory() as directory:
            catalog, output = Path(directory)/"catalog.json", Path(directory)/"result.json"
            catalog.write_text(json.dumps(rows), encoding="utf-8")
            with mock.patch.object(CREATE, "load_api_key", side_effect=AssertionError("unexpected credential read")):
                with mock.patch.object(CREATE, "requests", types.SimpleNamespace(Session=mock.Mock(side_effect=AssertionError("unexpected session")))):
                    code, _ = invoke(CREATE, ["--universe-id", "123", "--catalog", str(catalog), "--result", str(output), "--only-key", "alpha", "--dry-run"])
            self.assertEqual(code, 0)
            result = json.loads(output.read_text(encoding="utf-8"))
            self.assertEqual([(row["key"], row["status"]) for row in result], [("alpha", "dry-run")])

    def test_create_routes_both_valid_kinds_after_catalog_validation(self):
        rows = [{"key": "alpha", "kind": "DeveloperProduct", "name": "Product", "price": 20},
                {"key": "beta", "kind": "GamePass", "name": "Pass", "price": 30}]
        with tempfile.TemporaryDirectory() as directory:
            catalog, output = Path(directory)/"catalog.json", Path(directory)/"result.json"
            catalog.write_text(json.dumps(rows), encoding="utf-8")
            session = types.SimpleNamespace(api_key="mock-only")
            with contextlib.ExitStack() as stack:
                stack.enter_context(mock.patch.object(CREATE, "load_api_key", return_value="mock-only"))
                stack.enter_context(mock.patch.object(CREATE, "requests", types.SimpleNamespace(Session=lambda: session)))
                product = stack.enter_context(mock.patch.object(CREATE, "create_developer_product", return_value={"status": 201, "body": {"productId": 10}}))
                game_pass = stack.enter_context(mock.patch.object(CREATE, "create_game_pass", return_value={"status": 201, "body": {"gamePassId": 20}}))
                code, _ = invoke(CREATE, ["--universe-id", "123", "--catalog", str(catalog), "--result", str(output), "--sleep", "0"])
            self.assertEqual(code, 0)
            product.assert_called_once_with(session, 123, "Product", 20)
            game_pass.assert_called_once_with(session, 123, "Pass", 30)
            self.assertEqual([row["newId"] for row in json.loads(output.read_text(encoding="utf-8"))], [10, 20])

    def test_create_list_only_does_not_read_catalog_and_checks_both_lists(self):
        for pass_status, expected in [(200, 0), (403, 1)]:
            with self.subTest(pass_status=pass_status), contextlib.ExitStack() as stack:
                stack.enter_context(mock.patch.object(CREATE, "load_catalog", side_effect=AssertionError("list-only must not load catalog")))
                stack.enter_context(mock.patch.object(CREATE, "load_api_key", return_value="mock-only"))
                stack.enter_context(mock.patch.object(CREATE, "requests", types.SimpleNamespace(Session=lambda: types.SimpleNamespace())))
                stack.enter_context(mock.patch.object(CREATE, "list_developer_products", return_value={"status": 200, "body": {}}))
                stack.enter_context(mock.patch.object(CREATE, "list_game_passes", return_value={"status": pass_status, "body": {}}))
                self.assertEqual(invoke(CREATE, ["--universe-id", "123", "--list-only"])[0], expected)

    def test_rename_unknown_kind_fails_before_credentials(self):
        with tempfile.TemporaryDirectory() as directory:
            catalog = Path(directory)/"catalog.json"
            catalog.write_text(json.dumps([{"key": "bad", "allocated": False, "kind": "TypoPass", "newId": 30}]), encoding="utf-8")
            with mock.patch.object(RENAME, "load_api_key", side_effect=AssertionError("unexpected credential read")) as key:
                self.assertNotEqual(invoke(RENAME, ["--universe-id", "123", "--catalog", str(catalog)])[0], 0)
            key.assert_not_called()

    def test_rename_empty_or_only_valid_game_passes_skip_offline(self):
        with tempfile.TemporaryDirectory() as directory:
            catalog, output = Path(directory)/"catalog.json", Path(directory)/"result.json"
            for rows in [[], [{"key": "pass", "allocated": False, "kind": "GamePass", "newId": 30}]]:
                catalog.write_text(json.dumps(rows), encoding="utf-8")
                with mock.patch.object(RENAME, "load_api_key", side_effect=AssertionError("unexpected credential read")) as key:
                    with mock.patch.object(RENAME, "list_developer_products", side_effect=AssertionError("unexpected network")) as listed:
                        code, text = invoke(RENAME, ["--universe-id", "123", "--catalog", str(catalog), "--result", str(output)])
                self.assertEqual(code, 0)
                self.assertIn("SKIP:", text)
                key.assert_not_called()
                listed.assert_not_called()
                self.assertFalse(output.exists())

    def test_default_results_ignored_but_catalogs_trackable(self):
        generated = ["tools/products/created_products.json", "tools/products/price_update_results.json",
                     "tools/products/product_update_results.json", "tools/products/unused_product_rename_results.json",
                     "tools/analytics/raw_20261023_000000.json"]
        command = ["git", "-c", "safe.directory="+ROOT.as_posix(), "check-ignore", "--no-index", "--"]
        result = subprocess.run(command+generated, text=True, capture_output=True, encoding="utf-8", cwd=ROOT)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(set(result.stdout.splitlines()), set(generated))
        catalogs = ["tools/products/product_catalog.json", "tools/products/new_catalog.json"]
        result = subprocess.run(command+catalogs, text=True, capture_output=True, encoding="utf-8", cwd=ROOT)
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertEqual(result.stdout, "")


if __name__ == "__main__":
    unittest.main()
