from __future__ import annotations

import importlib.util
import json
import struct
import tempfile
import unittest
import zlib
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parents[1]
SCRIPT = SCRIPTS / "sprite_sheet.py"
REPO_ROOT = SCRIPTS.parent
KILLMESSAGES = REPO_ROOT / "server/mods/deathmatch/resources/[gameplay]/killmessages"


def load_module():
    spec = importlib.util.spec_from_file_location("sprite_sheet", SCRIPT)
    module = importlib.util.module_from_spec(spec)
    module.__dict__["__name__"] = "sprite_sheet"
    spec.loader.exec_module(module)
    return module


def write_png(path: Path, width: int, height: int, pixel: bytes = b"\xff") -> None:
    """PNG RGBA minimo valido (para no depender de Pillow)."""
    raw = b""
    row = pixel * 4 * width
    for _ in range(height):
        raw += b"\x00" + row

    def chunk(kind: bytes, data: bytes) -> bytes:
        return (
            struct.pack(">I", len(data))
            + kind
            + data
            + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)
        )

    header = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    path.write_bytes(
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", header)
        + chunk(b"IDAT", zlib.compress(raw))
        + chunk(b"IEND", b"")
    )


class PackTests(unittest.TestCase):
    def setUp(self) -> None:
        self.module = load_module()

    def test_pack_keeps_items_inside_the_row(self) -> None:
        items = [("a", 100, 20), ("b", 100, 20), ("c", 50, 20)]
        rects, rows, heights, width, height = self.module.pack(items, 1024)

        self.assertEqual(width, 1024)
        self.assertEqual(len(rows), 1)
        self.assertEqual(heights, [20])
        self.assertEqual(rects["a"], (0, 0, 100, 20))
        self.assertEqual(rects["b"], (100, 0, 100, 20))
        self.assertEqual(rects["c"], (200, 0, 50, 20))
        self.assertEqual(height, 20)

    def test_pack_wraps_when_row_is_full(self) -> None:
        items = [("a", 600, 20), ("b", 600, 20)]
        rects, rows, _heights, _width, height = self.module.pack(items, 1024)

        self.assertEqual(len(rows), 2)
        self.assertEqual(rects["a"], (0, 0, 600, 20))
        self.assertEqual(rects["b"], (0, 20, 600, 20))
        self.assertEqual(height, 40)

    def test_pack_uses_row_height_of_the_tallest_item(self) -> None:
        items = [("tall", 112, 112), ("small", 20, 20)]
        rects, _rows, heights, _width, height = self.module.pack(items, 1024)

        self.assertEqual(heights, [112])
        self.assertEqual(rects["tall"], (0, 0, 112, 112))
        self.assertEqual(rects["small"], (112, 0, 20, 20))
        self.assertEqual(height, 112)

    def test_pack_does_not_overlap(self) -> None:
        items = [(f"i{n}", 37 + n, 20) for n in range(60)]
        rects, _rows, _heights, _width, _height = self.module.pack(items, 256)

        boxes = sorted(rects.values())
        for left, right in zip(boxes, boxes[1:]):
            lx, ly, lw, lh = left
            rx, ry, _rw, _rh = right
            overlap_x = lx < rx + 0 and rx < lx + lw
            overlap_y = ly < ry + lh and ry < ly + lh
            self.assertFalse(overlap_x and overlap_y, f"{left} vs {right}")


class CheckTests(unittest.TestCase):
    def setUp(self) -> None:
        self.module = load_module()
        self.tmp = tempfile.TemporaryDirectory(prefix="sheet-test-")
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.resource = self.root / "[gameplay]/killmessages"
        (self.resource / "icons").mkdir(parents=True)
        write_png(self.resource / "icons/a.png", 20, 20)
        write_png(self.resource / "icons/b.png", 30, 20)
        self._patch_resources()

    def _patch_resources(self) -> None:
        module = self.module
        module.RESOURCES = self.root
        module.TARGETS = {
            "killmessages": {
                **module.TARGETS["killmessages"],
                "resource": "[gameplay]/killmessages",
            }
        }

    def _write_manifest(self) -> None:
        target = self.module.TARGETS["killmessages"]
        items = self.module.collect(target)
        rects, _rows, _heights, width, height = self.module.pack(items, 1024)
        manifest = {
            "sheet": {"width": width, "height": height},
            "sources": {
                name: {
                    "sha256": self.module.sha256(self.resource / name),
                    "width": w,
                    "height": h,
                    "rect": list(rects[name]),
                }
                for name, w, h in items
            },
        }
        (self.resource / "icons/sheet.manifest.json").write_text(
            json.dumps(manifest), encoding="utf-8"
        )
        write_png(self.resource / "icons/sheet.png", width, height)

    def test_check_passes_when_sources_match(self) -> None:
        self._write_manifest()
        self.assertEqual(self.module.check("killmessages"), 0)

    def test_check_detects_changed_png(self) -> None:
        self._write_manifest()
        write_png(self.resource / "icons/a.png", 20, 20, pixel=b"\x00")

        self.assertEqual(self.module.check("killmessages"), 1)

    def test_check_detects_new_png(self) -> None:
        self._write_manifest()
        write_png(self.resource / "icons/c.png", 20, 20)

        self.assertEqual(self.module.check("killmessages"), 1)

    def test_check_detects_size_change(self) -> None:
        self._write_manifest()
        write_png(self.resource / "icons/a.png", 20, 20, pixel=b"\x11")
        write_png(self.resource / "icons/a.png", 24, 20, pixel=b"\x11")

        self.assertEqual(self.module.check("killmessages"), 1)


class RepoSyncTests(unittest.TestCase):
    """Guarda del CI: la hoja commiteada tiene que coincidir con las fuentes."""

    def test_sheet_is_in_sync_with_sources(self) -> None:
        module = load_module()
        self.assertTrue(
            (KILLMESSAGES / "icons/sheet.manifest.json").is_file(),
            "falta el manifest de la hoja",
        )
        self.assertEqual(module.check("killmessages"), 0)

    def test_every_icon_path_used_by_definitions_is_in_the_sheet(self) -> None:
        """definitions.lua es el consumidor: cada path tiene que estar indexado."""
        import re

        definitions = (KILLMESSAGES / "definitions.lua").read_text(encoding="utf-8")
        used = sorted(set(re.findall(r'"(icons/[^"]+\.png)"', definitions)))
        index = (KILLMESSAGES / "sheet.lua").read_text(encoding="utf-8")
        self.assertTrue(used)
        missing = [path for path in used if f'["{path}"]' not in index]
        self.assertEqual(missing, [], f"iconos sin region en la hoja: {missing}")

    def test_index_covers_every_source(self) -> None:
        index = (KILLMESSAGES / "sheet.lua").read_text(encoding="utf-8")
        sources = sorted(
            path.name
            for path in (KILLMESSAGES / "icons").glob("*.png")
            if path.name != "sheet.png"
        )
        self.assertTrue(sources)
        for name in sources:
            self.assertIn(f'["icons/{name}"]', index)


if __name__ == "__main__":
    unittest.main()