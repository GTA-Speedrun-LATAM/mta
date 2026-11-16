#!/usr/bin/env python3
"""Estimate the per-client download cost of a raw MTA map asset pack.

The estimator walks a directory of map assets (.dff, .txd, .col, audio, docs),
measures every file raw and gzip level 5, and models how the server's nginx
delivers them: compression only for MIME types listed in gzip_types and only
above gzip_min_length, plus HTTP overhead per request.

It prints numbers, never a verdict: the operator decides whether a pack is too
heavy for the server.
"""

from __future__ import annotations

import argparse
import fnmatch
import json
import os
import re
import sys
import zlib
from dataclasses import dataclass
from pathlib import Path
from typing import Sequence

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_NGINX_CONF = REPO_ROOT / "docker/nginx/nginx.conf.template"
CHUNK = 262_144
DEFAULT_MIME = "application/octet-stream"

# nginx always compresses text/html, and these are the values the repo's
# docker/nginx/nginx.conf.template uses today. They are only a fallback for a
# missing or unreadable config file.
REPO_DEFAULT_TYPES = (
    "text/html",
    "text/plain",
    "text/css",
    "text/xml",
    "application/javascript",
    "application/json",
    "application/xml",
    "application/octet-stream",
)

# Mirrors /etc/nginx/mime.types from the runtime image (nginx 1.26.3 on
# Debian trixie, nginx-light). Extensions the image does not know -- dff, txd,
# col, lua, wav, flac, wma, ttf, ... -- fall back to application/octet-stream
# via default_type, and octet-stream IS listed in gzip_types, so those files
# compress. Keep this table in sync with the image, not with a desktop nginx.
MIME_TYPES: dict[str, str] = {
    "html": "text/html",
    "htm": "text/html",
    "css": "text/css",
    "xml": "text/xml",
    "txt": "text/plain",
    "js": "application/javascript",
    "json": "application/json",
    "pdf": "application/pdf",
    "zip": "application/zip",
    "rar": "application/x-rar-compressed",
    "7z": "application/x-7z-compressed",
    "png": "image/png",
    "jpg": "image/jpeg",
    "jpeg": "image/jpeg",
    "gif": "image/gif",
    "bmp": "image/x-ms-bmp",
    "webp": "image/webp",
    "svg": "image/svg+xml",
    "ico": "image/x-icon",
    "mp3": "audio/mpeg",
    "ogg": "audio/ogg",
    "m4a": "audio/x-m4a",
    "mp4": "video/mp4",
    "webm": "video/webm",
    "avi": "video/x-msvideo",
    "woff": "font/woff",
    "woff2": "font/woff2",
    "bin": DEFAULT_MIME,
    "exe": DEFAULT_MIME,
    "dll": DEFAULT_MIME,
    "img": DEFAULT_MIME,
    "iso": DEFAULT_MIME,
    "dmg": DEFAULT_MIME,
}


@dataclass(frozen=True)
class GzipConfig:
    enabled: bool
    level: int
    min_length: int
    types: frozenset[str]


def load_gzip_config(path: Path) -> GzipConfig:
    """Read nginx gzip directives, falling back to the repo defaults."""
    try:
        text = path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        print(
            f"warning: cannot read nginx config {path}; using repo defaults",
            file=sys.stderr,
        )
        return GzipConfig(True, 5, 1024, frozenset(REPO_DEFAULT_TYPES))

    # Comments can contain directive-looking text; drop them before matching.
    text = "\n".join(line.split("#", 1)[0] for line in text.splitlines())

    switch = re.search(r"^\s*gzip\s+(on|off)\s*;", text, re.MULTILINE)
    level_match = re.search(r"gzip_comp_level\s+(\d+)\s*;", text)
    min_length_match = re.search(r"gzip_min_length\s+(\d+)\s*;", text)
    types_match = re.search(r"gzip_types\s+([^;]*);", text)

    if switch is None:
        print(
            f"warning: no gzip directive in {path}; assuming gzip is off "
            "(nginx default; include directives are not followed)",
            file=sys.stderr,
        )
    enabled = bool(switch) and switch.group(1) == "on"
    level = 1
    if level_match:
        level = max(1, min(9, int(level_match.group(1))))
    min_length = int(min_length_match.group(1)) if min_length_match else 20

    types = {"text/html"}
    if types_match:
        types.update(types_match.group(1).split())

    return GzipConfig(enabled, level, min_length, frozenset(types))


def mime_for(name: str) -> str:
    """Resolve the MIME type nginx would use for a file name."""
    return MIME_TYPES.get(_suffix(name), DEFAULT_MIME)


def compressed_size(path: Path, size: int, mime: str, cfg: GzipConfig) -> int:
    """Bytes nginx would put on the wire for one file.

    Streams in CHUNK pieces so a 34 MB .txd never lands in memory whole.
    """
    if not cfg.enabled or size < cfg.min_length or mime not in cfg.types:
        return size

    compressor = zlib.compressobj(
        cfg.level, zlib.DEFLATED, 31, 8, zlib.Z_DEFAULT_STRATEGY
    )
    total = 0
    with path.open("rb") as handle:
        while chunk := handle.read(CHUNK):
            total += len(compressor.compress(chunk))
    return total + len(compressor.flush())

# Extensions that identify each reporting group. Order does not matter: no
# extension appears twice.
GROUP_EXTENSIONS: dict[str, tuple[str, ...]] = {
    "models": ("dff", "ifp", "anm"),
    "textures": ("txd", "dds", "png", "jpg", "jpeg", "bmp", "tga", "webp", "gif", "svg"),
    "collision": ("col",),
    "audio": ("mp3", "ogg", "wav", "wma", "flac", "m4a"),
    "scripts": ("lua", "js", "html", "htm", "css", "xml", "json", "map"),
}


def _suffix(name: str) -> str:
    _, dot, extension = name.rpartition(".")
    return extension.lower() if dot else ""


def group_for(name: str) -> str:
    """Reporting group for a file name."""
    extension = _suffix(name)
    for group, extensions in GROUP_EXTENSIONS.items():
        if extension in extensions:
            return group
    return "other"


@dataclass(frozen=True)
class FileCost:
    path: str
    size: int
    gzip_size: int
    mime: str
    group: str


@dataclass
class Report:
    root: str
    files: list[FileCost]
    excluded: list[tuple[str, int]]
    skipped: list[tuple[str, str]]
    gzip: GzipConfig
    nginx_conf: str
    overhead: int
    speeds: tuple[float, ...]


@dataclass(frozen=True)
class GroupTotal:
    group: str
    extensions: tuple[str, ...]
    files: int
    raw: int
    gzip: int


@dataclass(frozen=True)
class Totals:
    raw: int
    gzip: int
    overhead: int
    wire: int


def scan(
    root: Path,
    cfg: GzipConfig,
    excludes: Sequence[str] = (),
    overhead: int = 300,
    speeds: tuple[float, ...] = (10.0, 25.0, 50.0),
    nginx_conf: Path = DEFAULT_NGINX_CONF,
) -> Report:
    """Measure every file under root, honoring the exclude globs."""
    patterns = list(excludes)
    files: list[FileCost] = []
    excluded: list[tuple[str, int]] = []
    skipped: list[tuple[str, str]] = []

    def on_error(exc: OSError) -> None:
        path = Path(exc.filename) if exc.filename else root
        try:
            relative = path.relative_to(root).as_posix()
        except ValueError:
            relative = str(path)
        skipped.append((relative, str(exc)))

    for current, dirnames, filenames in os.walk(
        root, followlinks=False, onerror=on_error
    ):
        dirnames.sort()
        for name in sorted(filenames):
            path = Path(current) / name
            relative = path.relative_to(root).as_posix()
            try:
                size = path.stat().st_size
            except OSError as exc:
                skipped.append((relative, str(exc)))
                continue
            if any(
                fnmatch.fnmatch(relative, pattern) or fnmatch.fnmatch(name, pattern)
                for pattern in patterns
            ):
                excluded.append((relative, size))
                continue
            mime = mime_for(name)
            try:
                gzip_size = compressed_size(path, size, mime, cfg)
            except OSError as exc:
                skipped.append((relative, str(exc)))
                continue
            files.append(
                FileCost(
                    path=relative,
                    size=size,
                    gzip_size=gzip_size,
                    mime=mime,
                    group=group_for(name),
                )
            )

    files.sort(key=lambda entry: entry.path)
    return Report(
        root=str(root),
        files=files,
        excluded=excluded,
        skipped=skipped,
        gzip=cfg,
        nginx_conf=str(nginx_conf),
        overhead=overhead,
        speeds=speeds,
    )


def group_totals(report: Report) -> list[GroupTotal]:
    """Per-group sums, heaviest first, ties broken by group name."""
    buckets: dict[str, list] = {}
    for entry in report.files:
        bucket = buckets.setdefault(entry.group, [0, 0, 0, set()])
        bucket[0] += 1
        bucket[1] += entry.size
        bucket[2] += entry.gzip_size
        bucket[3].add(_suffix(Path(entry.path).name))

    result = [
        GroupTotal(
            group=group,
            extensions=tuple(sorted(extension for extension in extensions if extension)),
            files=count,
            raw=raw,
            gzip=gzip_size,
        )
        for group, (count, raw, gzip_size, extensions) in buckets.items()
    ]
    result.sort(key=lambda entry: (-entry.raw, entry.group))
    return result


def totals(report: Report) -> Totals:
    raw = sum(entry.size for entry in report.files)
    gzip_size = sum(entry.gzip_size for entry in report.files)
    overhead = report.overhead * len(report.files)
    return Totals(raw=raw, gzip=gzip_size, overhead=overhead, wire=gzip_size + overhead)


def download_seconds(wire: int, mbps: float) -> float:
    """Seconds to move wire bytes over a link of mbps megabits per second."""
    return wire / (mbps * 1_000_000 / 8)


def largest(report: Report, limit: int = 10) -> list[FileCost]:
    return sorted(report.files, key=lambda entry: (-entry.size, entry.path))[:limit]


def format_bytes(value: int) -> str:
    if value < 1024:
        return f"{value} B"
    amount = value / 1024
    for unit in ("KiB", "MiB", "GiB", "TiB"):
        if amount < 1024 or unit == "TiB":
            return f"{amount:.1f} {unit}"
        amount /= 1024
    return f"{amount:.1f} TiB"


def format_seconds(seconds: float) -> str:
    total = int(round(seconds))
    if total < 60:
        return f"{total} s"
    return f"{total // 60}m {total % 60:02d}s"


def _ratio(gzip_size: int, raw: int) -> str:
    return f"{100 * gzip_size / raw:.0f}%" if raw else "-"


def render_text(report: Report, top: int = 10) -> str:
    """Human table: group totals, wire bytes and the largest files."""
    data = totals(report)
    lines = [f"Path: {report.root} · {len(report.files)} files", ""]
    lines.append(
        f"{'group':<12} {'ext':<22} {'files':>7} {'raw':>10} {'gzip5':>10} {'ratio':>7}"
    )
    for entry in group_totals(report):
        extensions = " ".join(entry.extensions[:4])
        if len(entry.extensions) > 4:
            extensions += f" +{len(entry.extensions) - 4}"
        lines.append(
            f"{entry.group:<12} {extensions:<22} {entry.files:>7} "
            f"{format_bytes(entry.raw):>10} {format_bytes(entry.gzip):>10} "
            f"{_ratio(entry.gzip, entry.raw):>7}"
        )
    lines.append("-" * 72)
    lines.append(
        f"{'total':<12} {'':<22} {len(report.files):>7} "
        f"{format_bytes(data.raw):>10} {format_bytes(data.gzip):>10} "
        f"{_ratio(data.gzip, data.raw):>7}"
    )
    lines.append("")
    if report.excluded:
        dropped = sum(size for _, size in report.excluded)
        lines.append(f"excluded: {len(report.excluded)} files ({format_bytes(dropped)})")
    if report.skipped:
        lines.append(f"skipped: {len(report.skipped)} files")
    lines.append(
        f"requests: {len(report.files)} × {report.overhead} B = {format_bytes(data.overhead)}"
    )
    lines.append(f"wire: {format_bytes(data.wire)}   raw: {format_bytes(data.raw)}")
    lines.append(
        " · ".join(
            f"{speed:g} Mbps ≈ {format_seconds(download_seconds(data.wire, speed))}"
            for speed in report.speeds
        )
    )
    lines.append("")
    lines.append("largest files")
    for entry in largest(report, top):
        lines.append(
            f"  {format_bytes(entry.size)} → {format_bytes(entry.gzip_size)}   {entry.path}"
        )
    return "\n".join(lines)


def to_dict(report: Report, top: int = 10) -> dict[str, object]:
    """Same figures as the text table, with stable keys and byte integers."""
    data = totals(report)
    return {
        "path": report.root,
        "nginx": {
            "config": report.nginx_conf,
            "gzip": report.gzip.enabled,
            "level": report.gzip.level,
            "min_length": report.gzip.min_length,
            "types": sorted(report.gzip.types),
        },
        "files": {
            "count": len(report.files),
            "excluded": len(report.excluded),
            "skipped": len(report.skipped),
        },
        "groups": [
            {
                "group": entry.group,
                "extensions": list(entry.extensions),
                "files": entry.files,
                "raw": entry.raw,
                "gzip": entry.gzip,
                "ratio": entry.gzip / entry.raw if entry.raw else 0.0,
            }
            for entry in group_totals(report)
        ],
        "totals": {
            "raw": data.raw,
            "gzip": data.gzip,
            "overhead": data.overhead,
            "wire": data.wire,
        },
        "download_seconds": {
            f"{speed:g}": download_seconds(data.wire, speed) for speed in report.speeds
        },
        "largest": [
            {
                "path": entry.path,
                "raw": entry.size,
                "gzip": entry.gzip_size,
                "mime": entry.mime,
            }
            for entry in largest(report, top)
        ],
        "excluded": [{"path": path, "bytes": size} for path, size in report.excluded],
        "skipped": [{"path": path, "reason": reason} for path, reason in report.skipped],
    }


def _positive_float(text: str) -> float:
    value = float(text)
    if value <= 0:
        raise argparse.ArgumentTypeError(f"must be greater than 0: {text}")
    return value


def _non_negative_int(text: str) -> int:
    value = int(text)
    if value < 0:
        raise argparse.ArgumentTypeError(f"must be 0 or more: {text}")
    return value


def main(argv: list[str] | None = None) -> int:
    for stream in (sys.stdout, sys.stderr):
        reconfigure = getattr(stream, "reconfigure", None)
        if reconfigure is not None:
            # Names copied from a Windows mod pack can be non-UTF-8; never
            # crash on a terminal that cannot encode them.
            reconfigure(errors="replace")

    parser = argparse.ArgumentParser(
        description=(
            "Estimate the per-client download cost of a raw MTA map asset pack, "
            "raw and gzip, as this server's nginx would serve it."
        )
    )
    parser.add_argument("path", help="directory with the map assets")
    parser.add_argument("--json", action="store_true", help="print JSON instead of a table")
    parser.add_argument(
        "--nginx-conf",
        type=Path,
        default=DEFAULT_NGINX_CONF,
        help=f"nginx config with the gzip directives (default: {DEFAULT_NGINX_CONF})",
    )
    parser.add_argument(
        "--exclude",
        action="append",
        default=[],
        metavar="GLOB",
        help="skip files matching GLOB (repeatable, matched against path and name)",
    )
    parser.add_argument(
        "--overhead",
        type=_non_negative_int,
        default=300,
        metavar="BYTES",
        help="HTTP overhead per served file (default: 300)",
    )
    parser.add_argument(
        "--speed",
        action="append",
        type=_positive_float,
        metavar="MBPS",
        help="link speed for the download estimate (repeatable, default: 10 25 50)",
    )
    parser.add_argument(
        "--top",
        type=_non_negative_int,
        default=10,
        metavar="N",
        help="how many of the largest files to list (default: 10)",
    )
    args = parser.parse_args(argv)

    root = Path(args.path)
    if not root.is_dir():
        print(f"error: not a directory: {args.path}", file=sys.stderr)
        return 1

    cfg = load_gzip_config(args.nginx_conf)
    speeds = tuple(args.speed) if args.speed else (10.0, 25.0, 50.0)
    report = scan(root, cfg, args.exclude, args.overhead, speeds, args.nginx_conf)

    if args.json:
        print(json.dumps(to_dict(report, args.top), indent=2, ensure_ascii=False))
    else:
        print(render_text(report, args.top))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
