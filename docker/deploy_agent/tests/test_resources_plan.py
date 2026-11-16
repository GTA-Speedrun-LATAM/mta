from __future__ import annotations

import unittest

from deploy_agent import resources
from deploy_agent.util import DeployError


def _plan(**overrides) -> dict:
    plan = {
        "mode": "hot",
        "commands_before_apply": ["stop a"],
        "commands_after_apply": ["refresh", "reload a"],
        "commands_start": ["start a"],
        "resources": {},
    }
    plan.update(overrides)
    return plan


class ValidatePlanTests(unittest.TestCase):
    def test_accepts_commands_start(self) -> None:
        resources.validate_plan(_plan())

    def test_accepts_old_plan_without_commands_start(self) -> None:
        plan = _plan()
        plan.pop("commands_start")
        resources.validate_plan(plan)

    def test_rejects_non_list_commands_start(self) -> None:
        with self.assertRaises(DeployError):
            resources.validate_plan(_plan(commands_start="start a"))

    def test_rejects_empty_command(self) -> None:
        with self.assertRaises(DeployError):
            resources.validate_plan(_plan(commands_start=[""]))


if __name__ == "__main__":
    unittest.main()