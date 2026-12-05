from __future__ import annotations

import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

from deploy_agent import agent, r2
from deploy_agent.util import DeployError


class _Store:
    def __init__(self, state: dict | None = None) -> None:
        self.calls: list[tuple[str, str, dict]] = []
        self._state = state or {"tag": "v1"}

    def status(self) -> dict:
        return {}

    def state(self) -> dict:
        return self._state

    def write_status(self, phase: str, message: str, **kwargs) -> None:
        self.calls.append((phase, message, kwargs))


def _stub(configured: bool = True):
    stub = agent.Agent.__new__(agent.Agent)
    stub.store = _Store()
    # Carpeta inexistente: la poda del cache no tiene nada que hacer.
    stub.cfg = SimpleNamespace(
        r2_configured=configured, http_client_files=Path("/nonexistent/http-client-files")
    )
    return stub


class SyncActionTests(unittest.TestCase):
    def test_sync_ok_writes_synced(self) -> None:
        stub = _stub()
        with mock.patch.object(
            agent.r2, "sync", return_value=r2.SyncResult(True, uploaded=3)
        ):
            agent.Agent.handle_sync(stub, {"id": "req"})
        phase, _, kwargs = stub.store.calls[-1]
        self.assertEqual(phase, "synced")
        self.assertEqual(kwargs["sync"]["uploaded"], 3)

    def test_sync_failure_raises(self) -> None:
        stub = _stub()
        with mock.patch.object(
            agent.r2, "sync", return_value=r2.SyncResult(False, error="boom")
        ):
            with self.assertRaises(DeployError):
                agent.Agent.handle_sync(stub, {"id": "req"})

    def test_unconfigured_skips_sync(self) -> None:
        stub = _stub(configured=False)
        with mock.patch.object(agent.r2, "sync") as sync_mock:
            agent.Agent.handle_sync(stub, {"id": "req"})
        sync_mock.assert_not_called()
        self.assertEqual(stub.store.calls[-1][0], "synced")


class CacheReadyWaitTests(unittest.TestCase):
    def _stub(
        self,
        plan_resources: dict,
        *,
        states: dict | None = None,
        log_lines: str = "",
        timeout: int = 1,
    ):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        log = Path(tmp.name) / "server.log"
        log.write_text(log_lines, encoding="utf-8")
        state = {
            "tag": "v1",
            "verify_offset": 0,
            "plan": {"resources": plan_resources},
        }
        stub = agent.Agent.__new__(agent.Agent)
        stub.store = _Store(state)
        stub.cfg = SimpleNamespace(
            r2_configured=True,
            server_log=log,
            reload_timeout=timeout,
            http_client_files=Path(tmp.name) / "http-client-files",
        )
        stub.mta = SimpleNamespace(resource_states=lambda: states or {})
        return stub

    def test_waits_for_reload_ack_before_sync(self) -> None:
        stub = self._stub(
            {"reload": ["race"]}, log_lines="reload: Resource 'race' reloaded\n"
        )
        with mock.patch.object(
            agent.r2, "sync", return_value=r2.SyncResult(True)
        ) as sync_mock:
            agent.Agent.handle_sync(stub, {"id": "req"})
        sync_mock.assert_called_once()
        self.assertEqual(stub.store.calls[-1][0], "synced")

    def test_reload_failure_aborts_sync(self) -> None:
        stub = self._stub(
            {"reload": ["race"]},
            log_lines="reload: Resource 'race' is running; stop it first\n",
        )
        with mock.patch.object(agent.r2, "sync") as sync_mock:
            with self.assertRaises(DeployError):
                agent.Agent.handle_sync(stub, {"id": "req"})
        sync_mock.assert_not_called()

    def test_waits_for_added_resource_to_load(self) -> None:
        stub = self._stub({"added": ["newmod"]}, states={"newmod": "loaded"})
        with mock.patch.object(
            agent.r2, "sync", return_value=r2.SyncResult(True)
        ) as sync_mock:
            agent.Agent.handle_sync(stub, {"id": "req"})
        sync_mock.assert_called_once()

    def test_timeout_aborts_sync(self) -> None:
        stub = self._stub({"reload": ["race"]}, timeout=0)
        with mock.patch.object(agent.r2, "sync") as sync_mock:
            with self.assertRaises(DeployError):
                agent.Agent.handle_sync(stub, {"id": "req"})
        sync_mock.assert_not_called()


if __name__ == "__main__":
    unittest.main()