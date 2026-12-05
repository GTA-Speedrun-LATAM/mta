import re
import unittest
from collections import Counter
from pathlib import Path

RESOURCES = Path(__file__).resolve().parents[1] / "server/mods/deathmatch/resources"
MAPS = RESOURCES / "[maps]"
def read(path):
    return path.read_text(errors="replace")


def map_names():
    return {meta.parent.name for meta in MAPS.rglob("meta.xml")}


class MapPoolTest(unittest.TestCase):
    def test_map_count(self):
        counts = Counter(meta.relative_to(MAPS).parts[0] for meta in MAPS.rglob("meta.xml"))
        self.assertEqual(counts, {"[R]": 53, "[SR]": 34, "[F2F]": 7, "[RANDOM]": 6})

    def test_no_include_points_to_a_missing_resource(self):
        resources = {meta.parent.name for meta in RESOURCES.rglob("meta.xml")}
        missing = [(str(meta.relative_to(RESOURCES)), name)
                   for meta in MAPS.rglob("meta.xml")
                   for name in re.findall(r'<include\s+resource="([^"]+)"', read(meta))
                   if name not in resources]
        self.assertEqual(missing, [])


class RemovedResourcesTest(unittest.TestCase):
    NAMES = ("achievements", "tiki", "stuntbonus", "2048-GUI-Minigame-v3")

    def test_resources_are_gone(self):
        found = [meta.parent.name for meta in RESOURCES.rglob("meta.xml") if meta.parent.name in self.NAMES]
        self.assertEqual(found, [])

    def test_nothing_refers_to_the_achievements_system(self):
        pattern = re.compile(r"exports\.achievements|[\"']achievements[\"'.]|achievements\.db|\"ach_|voteStartedBy")
        leaks = [f"{source.relative_to(RESOURCES)}:{number}"
                 for source in RESOURCES.rglob("*.lua")
                 for number, line in enumerate(read(source).splitlines(), 1)
                 if pattern.search(line)]
        self.assertEqual(leaks, [])


class MapTitlesTest(unittest.TestCase):
    def test_every_map_is_listed_in_the_global_leaderboard(self):
        # globalleaderboards solo toma mapas con gamemodes exactamente "race".
        other = [meta.parent.name for meta in MAPS.rglob("meta.xml")
                 if not re.search(r'<info\b[^>]*?\sgamemodes="race"', read(meta), re.S)]
        self.assertEqual(other, [])

    def test_titles_are_unique(self):
        # Tiempos y ranking identifican cada mapa por su título.
        titles = Counter(re.search(r'<info\b[^>]*?\sname="([^"]*)"', read(meta), re.S)[1].lower()
                         for meta in MAPS.rglob("meta.xml"))
        self.assertEqual([title for title, count in titles.items() if count > 1], [])

    def test_f2f_wood_was_renamed(self):
        meta = MAPS / "[F2F]/FacetoFaceWood/meta.xml"
        self.assertTrue(meta.is_file())
        self.assertIn('name="FacetoFaceWood"', read(meta))
        self.assertIn('<map src="FacetoFaceWood.map"', read(meta))
