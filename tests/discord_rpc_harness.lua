-- Dobles minimos de MTA para correr client.lua y server.lua con lua5.1.
local dir = ...
calls, handlers, timers, sent, tick = {}, {}, {}, {}, 0
root, resourceRoot, localPlayer = "root", "resourceRoot", "me"
elementData, players = {}, { "me" }
function addEvent() end
function addEventHandler(name, _, fn) handlers[name] = handlers[name] or {}; table.insert(handlers[name], fn) end
function fire(name, src, ...) source = src; for _, fn in ipairs(handlers[name] or {}) do fn(...) end end
function getTickCount() return tick end
function setTimer(fn, ms, _, ...) local t = { at = tick + ms, fn = fn, args = { ... } }; table.insert(timers, t); return t end
function isTimer(t) for _, x in ipairs(timers) do if x == t then return true end end return false end
function advance(ms)
    tick = tick + ms
    local i = 1
    while i <= #timers do
        if timers[i].at <= tick then local t = table.remove(timers, i); t.fn(unpack(t.args)); i = 1 else i = i + 1 end
    end
end
function getElementData(el, key) return (elementData[el] or {})[key] or false end
function getElementsByType(kind) if kind == "player" then return players end return { 1, 2, 3 } end
function triggerServerEvent(name) table.insert(sent, { name = name }) end
function triggerClientEvent(to, name, _, ...) table.insert(sent, { to = to, name = name, args = { ... } }) end
local function record(name) _G[name] = function(...) table.insert(calls, { name, ... }); return true end end
for _, n in ipairs({ "setDiscordApplicationID", "setDiscordRichPresenceDetails", "setDiscordRichPresenceState",
    "setDiscordRichPresencePartySize", "setDiscordRichPresenceStartTime", "setDiscordRichPresenceAsset",
    "setDiscordRichPresenceButton", "resetDiscordRichPresenceData" }) do record(n) end
function called(name) local out = {} for _, c in ipairs(calls) do if c[1] == name then table.insert(out, c) end end return out end
function check(label, got, want) if got ~= want then print(label .. " -> " .. tostring(got) .. " (esperado " .. tostring(want) .. ")") end end
dofile(dir .. "/format.lua")
