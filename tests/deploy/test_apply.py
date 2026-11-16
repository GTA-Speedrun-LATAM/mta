from __future__ import annotations

import shutil
import unittest
from pathlib import Path

from . import DeployTestCase, ROOT
from deploy_agent import apply, backup


@unittest.skipUnless(shutil.which("rsync"), "rsync is required")
class FullApplyTests(DeployTestCase):
    def test_apply_full_preserves_runtime_and_rolls_back(self) -> None:
        cfg = self.config(DEPLOY_SYNC_EXCLUDES=str(ROOT / "docker/sync-excludes.txt"))
        target = self.root
        (target / "mods/deathmatch/resources/[gameplay]").mkdir(parents=True)
        old = target / "mods/deathmatch/resources/[gameplay]/old.lua"
        old.write_text("old\n", encoding="utf-8")
        (target / "mods/deathmatch/registry.db").write_text("db\n", encoding="utf-8")
        (target / "mods/deathmatch/settings.xml").write_text("settings\n", encoding="utf-8")
        (target / "mods/deathmatch/resources/[managers]/autologin").mkdir(parents=True)
        (target / "mods/deathmatch/resources/[managers]/autologin/encryption_key.txt").write_text(
            "key\n", encoding="utf-8"
        )
        (target / ".deploy").mkdir(parents=True, exist_ok=True)
        (target / ".deploy/state.json").write_text("state\n", encoding="utf-8")
        (target / "logs/server.log").write_text("log\n", encoding="utf-8")

        staging = cfg.staging_dir / "test"
        (staging / "mods/deathmatch/resources/[gameplay]/new").mkdir(parents=True)
        new = staging / "mods/deathmatch/resources/[gameplay]/new/new.lua"
        new.write_text("new\n", encoding="utf-8")
        (staging / "mods/deathmatch/registry.db").write_text("new-db\n", encoding="utf-8")
        (staging / "mods/deathmatch/settings.xml").write_text("new-settings\n", encoding="utf-8")
        (staging / "version.json").write_text('{"tag":"v1.1.0"}\n', encoding="utf-8")
        (staging / "mta-server64").write_text("binary\n", encoding="utf-8")

        backup_dir = backup.new_backup(cfg, "v1.1.0")
        result = apply.apply_full(
            cfg,
            staging,
            {"tag": "v1.1.0", "previous_tag": "v1.0.0"},
            backup_dir,
        )
        self.assertTrue((target / "mods/deathmatch/resources/[gameplay]/new/new.lua").is_file())
        self.assertFalse(old.exists())
        self.assertEqual((target / "mods/deathmatch/registry.db").read_text(), "db\n")
        self.assertEqual((target / "mods/deathmatch/settings.xml").read_text(), "settings\n")
        self.assertEqual(
            (target / "mods/deathmatch/resources/[managers]/autologin/encryption_key.txt").read_text(),
            "key\n",
        )
        self.assertEqual((target / ".deploy/state.json").read_text(), "state\n")
        self.assertEqual((target / "logs/server.log").read_text(), "log\n")
        self.assertTrue((backup_dir / "journal.json").is_file())
        self.assertTrue(result["written"])

        backup.rollback(cfg, backup_dir)
        self.assertEqual(old.read_text(), "old\n")
        self.assertFalse((target / "mods/deathmatch/resources/[gameplay]/new/new.lua").exists())


class DeltaApplyTests(DeployTestCase):
    def test_delta_skips_image_owned_engine(self) -> None:
        # Old release manifests may include the engine; the agent must ignore
        # it instead of overwriting or deleting the image-owned binary.
        cfg = self.config()
        target = self.root
        (target / "mta-server64").write_text("old-engine\n", encoding="utf-8")
        (target / "x64").mkdir()
        (target / "x64/core.so").write_text("old-core\n", encoding="utf-8")
        (target / "x64/xmll.so").write_text("old-xmll\n", encoding="utf-8")

        staging = cfg.staging_dir / "delta"
        staging.mkdir(parents=True)
        (staging / "mta-server64").write_text("new-engine\n", encoding="utf-8")
        (staging / "x64").mkdir()
        (staging / "x64/core.so").write_text("new-core\n", encoding="utf-8")
        (staging / "mods/deathmatch").mkdir(parents=True)
        (staging / "mods/deathmatch/new.lua").write_text("new\n", encoding="utf-8")

        manifest = {
            "tag": "v1.1.0",
            "changes": {
                "modified": ["mta-server64", "x64/core.so", "mods/deathmatch/new.lua"],
                "added": [],
                "deleted": ["x64/xmll.so"],
            },
        }
        result = apply.apply_delta(
            cfg, staging, manifest, backup.new_backup(cfg, "v1.1.0")
        )
        self.assertEqual((target / "mta-server64").read_text(), "old-engine\n")
        self.assertEqual((target / "x64/core.so").read_text(), "old-core\n")
        self.assertTrue((target / "x64/xmll.so").is_file())
        self.assertEqual((target / "mods/deathmatch/new.lua").read_text(), "new\n")
        self.assertIn("mta-server64", result["skipped"])
        self.assertIn("x64/xmll.so", result["skipped"])


if __name__ == "__main__":
    unittest.main()
