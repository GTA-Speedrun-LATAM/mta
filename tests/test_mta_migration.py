import unittest
from pathlib import Path


class MigrationTests(unittest.TestCase):
    ROOT = Path(__file__).resolve().parents[1]

    def read(self, rel: str) -> str:
        return (self.ROOT / rel).read_text(encoding="utf-8", errors="ignore")

    def test_engine_is_pinned_mta_17(self):
        self.assertEqual(self.read("docker/engine/repo").strip(), "https://github.com/multitheftauto/mtasa-blue.git")
        self.assertEqual(self.read("docker/engine/ref").strip(), "5acf8adc84eaa717f28d234d325b09bc1c7d900a")
        self.assertEqual(self.read("docker/engine/build").strip(), "27003")
        dockerfile = self.read("docker/Dockerfile")
        for banned in ("Dryxio", "SAO_", "san-andreas-online", "MTASA_SKIP_VERSION_CHECKS"):
            self.assertNotIn(banned, dockerfile)
        self.assertIn("VERSION_TYPE_UNTESTED", dockerfile)
        self.assertEqual(self.read("docker/engine/net-sha256").strip(), "f346b161456c7f689a36232001046a43b7d7b930dfcd96777e184af044fa889e")
        workflow = self.read(".github/workflows/docker.yml")
        self.assertNotIn("SAO_", workflow)
        for pinned in ("MTA_BUILD_REF", "MTA_BUILD_NUMBER", "MTA_NET_SHA256"):
            self.assertIn(pinned + "=${{ env." + pinned + " }}", workflow)
