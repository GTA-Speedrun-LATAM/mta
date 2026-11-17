from __future__ import annotations

import unittest
from types import SimpleNamespace

from . import DeployTestCase
from .test_agent import FakeMta
from deploy_agent import resources
from deploy_agent.agent import Agent


class PruneHttpCacheTests(DeployTestCase):
    def _cache(self, *paths: str):
        cache = self.root / "cache"
        for rel in paths:
            path = cache / rel
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(rel, encoding="utf-8")
        return cache

    def _source(self, *paths: str):
        source = self.root / "src"
        for rel in paths:
            path = source / rel
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(rel, encoding="utf-8")
        return source

    def test_prunes_file_that_no_longer_exists(self) -> None:
        cache = self._cache("ip2c/client/a.lua", "ip2c/client/old.png")
        source = self._source("client/a.lua")

        removed, kept = resources.prune_http_cache(cache, {"ip2c": source})

        self.assertEqual(removed, ["ip2c/client/old.png"])
        self.assertEqual(kept, 1)
        self.assertFalse((cache / "ip2c/client/old.png").exists())
        self.assertTrue((cache / "ip2c/client/a.lua").exists())

    def test_keeps_file_that_still_exists_even_if_undeclared(self) -> None:
        # La fuente de verdad es el filesystem, no el meta: no se borra por no
        # estar declarado (el meta puede usar elementos que no enumeramos).
        cache = self._cache("res/files/extra.png")
        source = self._source("files/extra.png")

        removed, kept = resources.prune_http_cache(cache, {"res": source})

        self.assertEqual(removed, [])
        self.assertEqual(kept, 1)

    def test_prunes_whole_dir_when_resource_is_gone(self) -> None:
        cache = self._cache("gone/a.png", "gone/sub/b.png")

        removed, kept = resources.prune_http_cache(cache, {})

        self.assertEqual(sorted(removed), ["gone/a.png", "gone/sub/b.png"])
        self.assertEqual(kept, 0)
        self.assertFalse((cache / "gone").exists())

    def test_prunes_empty_dirs_after_removal(self) -> None:
        cache = self._cache("res/client/old.png")
        source = self._source("client/a.lua")

        resources.prune_http_cache(cache, {"res": source})

        self.assertFalse((cache / "res/client").exists())

    def test_missing_cache_dir_is_noop(self) -> None:
        removed, kept = resources.prune_http_cache(self.root / "nope", {})

        self.assertEqual(removed, [])
        self.assertEqual(kept, 0)

    def test_agent_hook_reports_pruned(self) -> None:
        cfg = SimpleNamespace(target=self.root, http_client_files=self._cache())
        cache = cfg.http_client_files
        source = self.root / "mods/deathmatch/resources/[admin]/ip2c"
        (source / "client/images/flags").mkdir(parents=True)
        (source / "meta.xml").write_text("<meta/>", encoding="utf-8")
        (source / "client/images/flags.png").write_text("sheet", encoding="utf-8")
        stale = cache / "ip2c/client/images/flags/ac.png"
        stale.parent.mkdir(parents=True)
        stale.write_text("old", encoding="utf-8")
        current = cache / "ip2c/client/images/flags.png"
        current.parent.mkdir(parents=True, exist_ok=True)
        current.write_text("sheet", encoding="utf-8")

        removed = Agent._prune_http_cache(SimpleNamespace(cfg=cfg))

        self.assertEqual(removed, ["ip2c/client/images/flags/ac.png"])
        self.assertFalse(stale.exists())
        self.assertTrue(current.exists())


class SyncHandlerPruneTests(DeployTestCase):
    def test_sync_prunes_cache_and_reports_it(self) -> None:
        cfg = self.config()
        source = self.root / "mods/deathmatch/resources/[gameplay]/scoreboard"
        source.mkdir(parents=True)
        (source / "meta.xml").write_text("<meta/>", encoding="utf-8")
        (source / "client.lua").write_text("-- nueva\n", encoding="utf-8")

        cache = cfg.http_client_files
        (cache / "scoreboard/old.png").parent.mkdir(parents=True)
        (cache / "scoreboard/old.png").write_text("old", encoding="utf-8")
        (cache / "scoreboard/client.lua").write_text("-- vieja\n", encoding="utf-8")

        agent = Agent(cfg, mta=FakeMta())
        agent.handle_sync({"id": "sync-1"})

        self.assertFalse((cache / "scoreboard/old.png").exists())
        self.assertTrue((cache / "scoreboard/client.lua").exists())
        status = agent.store.status()
        self.assertEqual(status["phase"], "synced")
        self.assertEqual(status["sync"]["pruned"], 1)


if __name__ == "__main__":
    unittest.main()