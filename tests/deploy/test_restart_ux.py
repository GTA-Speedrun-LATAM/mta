from __future__ import annotations

import json
import unittest

from . import DeployTestCase
from .test_deploy import FakeApi, options
from deploy import Deployer, announcement
from deploy_agent import resources

RACE = "mods/deathmatch/resources/[gamemodes]/[race]/race"


class AnnouncementTests(unittest.TestCase):
    def test_hot_says_it_stays_online(self):
        text = announcement({"requires_process_restart": False, "resources": {}}, {"tag": "v1.2.0"}, 30)
        self.assertEqual(text, "[deploy] v1.2.0: actualizacion en 30s sin reinicio, el server sigue online.")

    def test_hot_with_gamemode_warns_about_the_race(self):
        plan = {"resources": {"gamemodes": ["race"], "restart": ["race"]}}
        self.assertTrue(announcement(plan, {"tag": "v1.2.0"}, 20).endswith("La carrera actual se reinicia."))

    def test_restart_says_why(self):
        cases = [
            ({"reasons": ["non-resource path changed: mods/deathmatch/speedrun.conf.template"]}, {},
             "cambia la configuracion del server"),
            ({"reasons": ["protected resources changed: admin"]}, {}, "cambian recursos base"),
            ({"reasons": ["manifest requires a process restart (restart)"]}, {"docker_changed": True},
             "se actualiza la imagen del server"),
            ({"mode": "full", "reasons": ["manifest requests a full update"]}, {}, "es una actualizacion completa"),
            ({"reasons": ["non-resource path deleted: mods/x", "protected resources changed: admin"]}, {},
             "cambian recursos base y cambia la configuracion del server"),
            ({"reasons": []}, {}, "la actualizacion lo requiere"),
        ]
        for plan, manifest, why in cases:
            with self.subTest(why=why):
                text = announcement({"requires_process_restart": True, **plan}, {"tag": "v1.2.0", **manifest}, 30)
                self.assertEqual(
                    text, f"[deploy] v1.2.0: el server se reinicia en 30s porque {why}. Vuelve a entrar en un minuto.")
                self.assertTrue(text.isascii())


class ImageChangeForcesRestartTests(DeployTestCase):
    def test_image_current_docker_change_restarts_so_wings_pulls(self):
        plan = {"mode": "restart", "requires_process_restart": True, "commands_before_apply": [],
                "commands_after_apply": [], "resources": {}}
        manifest = {"tag": "v1.1.0", "mode": "recreate", "docker_changed": True,
                    "requires_process_restart": False, "requires_container_recreate": True}
        api = FakeApi(plan, restart=True)
        self.assertEqual(Deployer(api, manifest, options(allow_image_current=True)).deploy(), 0)
        staged = json.loads(api.files["/.deploy/download/update.json"])
        self.assertEqual((staged["mode"], staged["requires_process_restart"]), ("restart", True))
        self.assertEqual(api.power_signals, ["restart"])


class EditorFilesTests(DeployTestCase):
    def _plan(self, path):
        manifest = {"mode": "hot", "changes": {"modified": [path], "added": [], "deleted": []}}
        return resources.delta_plan(manifest, self.root / "current", self.root / "staging")

    def test_editor_files_do_not_restart_production(self):
        for name in ("editor.conf", "editor_acl.xml"):
            self.assertFalse(self._plan(f"mods/deathmatch/{name}")["requires_process_restart"], name)

    def test_server_config_still_restarts(self):
        self.assertTrue(self._plan("mods/deathmatch/speedrun.conf.template")["requires_process_restart"])
