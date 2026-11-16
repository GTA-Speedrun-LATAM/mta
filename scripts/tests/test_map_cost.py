import importlib.util
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parents[1]
SCRIPT = SCRIPTS / "map-cost.py"


def load_module():
    spec = importlib.util.spec_from_file_location("map_cost", SCRIPT)
    module = importlib.util.module_from_spec(spec)
    # Dataclasses resolve their module through sys.modules while the class is
    # being created, so the module has to be registered before exec.
    sys.modules["map_cost"] = module
    spec.loader.exec_module(module)
    return module


map_cost = load_module()


class TempDirTest(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.tmp = Path(self._tmp.name)
        self.addCleanup(self._tmp.cleanup)

    def write(self, rel: str, data: bytes) -> Path:
        path = self.tmp / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        return path

    def write_conf(self, text: str) -> Path:
        path = self.tmp / "nginx.conf"
        path.write_text(text)
        return path

class GzipConfigTest(TempDirTest):
    CONF = """
    http {
        gzip on;
        gzip_comp_level 9;
        gzip_min_length 2048;
        gzip_types text/plain application/json
                   application/octet-stream;
    }
    """

    def test_parses_directives_and_multiline_types(self):
        cfg = map_cost.load_gzip_config(self.write_conf(self.CONF))
        self.assertTrue(cfg.enabled)
        self.assertEqual(cfg.level, 9)
        self.assertEqual(cfg.min_length, 2048)
        self.assertEqual(
            cfg.types,
            frozenset(
                {
                    "text/html",
                    "text/plain",
                    "application/json",
                    "application/octet-stream",
                }
            ),
        )

    def test_gzip_off_is_honored(self):
        cfg = map_cost.load_gzip_config(self.write_conf("gzip off;"))
        self.assertFalse(cfg.enabled)

    def test_missing_conf_falls_back_to_repo_values(self):
        cfg = map_cost.load_gzip_config(self.tmp / "nope.conf")
        self.assertTrue(cfg.enabled)
        self.assertEqual(cfg.level, 5)
        self.assertEqual(cfg.min_length, 1024)
        self.assertIn("application/octet-stream", cfg.types)

    def test_unknown_extension_is_octet_stream(self):
        self.assertEqual(map_cost.mime_for("zzpcad93.dff"), "application/octet-stream")
        self.assertEqual(map_cost.mime_for("README"), "application/octet-stream")

    def test_extension_lookup_is_case_insensitive(self):
        self.assertEqual(map_cost.mime_for("MODEL.DFF"), "application/octet-stream")
        self.assertEqual(map_cost.mime_for("song.MP3"), "audio/mpeg")

    def test_known_types(self):
        self.assertEqual(map_cost.mime_for("song.mp3"), "audio/mpeg")
        self.assertEqual(map_cost.mime_for("logo.png"), "image/png")
        self.assertEqual(map_cost.mime_for("texture.TXD"), "application/octet-stream")


class CompressedSizeTest(TempDirTest):
    CFG = map_cost.GzipConfig(
        enabled=True,
        level=5,
        min_length=1024,
        types=frozenset({"application/octet-stream", "text/html"}),
    )

    def test_gzips_large_octet_stream(self):
        path = self.write("model.dff", b"A" * 20000)
        self.assertLess(map_cost.compressed_size(path, 20000, "application/octet-stream", self.CFG), 1000)

    def test_skips_mime_not_in_gzip_types(self):
        path = self.write("song.mp3", b"A" * 20000)
        self.assertEqual(map_cost.compressed_size(path, 20000, "audio/mpeg", self.CFG), 20000)

    def test_skips_files_below_min_length(self):
        path = self.write("small.dff", b"A" * 500)
        self.assertEqual(map_cost.compressed_size(path, 500, "application/octet-stream", self.CFG), 500)

    def test_returns_raw_when_gzip_disabled(self):
        cfg = map_cost.GzipConfig(enabled=False, level=5, min_length=1024, types=frozenset())
        path = self.write("model.dff", b"A" * 20000)
        self.assertEqual(map_cost.compressed_size(path, 20000, "application/octet-stream", cfg), 20000)

    def test_uses_streaming_chunk_constant(self):
        self.assertEqual(map_cost.CHUNK, 262144)