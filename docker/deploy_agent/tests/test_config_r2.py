from __future__ import annotations

import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from deploy_agent.config import Config


class R2ConfigTests(unittest.TestCase):
    def _config(self, **env: str) -> Config:
        target = tempfile.TemporaryDirectory()
        self.addCleanup(target.cleanup)
        values = {"DEPLOY_TARGET": target.name}
        values.update(env)
        clean = {
            key: value
            for key, value in os.environ.items()
            if not key.startswith(("R2_", "CF_", "DOWNLOAD_", "HTTP_DOWNLOAD"))
        }
        clean.update(values)
        with mock.patch.dict(os.environ, clean, clear=True):
            return Config.from_env()

    def test_endpoint_derived_from_account(self) -> None:
        cfg = self._config(R2_ACCOUNT_ID="abc123")
        self.assertEqual(cfg.r2_endpoint, "https://abc123.r2.cloudflarestorage.com")

    def test_explicit_endpoint_wins(self) -> None:
        cfg = self._config(R2_ACCOUNT_ID="abc123", R2_ENDPOINT="https://x.test")
        self.assertEqual(cfg.r2_endpoint, "https://x.test")

    def test_download_url_trailing_slash_removed(self) -> None:
        cfg = self._config(HTTP_DOWNLOAD_URL="https://host/")
        self.assertEqual(cfg.download_url, "https://host")
        self.assertEqual(cfg.r2_public_url, "https://host")

    def test_r2_public_url_overrides_download_url(self) -> None:
        cfg = self._config(
            HTTP_DOWNLOAD_URL="http://downloads.example/",
            R2_PUBLIC_URL="https://files.example/",
        )
        self.assertEqual(cfg.download_url, "http://downloads.example")
        self.assertEqual(cfg.r2_public_url, "https://files.example")

    def test_default_backend_is_nginx(self) -> None:
        cfg = self._config()
        self.assertEqual(cfg.download_backend, "nginx")
        self.assertFalse(cfg.r2_enabled)
        self.assertTrue(cfg.r2_warm)
        self.assertEqual(cfg.r2_warm_concurrency, 8)
        self.assertEqual(cfg.r2_warm_timeout, 300)

    def test_warm_can_be_disabled(self) -> None:
        cfg = self._config(R2_WARM="0")
        self.assertFalse(cfg.r2_warm)

    def test_r2_enabled_requires_backend_and_creds(self) -> None:
        creds = {
            "R2_ACCOUNT_ID": "abc",
            "R2_ACCESS_KEY_ID": "id",
            "R2_SECRET_ACCESS_KEY": "secret",
            "R2_BUCKET": "bucket",
        }
        cfg = self._config(DOWNLOAD_BACKEND="r2", **creds)
        self.assertTrue(cfg.r2_enabled)
        self.assertEqual(
            cfg.r2_manifest_path, cfg.state_dir / "r2-manifest.json"
        )

        cfg_nginx = self._config(**creds)
        self.assertFalse(cfg_nginx.r2_enabled)
        self.assertTrue(cfg_nginx.r2_configured)

    def test_missing_secret_disables_r2(self) -> None:
        cfg = self._config(
            DOWNLOAD_BACKEND="r2",
            R2_ACCOUNT_ID="abc",
            R2_ACCESS_KEY_ID="id",
            R2_SECRET_ACCESS_KEY="",
        )
        self.assertFalse(cfg.r2_enabled)


if __name__ == "__main__":
    unittest.main()