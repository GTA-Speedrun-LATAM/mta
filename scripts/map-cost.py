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

import re
import sys
import zlib
from dataclasses import dataclass
from pathlib import Path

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

# Subset of nginx's mime.types for the extensions a map pack can carry.
# Anything missing resolves to application/octet-stream, which is what nginx
# does with default_type.
MIME_TYPES: dict[str, str] = {
    "html": "text/html",
    "htm": "text/html",
    "css": "text/css",
    "xml": "text/xml",
    "txt": "text/plain",
    "text": "text/plain",
    "conf": "text/plain",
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
    "bmp": "image/bmp",
    "webp": "image/webp",
    "svg": "image/svg+xml",
    "ico": "image/x-icon",
    "mp3": "audio/mpeg",
    "ogg": "audio/ogg",
    "wav": "audio/x-wav",
    "wma": "audio/x-ms-wma",
    "flac": "audio/flac",
    "mp4": "video/mp4",
    "webm": "video/webm",
    "avi": "video/x-msvideo",
    "ttf": "font/ttf",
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
    _, dot, extension = name.rpartition(".")
    if not dot:
        return DEFAULT_MIME
    return MIME_TYPES.get(extension.lower(), DEFAULT_MIME)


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