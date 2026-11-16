import contextlib
import importlib.util
import io
import json
import os
import subprocess
import sys
import tracemalloc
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

class ScanTest(TempDirTest):
    CFG = map_cost.GzipConfig(
        enabled=True,
        level=5,
        min_length=1024,
        types=frozenset({"application/octet-stream"}),
    )

    def pack(self):
        self.write("model.dff", b"A" * 20000)
        self.write("model.txd", b"B" * 30000)
        self.write("model.col", b"C" * 40000)
        self.write("song.mp3", b"D" * 10000)
        self.write("README.txt", b"doc")
        self.write("zzpcad.ide", b"ide")
        self.write("zzpcad.ipl", b"ipl")
        return self.tmp

    def test_counts_every_file_and_sums_groups(self):
        report = map_cost.scan(self.pack(), self.CFG)
        self.assertEqual(len(report.files), 7)
        self.assertEqual(map_cost.totals(report).raw, 40000 + 30000 + 20000 + 10000 + 9)

    def test_groups_are_sorted_by_raw_descending(self):
        report = map_cost.scan(self.pack(), self.CFG)
        names = [g.group for g in map_cost.group_totals(report)]
        self.assertEqual(names, ["collision", "textures", "models", "audio", "other"])

    def test_mp3_is_not_compressed_but_dff_is(self):
        report = map_cost.scan(self.pack(), self.CFG)
        by_name = {f.path: f for f in report.files}
        self.assertEqual(by_name["song.mp3"].gzip_size, 10000)
        self.assertLess(by_name["model.dff"].gzip_size, 2000)

    def test_exclude_moves_files_out_of_totals(self):
        report = map_cost.scan(self.pack(), self.CFG, excludes=["*.mp3", "README*"])
        self.assertEqual(len(report.files), 5)
        excluded = dict((name, size) for name, size in report.excluded)
        self.assertEqual(excluded["song.mp3"], 10000)
        self.assertNotIn("song.mp3", [f.path for f in report.files])

    def test_exclude_matches_relative_path(self):
        report = map_cost.scan(self.pack(), self.CFG, excludes=["sub/*"])
        self.assertEqual(len(report.files), 7)
        self.write("sub/extra.dff", b"E" * 2000)
        report = map_cost.scan(self.tmp, self.CFG, excludes=["sub/*"])
        self.assertEqual(len(report.excluded), 1)

    def test_wire_includes_per_request_overhead(self):
        report = map_cost.scan(self.pack(), self.CFG, overhead=300)
        data = map_cost.totals(report)
        self.assertEqual(data.overhead, 300 * 7)
        self.assertEqual(data.wire, data.gzip + data.overhead)

    def test_download_seconds(self):
        self.assertAlmostEqual(map_cost.download_seconds(1_250_000, 10.0), 1.0)
        self.assertAlmostEqual(map_cost.download_seconds(1_250_000, 25.0), 0.4)

    def test_empty_directory_reports_zeros(self):
        report = map_cost.scan(self.tmp, self.CFG)
        self.assertEqual(report.files, [])
        self.assertEqual(map_cost.totals(report).wire, 0)
        self.assertEqual(map_cost.group_totals(report), [])

    def test_zero_byte_file(self):
        self.write("empty.dff", b"")
        report = map_cost.scan(self.tmp, self.CFG)
        self.assertEqual(report.files[0].size, 0)
        self.assertEqual(report.files[0].gzip_size, 0)

    def test_non_ascii_and_bracket_names(self):
        self.write("[maps]/ñandú.dff", b"A" * 2000)
        report = map_cost.scan(self.tmp, self.CFG)
        self.assertEqual(report.files[0].path, "[maps]/ñandú.dff")

    def test_broken_symlink_is_skipped(self):
        (self.tmp / "broken.dff").symlink_to(self.tmp / "missing.dff")
        report = map_cost.scan(self.tmp, self.CFG)
        self.assertEqual(report.files, [])
        self.assertEqual(len(report.skipped), 1)

    def test_large_file_is_measured_in_chunks(self):
        path = self.tmp / "big.txd"
        with path.open("wb") as handle:
            for _ in range(16):
                handle.write(b"Z" * map_cost.CHUNK)
        tracemalloc.start()
        try:
            report = map_cost.scan(self.tmp, self.CFG)
            peak = tracemalloc.get_traced_memory()[1]
        finally:
            tracemalloc.stop()
        self.assertEqual(report.files[0].size, 16 * map_cost.CHUNK)
        self.assertLess(report.files[0].gzip_size, report.files[0].size // 4)
        # A whole-file read of 4 MiB would blow this; streaming stays far below.
        self.assertLess(peak, 2_000_000)


class RenderTest(TempDirTest):
    def setUp(self):
        super().setUp()
        self.write("gta3.img/model.dff", b"A" * 20000)
        self.write("gta3.img/pack.txd", b"B" * 30000)
        self.write("song.mp3", b"D" * 10000)
        self.report = map_cost.scan(
            self.tmp,
            map_cost.GzipConfig(
                enabled=True,
                level=5,
                min_length=1024,
                types=frozenset({"application/octet-stream"}),
            ),
        )

    def test_text_contains_totals_and_wire(self):
        text = map_cost.render_text(self.report, top=2)
        self.assertIn("total", text)
        self.assertIn("wire:", text)
        self.assertIn("gzip5", text)

    def test_text_lists_largest_files_once(self):
        text = map_cost.render_text(self.report, top=3)
        self.assertEqual(text.count("song.mp3"), 1)

    def test_json_shape(self):
        data = map_cost.to_dict(self.report, top=3)
        self.assertEqual(set(data), {
            "path", "nginx", "files", "groups", "totals",
            "download_seconds", "largest", "excluded", "skipped",
        })
        self.assertEqual(data["files"]["count"], 3)
        self.assertEqual(data["totals"]["wire"], data["totals"]["gzip"] + data["totals"]["overhead"])
        self.assertIn("10", data["download_seconds"])
        self.assertIn("mp3", [f["path"].rsplit(".", 1)[-1] for f in data["largest"]])


class CliTest(TempDirTest):
    def run_cli(self, *args):
        return subprocess.run(
            [sys.executable, str(SCRIPT), *args],
            capture_output=True,
            text=True,
        )

    def test_json_flag_prints_only_json(self):
        self.write("a.dff", b"A" * 20000)
        result = self.run_cli(str(self.tmp), "--json")
        self.assertEqual(result.returncode, 0, result.stderr)
        data = json.loads(result.stdout)
        self.assertEqual(data["files"]["count"], 1)

    def test_missing_path_exits_1(self):
        result = self.run_cli(str(self.tmp / "nope"))
        self.assertEqual(result.returncode, 1)
        self.assertIn("not a directory", result.stderr)

    def test_file_path_exits_1(self):
        path = self.write("a.dff", b"A")
        result = self.run_cli(str(path))
        self.assertEqual(result.returncode, 1)

    def test_exclude_flag_is_reported(self):
        self.write("a.dff", b"A" * 20000)
        self.write("b.mp3", b"B" * 20000)
        result = self.run_cli(str(self.tmp), "--exclude", "*.mp3")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("excluded", result.stdout)

    def test_help_works(self):
        result = self.run_cli("--help")
        self.assertEqual(result.returncode, 0)
        self.assertIn("--json", result.stdout)


class ScanRobustnessTest(TempDirTest):
    CFG = map_cost.GzipConfig(
        enabled=True,
        level=5,
        min_length=1024,
        types=frozenset({"application/octet-stream"}),
    )

    @unittest.skipIf(os.geteuid() == 0, "root can read mode 000 files")
    def test_unreadable_file_is_skipped(self):
        self.write("ok.dff", b"A" * 2000)
        bad = self.write("secret.dff", b"B" * 2000)
        bad.chmod(0o000)
        self.addCleanup(bad.chmod, 0o600)
        report = map_cost.scan(self.tmp, self.CFG)
        self.assertEqual([entry.path for entry in report.files], ["ok.dff"])
        self.assertEqual(len(report.skipped), 1)

    @unittest.skipIf(os.geteuid() == 0, "root can read mode 000 directories")
    def test_unreadable_directory_is_reported(self):
        locked = self.tmp / "locked"
        locked.mkdir()
        (locked / "inside.dff").write_bytes(b"C" * 2000)
        locked.chmod(0o000)
        self.addCleanup(locked.chmod, 0o700)
        report = map_cost.scan(self.tmp, self.CFG)
        self.assertEqual(report.files, [])
        self.assertEqual(len(report.skipped), 1)

    def test_group_extensions_ignore_dots_in_directories(self):
        self.write("maps.v2/README", b"doc")
        report = map_cost.scan(self.tmp, self.CFG)
        self.assertEqual(map_cost.group_totals(report)[0].extensions, ())


class MimeProductionTableTest(unittest.TestCase):
    """Pins the extensions where the shipped nginx mime.types differs."""

    def test_m4a_is_a_known_audio_type(self):
        self.assertEqual(map_cost.mime_for("track.m4a"), "audio/x-m4a")

    def test_formats_absent_from_the_image_fall_back_to_octet_stream(self):
        for name in ("sound.wav", "sound.flac", "sound.wma", "font.ttf"):
            self.assertEqual(map_cost.mime_for(name), "application/octet-stream", name)

    def test_bmp_matches_the_image(self):
        self.assertEqual(map_cost.mime_for("tex.bmp"), "image/x-ms-bmp")


class ConfigWarningTest(TempDirTest):
    def test_readable_conf_without_gzip_directive_warns(self):
        stderr = io.StringIO()
        with contextlib.redirect_stderr(stderr):
            cfg = map_cost.load_gzip_config(self.write_conf("gzip_types text/plain;"))
        self.assertFalse(cfg.enabled)
        self.assertIn("gzip", stderr.getvalue())


class ArgValidationTest(TempDirTest):
    def run_cli(self, *args):
        return subprocess.run(
            [sys.executable, str(SCRIPT), *args],
            capture_output=True,
            text=True,
        )

    def test_zero_speed_is_a_usage_error(self):
        self.write("a.dff", b"A" * 2000)
        result = self.run_cli(str(self.tmp), "--speed", "0")
        self.assertEqual(result.returncode, 2)

    def test_negative_overhead_is_a_usage_error(self):
        self.write("a.dff", b"A" * 2000)
        result = self.run_cli(str(self.tmp), "--overhead", "-1")
        self.assertEqual(result.returncode, 2)

    def test_negative_top_is_a_usage_error(self):
        self.write("a.dff", b"A" * 2000)
        result = self.run_cli(str(self.tmp), "--top", "-1")
        self.assertEqual(result.returncode, 2)


class EncodingTest(TempDirTest):
    def test_non_ascii_output_survives_ascii_stdout(self):
        self.write("[maps]/ñandú.dff", b"A" * 2000)
        env = dict(os.environ, PYTHONIOENCODING="ascii", LC_ALL="C")
        result = subprocess.run(
            [sys.executable, str(SCRIPT), str(self.tmp)],
            capture_output=True,
            text=True,
            env=env,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
