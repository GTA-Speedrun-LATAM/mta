-- Datos del Map Editor. Es un server local: no hay boton para unirse.
Modes = Modes or {}
local Editor = {}
Modes.editor = Editor

function Editor.active()
    return runningResource("editor_main") and true or false
end

function Editor.fill(data)
    data.joinUrl = false
    -- Fijo: el contador mide la sesion de edicion.
    data.mapKey = 0
    data.mapName, data.objects, data.checkpoints, data.testing = exports.editor_main:getRpcInfo()
end

-- Colocar objetos dispara demasiados eventos; alcanza con refrescar cada tanto.
setTimer(function()
    if Editor.active() then broadcast() end
end, 5000, 0)
