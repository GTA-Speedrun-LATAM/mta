import importlib.util
import json
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def load():
    spec = importlib.util.spec_from_file_location("upstream_diff", ROOT / "scripts" / "upstream-diff.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class PendingCommitsTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.repo = Path(self.tmp.name)
        self.git("init", "-q")
        self.base = self.commit("res/[a]/one.lua", "base")
        self.inside = self.commit("res/[a]/two.lua", "inside")
        self.commit("other/file.lua", "outside")

    def git(self, *args):
        return subprocess.check_output(
            ["git", "-C", str(self.repo), "-c", "user.name=t", "-c", "user.email=t@example.invalid",
             "-c", "commit.gpgsign=false", *args], text=True).strip()

    def commit(self, path, message):
        target = self.repo / path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(message)
        self.git("add", "-A")
        self.git("commit", "-qm", message)
        return self.git("rev-parse", "HEAD")

    def pending(self, skipped=()):
        component = {"upstream": "res/[a]", "base": self.base, "skipped": list(skipped)}
        return load().pending_commits(str(self.repo), "HEAD", component)

    def test_lists_only_commits_after_base_touching_component(self):
        self.assertEqual([subject for _, subject in self.pending()], ["inside"])

    def test_skipped_commits_are_hidden(self):
        self.assertEqual(self.pending([self.inside[:9]]), [])


class ManifestTest(unittest.TestCase):
    def test_manifest_paths_exist(self):
        manifest = json.loads((ROOT / "scripts" / "upstream.json").read_text())
        self.assertEqual(set(manifest["components"]), {"race", "race_ghost", "ghosts_server"})
        for component in manifest["components"].values():
            self.assertTrue((ROOT / component["local"]).is_dir(), component["local"])
