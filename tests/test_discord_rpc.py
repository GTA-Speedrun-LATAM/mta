import re
import shutil
import subprocess
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEATHMATCH = ROOT / "server/mods/deathmatch"
RPC = DEATHMATCH / "resources/[gameplay]/discord_rpc"

CASES = [
    # MTA mide los limites en bytes.
    ('Rpc.truncate(("é"):rep(130), 128)', '("é"):rep(64)'),
    ('Rpc.truncate("a" .. ("é"):rep(64), 128)', '"a" .. ("é"):rep(63)'),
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


TOPTIMES = DEATHMATCH / "resources/[gamemodes]/[race]/[addons]/race_toptimes"
HARNESS = ROOT / "tests/discord_rpc_harness.lua"

CLIENT = r"""
dofile(DIR .. "/modes/race_client.lua")
dofile(DIR .. "/modes/editor_client.lua")
dofile(DIR .. "/client.lua")
fire("onClientResourceStart", resourceRoot)
check("pide datos", sent[1].name, "discordRpc:request")
local data = { mode = "race", appId = "1", joinUrl = false, discordUrl = "https://discord.gg/x", mapName = "Mapa",
    racetype = "R", mapKey = 1, recordName = "#ff0000terkz", recordTime = 112310, players = 5, maxPlayers = 32, checkpoints = 2 }
elementData.me = { ["race.checkpoint"] = 1 }
fire("discordRpc:data", resourceRoot, data)
advance(50)
check("detalle", called("setDiscordRichPresenceDetails")[1][2], "[R] Mapa")
check("estado", called("setDiscordRichPresenceState")[1][2], "Corriendo · CP 0/2")
check("hover", called("setDiscordRichPresenceAsset")[1][3], "Récord: 01:52.310 de terkz")
check("un boton", #called("setDiscordRichPresenceButton"), 1)
check("primera posicion", called("setDiscordRichPresenceButton")[1][2], 1)
check("texto boton", called("setDiscordRichPresenceButton")[1][3], "Discord de la comunidad")
check("contador", called("setDiscordRichPresenceStartTime")[1][2], 1)
elementData.me["race.checkpoint"] = 2
fire("onClientElementDataChange", localPlayer, "race.checkpoint")
advance(1000)
check("agrupa", #called("setDiscordRichPresenceState"), 1)
elementData.me["race.checkpoint"] = 3
fire("onClientElementDataChange", localPlayer, "race.checkpoint")
advance(4000)
check("ultimo estado", called("setDiscordRichPresenceState")[2][2], "Corriendo · CP 2/2")
check("contador una vez por mapa", #called("setDiscordRichPresenceStartTime"), 1)
fire("discordRpc:finished", resourceRoot, 2, 112310)
advance(5000)
check("final", called("setDiscordRichPresenceState")[3][2], "Terminó #2 · 01:52.310")
-- MTA entrega una tabla nueva en cada evento.
local copy = {} for k, v in pairs(data) do copy[k] = v end data = copy
data.mapKey = 2
fire("discordRpc:data", resourceRoot, data)
advance(5000)
check("mapa nuevo borra final", called("setDiscordRichPresenceState")[4][2], "Corriendo · CP 2/2")
check("mapa nuevo reinicia contador", #called("setDiscordRichPresenceStartTime"), 2)
fire("onClientResourceStop", resourceRoot)
check("limpia", #called("resetDiscordRichPresenceData"), 1)
"""

CLIENT_SILENT = r"""
%s
dofile(DIR .. "/modes/race_client.lua")
dofile(DIR .. "/modes/editor_client.lua")
dofile(DIR .. "/client.lua")
fire("onClientResourceStart", resourceRoot)
fire("discordRpc:data", resourceRoot, { mode = "race", appId = %s, mapKey = 1, players = 1, maxPlayers = 2 })
advance(10000)
check("no dibuja", #called("setDiscordRichPresenceDetails"), 0)
"""

SERVER = r"""
local race = { info = { mapInfo = { name = "Mapa", resname = "mapa", checkpointTotal = 7 } } }
local running = { race = true, race_toptimes = false }
function getResourceFromName(n) return n end
function getResourceState(r) return running[r] and "running" or "loaded" end
function getResourceRootElement(r) return r .. "Root" end
elementData.raceRoot = race
function getResourceInfo() return "R" end
function getServerConfigSetting(n) return ({ discord_app_id = "1", public_host = "ejemplo.test" })[n] or false end
function getRuleValue() return "discord.gg/x" end
function getServerPort() return 22003 end
function getMaxPlayers() return 32 end
function getPlayerName() return "ana" end
local top = false
exports = { race_toptimes = { getMapRecord = function() if top then return "bo", 5000 end return false end } }
dofile(DIR .. "/modes/race_server.lua")
dofile(DIR .. "/modes/editor_server.lua")
dofile(DIR .. "/server.lua")
client = "me"; fire("discordRpc:request", resourceRoot)
local d = sent[#sent].args[1]
check("solo a quien pide", sent[#sent].to, "me")
check("mapa a mitad", d.mapName, "Mapa")
check("total de race", d.checkpoints, 7)
check("union", d.joinUrl, "mtasa://ejemplo.test:22003")
check("discord", d.discordUrl, "https://discord.gg/x")
check("sin toptimes", d.recordName, false)
running.race_toptimes = true
fire("discordRpc:request", resourceRoot)
check("sin record", sent[#sent].args[1].recordName, nil)
top = true
local key = d.mapKey
fire("onMapStarting", root); advance(1000)
d = sent[#sent].args[1]
check("record", d.recordName, "bo")
check("mapa nuevo", d.mapKey, key + 1)
fire("onPlayerToptimeImprovement", "me", 1, 4000)
check("record nuevo", sent[#sent].args[1].recordTime, 4000)
players = { "me", "otro" }
fire("onPlayerQuit", "otro")
players = { "me" }; advance(100)
check("jugadores", sent[#sent].args[1].players, 1)
local n = #sent
fire("onPlayerQuit", "me"); players = {}; advance(100)
check("nada a quien se fue", #sent, n)
fire("onPlayerFinish", "otro", 1, 1000)
check("final solo a listos", #sent, n)
"""

EDITOR_CLIENT = r"""
dofile(DIR .. "/modes/race_client.lua")
dofile(DIR .. "/modes/editor_client.lua")
dofile(DIR .. "/client.lua")
local function data(extra)
    local d = { mode = "editor", appId = "1", joinUrl = false, discordUrl = "https://discord.gg/x",
        mapKey = 0, testing = false, mapName = false, objects = 245, checkpoints = 12 }
    for k, v in pairs(extra or {}) do d[k] = v end
    return d
end
fire("discordRpc:data", resourceRoot, data()); advance(50)
check("detalle", called("setDiscordRichPresenceDetails")[1][2], "Creando un mapa")
check("estado", called("setDiscordRichPresenceState")[1][2], "Sin guardar · 245 objetos · 12 CP")
check("hover", called("setDiscordRichPresenceAsset")[1][3], "Hecho por jugadores de acá")
check("sin jugadores", #called("setDiscordRichPresencePartySize"), 0)
check("un boton", #called("setDiscordRichPresenceButton"), 1)
fire("discordRpc:data", resourceRoot, data({ testing = true, mapName = "MiMapa" })); advance(5000)
check("probando", called("setDiscordRichPresenceDetails")[2][2], "Probando un mapa")
check("nombre", called("setDiscordRichPresenceState")[2][2], "MiMapa · 245 objetos · 12 CP")
check("contador de la sesion", #called("setDiscordRichPresenceStartTime"), 1)
"""

EDITOR_SERVER = r"""
local running = { editor_main = true, race = true }
function getResourceFromName(n) return n end
function getResourceState(r) return running[r] and "running" or "loaded" end
function getResourceRootElement(r) return r .. "Root" end
function getServerConfigSetting(n) return ({ discord_app_id = "1", public_host = "ejemplo.test" })[n] or false end
function getRuleValue() return "https://discord.gg/x" end
function getServerPort() return 22010 end
function getMaxPlayers() return 1 end
exports = { editor_main = { getRpcInfo = function() return "MiMapa", 245, 12, true end } }
dofile(DIR .. "/modes/race_server.lua")
dofile(DIR .. "/modes/editor_server.lua")
dofile(DIR .. "/server.lua")
client = "me"; fire("discordRpc:request", resourceRoot)
local d = sent[#sent].args[1]
check("modo", d.mode, "editor")
check("sin unirse", d.joinUrl, false)
check("mapa", d.mapName, "MiMapa")
check("objetos", d.objects, 245)
check("probando", d.testing, true)
local n = #sent
advance(5000)
check("se refresca solo", #sent, n + 1)
fire("onMapStarting", root); advance(1000)
check("probar no reinicia el contador", sent[#sent].args[1].mapKey, 0)
running.editor_main = false
n = #sent; advance(5000)
check("en carrera no hay refresco periodico", #sent, n)
"""


@unittest.skipUnless(shutil.which("lua5.1"), "requiere lua5.1")
class BehaviourTests(unittest.TestCase):
    def run_lua(self, body):
        script = f'DIR = [==[{RPC}]==]\nassert(loadfile([==[{HARNESS}]==]))(DIR)\n{body}'
        done = subprocess.run(["lua5.1", "-"], input=script, capture_output=True, text=True)
        self.assertEqual((done.returncode, done.stdout, done.stderr), (0, "", ""))

    def test_client_draws_the_card(self):
        self.run_lua(CLIENT)

    def test_client_stays_quiet_without_support_or_app_id(self):
        self.run_lua(CLIENT_SILENT % ("setDiscordApplicationID = nil", '"1"'))
        self.run_lua(CLIENT_SILENT % ("", "false"))
        self.run_lua(CLIENT_SILENT % ("setDiscordApplicationID = function() return false end", '"1"'))

    def test_server_collects_the_data(self):
        self.run_lua(SERVER)

    def test_editor(self):
        self.run_lua(EDITOR_CLIENT)
        self.run_lua(EDITOR_SERVER)


class ResourceTests(unittest.TestCase):
    def test_editor_config_ships_the_data(self):
        # editor.conf no parsea como XML estricto; MTA lo acepta asi.
        config = (DEATHMATCH / "editor.conf").read_text()
        self.assertIn("<servername>Speedrun LATAM · Editor de Mapas</servername>", config)
        self.assertRegex(config, r"<discord_app_id>\d{17,20}</discord_app_id>")
        self.assertRegex(config, r'<rule name="social_url_1" value="https://[^"]+" />')
        self.assertEqual(re.search(r'<resource src="([^"]+)"', config)[1], "discord_rpc")
        meta = (DEATHMATCH / "resources/[editor]/editor_main/meta.xml").read_text()
        self.assertIn('<export function="getRpcInfo" type="server"></export>', meta)

    def test_race_reports_the_checkpoints_left_after_sorting_chains(self):
        source = (DEATHMATCH / "resources/[gamemodes]/[race]/race/race_server.lua").read_text(errors="replace")
        sorted_at = source.index("g_Checkpoints = chains[1] or {}")
        self.assertGreater(source.index("g_MapInfo.checkpointTotal = #g_Checkpoints"), sorted_at)

    def test_meta(self):
        meta = ET.parse(RPC / "meta.xml").getroot()
        scripts = [(s.get("src"), s.get("type")) for s in meta.findall("script")]
        self.assertEqual(scripts, [("format.lua", "shared"), ("modes/race_server.lua", "server"),
                                   ("modes/editor_server.lua", "server"), ("server.lua", "server"),
                                   ("modes/race_client.lua", "client"), ("modes/editor_client.lua", "client"),
                                   ("client.lua", "client")])
        self.assertEqual(meta.find("min_mta_version").get("client"), "1.6.0")

    def test_template_starts_it_first(self):
        template = (DEATHMATCH / "speedrun.conf.template").read_text()
        order = re.findall(r'<resource src="([^"]+)" startup="1"', template)
        self.assertEqual(order[0], "discord_rpc")

    def test_toptimes_exports_the_record(self):
        meta = ET.parse(TOPTIMES / "meta.xml").getroot()
        self.assertIn("getMapRecord", [e.get("function") for e in meta.findall("export")])

    def test_no_addresses_in_the_resource(self):
        for path in RPC.rglob("*.*"):
            self.assertNotRegex(path.read_text(), r"mtasa://[\w.-]*\d|discord\.gg/")

    def test_absent_data_is_not_logged(self):
        for path in RPC.rglob("*.lua"):
            self.assertNotRegex(path.read_text(), r"output(ServerLog|DebugString|ChatBox)|iprint")
