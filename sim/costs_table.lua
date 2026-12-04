-- what each range costs at the snapshot prices, every profession (spend, net, crafts): for reviews
io.stdout:setvbuf("no")
local ns = {}
local function load(f) local chunk = assert(loadfile("CraftPath/" .. f)); chunk("CraftPath", ns) end
for _, f in ipairs({ "Data_Recipes.lua", "Data_FactionRecipes.lua", "Data_Sources.lua", "Data_Items.lua", "Data_DE.lua", "Data_PatternPrices.lua", "Data_Guides.lua", "Data_Trainers.lua" }) do load(f) end
ns.CAPITALS = {}
ns.safe = function(f, ...) if type(f) ~= "function" then return nil end local r = { pcall(f, ...) }; if r[1] then return select(2, unpack(r)) end end
ns.Have = function() return 0 end; ns.InBags = ns.Have
load("Prices.lua"); load("Plan.lua"); load("Disenchant.lua"); load("Fixes.lua")
local N = { [171] = "Alchemy", [164] = "Blacksmithing", [333] = "Enchanting", [202] = "Engineering", [165] = "Leatherworking", [197] = "Tailoring", [185] = "Cooking", [129] = "First Aid" }
local function g(c) return string.format("%.2fg", (c or 0) / 10000) end
for _, side in ipairs({ "H", "A" }) do
  for _, line in ipairs({ 171, 164, 333, 202, 165, 197, 185, 129 }) do
    local ctx = ns.MakeCtx({ faction = side, scanned = {}, now = 0, sellMode = "ah" })
    local parts = {}
    for _, row in ipairs(ns.CostTable(line, ctx)) do parts[#parts + 1] = string.format("%d-%d spend %s net %s crafts %d gaps %d", row.from, row.to, g(row.spend), g(row.cost), row.crafts or 0, row.gaps or 0) end
    print(side .. " " .. N[line] .. ": " .. table.concat(parts, " | "))
  end
end
