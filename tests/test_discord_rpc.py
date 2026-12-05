import shutil
import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEATHMATCH = ROOT / "server/mods/deathmatch"
RPC = DEATHMATCH / "resources/[gameplay]/discord_rpc"

CASES = [
    ('Rpc.truncate(("é"):rep(130), 128)', '("é"):rep(128)'),
    ('Rpc.truncate("corto", 128)', '"corto"'),
    ('Rpc.stripColors("#f3ae0bezekah")', '"ezekah"'),
    ('Rpc.formatTime(112310)', '"01:52.310"'),
    ('Rpc.detailsText("R", "Estacion Los Garcas")', '"[R] Estacion Los Garcas"'),
    ('Rpc.detailsText("", "X")', '"X"'),
    ('Rpc.detailsText(false, "X")', '"X"'),
    ('Rpc.stateText{waiting=true}', '"Esperando"'),
    ('Rpc.stateText{spectating=true, cp=3, total=9}', '"Espectando"'),
    ('Rpc.stateText{cp=7, total=15}', '"Corriendo · CP 7/15"'),
    ('Rpc.stateText{cp=0, total=0}', '"Corriendo"'),
    ('Rpc.stateText{finishedRank=2, finishedTime=112310, spectating=true}', '"Terminó #2 · 01:52.310"'),
    ('Rpc.recordText("#ff0000terkz", 112310)', '"Récord: 01:52.310 de terkz"'),
    ('Rpc.recordText(nil)', '"Sin récord todavía, estrénalo"'),
    ('Rpc.recordText(false)', '"Speedrun LATAM"'),
    ('Rpc.joinUrl("ejemplo.test", 22003)', '"mtasa://ejemplo.test:22003"'),
    ('Rpc.joinUrl("mtasa://ejemplo.test:1234/", 22003)', '"mtasa://ejemplo.test:1234"'),
    ('Rpc.joinUrl("", 22003)', 'nil'),
    ('Rpc.joinUrl(false, 22003)', 'nil'),
    ('Rpc.webUrl("discord.gg/abc")', '"https://discord.gg/abc"'),
    ('Rpc.webUrl("https://x.test/a")', '"https://x.test/a"'),
    ('Rpc.webUrl("http://x.test")', '"https://x.test"'),
    ('Rpc.webUrl("")', 'nil'),
    ('Rpc.webUrl(false)', 'nil'),
    ('Rpc.delayUntilSend(nil, 1000)', '0'),
    ('Rpc.delayUntilSend(1000, 3000)', '3000'),
    ('Rpc.delayUntilSend(1000, 9000)', '0'),
]


@unittest.skipUnless(shutil.which("lua5.1"), "requiere lua5.1")
class FormatTests(unittest.TestCase):
    def test_cases(self):
        script = f'dofile([==[{RPC / "format.lua"}]==])\n' + "".join(
            f'do local got, want = {call}, {want}; if got ~= want then print([==[{call}]==] .. " -> " .. tostring(got)) end end\n'
            for call, want in CASES
        )
        done = subprocess.run(["lua5.1", "-"], input=script, capture_output=True, text=True)
        self.assertEqual((done.returncode, done.stdout, done.stderr), (0, "", ""))
