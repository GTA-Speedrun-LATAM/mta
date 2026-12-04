import hashlib
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "docker"))
sys.path.insert(0, str(ROOT / "docker" / "ghosts_server"))

import ghost_store  # noqa: E402
from deploy_agent import backup  # noqa: E402

NAME = "ghostsInTheBeginning_player_73324.ghost"


def sharded(directory, name=NAME):
    digest = hashlib.md5(name.encode()).hexdigest()
    return directory / digest[0] / digest[:2] / name


class GhostStoreTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.volume = Path(tmp.name)
        self.ghosts = self.volume / "ghosts_server" / "ghosts"
        self.ghosts.mkdir(parents=True)

    def flat_ghost(self):
        """Un ghost real guardado como lo dejaba la versión anterior."""
        sample = next(p for p in (ROOT / "tests" / "fixtures").glob("*.ghost"))
        shutil.copy(sample, self.ghosts / NAME)
        return (self.ghosts / NAME).read_bytes()

    def test_path_is_sharded_by_md5(self):
        self.assertEqual(ghost_store.get_ghost_path(self.ghosts, NAME), sharded(self.ghosts))

    def test_migrated_flat_ghost_is_downloadable(self):
        import migrate_ghosts
        self.flat_ghost()
        migrate_ghosts.migrate(self.ghosts)
        self.assertIn('"recording"', ghost_store.GhostStore(self.ghosts).download_ghost(NAME))

    def test_migrate_twice_is_noop(self):
        import migrate_ghosts
        data = self.flat_ghost()
        migrate_ghosts.migrate(self.ghosts)
        migrate_ghosts.migrate(self.ghosts)
        files = [p for p in self.ghosts.rglob("*") if p.is_file()]
        self.assertEqual(files, [sharded(self.ghosts)])
        self.assertEqual(files[0].read_bytes(), data)

    def test_backup_snapshot_includes_nested_ghosts(self):
        target = sharded(self.ghosts)
        target.parent.mkdir(parents=True)
        target.write_bytes(b"x")
        out = self.volume / "backup"
        backup.snapshot_sensitive(SimpleNamespace(target=self.volume), out, "v0")
        with tarfile.open(out / "sensitive" / "directories.tar.gz") as archive:
            self.assertIn(target.relative_to(self.volume).as_posix(), archive.getnames())

    def test_documented_rollback_flattens_the_ghosts(self):
        readme = (ROOT / "pterodactyl" / "README.md").read_text()
        command = re.search(r"^find ghosts_server/ghosts .*$", readme, re.M)
        self.assertIsNotNone(command, "falta el comando de rollback en pterodactyl/README.md")
        self.flat_ghost()
        import migrate_ghosts
        migrate_ghosts.migrate(self.ghosts)
        subprocess.run(command[0], shell=True, check=True, cwd=self.volume)
        self.assertTrue((self.ghosts / NAME).is_file())
