from __future__ import annotations

import unittest

from deploy_agent import paths


class EnginePathTests(unittest.TestCase):
    def test_engine_is_runtime_not_managed(self) -> None:
        for rel in ("mta-server64", "x64/core.so", "x64/deathmatch.so", ".engine-version"):
            self.assertTrue(paths.is_runtime(rel), rel)
            self.assertFalse(paths.is_managed(rel), rel)

    def test_x64_dir_is_runtime_ancestor(self) -> None:
        self.assertTrue(paths.is_runtime_ancestor("x64"))
        self.assertFalse(paths.is_managed_ancestor("x64"))

    def test_game_files_stay_managed(self) -> None:
        self.assertTrue(paths.is_managed("mods/deathmatch/mtaserver.conf.template"))
        self.assertTrue(paths.is_managed("mods/deathmatch/resources/map/meta.xml"))


if __name__ == "__main__":
    unittest.main()