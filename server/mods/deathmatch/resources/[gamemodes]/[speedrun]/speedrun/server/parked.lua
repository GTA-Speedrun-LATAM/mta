-- Vehiculos estacionados por copia (server).
--
-- Los IPL de SA guardan autos/botes estacionados en la seccion `cars`. Este modulo los
-- recrea en la dimension de cada copia (igual que Ambient con el trafico), porque un
-- jugador en la dimension 1000+N no ve los elementos de la dimension 0.
--
-- Se crean bajo el mapa y recien despues se pasan a la dimension de la copia y se
-- posicionan en el agua (mismo staging que server/ambient.lua). El bote arranca congelado
-- y se descongela la primera vez que alguien lo aborda; desde ahi es un vehiculo normal.
-- No hay respawn dentro de la misma copia: al reiniciar la copia se recrean.
Parked = {}

local STAGING_X, STAGING_Y, STAGING_Z = 0, 0, -1000

-- [player] = { dim, set, entries = { { veh, used } } }
local copies = {}
-- [veh] = { player, rec = { veh, used }, entry = entrada normalizada }
local byVehicle = {}

local function srLog(...) Instances.log(...) end

local function destroySafe(el)
    if isElement(el) then destroyElement(el) end
end

local function own(el, player, dim)
    setElementDimension(el, dim)
    setElementInterior(el, 0)
    -- persist=true: el jugador sigue siendo syncer aunque se aleje.
    setElementSyncer(el, player, true)
end

function Parked.stopCopy(player)
    local copy = copies[player]
    if not copy then return end
    copies[player] = nil
    for _, rec in ipairs(copy.entries) do
        if isElement(rec[1]) then byVehicle[rec[1]] = nil end
    end
    for _, rec in ipairs(copy.entries) do destroySafe(rec[1]) end
    local remaining = 0
    for _, rec in ipairs(copy.entries) do
        if isElement(rec[1]) then remaining = remaining + 1 end
    end
    srLog("parked", "dim=" .. tostring(copy.dim), "set=" .. tostring(copy.set), "cleanup", remaining)
end

-- Crea el set de vehiculos estacionados en la dimension de la copia del jugador.
-- Sin setName no hace nada (la mision no usa el set). Devuelve true si creo algo.
function Parked.startCopy(player, dim, setName)
    if not isElement(player) then return false end
    Parked.stopCopy(player)
    if setName == nil then return true end
    if type(dim) ~= "number" or dim < 0 or dim ~= math.floor(dim) then
        srLog("parked", "invalid_dim", tostring(dim))
        return false
    end
    local entries, why = ParkedLogic.buildSet(setName)
    if not entries then
        srLog("parked", "invalid_set", tostring(setName), tostring(why))
        return false
    end
    local copy = { dim = dim, set = setName, entries = {} }
    copies[player] = copy
    local created = 0
    for _, entry in ipairs(entries) do
        local veh = createVehicle(entry.model, STAGING_X, STAGING_Y, STAGING_Z, 0, 0, entry.rot)
        if not veh then
            srLog("parked", "create_failed", "model=" .. tostring(entry.model),
                  "source=" .. tostring(entry.source))
        else
            own(veh, player, dim)
            setElementPosition(veh, entry.x, entry.y, entry.z)
            setElementFrozen(veh, true)
            local rec = { veh, false }
            copy.entries[#copy.entries + 1] = rec
            byVehicle[veh] = { player = player, rec = rec, entry = entry }
            created = created + 1
        end
    end
    srLog("parked", "dim=" .. dim, "set=" .. setName, "vehicles=" .. created)
    return created > 0
end

-- Primera vez que se aborda un vehiculo estacionado: se descongela y queda como
-- vehiculo normal (no se vuelve a congelar al bajar).
local function use(veh)
    local info = byVehicle[veh]
    if not info or info.rec[2] then return end
    info.rec[2] = true
    setElementFrozen(veh, false)
    srLog("parked", "used", "model=" .. tostring(info.entry.model),
          "source=" .. tostring(info.entry.source))
end

addEventHandler("onVehicleStartEnter", root, function()
    use(source)
end)

-- Fallback para warps/scripts que suben al jugador sin onVehicleStartEnter.
addEventHandler("onVehicleEnter", root, function()
    use(source)
end)

-- Si el vehiculo se destruye (explosion, cleanup externo), soltar la referencia.
addEventHandler("onElementDestroy", root, function()
    if byVehicle[source] then byVehicle[source] = nil end
end)