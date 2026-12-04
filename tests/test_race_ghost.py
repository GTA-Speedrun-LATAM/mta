import json
import re
import shutil
import subprocess
import unittest
from pathlib import Path

RESOURCE = Path(__file__).resolve().parents[1] / "server/mods/deathmatch/resources/[gamemodes]/[race]/[addons]/race_ghost"
LUA = shutil.which("lua5.1") or shutil.which("luajit")

# Carga xtra_stuff_server.lua con la API de MTA sustituida y ejecuta /ghosts.
HARNESS = r'''
local handlers, saved, sent = {}, {}, nil
local noop = function() end
setmetatable(_G, { __index = function() return noop end })
root, resourceRoot = {}, {}
addCommandHandler = function(name, fn) handlers[name] = fn end
getPlayerAccount = function() return {} end
isGuestAccount = function() return false end
setAccountData = function(_, key, value) saved[key] = value end
triggerClientEvent = function(_, _, _, top, pb, extra) sent = { top, pb, extra } end
outputChatBox = function() sent = "usage" end
dofile(arg[1])
local args = {}
for i = 2, #arg do args[#args + 1] = arg[i] end
handlers.ghosts({}, "ghosts", unpack(args))
if type(sent) == "table" then print(tostring(sent[1]) .. " " .. tostring(sent[2]) .. " " .. sent[3]) else print(sent) end
'''


@unittest.skipUnless(LUA, "sin intérprete Lua 5.1")
class GhostsCommandTest(unittest.TestCase):
    def ghosts(self, *args):
        return subprocess.check_output(
            [LUA, "-", str(RESOURCE / "xtra_stuff_server.lua"), *args], input=HARNESS, text=True).strip()

    def test_single_number_keeps_our_numbering(self):
        expected = {"0": "false false 0", "1": "true false 0", "2": "false true 0",
                    "3": "true true 0", "4": "true true 1", "13": "true true 10", "99": "true true 10"}
        self.assertEqual({n: self.ghosts(n) for n in expected}, expected)

    def test_upstream_words_work(self):
        self.assertEqual(self.ghosts("pb", "2"), "false true 2")
        self.assertEqual(self.ghosts("top", "pb"), "true true 0")
        self.assertEqual(self.ghosts("none"), "false false 0")
        self.assertEqual(self.ghosts("banana"), "usage")


class GhostServerLogTest(unittest.TestCase):
    def test_server_url_is_never_logged(self):
        leaks = [f"{source.name}:{number}"
                 for source in RESOURCE.glob("*.lua")
                 for number, line in enumerate(source.read_text(errors="replace").splitlines(), 1)
                 if re.match(r"\s*(iprint|outputDebug\w*|outputServerLog)\(.*ghostserverurl", line)]
        self.assertEqual(leaks, [])
