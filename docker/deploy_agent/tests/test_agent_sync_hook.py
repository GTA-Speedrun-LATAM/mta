from __future__ import annotations

import unittest
from types import SimpleNamespace
from unittest import mock

from deploy_agent import agent, r2
from deploy_agent.verify import VerifyResult


class _Store:
    def __init__(self) -> None:
        self.calls: list[tuple[str, str, dict]] = []

    def write_status(self, phase: str, message: str, **kwargs) -> None:
        self.calls.append((phase, message, kwargs))


class _Stub:
    def _cleanup_staging(self) -> None:
        return None


def _stub(r2_configured: bool) -> _Stub:
    stub = _Stub()
    stub.store = _Store()
    stub.cfg = SimpleNamespace(r2_configured=r2_configured, r2_enabled=r2_configured)
    return stub


class SyncHookTests(unittest.TestCase):
    def _run(self, stub: _Stub, result: VerifyResult) -> None:
        state = {"tag": "v1", "plan": {"expected_resources": ["res"]}, "apply": {}}
        with mock.patch.object(agent.backup, "prune", lambda *_: None):
            agent.Agent._finish_verify(stub, "req-1", state, result)

    def test_sync_ok_marks_done(self) -> None:
        stub = _stub(r2_configured=True)
        with mock.patch.object(
            agent.r2, "sync", return_value=r2.SyncResult(True, uploaded=2)
        ) as sync_mock:
            self._run(stub, VerifyResult(found=["res"]))
        sync_mock.assert_called_once()
        phase = stub.store.calls[-1][0]
        self.assertEqual(phase, "done")
        self.assertEqual(stub.store.calls[-1][2]["result"]["sync"]["uploaded"], 2)

    def test_sync_failure_marks_failed(self) -> None:
        stub = _stub(r2_configured=True)
        with mock.patch.object(
            agent.r2, "sync", return_value=r2.SyncResult(False, error="boom")
        ):
            self._run(stub, VerifyResult(found=["res"]))
        phase, _, kwargs = stub.store.calls[-1]
        self.assertEqual(phase, "failed")
        self.assertEqual(kwargs["error"]["code"], "E_SYNC")

    def test_unconfigured_skips_sync(self) -> None:
        stub = _stub(r2_configured=False)
        with mock.patch.object(agent.r2, "sync") as sync_mock:
            self._run(stub, VerifyResult(found=["res"]))
        sync_mock.assert_not_called()
        self.assertEqual(stub.store.calls[-1][0], "done")


if __name__ == "__main__":
    unittest.main()