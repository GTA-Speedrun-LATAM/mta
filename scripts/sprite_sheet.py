#!/usr/bin/env python3
"""Empaqueta las imagenes de un resource en una sola hoja y genera el indice.

El join de MTA cuesta por archivo, no por peso: declarar 112 PNG sueltos cuesta
mas que un solo PNG del mismo tamaño total. Este script arma la hoja y el indice
de rectangulos que consumen los scripts.

Uso:

    python3 scripts/sprite_sheet.py build killmessages
    python3 scripts/sprite_sheet.py check killmessages

`build` necesita ImageMagick (`magick` o `convert`) para componer la imagen.
`check` es solo stdlib: compara los sha256 de las fuentes contra el manifest
commiteado, asi el CI detecta "cambiaron un PNG y no regeneraron la hoja".

Las fuentes (`icons/*.png`) quedan en el repo pero NO se declaran en el meta: no
se descargan, solo se usan para regenerar la hoja.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import struct
import subprocess
import sys
from pathlib import Path
from typing import Iterable

REPO_ROOT = Path(__file__).resolve().parent.parent
RESOURCES = REPO_ROOT / "server/mods/deathmatch/resources"

# Configuracion por target. `sources` es relativo al resource, `sheet` y `index`
# tambien. `index_name` es la tabla Lua global que consumen los scripts.
TARGETS: dict[str, dict[str, object]] = {
    "killmessages": {
        "resource": "[gameplay]/killmessages",
        "sources": "icons",
        "skip": {"sheet.png"},
        "sheet": "icons/sheet.png",
        "manifest": "icons/sheet.manifest.json",
        "index": "sheet.lua",
        "index_name": "KILL_ICON_SHEET",
        "index_prefix": "icons/",
        "max_width": 1024,
    },
}


def png_size(path: Path) -> tuple[int, int]:
    """Ancho y alto leyendo el header IHDR (sin dependencias)."""
    with path.open("rb") as handle:
        header = handle.read(24)
    if len(header) < 24 or header[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError(f"no es un PNG valido: {path}")
    return struct.unpack(">II", header[16:24])


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(65536), b""):
            digest.update(chunk)
    return digest.hexdigest()


def collect(target: dict[str, object]) -> list[tuple[str, int, int]]:
    """Lista (nombre relativo, ancho, alto) ordenada, sin la propia hoja."""
    resource = RESOURCES / str(target["resource"])
    sources = resource / str(target["sources"])
    skip = target["skip"]
    items: list[tuple[str, int, int]] = []
    for path in sorted(sources.glob("*.png")):
        if path.name in skip:
            continue
        width, height = png_size(path)
        items.append((f"{target['index_prefix']}{path.name}", width, height))
    if not items:
        raise SystemExit(f"sin imagenes en {sources}")
    return items


def pack(
    items: Iterable[tuple[str, int, int]], max_width: int
) -> tuple[dict[str, tuple[int, int, int, int]], list[list[str]], list[int], int, int]:
    """Shelf packing determinista (orden alfabetico, filas de `max_width`).

    Devuelve (rects, filas de nombres, alturas de fila, ancho, alto).
    """
    rects: dict[str, tuple[int, int, int, int]] = {}
    rows: list[list[str]] = []
    heights: list[int] = []
    row: list[str] = []
    row_width = 0
    row_height = 0
    y = 0
    for name, width, height in items:
        if row and row_width + width > max_width:
            rows.append(row)
            heights.append(row_height)
            y += row_height
            row, row_width, row_height = [], 0, 0
        rects[name] = (row_width, y, width, height)
        row.append(name)
        row_width += width
        row_height = max(row_height, height)
    if row:
        rows.append(row)
        heights.append(row_height)
        y += row_height
    return rects, rows, heights, max_width, y


def compose(resource: Path, rects, rows, heights, width, height, output: Path) -> None:
    """Compone la hoja con ImageMagick (filas con +append, luego -append)."""
    magick = _magick()
    tmp = output.parent / ".sheet-rows"
    tmp.mkdir(exist_ok=True)
    try:
        row_files = []
        for index, (row, row_height) in enumerate(zip(rows, heights)):
            files = [str(resource / name) for name in row]
            row_path = tmp / f"row-{index:03d}.png"
            _run(
                magick,
                *files,
                "-background", "none", "-gravity", "northwest", "+append",
                "-background", "none", "-extent", f"{width}x{row_height}",
                "-strip",
                str(row_path),
            )
            row_files.append(str(row_path))
        _run(magick, *row_files, "-background", "none", "-append", "-strip", str(output))
    finally:
        for leftover in tmp.glob("*.png"):
            leftover.unlink()
        tmp.rmdir()

    actual = png_size(output)
    if actual != (width, height):
        raise SystemExit(f"la hoja salio {actual}, se esperaba {(width, height)}")


def _magick() -> str:
    for candidate in ("magick", "convert"):
        try:
            subprocess.run([candidate, "-version"], capture_output=True, check=True)
        except (OSError, subprocess.CalledProcessError):
            continue
        return candidate
    raise SystemExit("hace falta ImageMagick (magick o convert) para 'build'")


def _run(*command: str) -> None:
    result = subprocess.run(list(command), capture_output=True, text=True)
    if result.returncode != 0:
        raise SystemExit(f"fallo: {' '.join(command)}\n{result.stderr.strip()}")


def write_index(target: dict[str, object], rects, width, height) -> None:
    resource = RESOURCES / str(target["resource"])
    name = str(target["index_name"])
    lines = [
        "-- Generado por scripts/sprite_sheet.py. No editar a mano.",
        "-- Fuentes: %s/*.png (quedan en el repo, no se descargan)." % target["sources"],
        "-- Para reemplazar un icono: cambia el PNG y corre",
        "--   python3 scripts/sprite_sheet.py build killmessages",
        "",
        "%s = {" % name,
        '\tpath = ":%s/%s",' % (resource.name, target["sheet"]),
        "\twidth = %d," % width,
        "\theight = %d," % height,
        "\tindex = {",
    ]
    for key in sorted(rects):
        x, y, w, h = rects[key]
        lines.append('\t\t["%s"] = { %d, %d, %d, %d },' % (key, x, y, w, h))
    lines += ["\t},", "}", ""]
    (resource / str(target["index"])).write_text("\n".join(lines), encoding="utf-8")


def build(key: str) -> int:
    target = TARGETS[key]
    resource = RESOURCES / str(target["resource"])
    items = collect(target)
    rects, rows, heights, width, height = pack(items, int(target["max_width"]))
    compose(resource, rects, rows, heights, width, height, resource / str(target["sheet"]))
    manifest = {
        "generator": "scripts/sprite_sheet.py",
        "target": key,
        "sheet": {"width": width, "height": height},
        "sources": {
            name: {
                "sha256": sha256(resource / name),
                "width": w,
                "height": h,
                "rect": list(rects[name]),
            }
            for name, w, h in items
        },
    }
    (resource / str(target["manifest"])).write_text(
        json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8"
    )
    write_index(target, rects, width, height)
    print(
        f"{key}: {len(items)} imagenes -> {width}x{height} "
        f"({target['sheet']}, {target['index']})"
    )
    return 0


def check(key: str) -> int:
    target = TARGETS[key]
    resource = RESOURCES / str(target["resource"])
    manifest_path = resource / str(target["manifest"])
    if not manifest_path.is_file():
        print(f"falta {manifest_path}", file=sys.stderr)
        return 1
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    recorded = manifest.get("sources", {})

    problems: list[str] = []
    items = collect(target)
    current = {name: (w, h) for name, w, h in items}

    for name in sorted(set(recorded) - set(current)):
        problems.append(f"sobra en el manifest: {name}")
    for name in sorted(set(current) - set(recorded)):
        problems.append(f"falta en el manifest: {name}")
    for name, (w, h) in sorted(current.items()):
        entry = recorded.get(name)
        if entry is None:
            continue
        if (entry.get("width"), entry.get("height")) != (w, h):
            problems.append(
                f"cambio el tamaño: {name} "
                f"{entry.get('width')}x{entry.get('height')} -> {w}x{h}"
            )
        elif entry.get("sha256") != sha256(resource / name):
            problems.append(f"cambio el png: {name}")

    rects, _rows, _heights, width, height = pack(items, int(target["max_width"]))
    if (width, height) != (manifest["sheet"]["width"], manifest["sheet"]["height"]):
        problems.append(
            "la hoja cambio de tamaño: "
            f"{manifest['sheet']['width']}x{manifest['sheet']['height']} -> {width}x{height}"
        )
    for name, rect in sorted(rects.items()):
        entry = recorded.get(name) or {}
        if entry.get("rect") and list(rect) != entry["rect"]:
            problems.append(f"cambio el rect: {name} {entry['rect']} -> {list(rect)}")

    sheet = resource / str(target["sheet"])
    if not sheet.is_file():
        problems.append(f"falta la hoja: {sheet}")
    elif png_size(sheet) != (width, height):
        problems.append(f"la hoja mide {png_size(sheet)}, se esperaba {(width, height)}")

    if problems:
        print("la hoja esta desincronizada con las fuentes:", file=sys.stderr)
        for problem in problems:
            print(f"  - {problem}", file=sys.stderr)
        print(f"\ncorre: python3 scripts/sprite_sheet.py build {key}", file=sys.stderr)
        return 1
    print(f"{key}: hoja e indice al dia ({len(current)} imagenes)")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["build", "check"])
    parser.add_argument("target", choices=sorted(TARGETS))
    args = parser.parse_args(argv)
    return build(args.target) if args.action == "build" else check(args.target)


if __name__ == "__main__":
    raise SystemExit(main())