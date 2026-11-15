-- Datos de vehiculos estacionados (seccion `cars` de los IPL de San Fierro).
-- Cubre que la tabla extraida sea coherente y que normalize/buildSet rechacen basura.

test("buildSet('sf') devuelve los 35 botes de San Fierro", function()
  local list = assert(ParkedLogic.buildSet("sf"))
  assertEq(#list, 35)
  local models = {}
  for _, e in ipairs(list) do models[e.model] = (models[e.model] or 0) + 1 end
  assertEq(models[472], 11) -- Coastguard
  assertEq(models[484], 8)  -- Marquis
  assertEq(models[453], 6)  -- Reefer
  assertEq(models[446], 4)  -- Squalo
  assertEq(models[452], 2)  -- Speeder
  assertEq(models[473], 2)  -- Dinghy
  assertEq(models[493], 1)  -- Jetmax
  assertEq(models[595], 1)  -- Launch
  -- El Tropic de sfe_stream1 (junto al Squalo) se excluye a proposito.
  assertEq(models[454], nil)
  assertEq(models[430], nil)
end)

test("todas las entradas son botes en el agua y con rotacion valida", function()
  local list = assert(ParkedLogic.buildSet("sf"))
  for i, e in ipairs(list) do
    assertEq(ParkedLogic.isBoat(e.model), true, "modelo " .. i)
    assertEq(e.z >= -5 and e.z <= 5, true, "z " .. i)
    assertEq(e.rot >= 0 and e.rot < 360, true, "rot " .. i)
    assertEq(ParkedLogic.isFinite(e.x), true, "x " .. i)
    assertEq(ParkedLogic.isFinite(e.y), true, "y " .. i)
    assertEq(type(e.source), "string", "source " .. i)
  end
  -- El Coastguard mas cercano al garaje de Doherty (cruce de la bahia).
  local found = false
  for _, e in ipairs(list) do
    if e.model == 472 and math.abs(e.x + 1623.010010) < 0.01 and math.abs(e.y + 80.056602) < 0.01 then
      found = true
      assertEq(math.abs(e.rot - 134.5001) < 0.01, true)
    end
  end
  assertEq(found, true)
end)

test("normalize acepta un bote y normaliza la rotacion negativa", function()
  local e = assert(ParkedLogic.normalize({ model = 472, x = -1600, y = 100, z = 0, rot = -90 }))
  assertEq(e.rot, 270)
  assertEq(e.model, 472)
  local e2 = assert(ParkedLogic.normalize({ model = 446, x = -1600, y = 100, z = 0.25, rot = 720 }))
  assertEq(e2.rot, 0)
end)

test("normalize rechaza autos, basura y coordenadas fuera del agua", function()
  local _, why = ParkedLogic.normalize({ model = 410, x = 0, y = 0, z = 13, rot = 0 })
  assertEq(why, "boat")
  _, why = ParkedLogic.normalize({ model = 484.5, x = 0, y = 0, z = 0, rot = 0 })
  assertEq(why, "model")
  _, why = ParkedLogic.normalize({ model = 484, x = 0 / 0, y = 0, z = 0, rot = 0 })
  assertEq(why, "shape")
  _, why = ParkedLogic.normalize({ model = 484, x = 0, y = 0, z = 900, rot = 0 })
  assertEq(why, "world")
  _, why = ParkedLogic.normalize({ model = 484, x = 0, y = 0, z = 0, rot = "norte" })
  assertEq(why, "rotation")
  _, why = ParkedLogic.normalize("nope")
  assertEq(why, "shape")
end)

test("buildSet rechaza sets inexistentes y entradas duplicadas", function()
  local _, why = ParkedLogic.buildSet("nope")
  assertEq(why, "set")
  _, why = ParkedLogic.buildSet(nil)
  assertEq(why, "set")

  ParkedVehicles.sets.__test = {
    boats = {
      { model = 472, x = -1600, y = 100, z = 0, rot = 0 },
      { model = 472, x = -1600, y = 100, z = 0, rot = 90 },
    },
  }
  _, why = ParkedLogic.buildSet("__test")
  assertEq(why, "duplicate:2")

  ParkedVehicles.sets.__test = {
    boats = {
      { model = 472, x = -1600, y = 100, z = 0, rot = 0 },
      { model = 410, x = -1700, y = 100, z = 13, rot = 0 },
    },
  }
  _, why = ParkedLogic.buildSet("__test")
  assertEq(why, "boat:2")
  ParkedVehicles.sets.__test = nil
end)