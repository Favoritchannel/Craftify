-- Dumps CraftPath's recipe database as the add-on sees it in game (data files + Fixes.lua), one TSV row per recipe,
-- for <project>/tools/audit_recipes.py.
-- usage (from <project>\addons): fuscript -l lua ..\tools\dump_recipes.lua > recipes_dump.tsv
local ns = {}
local function load(f) local chunk = assert(loadfile("CraftPath/" .. f)); chunk("CraftPath", ns) end
for _, f in ipairs({ "Data_Recipes.lua", "Data_FactionRecipes.lua", "Data_Sources.lua", "Data_Items.lua", "Data_DE.lua",
                     "Data_PatternPrices.lua", "Data_Guides.lua", "Data_Trainers.lua" }) do load(f) end
ns.CAPITALS = {}
ns.safe = function(f, ...) if type(f) ~= "function" then return nil end local r = { pcall(f, ...) }; if r[1] then return select(2, unpack(r)) end end
ns.Have = function() return 0 end; ns.InBags = ns.Have
load("Prices.lua"); load("Plan.lua"); load("Disenchant.lua"); load("Fixes.lua")
local ids = {}
for spell, r in pairs(ns.RECIPES) do if not r.de then ids[#ids + 1] = spell end end
table.sort(ids)
io.write("spell\tline\tproduct\tcount\torange\tyellow\tgreen\tgrey\thow\tval\treagents\ttools\tcooldown\tr4data\n")
for _, spell in ipairs(ids) do
    local r = ns.RECIPES[spell]
    local regs = {}
    for i = 1, #r[10], 2 do regs[#regs + 1] = r[10][i] .. ":" .. r[10][i + 1] end
    io.write(table.concat({ spell, r[1], r[2], r[3], r[4], r[5], r[6], r[7], r[8], r[9], table.concat(regs, ","),
        table.concat(ns.ToolItems(spell), ","), r.cooldown and 1 or 0, r.r4data or r[4] }, "\t") .. "\n")
end
-- vendor goods as the add-on prices them: item, unit price, the NPCs that sell it (for the vendor audit)
local vf = io.open("../tools/vendors_dump.tsv", "w")
vf:write("item\tprice\tnpcs\n")
local items = {}
for id in pairs(ns.VENDOR_MATS or {}) do items[#items + 1] = id end
table.sort(items)
for _, id in ipairs(items) do
    local v = ns.VENDOR_MATS[id]
    vf:write(id .. "\t" .. v[1] .. "\t" .. table.concat(v[2], ",") .. "\n")
end
vf:close()
-- trainers as the add-on knows them: line, npc, name, the highest rank it teaches, zone, side
local tf = io.open("../tools/trainers_dump.tsv", "w")
tf:write("line\tnpc\tname\tmax\tzone\tside\n")
for line, list in pairs(ns.TRAINERS or {}) do
    for _, t in ipairs(list) do tf:write(table.concat({ line, t[7] or 0, t[1], t[2], t[3], t[6] or "" }, "\t") .. "\n") end
end
tf:close()
