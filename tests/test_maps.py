import re
import unittest
from collections import Counter
from pathlib import Path

RESOURCES = Path(__file__).resolve().parents[1] / "server/mods/deathmatch/resources"
MAPS = RESOURCES / "[maps]"
ACHIEVEMENTS = RESOURCES / "[gameplay]/achievements"
# Logros que perdieron su último mapa con la limpieza de mapas de robot.
REMOVED = ("general10", "general23", "sub420Monster", "disco4", "disco5", "disco11", "disco12",
           "drschoolNoCones", "disco17", "ogBMXChallenge", "sssAveh423Nitro",
           "sssAveh406Shortcuts", "withFullGallop", "sssIE10M")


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


class AchievementsTest(unittest.TestCase):
    def test_achievements_without_maps_are_gone(self):
        for source in ACHIEVEMENTS.glob("*.lua"):
            for achievement in REMOVED:
                self.assertNotIn(f'"{achievement}"', read(source), source.name)

    def test_og_racer_maps_all_exist(self):
        line = next(l for l in read(ACHIEVEMENTS / "achievements_list.lua").splitlines()
                    if 'ID = "general9"' in l)
        wanted = re.findall(r'"([^"]+)"', line.split("maps = {")[1])
        self.assertEqual(len(wanted), 23)
        self.assertEqual(set(wanted) - map_names(), set())
