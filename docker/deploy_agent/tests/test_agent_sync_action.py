from __future__ import annotations

import unittest
from types import SimpleNamespace
from unittest import mock

from deploy_agent import agent, r2
from deploy_agent.util import DeployError


class _Store:
    def __init__(self) -> None:
        self.calls: list[tuple[str, str, dict]] = []

    def status(self) -> dict:
        return {}

    def state(self) -> dict:
        return {"tag": "v1"}

    def write_status(self, phase: str, message: str, **kwargs) -> None:
        self.calls.append((phase, message, kwargs))


class _Stub:
    pass


def _stub(configured: bool = True) -> _Stub:
    stub = _Stub()
    stub.store = _Store()
    stub.cfg = SimpleNamespace(r2_configured=configured)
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


if __name__ == "__main__":
    unittest.main()