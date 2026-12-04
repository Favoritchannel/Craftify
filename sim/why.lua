io.stdout:setvbuf("no")
local ns = {}
local function load(f) local chunk = assert(loadfile("CraftPath/" .. f)); chunk("CraftPath", ns) end
for _, f in ipairs({ "Data_Recipes.lua", "Data_FactionRecipes.lua", "Data_Sources.lua", "Data_Items.lua", "Data_DE.lua", "Data_PatternPrices.lua", "Data_Guides.lua", "Data_Trainers.lua" }) do load(f) end
ns.CAPITALS = {}
ns.safe = function(f, ...) if type(f) ~= "function" then return nil end local r = { pcall(f, ...) }; if r[1] then return select(2, unpack(r)) end end
ns.Have = function() return 0 end; ns.InBags = ns.Have
load("Prices.lua"); load("Plan.lua"); load("Disenchant.lua"); load("Fixes.lua")
local line, skill = tonumber(arg[1]), tonumber(arg[2])
local ctx = ns.MakeCtx({ faction = "H", scanned = {}, now = 0, sellMode = "ah" })
for _, a in ipairs(ns.Alternatives(line, skill, ctx, 8) or {}) do
  local r = ns.RECIPES[a.spell]
  local nm = ns.ITEMS[r[2]] and ns.ITEMS[r[2]][1] or ("spell " .. a.spell)
  print(string.format("%-28s chance %.2f cost %5dc net %5dc learn %5d  score %s", nm, a.chance, a.cost or -1, a.net or -1, a.learn or 0, tostring(a.score or a.perPoint or "")))
end
