addEventHandler("onClientResourceStart", resourceRoot, function()
    local sound = playSound("music.mp3", true)

    if sound then
        setSoundVolume(sound, 0.5)
    else
        outputChatBox("Error al cargar la musica")
    end
end)