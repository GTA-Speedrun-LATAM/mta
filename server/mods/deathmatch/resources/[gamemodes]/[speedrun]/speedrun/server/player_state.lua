-- Estado de CJ definido por la mision: spawn, stats, vida, chaleco y armas.
-- Los stats van siempre sobre la base de partida nueva (logic/player_stats.lua).
PlayerState = {}

-- Outfit inicial del singleplayer para CJ (model 0). MTA spawnea el modelo
-- crudo con player_torso/player_legs, que se ven como el tank negro; el SP
-- viste a CJ por script (Player.SetClothes del SCM). Solo se setea el torso:
-- piernas y pies ya vienen bien en el modelo base de MTA y pisarlos cambiaba
-- el resto del outfit sin necesidad.
local CJ_DEFAULT_CLOTHES = {
    {"vest", "vest", 0},        -- White Tank (tank blanco del inicio)
}

function PlayerState.applyDefaultClothes(player)
    if not isElement(player) or getElementModel(player) ~= 0 then return false end
    for _, clothes in ipairs(CJ_DEFAULT_CLOTHES) do
        pcall(addPedClothes, player, clothes[1], clothes[2], clothes[3])
    end
    return true
end

-- Pone los stats de PlayerStats.merge(stats, maxHealthStat). La vida maxima (24) se pone ahi
-- tambien: hay que llamarla antes de setElementHealth, si no la vida se recorta al maximo anterior.
function PlayerState.applyStats(player, stats, maxHealthStat)
    if not isElement(player) then return false end
    for id, value in pairs(PlayerStats.merge(stats, maxHealthStat)) do
        setPedStat(player, id, value)
    end
    return true
end

-- Solo la base (lobby y parada del gamemode).
function PlayerState.applyBaseline(player)
    return PlayerState.applyStats(player, nil, nil)
end

function applyPlayerState(player, ps, dim)
    if not isElement(player) or type(ps) ~= "table" then return false end
    local ok = spawnPlayer(player, ps.x, ps.y, ps.z, ps.rot or 0, ps.skin or 0, ps.interior or 0, dim or 0)
    if not ok then return false end

    setPlayerWantedLevel(player, 0)
    takeAllWeapons(player)

    PlayerState.applyStats(player, ps.stats, ps.maxHealthStat)
    setElementHealth(player, ps.health or 100)
    setPedArmor(player, ps.armor or 0)
    if type(ps.money) == "number" then setPlayerMoney(player, math.floor(ps.money)) end

    if type(ps.weapons) == "table" then
        -- currentWeapon: id del arma que queda equipada. nil = la primera de la lista
        -- (comportamiento historico); 0 = ninguna (todas quedan en el inventario).
        local current = tonumber(ps.currentWeapon)
        for i, w in ipairs(ps.weapons) do
            local id = tonumber(w[1] or w.id)
            local ammo = tonumber(w[2] or w.ammo) or 1
            if id then
                local equip
                if current == nil then
                    equip = (i == 1)
                elseif current == 0 then
                    equip = false
                else
                    equip = (id == current)
                end
                giveWeapon(player, id, ammo, equip)
            end
        end
    end

    -- El spawn resetea la ropa; devolver a CJ el outfit del inicio del SP.
    PlayerState.applyDefaultClothes(player)

    setCameraTarget(player, player)
    fadeCamera(player, true)
    return true
end

PlayerState.apply = applyPlayerState
