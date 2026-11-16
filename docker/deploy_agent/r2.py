"""Sync de ``http-client-files`` a Cloudflare R2.

MTA genera ``mods/deathmatch/resource-cache/http-client-files`` al arrancar los
resources: es una copia verbatim de los files client. Este módulo la espeja en
R2 con las mismas rutas (``/<resource>/<path>``), pre-comprime los tipos
comprimibles y purga el edge de los resources que cambiaron.

Se ejecuta después de verify. Si falla, el deploy no debe reportarse como
``done``.
"""

from __future__ import annotations

import gzip
import io
import json
import logging
import mimetypes
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Iterable

from . import util
from .config import Config

log = logging.getLogger(__name__)

CF_API = "https://api.cloudflare.com/client/v4"
PURGE_BATCH = 30
DELETE_BATCH = 1000
UPLOAD_WORKERS = 8

TTL_YEAR = 31536000
TTL_30D = 2592000
TTL_1H = 3600
TTL_1D = 86400

# Modelos, texturas, audio, fuentes, video: pesados y raramente cambian.
HEAVY_EXT = {
    "dff", "txd", "col", "ifp", "anm", "ipf", "mp3", "ogg", "wav",
    "ttf", "otf", "mp4", "webm",
}
IMAGE_EXT = {"png", "jpg", "jpeg", "gif", "webp", "ico", "bmp", "tga"}
# Scripts y datos: chicos y cambian seguido. También son los que se pre-comprimen.
TEXT_EXT = {"lua", "xml", "json", "js", "css", "html", "txt", "cfg", "ini"}

CONTENT_TYPE_OVERRIDE = {
    "lua": "application/octet-stream",
    "dff": "application/octet-stream",
    "txd": "application/octet-stream",
    "col": "application/octet-stream",
    "ifp": "application/octet-stream",
    "anm": "application/octet-stream",
    "ipf": "application/octet-stream",
    "mp3": "audio/mpeg",
    "ogg": "audio/ogg",
    "wav": "audio/wav",
}


@dataclass
class SyncResult:
    ok: bool
    uploaded: int = 0
    deleted: int = 0
    purged: int = 0
    manifest_files: int = 0
    error: str = ""

    def as_dict(self) -> dict[str, Any]:
        return {
            "ok": self.ok,
            "uploaded": self.uploaded,
            "deleted": self.deleted,
            "purged": self.purged,
            "manifest_files": self.manifest_files,
            "error": self.error,
        }


def _ext(path: str) -> str:
    return Path(path).suffix.lower().lstrip(".")


def ttl_for(path: str) -> int:
    ext = _ext(path)
    if ext in HEAVY_EXT:
        return TTL_YEAR
    if ext in IMAGE_EXT:
        return TTL_30D
    if ext in TEXT_EXT:
        return TTL_1H
    return TTL_1D


def should_gzip(path: str) -> bool:
    return _ext(path) in TEXT_EXT


def content_type(path: str) -> str:
    ext = _ext(path)
    if ext in CONTENT_TYPE_OVERRIDE:
        return CONTENT_TYPE_OVERRIDE[ext]
    guessed = mimetypes.guess_type(path)[0]
    return guessed or "application/octet-stream"


def cache_control(path: str) -> str:
    return f"public, max-age={ttl_for(path)}"


def key_for(rel: str) -> str:
    return rel.replace("\\", "/").lstrip("/")


def iter_files(root: Path) -> Iterable[Path]:
    if not root.is_dir():
        return
    for path in sorted(root.rglob("*")):
        if path.is_file():
            yield path


def scan(root: Path) -> dict[str, dict[str, Any]]:
    files: dict[str, dict[str, Any]] = {}
    for path in iter_files(root):
        rel = path.relative_to(root).as_posix()
        key = key_for(rel)
        files[key] = {
            "sha256": util.sha256_file(path),
            "size": path.stat().st_size,
            "gzip": should_gzip(key),
        }
    return files


def plan_sync(
    root: Path,
    manifest: dict[str, Any] | None,
    resources: Iterable[str] | None = None,
) -> dict[str, Any]:
    previous = (manifest or {}).get("files", {}) or {}
    current = scan(root)

    added = sorted(k for k in current if k not in previous)
    modified = sorted(
        k
        for k in current
        if k in previous and previous[k].get("sha256") != current[k].get("sha256")
    )
    deleted = sorted(k for k in previous if k not in current)

    changed = added + modified
    prefixes = sorted({_resource_prefix(key, resources) for key in changed})
    return {
        "added": added,
        "modified": modified,
        "deleted": deleted,
        "prefixes": prefixes,
        "files": current,
    }


def _resource_prefix(key: str, resources: Iterable[str] | None) -> str:
    """Devuelve ``/<resource>/`` del resource dueño de ``key``.

    Los nombres de resource pueden contener ``/`` (ej.
    ``[gamemodes]/[speedrun]/speedrun``), así que no alcanza con el primer
    segmento. Se elige el nombre más largo que sea prefijo del key.
    """
    best = ""
    for name in resources or ():
        normalized = name.strip("/")
        if not normalized:
            continue
        if key == normalized or key.startswith(normalized + "/"):
            if len(normalized) > len(best):
                best = normalized
    if not best:
        best = key.split("/", 1)[0]
    return f"/{best}/"


def load_manifest(path: Path) -> dict[str, Any]:
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return {}
    return data if isinstance(data, dict) else {}


def _s3_client(cfg: Config):
    import boto3
    from botocore.config import Config as BotoConfig

    return boto3.client(
        "s3",
        endpoint_url=cfg.r2_endpoint,
        aws_access_key_id=cfg.r2_access_key_id,
        aws_secret_access_key=cfg.r2_secret_access_key,
        region_name="auto",
        config=BotoConfig(signature_version="s3v4", retries={"max_attempts": 3}),
    )


def _put(client, cfg: Config, root: Path, key: str) -> None:
    path = root / key
    data = path.read_bytes()
    extra: dict[str, Any] = {
        "Bucket": cfg.r2_bucket,
        "Key": key,
        "Body": data,
        "ContentType": content_type(key),
        "CacheControl": cache_control(key),
    }
    if should_gzip(key):
        extra["Body"] = gzip.compress(data, compresslevel=5, mtime=0)
        extra["ContentEncoding"] = "gzip"
        extra["ContentType"] = content_type(key)
    client.put_object(**extra)


def _delete(client, cfg: Config, keys: list[str]) -> int:
    deleted = 0
    for start in range(0, len(keys), DELETE_BATCH):
        batch = keys[start : start + DELETE_BATCH]
        client.delete_objects(
            Bucket=cfg.r2_bucket,
            Delete={"Objects": [{"Key": key} for key in batch], "Quiet": True},
        )
        deleted += len(batch)
    return deleted


def _purge(cfg: Config, prefixes: list[str]) -> int:
    if not prefixes:
        return 0
    if not (cfg.cf_zone_id and cfg.cf_api_token):
        log.warning("purge omitido: falta CF_ZONE_ID o CF_API_TOKEN")
        return 0
    base = cfg.r2_public_url.rstrip("/")
    if not base:
        log.warning("purge omitido: falta R2_PUBLIC_URL/HTTP_DOWNLOAD_URL")
        return 0
    urls = [f"{base}{prefix}" for prefix in prefixes]
    purged = 0
    for start in range(0, len(urls), PURGE_BATCH):
        batch = urls[start : start + PURGE_BATCH]
        body = json.dumps({"prefixes": batch}).encode("utf-8")
        request = urllib.request.Request(
            f"{CF_API}/zones/{cfg.cf_zone_id}/purge_cache",
            data=body,
            method="POST",
        )
        request.add_header("Authorization", f"Bearer {cfg.cf_api_token}")
        request.add_header("Content-Type", "application/json")
        try:
            with urllib.request.urlopen(request, timeout=30) as response:
                response.read()
        except urllib.error.HTTPError as exc:
            detail = exc.read().decode("utf-8", "replace")[:300]
            raise RuntimeError(f"purge {exc.code}: {detail}") from exc
        except urllib.error.URLError as exc:
            raise RuntimeError(f"purge unreachable: {exc.reason}") from exc
        purged += len(batch)
    return purged


def _current_tag(cfg: Config) -> str:
    try:
        return str(util.read_json(cfg.current_path, {}) or {}).get("tag", "")
    except Exception:  # pragma: no cover - defensivo
        return ""


def sync(cfg: Config, resources: Iterable[str] | None = None) -> SyncResult:
    if not cfg.r2_configured:
        return SyncResult(False, error="R2 no configurado")
    root = cfg.http_client_files
    if not root.is_dir():
        return SyncResult(False, error=f"falta {root}")

    manifest = load_manifest(cfg.r2_manifest_path)
    plan = plan_sync(root, manifest, resources)
    total = len(plan["files"])
    if total == 0:
        return SyncResult(False, error="http-client-files vacío")

    changed = plan["added"] + plan["modified"]
    if not changed and not plan["deleted"] and manifest.get("files"):
        log.info("r2: sin cambios (%s files)", total)
        return SyncResult(True, manifest_files=total)

    client = _s3_client(cfg)
    try:
        if changed:
            with ThreadPoolExecutor(max_workers=UPLOAD_WORKERS) as pool:
                futures = [pool.submit(_put, client, cfg, root, key) for key in changed]
                for future in futures:
                    future.result()
        deleted = _delete(client, cfg, plan["deleted"])
        purged = _purge(cfg, plan["prefixes"])
    except Exception as exc:  # noqa: BLE001 - se reporta como error de sync
        return SyncResult(False, error=f"sync: {exc}")

    util.atomic_write_json(
        cfg.r2_manifest_path,
        {
            "version": 1,
            "generated_at": util.utc_now(),
            "tag": _current_tag(cfg),
            "files": plan["files"],
        },
    )
    log.info(
        "r2: %s subidos, %s borrados, %s prefijos purgados",
        len(changed),
        deleted,
        purged,
    )
    return SyncResult(
        True,
        uploaded=len(changed),
        deleted=deleted,
        purged=purged,
        manifest_files=total,
    )