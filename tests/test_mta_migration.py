import json
import subprocess
import unittest
from pathlib import Path


class MigrationTests(unittest.TestCase):
    ROOT = Path(__file__).resolve().parents[1]

    def read(self, rel: str) -> str:
        return (self.ROOT / rel).read_text(encoding="utf-8", errors="ignore")

    ENGINES = {
        "1.6": ("a5cc07d71da0f5076a05ae56fa142683b3f55329", "24159",
                "c2b39b5b9e1a7df6fdf31863bf76d0c1fe2e385f4d88010fae9920b78659b9c3",
                "https://mirror-cdn.multitheftauto.com/bdata/1.6/net_64.so", "VERSION_TYPE_RELEASE", "16"),
        "1.7": ("5acf8adc84eaa717f28d234d325b09bc1c7d900a", "27003",
                "f346b161456c7f689a36232001046a43b7d7b930dfcd96777e184af044fa889e",
                "https://mirror-cdn.multitheftauto.com/bdata/net_64.so", "VERSION_TYPE_UNTESTED", "17"),
    }

    def test_both_engines_are_pinned(self):
        self.assertEqual(self.read("docker/engine/repo").strip(), "https://github.com/multitheftauto/mtasa-blue.git")
        for version, (ref, build, sha, url, kind, _) in self.ENGINES.items():
            base = f"docker/engine/{version}/"
            for name, value in (("ref", ref), ("build", build), ("net-sha256", sha),
                                ("net-url", url), ("version-type", kind)):
                self.assertEqual(self.read(base + name).strip(), value, base + name)
        self.assertTrue((self.ROOT / "docker/engine/1.7/patches/0002-resource-include-static-definitions.patch").exists())

    def test_dockerfile_builds_either_version(self):
        dockerfile = self.read("docker/Dockerfile")
        for banned in ("Dryxio", "SAO_", "san-andreas-online", "MTASA_SKIP_VERSION_CHECKS"):
            self.assertNotIn(banned, dockerfile)
        self.assertIn("ARG MTA_VERSION=1.6", dockerfile)
        self.assertIn("FROM build-${MTA_VERSION} AS engine", dockerfile)
        # el volumen se refresca aunque solo cambien parches o tipo de version
        self.assertIn("sha256sum Bin/server/x64/deathmatch.so", dockerfile)

    def test_workflow_builds_only_the_current_version(self):
        self.assertEqual(self.read("docker/engine/current").strip(), "1.7")
        workflow = self.read(".github/workflows/docker.yml")
        self.assertNotIn("SAO_", workflow)
        self.assertNotIn("matrix", workflow)
        self.assertIn("cat docker/engine/current", workflow)
        self.assertIn("branches: ['blue-*']", workflow)
        for version, (ref, build, sha, _, _, short) in self.ENGINES.items():
            for var, value in (("BUILD_REF", ref), ("BUILD_NUMBER", build), ("NET_SHA256", sha)):
                self.assertIn(f"vars.MTA{short}_{var} || '{value}'", workflow)
        for arg in ("MTA_VERSION", "MTA_BUILD_REF", "MTA_BUILD_NUMBER", "MTA_NET_SHA256"):
            self.assertIn(arg + "=${{", workflow)
        self.assertIn("value=latest,enable=${{ env.VERSION == '1.6' && github.ref == 'refs/heads/blue-1.6' }}", workflow)

    def test_ci_follows_the_new_branches(self):
        tests = self.read(".github/workflows/tests.yml")
        self.assertIn("branches: ['blue-*']", tests)
        self.assertIn("runs-on: ubuntu-latest", tests)
        self.assertNotIn("self-hosted", tests)
        self.assertIn("origin/blue-1.6", self.read(".github/workflows/cd-manual.yml"))
        for rel in (".github/ISSUE_TEMPLATE/config.yml", ".github/ISSUE_TEMPLATE/map_submission.yml",
                    "docs/cd.md", "docs/contributing.md", "docs/deployment.md"):
            self.assertNotRegex(self.read(rel), r"blob/main|`main`|checkout main|a main\b", rel)

    def test_no_private_registry_credentials(self):
        self.assertFalse((self.ROOT / "pterodactyl/sl-cred-sync.sh").exists())
        for rel in ("pterodactyl/README.md", "docs/deployment.md", "docs/development.md"):
            self.assertNotRegex(self.read(rel), r"sl-cred-sync|read:packages|\*\*privados\*\*|es privado", rel)

    def test_local_build_defaults_to_16(self):
        self.assertIn("MTA_VERSION: ${MTA_VERSION:-1.6}", self.read("compose.build.yaml"))

    def test_config_template_survives_the_server(self):
        # MTA oficial borra mtaserver.conf.template despues de leerlo.
        mod = self.ROOT / "server/mods/deathmatch"
        self.assertTrue((mod / "speedrun.conf.template").exists())
        tracked = subprocess.run(["git", "grep", "-l", "mtaserver\\.conf\\.template", "--", ".", ":!tests/test_mta_migration.py"],
                                 cwd=self.ROOT, capture_output=True, text=True).stdout
        self.assertEqual(tracked, "")

    def test_no_sao_resources(self):
        base = self.ROOT / "server/mods/deathmatch/resources"
        for name in ("native-ped-traffic", "native-vehicle-traffic", "native-task-runtime",
                     "native-wanted-police", "story-world-runtime"):
            self.assertFalse((base / "[gameplay]" / name).exists(), name)
        for meta in base.rglob("meta.xml"):
            self.assertNotRegex(meta.read_text(errors="ignore"), r'"#(traffic|wanted)"', str(meta))
        race = base / "[gamemodes]/[race]/race"
        for rel in ("meta.xml", "race_server.lua", "racemap.lua", "edf/race.edf"):
            self.assertNotRegex((race / rel).read_text(errors="ignore"), r"(?i)world_?features|\btraffic\b|\bwanted\b", rel)

    def test_no_neon_config(self):
        for rel in ("server/mods/deathmatch/speedrun.conf.template", "docker/entrypoint.sh",
                    "compose.yaml", ".env.example", "pterodactyl/egg-speedrun-latam.json"):
            self.assertNotRegex(self.read(rel), r"NEON_|<neon_", rel)
        json.loads(self.read("pterodactyl/egg-speedrun-latam.json"))

    def assert_client_side_map(self, name):
        root = self.ROOT / "server/mods/deathmatch/resources/[maps]/[R]" / name
        meta = (root / "meta.xml").read_text()
        self.assertRegex(meta, r'src="shared/objects.lua" type="client"')
        self.assertNotIn("server/main.lua", meta)
        self.assertFalse((root / "server/main.lua").exists())
        client = (root / "client/main.lua").read_text()
        for required in ("engineRequestModel", "createObject", "onClientElementDimensionChange"):
            self.assertIn(required, client)
        for banned in ("custom_models", "engineRestreamModel", "engineLoadVehicleAudioConfig", "triggerServerEvent"):
            self.assertNotIn(banned, client)

    def test_shar_is_client_side(self):
        self.assert_client_side_map("SHARHomer1")

    def test_shrine_is_client_side(self):
        self.assert_client_side_map("ShrineRouteDrift")

    def test_custom_models_is_gone(self):
        base = self.ROOT / "server/mods/deathmatch"
        self.assertFalse((base / "resources/[managers]/custom_models").exists())
        self.assertNotIn("custom_models", (base / "speedrun.conf.template").read_text())
        self.assertFalse((base / "resources/[maps]/[R]/ShrineRouteDrift/audio").exists())
        self.assertFalse((self.ROOT / "scripts/gta-map-import.py").exists())
        self.assertNotIn("gta-map-import", self.read("docs/contributing.md"))

    def test_repo_renamed_and_engine_documented(self):
        files = ["pterodactyl/egg-speedrun-latam.json", "pterodactyl/README.md", "compose.yaml",
                 "compose.build.yaml", ".env.example", "docker/install-server.sh",
                 "docker/deploy_agent/config.py", "scripts/deploy.py", "scripts/build-release.py",
                 "docs/engine.md", "docs/development.md", "docs/deployment.md", "docs/cd.md",
                 "docs/contributing.md", ".github/ISSUE_TEMPLATE/config.yml",
                 ".github/ISSUE_TEMPLATE/map_submission.yml"]
        for rel in files:
            self.assertNotRegex(self.read(rel), r"(?i)(GTA-Speedrun-LATAM|ferecece)/speedrunlatam", rel)
            self.assertNotRegex(self.read(rel), r"San Andreas Online|SA:O|Dryxio|SAO_", rel)
        self.assertNotIn("neon", self.read("server/mods/deathmatch/editor.conf").lower())

    def test_egg_defaults_to_16(self):
        egg = json.loads(self.read("pterodactyl/egg-speedrun-latam.json"))
        images = list(egg["docker_images"].values())
        self.assertEqual(images, ["ghcr.io/gta-speedrun-latam/mta:1.6", "ghcr.io/gta-speedrun-latam/mta:1.7"])
        self.assertEqual(egg["scripts"]["installation"]["container"], images[0])
        self.assertIn("mta:1.6}", self.read("compose.yaml"))
