from __future__ import annotations

import tempfile
import unittest
from pathlib import Path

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

    def test_gzip_only_text(self) -> None:
        self.assertTrue(r2.should_gzip("a.lua"))
        self.assertTrue(r2.should_gzip("a.xml"))
        self.assertFalse(r2.should_gzip("a.dff"))
        self.assertFalse(r2.should_gzip("a.png"))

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
                "res/keep.lua": {"sha256": r2.util.sha256_file(root / "res" / "keep.lua")},
                "res/changed.lua": {"sha256": "deadbeef"},
                "gone/old.lua": {"sha256": "deadbeef"},
            }
        }
        plan = r2.plan_sync(root, manifest, resources=["res", "sub"])
        self.assertEqual(plan["added"], ["sub/model.dff"])
        self.assertEqual(plan["modified"], ["res/changed.lua"])
        self.assertEqual(plan["deleted"], ["gone/old.lua"])
        self.assertEqual(plan["prefixes"], ["/res/", "/sub/"])
        self.assertEqual(len(plan["files"]), 3)

    def test_nested_resource_name_gets_full_prefix(self) -> None:
        root = self._root()
        nested = root / "[gamemodes]" / "[race]"
        nested.mkdir(parents=True)
        (nested / "map.lua").write_text("d", encoding="utf-8")
        plan = r2.plan_sync(
            root, {}, resources=["[gamemodes]/[race]", "res", "sub"]
        )
        self.assertIn("/[gamemodes]/[race]/", plan["prefixes"])


if __name__ == "__main__":
    unittest.main()