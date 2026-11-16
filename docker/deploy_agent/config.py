from __future__ import annotations

import os
from dataclasses import dataclass
from pathlib import Path

DEFAULT_REPO = "GTA-Speedrun-LATAM/speedrunlatam"
DEFAULT_RELEASE_BASE = "https://github.com"
DEFAULT_READY_PATTERN = "Server started and is ready to accept connections!"
TOKEN_FILE_NAME = "github.token"


def env_bool(name: str, default: bool) -> bool:
    value = os.environ.get(name)
    if value is None or value == "":
        return default
    return value.strip().lower() in {"1", "true", "yes", "on"}


def env_int(name: str, default: int) -> int:
    value = os.environ.get(name)
    if value is None or value == "":
        return default
    try:
        return int(value)
    except ValueError:
        return default


def env_float(name: str, default: float) -> float:
    value = os.environ.get(name)
    if value is None or value == "":
        return default
    try:
        return float(value)
    except ValueError:
        return default


@dataclass(frozen=True)
class Config:
    target: Path
    state_dir: Path
    logs_dir: Path

    repo: str
    release_base_url: str
    github_token: str
    token_file: Path

    enabled: bool
    dry_run: bool
    backup_keep: int
    max_asset_mb: int
    max_files: int
    max_unpacked_mb: int

    poll_interval: float
    ready_timeout: int
    verify_timeout: int
    reload_timeout: int
    r2_warm: bool
    r2_warm_concurrency: int
    r2_warm_timeout: int
    ready_pattern: str

    mta_http_url: str
    bot_user: str
    bot_password: str
    mta_http_timeout: int

    download_backend: str
    download_url: str
    r2_public_url: str
    r2_account_id: str
    r2_bucket: str
    r2_access_key_id: str
    r2_secret_access_key: str
    r2_endpoint: str
    cf_zone_id: str
    cf_api_token: str

    r2_manifest_path: Path
    http_client_files: Path

    logfile: Path
    request_path: Path
    status_path: Path
    state_path: Path
    current_path: Path
    installed_path: Path
    version_path: Path
    download_dir: Path
    staging_dir: Path
    backups_dir: Path

    @classmethod
    def from_env(cls) -> "Config":
        target = Path(os.environ.get("DEPLOY_TARGET", "/home/container")).resolve()
        state_dir = target / ".deploy"
        logs_dir = target / "logs"
        r2_account_id = os.environ.get("R2_ACCOUNT_ID", "").strip()
        r2_endpoint = os.environ.get("R2_ENDPOINT", "").strip()
        if not r2_endpoint and r2_account_id:
            r2_endpoint = f"https://{r2_account_id}.r2.cloudflarestorage.com"
        download_url = os.environ.get("HTTP_DOWNLOAD_URL", "").strip().rstrip("/")
        r2_public_url = (
            os.environ.get("R2_PUBLIC_URL", "").strip().rstrip("/") or download_url
        )
        return cls(
            target=target,
            state_dir=state_dir,
            logs_dir=logs_dir,
            repo=os.environ.get("DEPLOY_ALLOWED_REPO", DEFAULT_REPO).strip(),
            release_base_url=os.environ.get(
                "DEPLOY_RELEASE_BASE_URL", DEFAULT_RELEASE_BASE
            ).rstrip("/"),
            github_token=os.environ.get("GITHUB_TOKEN", "").strip(),
            token_file=state_dir / TOKEN_FILE_NAME,
            enabled=env_bool("DEPLOY_AGENT", True),
            dry_run=env_bool("DEPLOY_DRY_RUN", False),
            backup_keep=env_int("DEPLOY_BACKUP_KEEP", 3),
            max_asset_mb=env_int("DEPLOY_MAX_ASSET_MB", 160),
            max_files=env_int("DEPLOY_MAX_FILES", 30000),
            max_unpacked_mb=env_int("DEPLOY_MAX_UNPACKED_MB", 512),
            poll_interval=env_float("DEPLOY_POLL_INTERVAL", 2.0),
            ready_timeout=env_int("DEPLOY_READY_TIMEOUT", 300),
            verify_timeout=env_int("DEPLOY_VERIFY_TIMEOUT", 120),
            reload_timeout=env_int("DEPLOY_RELOAD_TIMEOUT", 300),
            r2_warm=env_bool("R2_WARM", True),
            r2_warm_concurrency=env_int("R2_WARM_CONCURRENCY", 8),
            r2_warm_timeout=env_int("R2_WARM_TIMEOUT", 300),
            ready_pattern=os.environ.get("DEPLOY_READY_PATTERN", DEFAULT_READY_PATTERN),
            mta_http_url=os.environ.get(
                "DEPLOY_BOT_URL", "http://127.0.0.1:22007"
            ).rstrip("/"),
            bot_user=os.environ.get("DEPLOY_BOT_USER", "deploy_bot").strip(),
            bot_password=os.environ.get("DEPLOY_BOT_PASSWORD", "").strip(),
            mta_http_timeout=env_int("DEPLOY_BOT_TIMEOUT", 10),
            download_backend=(
                os.environ.get("DOWNLOAD_BACKEND", "nginx").strip().lower() or "nginx"
            ),
            download_url=download_url,
            r2_public_url=r2_public_url,
            r2_account_id=r2_account_id,
            r2_bucket=os.environ.get("R2_BUCKET", "").strip(),
            r2_access_key_id=os.environ.get("R2_ACCESS_KEY_ID", "").strip(),
            r2_secret_access_key=os.environ.get("R2_SECRET_ACCESS_KEY", "").strip(),
            r2_endpoint=r2_endpoint,
            cf_zone_id=os.environ.get("CF_ZONE_ID", "").strip(),
            cf_api_token=os.environ.get("CF_API_TOKEN", "").strip(),
            r2_manifest_path=state_dir / "r2-manifest.json",
            http_client_files=(
                target / "mods/deathmatch/resource-cache/http-client-files"
            ),
            logfile=logs_dir / "update-agent.log",
            request_path=state_dir / "request.json",
            status_path=state_dir / "status.json",
            state_path=state_dir / "state.json",
            current_path=state_dir / "current.json",
            installed_path=state_dir / "installed.json",
            version_path=target / "version.json",
            download_dir=state_dir / "download",
            staging_dir=state_dir / "staging",
            backups_dir=state_dir / "backups",
        )

    def ensure_dirs(self) -> None:
        for directory in (
            self.state_dir,
            self.logs_dir,
            self.download_dir,
            self.staging_dir,
            self.backups_dir,
        ):
            directory.mkdir(parents=True, exist_ok=True)

    @property
    def r2_configured(self) -> bool:
        return bool(
            self.r2_endpoint
            and self.r2_bucket
            and self.r2_access_key_id
            and self.r2_secret_access_key
        )

    @property
    def r2_enabled(self) -> bool:
        return self.download_backend == "r2" and self.r2_configured

    def current_token(self) -> str:
        """Token vigente para descargar assets del release.

        Prioridad: la variable de entorno GITHUB_TOKEN; si no, el archivo
        .deploy/github.token del volumen (mantenido por sl-cred-sync.sh en el
        homelab). El archivo se relee en cada llamada para poder rotar el
        token sin reiniciar el agente ni el server.
        """
        if self.github_token:
            return self.github_token
        try:
            return self.token_file.read_text(encoding="utf-8").strip()
        except OSError:
            return ""

    @property
    def server_log(self) -> Path:
        # MTA runs from mods/deathmatch, so <logfile>logs/server.log</logfile>
        # resolves there. The container-level logs/ directory is for the agent,
        # nginx and the ghosts API.
        return self.target / "mods/deathmatch/logs/server.log"

    @property
    def sync_excludes(self) -> Path:
        override = os.environ.get("DEPLOY_SYNC_EXCLUDES")
        return Path(override) if override else Path("/opt/sync-excludes.txt")
