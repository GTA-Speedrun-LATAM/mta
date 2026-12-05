-- Tarjeta en el Map Editor.
Cards = Cards or {}

function Cards.editor(data)
    return {
        details = data.testing and "Probando un mapa" or "Creando un mapa",
        state = (data.mapName or "Sin guardar") .. " · " .. (data.objects or 0) .. " objetos · "
            .. (data.checkpoints or 0) .. " CP",
        hover = "Hecho por jugadores de acá",
    }
end
