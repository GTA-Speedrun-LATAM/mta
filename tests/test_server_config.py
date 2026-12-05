import json
import os
import subprocess
import tempfile
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULTS = {
    "SERVER_PASSWORD": "",
    "SERVER_DESCRIPTION": "MTA Speedrun LATAM 2: Ahora es personal.",
    "SERVER_LANGUAGES": "es",
    "SERVER_TAGS": "racing,fun,speedrun,latam",
    "SERVER_WEBSITE": "",
    "SERVER_DISCORD": "",
    "SERVER_MIN_CLIENT": "",
    "SERVER_RECOMMENDED_CLIENT": "",
    "SERVER_ASE": "1",
    "SERVER_VOICE": "0",
    "HTTP_DOS_EXCLUDE": "127.0.0.1",
    "DISCORD_APP_ID": "",
    "PUBLIC_HOST": "",
}
NODES = {
    "SERVER_PASSWORD": "password",
    "SERVER_MIN_CLIENT": "minclientversion",
    "SERVER_RECOMMENDED_CLIENT": "recommendedclientversion",
    "SERVER_ASE": "ase",
    "SERVER_VOICE": "voice",
    "HTTP_DOS_EXCLUDE": "http_dos_exclude",
    "DISCORD_APP_ID": "discord_app_id",
    "PUBLIC_HOST": "public_host",
}
RULES = {
    "SERVER_DESCRIPTION": "description",
    "SERVER_LANGUAGES": "languages",
    "SERVER_TAGS": "tags",
    "SERVER_WEBSITE": "website_url",
    "SERVER_DISCORD": "social_url_1",
}


def generate(env):
    """Corre el bloque del entrypoint que genera mtaserver.conf."""
    script = (ROOT / "docker/entrypoint.sh").read_text()
    start = script.index("# Generate mtaserver.conf")
    end = script.index("# Nginx serves only resource downloads")
    with tempfile.TemporaryDirectory() as tmp:
        deathmatch = Path(tmp) / "mods/deathmatch"
        deathmatch.mkdir(parents=True)
        template = ROOT / "server/mods/deathmatch/speedrun.conf.template"
        (deathmatch / template.name).write_bytes(template.read_bytes())
        block = "set -u\n" + script[start:end].replace("/home/container", tmp)
        subprocess.run(["bash", "-c", block], env={"PATH": os.environ["PATH"], **env}, check=True)
        return ET.parse(deathmatch / "mtaserver.conf").getroot()


def values(config):
    found = {key: (config.findtext(node) or "").strip() for key, node in NODES.items()}
    for key, rule in RULES.items():
        found[key] = config.find(f"rule[@name='{rule}']").get("value")
    return found


class ServerConfigTests(unittest.TestCase):
    def test_egg_public_host_rules(self):
        egg = json.loads((ROOT / "pterodactyl/egg-speedrun-latam.json").read_text())
        found = [v for v in egg["variables"] if v["env_variable"] == "PUBLIC_HOST"]
        self.assertEqual([(v["default_value"], v["rules"]) for v in found], [("", "nullable|string|max:261")])

    def test_defaults(self):
        self.assertEqual(values(generate({})), DEFAULTS)

    def test_empty_panel_values_use_defaults(self):
        self.assertEqual(values(generate({key: "" for key in DEFAULTS})), DEFAULTS)

    def test_special_characters_are_not_expanded(self):
        text = 'a "b" <c> & {{SERVER_PASSWORD}}'
        found = values(generate({"SERVER_DESCRIPTION": text, "SERVER_PASSWORD": "secreto"}))
        self.assertEqual(found["SERVER_DESCRIPTION"], text)
        self.assertEqual(found["SERVER_PASSWORD"], "secreto")

    def test_every_variable_reaches_the_config(self):
        env = {key: f"x-{index}" for index, key in enumerate(DEFAULTS)}
        self.assertEqual(values(generate(env)), env)

    def test_egg_and_compose_offer_them(self):
        egg = json.loads((ROOT / "pterodactyl/egg-speedrun-latam.json").read_text())
        offered = {v["env_variable"]: v["default_value"] for v in egg["variables"]}
        compose = (ROOT / "compose.yaml").read_text()
        for key, default in DEFAULTS.items():
            self.assertEqual(offered.get(key), default, key)
            self.assertIn(f"{key}: ${{{key}:-}}", compose)
