from __future__ import annotations

import json
import re
import subprocess
import sys
import tarfile
import unittest
from pathlib import Path

from . import DeployTestCase

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts/build-release.py"


class BuildReleaseTests(DeployTestCase):
    def _git(self, *args: str) -> None:
        subprocess.run(
            ["git", "-C", str(self.repo), *args],
            check=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )

    def _write(self, rel: str, content: str) -> None:
        path = self.repo / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content, encoding="utf-8")

    def _commit(self, tag: str) -> None:
        self._git("add", "-A")
        self._git("commit", "-m", tag)
        self._git("tag", tag)

    def setUp(self) -> None:
        super().setUp()
        self.repo = self.root / "repo"
        self.repo.mkdir()
        self._git("init")
        self._git("config", "user.email", "test@example.com")
        self._git("config", "user.name", "test")
        self._write(
            "server/mods/deathmatch/speedrun.conf.template",
            '<config><resource src="race" startup="1" protected="0"></resource></config>\n',
        )
        self._write(
            "server/mods/deathmatch/resources/[gamemodes]/[race]/race/meta.xml",
            '<meta><info name="Race" type="gamemode" /></meta>\n',
        )
        self._write(
            "server/mods/deathmatch/resources/[gamemodes]/[race]/race/server.lua",
            "-- v1\n",
        )
        self._write("server/mods/deathmatch/settings.xml", "<settings />\n")
        self._write("server/mta-server64", "binary-v1\n")
        self._write("docker/Dockerfile", "FROM debian\n")
        self._commit("v1.0.0")

    def _build(self, tag: str, previous: str, out: Path) -> dict:
        subprocess.run(
            [
                sys.executable,
                str(SCRIPT),
                "--tag",
                tag,
                "--previous-tag",
                previous,
                "--repo",
                "test/repo",
                "--out",
                str(out),
                "--server-dir",
                str(self.repo),
            ],
            check=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        return json.loads((out / "update.json").read_text())

    def test_editor_only_change_is_hot(self) -> None:
        self._write("server/mods/deathmatch/editor.conf", "<config />\n")
        self._commit("v1.0.1")
        manifest = self._build("v1.0.1", "v1.0.0", self.root / "out")
        self.assertEqual((manifest["mode"], manifest["requires_process_restart"]), ("hot", False))

    def test_hot_resource_change(self) -> None:
        self._write(
            "server/mods/deathmatch/resources/[gamemodes]/[race]/race/server.lua",
            "-- v2\n",
        )
        self._commit("v1.1.0")
        out = self.root / "dist1"
        manifest = self._build("v1.1.0", "v1.0.0", out)
        self.assertEqual(manifest["mode"], "hot")
        self.assertFalse(manifest["requires_process_restart"])
        self.assertEqual(manifest["resources"]["changed"], ["race"])
        self.assertEqual(
            manifest["changes"]["modified"],
            ["mods/deathmatch/resources/[gamemodes]/[race]/race/server.lua"],
        )
        self.assertTrue((out / "server-update.tar.gz").is_file())
        with tarfile.open(out / "server-update.tar.gz") as archive:
            self.assertIn(
                "mods/deathmatch/resources/[gamemodes]/[race]/race/server.lua",
                archive.getnames(),
            )
        with tarfile.open(out / "server-template.tar.gz") as archive:
            self.assertIn("version.json", archive.getnames())
            # Engine ships in the image, not in the release template.
            self.assertNotIn("mta-server64", archive.getnames())

    def test_restart_for_template_change(self) -> None:
        self._write(
            "server/mods/deathmatch/speedrun.conf.template",
            '<config><!-- change --><resource src="race" startup="1" protected="0"></resource></config>\n',
        )
        self._commit("v1.2.0")
        out = self.root / "dist2"
        manifest = self._build("v1.2.0", "v1.0.0", out)
        self.assertEqual(manifest["mode"], "restart")
        self.assertTrue(manifest["requires_process_restart"])
        self.assertIn(
            "mods/deathmatch/speedrun.conf.template",
            manifest["changes"]["modified"],
        )

    def test_recreate_for_docker_change(self) -> None:
        self._write("docker/Dockerfile", "FROM debian:trixie\n")
        self._commit("v1.3.0")
        out = self.root / "dist3"
        manifest = self._build("v1.3.0", "v1.0.0", out)
        self.assertEqual(manifest["mode"], "recreate")
        self.assertTrue(manifest["requires_container_recreate"])

    def test_manual_only_change(self) -> None:
        self._write("server/mods/deathmatch/settings.xml", "<settings changed=\"1\" />\n")
        self._commit("v1.4.0")
        out = self.root / "dist4"
        manifest = self._build("v1.4.0", "v1.0.0", out)
        self.assertEqual(manifest["mode"], "manual")
        self.assertIsNone(manifest["update"])
        self.assertIn("mods/deathmatch/settings.xml", manifest["changes"]["manual"])


if __name__ == "__main__":
    unittest.main()


def bundler_version() -> int:
    source = (SCRIPT.parent / "bundle_scripts.py").read_text()
    return int(re.search(r"^BUNDLER_VERSION = (\d+)$", source, re.M)[1])


class BundledReleaseTests(DeployTestCase):
    """El release publica bundles compilados en vez de los scripts sueltos."""

    def _git(self, *args: str) -> None:
        subprocess.run(
            ["git", "-C", str(self.repo), *args],
            check=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )

    def _write(self, rel: str, content: str) -> None:
        path = self.repo / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content, encoding="utf-8")

    def _commit(self, tag: str) -> None:
        self._git("add", "-A")
        self._git("commit", "-m", tag)
        self._git("tag", tag)

    def setUp(self) -> None:
        super().setUp()
        self.repo = self.root / "repo"
        self.repo.mkdir()
        self._git("init")
        self._git("config", "user.email", "test@example.com")
        self._git("config", "user.name", "test")
        self.cache = self.root / "luac-cache"
        self._write(
            "server/mods/deathmatch/speedrun.conf.template",
            '<config><resource src="res" startup="1"></resource></config>\n',
        )
        self._write("server/mods/deathmatch/settings.xml", "<settings />\n")
        base = "server/mods/deathmatch/resources/[gameplay]/res"
        self._write(
            f"{base}/meta.xml",
            "<meta>\n"
            '  <info name="res" />\n'
            '  <script src="a.lua" type="client"></script>\n'
            '  <script src="b.lua" type="client"></script>\n'
            '  <script src="s.lua" type="server"></script>\n'
            "</meta>\n",
        )
        self._write(f"{base}/a.lua", "-- a\n")
        self._write(f"{base}/b.lua", "-- b\n")
        self._write(f"{base}/s.lua", "-- s\n")
        # v0.9.0 simula el último release sin bundling (sin bundles.json).
        self._commit("v0.9.0")
        self._write("bundles.json", json.dumps({"version": bundler_version()}) + "\n")
        self._commit("v1.0.0")

    def _build(self, tag: str, previous: str, out: Path) -> dict:
        subprocess.run(
            [
                sys.executable,
                str(SCRIPT),
                "--tag",
                tag,
                "--previous-tag",
                previous,
                "--repo",
                "test/repo",
                "--out",
                str(out),
                "--server-dir",
                str(self.repo),
                "--luac-cache",
                str(self.cache),
            ],
            check=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        return json.loads((out / "update.json").read_text())

    def test_first_bundled_release_ships_every_bundle(self) -> None:
        """Si el release anterior no venía bundleado, se envían todos."""
        out = self.root / "dist0"
        manifest = self._build("v1.0.0", "v0.9.0", out)

        bundles = [rel for rel in manifest["files"] if rel.endswith("client_bundle.lua")]
        self.assertEqual(len(bundles), 1)

    def test_update_ships_bundle_and_rewritten_meta(self) -> None:
        self._write(
            "server/mods/deathmatch/resources/[gameplay]/res/b.lua", "-- b v2\n"
        )
        self._commit("v1.1.0")
        out = self.root / "dist"
        manifest = self._build("v1.1.0", "v1.0.0", out)

        bundle = "mods/deathmatch/resources/[gameplay]/res/compiled/client_bundle.lua"
        meta = "mods/deathmatch/resources/[gameplay]/res/meta.xml"
        self.assertEqual(manifest["mode"], "hot")
        self.assertIn(bundle, manifest["files"])
        with tarfile.open(out / "server-update.tar.gz") as archive:
            self.assertIn(bundle, archive.getnames())
            data = archive.extractfile(bundle).read()
            self.assertEqual(data[:4], b"\x1cMvb")  # bytecode ofuscado
        # El meta no cambia entre releases (mismo contenido transformado): se
        # verifica en el template.
        with tarfile.open(out / "server-template.tar.gz") as archive:
            meta_text = archive.extractfile(meta).read().decode()
        self.assertEqual(meta_text.count('type="client"'), 1)
        self.assertIn("compiled/client_bundle.lua", meta_text)
        self.assertIn('<script src="s.lua" type="server"></script>', meta_text)

    def test_template_contains_bundle(self) -> None:
        self._write(
            "server/mods/deathmatch/resources/[gameplay]/res/a.lua", "-- a v2\n"
        )
        self._commit("v1.2.0")
        out = self.root / "dist2"
        self._build("v1.2.0", "v1.0.0", out)

        bundle = "mods/deathmatch/resources/[gameplay]/res/compiled/client_bundle.lua"
        with tarfile.open(out / "server-template.tar.gz") as archive:
            self.assertIn(bundle, archive.getnames())

    def test_repo_marker_matches_the_bundler(self) -> None:
        """Si difieren, cada release cree que el anterior salio con otro bundler."""
        root = SCRIPT.parent.parent
        marker = json.loads((root / "bundles.json").read_text())
        self.assertEqual(marker["version"], bundler_version())

    def test_second_release_does_not_reship_unchanged_bundle(self) -> None:
        self._write(
            "server/mods/deathmatch/resources/[gameplay]/res/a.lua", "-- a v2\n"
        )
        self._commit("v1.3.0")
        first = self.root / "d1"
        self._build("v1.3.0", "v1.0.0", first)

        # Segundo release que no toca el resource: el bundle no se republica.
        self._write("server/mods/deathmatch/settings.xml", "<settings x=\"1\" />\n")
        self._commit("v1.4.0")
        out = self.root / "d2"
        manifest = self._build("v1.4.0", "v1.3.0", out)

        bundle = "mods/deathmatch/resources/[gameplay]/res/compiled/client_bundle.lua"
        self.assertEqual(manifest["mode"], "manual")
        self.assertNotIn(bundle, manifest["files"])
