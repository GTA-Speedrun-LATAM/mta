#!/usr/bin/env python3
"""Convierte un mod de mapa clasico de GTA:SA a un resource de mapa de MTA.

Lee el par IDE/IPL del mod y la carpeta de assets (DFF, TXD, COL) y genera:

  assets/<modelo>.dff      modelos
  assets/<txd>.txd         diccionarios de texturas (uno por nombre)
  assets/<modelo>.col      colisiones, un COL3 por archivo
  shared/models.lua        tabla de modelos (dff, txd, col, distancia)
  shared/objects.lua       tabla de instancias del IPL

Los modelos NO llevan ID nativo: el resource del mapa pide IDs logicos con
engineRequestModel y crea los objetos por script. Ver docs/mapas-custom.md.

Uso:
  ./scripts/gta-map-import.py \
      --ide ShrineRoute/shrr.IDE --ipl ShrineRoute/shrr.IPL \
      --assets ShrineRoute/gta3img --out <resource>/  --name "Shrine Route Drift"
"""

from __future__ import annotations

import argparse
import math
import shutil
import struct
import sys
from pathlib import Path

# ---------------------------------------------------------------------------
# IDE
# ---------------------------------------------------------------------------

def parse_ide(path: Path) -> dict[int, dict]:
    """Devuelve {id: {name, txd, distance, flags}} de la seccion objs."""
    models: dict[int, dict] = {}
    section = None
    for raw in path.read_text(encoding="latin-1").splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        if line in ("objs", "tobj", "anim", "txdp", "2dfx", "path", "weap", "cars", "hier", "peds", "end"):
            section = None if line == "end" else line
            continue
        if section != "objs":
            continue
        parts = [p.strip() for p in line.split(",")]
        if len(parts) < 5:
            continue
        try:
            model_id = int(parts[0])
        except ValueError:
            continue
        models[model_id] = {
            "name": parts[1],
            "txd": parts[2],
            "distance": float(parts[3]),
            "flags": parts[4],
        }
    return models


# ---------------------------------------------------------------------------
# IPL
# ---------------------------------------------------------------------------

def quat_to_euler(qx: float, qy: float, qz: float, qw: float) -> tuple[float, float, float]:
    """Cuantenion del IPL a angulos de Euler en grados, orden ZYX (yaw/pitch/roll).

    Casi todos los objetos de un mapa urbano son solo yaw; para esos el
    resultado es exacto sin importar el orden de aplicacion.
    """
    norm = math.sqrt(qx * qx + qy * qy + qz * qz + qw * qw)
    if norm == 0:
        return 0.0, 0.0, 0.0
    qx, qy, qz, qw = qx / norm, qy / norm, qz / norm, qw / norm

    sin_pitch = 2.0 * (qw * qy - qz * qx)
    sin_pitch = max(-1.0, min(1.0, sin_pitch))

    yaw = math.atan2(2.0 * (qw * qz + qx * qy), 1.0 - 2.0 * (qy * qy + qz * qz))
    pitch = math.asin(sin_pitch)
    roll = math.atan2(2.0 * (qw * qx + qy * qz), 1.0 - 2.0 * (qx * qx + qy * qy))
    return (math.degrees(roll), math.degrees(pitch), math.degrees(yaw))


def parse_ipl(path: Path, conjugate: bool = False) -> list[dict]:
    instances: list[dict] = []
    section = None
    for raw in path.read_text(encoding="latin-1").splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        if line in ("inst", "cull", "path", "grge", "enex", "pick", "jump", "tcyc", "auzo", "mult", "end"):
            section = None if line == "end" else line
            continue
        if section != "inst":
            continue
        parts = [p.strip() for p in line.split(",")]
        if len(parts) < 10:
            continue
        try:
            model_id = int(parts[0])
            interior = int(parts[2])
            x, y, z = (float(parts[3]), float(parts[4]), float(parts[5]))
            qx, qy, qz, qw = (float(parts[6]), float(parts[7]), float(parts[8]), float(parts[9]))
            lod = int(parts[10]) if len(parts) > 10 else -1
        except ValueError:
            continue
        if conjugate:
            qx, qy, qz = -qx, -qy, -qz
        rx, ry, rz = quat_to_euler(qx, qy, qz, qw)
        instances.append(
            {
                "model_id": model_id,
                "interior": interior,
                "x": x, "y": y, "z": z,
                "rx": rx, "ry": ry, "rz": rz,
                "lod": lod,
            }
        )
    return instances


# ---------------------------------------------------------------------------
# COL3 (los bloques llevan el nombre del modelo en el campo name del header)
# ---------------------------------------------------------------------------

COL_HEADER = 0x20  # version[4] + size[4] + name[24]


def split_cols(paths: list[Path]) -> dict[str, bytes]:
    """Devuelve {nombre_modelo: bytes_del_bloque_completo}."""
    blocks: dict[str, bytes] = {}
    for path in paths:
        data = path.read_bytes()
        offset = 0
        while offset < len(data):
            magic = data[offset:offset + 4]
            if magic not in (b"COL1", b"COL2", b"COL3", b"COL4", b"COLL"):
                raise ValueError(f"{path}: magic inesperado {magic!r} en offset {offset}")
            size = struct.unpack("<I", data[offset + 4:offset + 8])[0]
            end = offset + 8 + size
            name = data[offset + 8:offset + 8 + 24].split(b"\0", 1)[0].decode("latin-1").strip()
            if name:
                blocks[name] = data[offset:end]
            offset = end
    return blocks


# ---------------------------------------------------------------------------
# Lua
# ---------------------------------------------------------------------------

def lua_string(value: str) -> str:
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'


def lua_number(value: float) -> str:
    text = f"{value:.4f}".rstrip("0").rstrip(".")
    return text if text not in ("", "-0") else "0"


def write_lua_table(path: Path, global_name: str, rows: list[str], comment: str) -> None:
    body = ",\n".join(f"    {row}" for row in rows)
    path.write_text(
        f"-- Generado por scripts/gta-map-import.py. No editar a mano.\n"
        f"-- {comment}\n\n"
        f"{global_name} = {{\n{body}\n}}\n",
        encoding="utf-8",
    )


ASSETS_BEGIN = "    <!-- ASSETS:BEGIN (generado por scripts/gta-map-import.py) -->"
ASSETS_END = "    <!-- ASSETS:END -->"


def write_meta_files(out: Path, block: str) -> None:
    """Actualiza el bloque de <file> de meta.xml si el archivo existe."""
    meta = out / "meta.xml"
    if not meta.exists():
        (out / "assets" / "files.txt").write_text(block + "\n", encoding="utf-8")
        return
    text = meta.read_text(encoding="utf-8")
    start = text.find(ASSETS_BEGIN)
    end = text.find(ASSETS_END)
    if start < 0 or end < 0:
        print(f"aviso: {meta} no tiene los marcadores ASSETS; no se actualizo", file=sys.stderr)
        return
    meta.write_text(
        text[:start + len(ASSETS_BEGIN)] + "\n" + block + "\n" + text[end:],
        encoding="utf-8",
    )


# ---------------------------------------------------------------------------
# main
# ---------------------------------------------------------------------------

def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--ide", required=True, type=Path)
    parser.add_argument("--ipl", required=True, type=Path)
    parser.add_argument("--assets", required=True, type=Path, help="carpeta con los .dff/.txd/.col")
    parser.add_argument("--out", required=True, type=Path, help="carpeta del resource destino")
    parser.add_argument("--name", default="", help="nombre visible del mapa (solo comentarios)")
    parser.add_argument("--conjugate", action="store_true",
                        help="invierte el cuaternion antes de convertirlo (si el yaw sale espejado)")
    parser.add_argument("--force", action="store_true")
    args = parser.parse_args()

    out: Path = args.out
    if out.exists() and any(out.iterdir()) and not args.force:
        print(f"error: {out} no esta vacio (usar --force)", file=sys.stderr)
        return 1

    ide = parse_ide(args.ide)
    instances = parse_ipl(args.ipl, conjugate=args.conjugate)
    cols = split_cols(sorted(args.assets.glob("*.col")))

    assets_out = out / "assets"
    shared_out = out / "shared"
    assets_out.mkdir(parents=True, exist_ok=True)
    shared_out.mkdir(parents=True, exist_ok=True)

    # Modelos que existen como DFF en el disco (los LOD sin archivo se descartan).
    used_ids = {inst["model_id"] for inst in instances}
    models = []
    for model_id, info in sorted(ide.items()):
        dff = args.assets / f"{info['name']}.dff"
        if not dff.exists():
            if model_id in used_ids:
                print(f"aviso: {info['name']} esta en el IPL pero no hay DFF; se omite")
            continue
        txd = args.assets / f"{info['txd']}.txd"
        if not txd.exists():
            print(f"error: falta {txd.name} para {info['name']}", file=sys.stderr)
            return 1

        # Distancia de dibujo: el modelo hereda la del padre (engineRequestModel
        # usa 1337, un tacho), asi que hay que ampliarla. Las mallas grandes se
        # ven desde lejos; los props alcanzan con menos.
        extent = 0.0
        col = cols.get(info["name"])
        if col and len(col) >= 56:
            mn = struct.unpack("<3f", col[32:44])
            mx = struct.unpack("<3f", col[44:56])
            extent = max(abs(mx[i] - mn[i]) for i in range(3))
        distance = 3000.0 if extent > 100 else 600.0

        models.append({
            "name": info["name"],
            "txd": info["txd"],
            "distance": max(float(info["distance"]), distance),
            "lod_copy": extent > 100,
            "dff": dff,
            "txd_path": txd,
            "col": col,
        })

    known = {m["name"] for m in models}
    by_id = {mid: info["name"] for mid, info in ide.items()}

    copied_txd: set[str] = set()
    for model in models:
        shutil.copyfile(model["dff"], assets_out / model["dff"].name)
        if model["txd"] not in copied_txd:
            shutil.copyfile(model["txd_path"], assets_out / model["txd_path"].name)
            copied_txd.add(model["txd"])
        if model["col"]:
            (assets_out / f"{model['name']}.col").write_bytes(model["col"])

    model_rows = []
    for model in models:
        col = lua_string(f"assets/{model['name']}.col") if model["col"] else "nil"
        model_rows.append(
            "{{ name = {}, dff = {}, txd = {}, col = {}, distance = {}, lodCopy = {} }}".format(
                lua_string(model["name"]),
                lua_string(f"assets/{model['name']}.dff"),
                lua_string(f"assets/{model['txd']}.txd"),
                col,
                lua_number(model["distance"]),
                "true" if model["lod_copy"] else "false",
            )
        )

    object_rows = []
    skipped = 0
    for inst in instances:
        name = by_id.get(inst["model_id"])
        if name is not None:
            if name not in known:
                skipped += 1
                continue
            model_ref = lua_string(name)
        else:
            model_ref = str(inst["model_id"])
        object_rows.append(
            "{{ model = {}, x = {}, y = {}, z = {}, rx = {}, ry = {}, rz = {} }}".format(
                model_ref,
                lua_number(inst["x"]), lua_number(inst["y"]), lua_number(inst["z"]),
                lua_number(inst["rx"]), lua_number(inst["ry"]), lua_number(inst["rz"]),
            )
        )

    label = args.name or out.name
    write_lua_table(shared_out / "models.lua", "SHRINE_MODELS", model_rows,
                    f"{label}: modelos custom ({len(models)})")
    write_lua_table(shared_out / "objects.lua", "SHRINE_OBJECTS", object_rows,
                    f"{label}: instancias del IPL ({len(object_rows)})")

    # Los assets tienen que estar declarados en meta.xml para que el cliente
    # los descargue. Se mantiene el bloque entre marcadores.
    files = sorted(p.name for p in assets_out.iterdir() if p.is_file())
    block = "\n".join(f'    <file src="assets/{name}" />' for name in files)
    write_meta_files(out, block)

    total = sum(p.stat().st_size for p in assets_out.iterdir())
    print(f"modelos: {len(models)}")
    print(f"instancias: {len(object_rows)} (omitidas {skipped} sin DFF)")
    print(f"txd: {len(copied_txd)}")
    print(f"assets: {total / 1_000_000:.1f} MB en {assets_out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())