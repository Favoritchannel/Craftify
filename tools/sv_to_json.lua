-- Reads Craftify's collected data out of the game's SavedVariables file (read-only) and writes it as JSON for build_db.py.
-- usage: lua5.1 tools/sv_to_json.lua <SavedVariables\Craftify.lua> <out.json>
local src, out = arg[1], arg[2]
local env = {}
local chunk = assert(loadfile(src))
setfenv(chunk, env) -- the file only assigns tables; it runs with no access to anything else
chunk()
local db = env.CraftifyDB or env.CraftPathDB -- the add-on was called CraftPath before 2.1
local c = db and db.collect or {}

local function esc(s) return (s:gsub('[%c"\\]', function(ch) return string.format("\\u%04x", ch:byte()) end)) end
local function enc(v)
    local t = type(v)
    if t == "table" then
        local n, isArr = 0, true
        for k in pairs(v) do n = n + 1; if type(k) ~= "number" or k < 1 or k % 1 ~= 0 then isArr = false end end
        if isArr and n == #v then
            local parts = {}
            for i = 1, #v do parts[i] = enc(v[i]) end
            return "[" .. table.concat(parts, ",") .. "]"
        end
        local parts = {}
        for k, x in pairs(v) do parts[#parts + 1] = '"' .. esc(tostring(k)) .. '":' .. enc(x) end
        return "{" .. table.concat(parts, ",") .. "}"
    elseif t == "string" then return '"' .. esc(v) .. '"'
    elseif t == "number" then return (v ~= v or v == math.huge or v == -math.huge) and "null" or tostring(v)
    elseif t == "boolean" then return tostring(v) end
    return "null"
end
local f = assert(io.open(out, "w"))
f:write(enc(c))
f:close()
local function count(t) local k = 0; for _ in pairs(t or {}) do k = k + 1 end; return k end
print("recipes " .. count(c.recipes) .. ", trainers " .. count(c.trainers) .. ", vendors " .. count(c.vendors) .. ", items " .. count(c.items))
