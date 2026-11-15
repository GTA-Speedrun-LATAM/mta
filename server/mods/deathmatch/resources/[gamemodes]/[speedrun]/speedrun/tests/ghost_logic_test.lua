-- Reglas puras de los fantasmas: controles, crouch, mira y correccion.

test("sanitizeControls deja solo booleanos y completa los controles", function()
  local c = GhostLogic.sanitizeControls({ forwards = true, sprint = 1, jump = "yes" })
  assertEq(c.forwards, true)
  assertEq(c.sprint, false)
  assertEq(c.jump, false)
  assertEq(c.backwards, false)
  assertEq(c.left, false)
  assertEq(c.right, false)
  assertEq(c.walk, false)
end)

test("sanitizeControls tolera payloads que no son tabla", function()
  local c = GhostLogic.sanitizeControls(nil)
  for _, name in ipairs(GhostLogic.CONTROLS) do
    assertEq(c[name], false, name)
  end
end)

test("changedControls devuelve solo las transiciones reales", function()
  local current = GhostLogic.sanitizeControls({ forwards = true })
  local desired = GhostLogic.sanitizeControls({ forwards = true, sprint = true, left = true })
  local changed = GhostLogic.changedControls(current, desired)
  assertEq(#changed, 2)
  local byName = {}
  for _, c in ipairs(changed) do byName[c.name] = c.state end
  assertEq(byName.sprint, true)
  assertEq(byName.left, true)
  assertEq(byName.forwards, nil)
end)

test("changedControls no repite estados ya aplicados", function()
  local current = GhostLogic.sanitizeControls({ forwards = true, sprint = true })
  local desired = GhostLogic.sanitizeControls({ forwards = true, sprint = true })
  assertEq(#GhostLogic.changedControls(current, desired), 0)
end)

test("crouchToggle solo togglea cuando cambia el estado real", function()
  local toggle, state = GhostLogic.crouchToggle(true, false)
  assertEq(toggle, true)
  assertEq(state, true)

  toggle, state = GhostLogic.crouchToggle(false, true)
  assertEq(toggle, true)
  assertEq(state, false)

  toggle, state = GhostLogic.crouchToggle(true, true)
  assertEq(toggle, false)
  assertEq(state, true)

  toggle, state = GhostLogic.crouchToggle(nil, false)
  assertEq(toggle, false)
  assertEq(state, false)
end)

test("aimPoint acepta coordenadas validas y descarta basura", function()
  local x, y, z = GhostLogic.aimPoint({ x = 1, y = 2.5, z = 3 })
  assertEq(x, 1)
  assertEq(y, 2.5)
  assertEq(z, 3)

  assertEq(GhostLogic.aimPoint({ x = 0 / 0, y = 2, z = 3 }), nil)
  assertEq(GhostLogic.aimPoint({ x = math.huge, y = 2, z = 3 }), nil)
  assertEq(GhostLogic.aimPoint({ x = 1, y = 2 }), nil)
  assertEq(GhostLogic.aimPoint({ x = "1", y = 2, z = 3 }), nil)
  assertEq(GhostLogic.aimPoint(nil), nil)
end)

test("correction snapea cuando la distancia supera el umbral", function()
  local x, y, z, snapped = GhostLogic.correction(0, 0, 0, 10, 0, 0, 0.016, 0.35, 3, 7)
  assertEq(x, 10)
  assertEq(y, 0)
  assertEq(z, 0)
  assertEq(snapped, true)
end)

test("correction acerca suavemente dentro del rango blando", function()
  local x, y, z, snapped = GhostLogic.correction(0, 0, 0, 1, 0, 0, 0.1, 0.35, 3, 5)
  assertEq(x, 0.5)
  assertEq(snapped, false)
  assertEq(y, 0)
  assertEq(z, 0)
end)

test("correction no toca dentro del dead zone", function()
  local x, y, z, snapped = GhostLogic.correction(1, 2, 3, 1.1, 2, 3, 0.016, 0.35, 3, 7)
  assertEq(x, 1)
  assertEq(y, 2)
  assertEq(z, 3)
  assertEq(snapped, false)
end)

test("correction limita el factor de acercamiento a 1", function()
  local x = GhostLogic.correction(0, 0, 0, 1, 0, 0, 10, 0.35, 3, 7)
  assertEq(x, 1)
end)

test("forwardSpeed proyecta la velocidad sobre el eje del vehiculo", function()
  -- yaw 0 mira hacia +Y
  assertEq(GhostLogic.forwardSpeed(0, 10, 0), 10)
  -- yaw 90 mira hacia -X
  assertEq(GhostLogic.forwardSpeed(-10, 0, 90), 10)
  -- reversa
  assertEq(GhostLogic.forwardSpeed(0, -10, 0), -10)
  -- velocidad lateral no cuenta
  assertEq(GhostLogic.forwardSpeed(10, 0, 0), 0)
  -- basura
  assertEq(GhostLogic.forwardSpeed(nil, 10, 0), 0)
  assertEq(GhostLogic.forwardSpeed(0 / 0, 10, 0), 0)
end)

test("wheelSpin avanza y retrocede el angulo segun la velocidad", function()
  local r = 180 / math.pi -- 1 grado por metro
  local a = GhostLogic.wheelSpin(0, 10, 1, r)
  assertEq(math.abs(a - 10) < 1e-9, true, tostring(a))
  local b = GhostLogic.wheelSpin(10, -10, 1, r)
  assertEq(math.abs(b) < 1e-9 or math.abs(b - 360) < 1e-9, true, tostring(b))
end)

test("wheelSpin envuelve el angulo y respeta el signo", function()
  local r = 180 / math.pi
  local a = GhostLogic.wheelSpin(359.5, 1, 1, r)
  assertEq(math.abs(a - 0.5) < 1e-9, true, tostring(a))
  local b = GhostLogic.wheelSpin(0, 10, 1, r, -1)
  assertEq(math.abs(b - 350) < 1e-9, true, tostring(b))
end)

test("wheelSpin no divide por cero ni acepta dt invalido", function()
  assertEq(GhostLogic.wheelSpin(42, 10, 0, 0.35), 42)
  assertEq(GhostLogic.wheelSpin(42, 10, 1, 0), 42)
  assertEq(GhostLogic.wheelSpin(42, 0 / 0, 1, 0.35), 42)
end)