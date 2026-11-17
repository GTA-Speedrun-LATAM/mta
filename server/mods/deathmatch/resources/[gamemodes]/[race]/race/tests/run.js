// Runs pure-logic Lua tests (no MTA APIs) with fengari.
const fs = require("fs");
const path = require("path");
const { lua, lauxlib, lualib, to_luastring, to_jsstring } = require("fengari");

const L = lauxlib.luaL_newstate();
lualib.luaL_openlibs(L);

let passed = 0, failed = 0, currentFile = "";

function pushJsFn(name, fn) {
  lua.lua_pushjsfunction(L, fn);
  lua.lua_setglobal(L, to_luastring(name));
}

// __report(name, ok, message)
pushJsFn("__report", (L) => {
  const name = to_jsstring(lua.lua_tostring(L, 1));
  const ok = lua.lua_toboolean(L, 2);
  const msg = lua.lua_isnil(L, 3) ? "" : to_jsstring(lua.lua_tostring(L, 3));
  if (ok) { passed++; console.log("PASS " + currentFile + ": " + name); }
  else { failed++; console.log("FAIL " + currentFile + ": " + name + "\n     " + msg); }
  return 0;
});

function run(code, chunkname) {
  const buf = to_luastring(code);
  let st = lauxlib.luaL_loadbuffer(L, buf, buf.length, to_luastring("@".concat(chunkname)));
  if (st === lua.LUA_OK) st = lua.lua_pcall(L, 0, 0, 0);
  if (st !== lua.LUA_OK) {
    const m = to_jsstring(lua.lua_tostring(L, -1));
    lua.lua_pop(L, 1);
    return m;
  }
  return null;
}

const prelude = `
function assertEq(actual, expected, msg)
  if actual ~= expected then
    error((msg or "assertEq") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
  end
end
function test(name, fn)
  local ok, err = pcall(fn)
  __report(name, ok, (not ok) and tostring(err) or nil)
end
`;
let err = run(prelude, "prelude");
if (err) { console.log("prelude error: " + err); process.exit(2); }

const root = path.join(__dirname, "..");
// Pure-logic dirs (no MTA APIs at load time).
for (const dirName of ["logic", "shared"]) {
  const dir = path.join(root, dirName);
  const files = fs.existsSync(dir) ? fs.readdirSync(dir).filter(f => f.endsWith(".lua")).sort() : [];
  for (const f of files) {
    err = run(fs.readFileSync(path.join(dir, f), "utf8"), dirName + "/" + f);
    if (err) { failed++; console.log("FAIL loading " + dirName + "/" + f + "\n     " + err); }
  }
}

const testFiles = fs.readdirSync(__dirname).filter(f => f.endsWith("_test.lua")).sort()
  .map(f => ({ label: f, file: path.join(__dirname, f) }));

for (const t of testFiles) {
  currentFile = t.label;
  err = run(fs.readFileSync(t.file, "utf8"), t.label);
  if (err) { failed++; console.log("FAIL " + t.label + " (file error)\n     " + err); }
}

console.log(`\n${passed} passed, ${failed} failed`);
process.exit(failed > 0 ? 1 : 0);