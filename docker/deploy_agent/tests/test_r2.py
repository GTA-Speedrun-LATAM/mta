from __future__ import annotations

import gzip
import hashlib
import json
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

from deploy_agent import r2


class TtlTests(unittest.TestCase):
    def test_heavy_assets_long_ttl(self) -> None:
        self.assertEqual(r2.ttl_for("map/model.dff"), r2.TTL_YEAR)
        self.assertEqual(r2.ttl_for("map/texture.TXD"), r2.TTL_YEAR)

    def test_images_thirty_days(self) -> None:
        self.assertEqual(r2.ttl_for("img/logo.png"), r2.TTL_30D)

    def test_scripts_one_hour(self) -> None:
        self.assertEqual(r2.ttl_for("script.lua"), r2.TTL_1H)
        self.assertEqual(r2.ttl_for("conf/settings.xml"), r2.TTL_1H)

    def test_unknown_one_day(self) -> None:
        self.assertEqual(r2.ttl_for("blob.bin"), r2.TTL_1D)

    def test_cache_control_uses_ttl(self) -> None:
        self.assertIn(f"max-age={r2.TTL_1H}", r2.cache_control("a.lua"))


class ContentTests(unittest.TestCase):
    def test_lua_is_octet_stream(self) -> None:
        self.assertEqual(r2.content_type("a.lua"), "application/octet-stream")

    def test_audio_and_image_types(self) -> None:
        self.assertEqual(r2.content_type("a.mp3"), "audio/mpeg")
        self.assertEqual(r2.content_type("a.png"), "image/png")

    def test_gzip_text_and_renderware_binaries(self) -> None:
        self.assertTrue(r2.should_gzip("a.lua"))
        self.assertTrue(r2.should_gzip("a.xml"))
        self.assertTrue(r2.should_gzip("a.conf"))
        self.assertTrue(r2.should_gzip("a.dff"))
        self.assertTrue(r2.should_gzip("a.txd"))
        self.assertTrue(r2.should_gzip("a.col"))
        self.assertFalse(r2.should_gzip("a.bank"))
        self.assertFalse(r2.should_gzip("a.png"))

    def test_ttl_for_bank_and_conf(self) -> None:
        self.assertIn(f"max-age={r2.TTL_YEAR}", r2.cache_control("a.bank"))
        self.assertIn(f"max-age={r2.TTL_1H}", r2.cache_control("a.conf"))

    def test_key_for_is_posix(self) -> None:
        self.assertEqual(r2.key_for("\\a\\b.lua"), "a/b.lua")
        self.assertEqual(r2.key_for("/a/b.lua"), "a/b.lua")


class PlanTests(unittest.TestCase):
    def _root(self) -> Path:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = Path(tmp.name)
        (root / "res").mkdir()
        (root / "res" / "keep.lua").write_text("a", encoding="utf-8")
        (root / "res" / "changed.lua").write_text("b", encoding="utf-8")
        (root / "sub").mkdir()
        (root / "sub" / "model.dff").write_text("c", encoding="utf-8")
        return root

    def test_added_modified_deleted_and_prefixes(self) -> None:
        root = self._root()
        manifest = {
            "files": {
                "res/keep.lua": {
                    "sha256": r2.util.sha256_file(root / "res" / "keep.lua"),
                    "gzip": True,
                },
                "res/changed.lua": {"sha256": "deadbeef", "gzip": True},
                "gone/old.lua": {"sha256": "deadbeef"},
            }
        }
        plan = r2.plan_sync(root, manifest)
        self.assertEqual(plan["added"], ["sub/model.dff"])
        self.assertEqual(plan["modified"], ["res/changed.lua"])
        self.assertEqual(plan["deleted"], ["gone/old.lua"])
        self.assertEqual(len(plan["files"]), 3)

    def test_compression_policy_change_forces_upload(self) -> None:
        root = self._root()
        manifest = {
            "files": {
                "sub/model.dff": {
                    "sha256": r2.util.sha256_file(root / "sub" / "model.dff"),
                    "gzip": False,
                }
            }
        }
        plan = r2.plan_sync(root, manifest)
        self.assertIn("sub/model.dff", plan["modified"])

    def test_empty_tree_marks_previous_files_deleted(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        plan = r2.plan_sync(
            Path(tmp.name), {"files": {"a.lua": {"sha256": "x"}}}
        )
        self.assertEqual(plan["deleted"], ["a.lua"])
        self.assertEqual(plan["files"], {})

    def test_nested_resource_key_is_plain_relative_path(self) -> None:
        root = self._root()
        nested = root / "[gamemodes]" / "[race]"
        nested.mkdir(parents=True)
        (nested / "map.lua").write_text("d", encoding="utf-8")
        plan = r2.plan_sync(root, {})
        self.assertIn("[gamemodes]/[race]/map.lua", plan["added"])


class PurgeTests(unittest.TestCase):
    class _Response:
        def __enter__(self):
            return self

        def __exit__(self, *args):
            return False

        def read(self) -> bytes:
            return b'{"success": true}'

    def _cfg(self, **overrides):
        base = SimpleNamespace(
            cf_zone_id="zone",
            cf_api_token="token",
            r2_public_url="https://host",
            download_url="https://host",
        )
        for key, value in overrides.items():
            setattr(base, key, value)
        return base

    def test_purge_uses_purge_cache_and_exact_urls(self) -> None:
        captured = {}

        def fake_urlopen(request, timeout=30):
            captured["url"] = request.full_url
            captured["body"] = json.loads(request.data.decode("utf-8"))
            return self._Response()

        with mock.patch.object(r2.urllib.request, "urlopen", fake_urlopen):
            count = r2._purge(self._cfg(), ["res/a.lua"])

        self.assertEqual(count, 1)
        self.assertTrue(captured["url"].endswith("/zones/zone/purge_cache"))
        self.assertEqual(captured["body"]["files"], ["https://host/res/a.lua"])

    def test_purge_raises_when_cloudflare_rejects(self) -> None:
        class Rejected:
            def __enter__(self):
                return self

            def __exit__(self, *args):
                return False

            def read(self) -> bytes:
                return b'{"success": false, "errors": [{"message": "nope"}]}'

        with mock.patch.object(
            r2.urllib.request, "urlopen", lambda *_a, **_k: Rejected()
        ):
            with self.assertRaises(RuntimeError):
                r2._purge(self._cfg(), ["res/a.lua"])

    def test_purge_skips_without_token(self) -> None:
        with mock.patch.object(r2.urllib.request, "urlopen") as urlopen:
            count = r2._purge(self._cfg(cf_api_token=""), ["res/a.lua"])
        self.assertEqual(count, 0)
        urlopen.assert_not_called()


class WarmTests(unittest.TestCase):
    class _Response:
        def __init__(self, body: bytes, encoding: str = "gzip") -> None:
            self.body = body
            self.headers = {"Content-Encoding": encoding}

        def __enter__(self):
            return self

        def __exit__(self, *args):
            return False

        def read(self) -> bytes:
            return self.body

    def _cfg(self, enabled: bool = True):
        return SimpleNamespace(
            r2_warm=enabled,
            r2_warm_concurrency=2,
            r2_warm_timeout=5,
            r2_public_url="https://host",
        )

    def test_warm_verifies_content_hash(self) -> None:
        payload = b"v2"
        body = gzip.compress(payload, 5, mtime=0)
        expected = hashlib.sha256(payload).hexdigest()
        with mock.patch.object(
            r2.urllib.request,
            "urlopen",
            lambda req, timeout=30: self._Response(body),
        ):
            ok, failed = r2._warm(self._cfg(), ["a.lua"], {"a.lua": expected})
        self.assertEqual((ok, failed), (1, 0))

    def test_warm_retries_stale_content(self) -> None:
        body = gzip.compress(b"old", 5, mtime=0)
        expected = hashlib.sha256(b"new").hexdigest()
        with mock.patch.object(
            r2.urllib.request,
            "urlopen",
            lambda req, timeout=30: self._Response(body),
        ), mock.patch.object(r2.time, "sleep", lambda *_: None):
            ok, failed = r2._warm(self._cfg(), ["a.lua"], {"a.lua": expected})
        self.assertEqual((ok, failed), (0, 1))

    def test_warm_disabled_does_nothing(self) -> None:
        with mock.patch.object(r2.urllib.request, "urlopen") as urlopen:
            ok, failed = r2._warm(self._cfg(enabled=False), ["a.lua"], {})
        self.assertEqual((ok, failed), (0, 0))
        urlopen.assert_not_called()


if __name__ == "__main__":
    unittest.main()