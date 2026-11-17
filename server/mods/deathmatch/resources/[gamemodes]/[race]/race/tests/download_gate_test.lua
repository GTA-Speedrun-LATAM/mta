-- Tests de la puerta de descarga. Logica pura, sin MTA.

test("estimate: mapa vacio usa el piso de 15s", function()
    assertEq(DownloadGate.estimate(0), 15)
end)

test("estimate: 3 MB todavia cae en el piso", function()
    -- 10 + 3e6/1500 = 12s -> clamp 15
    assertEq(DownloadGate.estimate(3 * 1000 * 1000), 15)
end)

test("estimate: 86 MB da 67s", function()
    -- 10 + 86e6/1500 = 67.33 -> 67
    assertEq(DownloadGate.estimate(86 * 1000 * 1000), 67)
end)

test("estimate: tamano absurdo se clava en 180s", function()
    assertEq(DownloadGate.estimate(1e12), 180)
end)

test("deadline: usa el map start si el jugador ya estaba", function()
    assertEq(DownloadGate.deadline(1000, 5000, 20), 25000)
end)

test("deadline: usa el join si entro despues del map start", function()
    assertEq(DownloadGate.deadline(9000, 5000, 20), 29000)
end)

test("ceiling: estimate + 30s sobre el map start", function()
    assertEq(DownloadGate.ceiling(5000, 20), 55000)
end)

test("pending: todos cargados arranca", function()
    local players = {
        { name = "a", joinedAt = 0, loadedAt = 5000 },
        { name = "b", joinedAt = 0, loadedAt = 6000 },
    }
    local allReady, allDone, names = DownloadGate.pending(10000, players, 0, 60)
    assertEq(allReady, true)
    assertEq(allDone, true)
    assertEq(#names, 0)
end)

test("pending: uno dentro del deadline espera", function()
    local players = {
        { name = "a", joinedAt = 0, loadedAt = 5000 },
        { name = "b", joinedAt = 0 },
    }
    local allReady, allDone, names = DownloadGate.pending(10000, players, 0, 60)
    assertEq(allReady, false)
    assertEq(allDone, false)
    assertEq(#names, 1)
    assertEq(names[1], "b")
end)

test("pending: pasado el deadline arranca igual", function()
    local players = {
        { name = "a", joinedAt = 0, loadedAt = 5000 },
        { name = "b", joinedAt = 0 },
    }
    -- deadline de b = 60000, ceiling = 90000
    local allReady, allDone, names = DownloadGate.pending(60000, players, 0, 60)
    assertEq(allReady, false)
    assertEq(allDone, true)
    assertEq(#names, 0)
end)

test("pending: el ceiling corta a un deadline largo", function()
    local players = { { name = "a", joinedAt = 0 } }
    -- estimate 60 -> deadline 60000, ceiling 90000. A los 90000 ya no espera.
    local _, allDone = DownloadGate.pending(90000, players, 0, 60)
    assertEq(allDone, true)
end)

test("pending: el que entra despues del ceiling no estira el lobby", function()
    local players = {
        { name = "a", joinedAt = 0 },
        { name = "late", joinedAt = 95000 },
    }
    local _, allDone, names = DownloadGate.pending(90000, players, 0, 60)
    assertEq(allDone, true)
    assertEq(#names, 0)
end)

test("actionFor: downloading espera siempre", function()
    assertEq(DownloadGate.actionFor("Running", "downloading"), "wait")
    assertEq(DownloadGate.actionFor("GridCountdown", "downloading"), "wait")
end)

test("actionFor: cargado durante el countdown va al grid", function()
    assertEq(DownloadGate.actionFor("PreGridCountdown", "loaded"), "grid")
    assertEq(DownloadGate.actionFor("GridCountdown", "loaded"), "grid")
end)

test("actionFor: cargado con la carrera corriendo entra tarde", function()
    assertEq(DownloadGate.actionFor("Running", "loaded"), "late-join")
    assertEq(DownloadGate.actionFor("SomeoneWon", "loaded"), "late-join")
end)

test("actionFor: fuera de ronda se ignora", function()
    assertEq(DownloadGate.actionFor("PostFinish", "loaded"), "ignore")
    assertEq(DownloadGate.actionFor("NextMapVote", "loaded"), "ignore")
    assertEq(DownloadGate.actionFor("NextMapSelect", "loaded"), "ignore")
end)

test("actionFor: cargado mientras carga el mapa va al grid (no dead-end)", function()
    assertEq(DownloadGate.actionFor("LoadingMap", "loaded"), "grid")
    assertEq(DownloadGate.actionFor("NoMap", "loaded"), "grid")
end)

test("actionFor: cargado durante un vote a mitad de ronda entra tarde", function()
    assertEq(DownloadGate.actionFor("MidMapVote", "loaded"), "late-join")
end)