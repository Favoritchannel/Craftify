-- Craftify. Copyright (c) 2026 Favoritchannel. License: GPL-2.0-or-later (see LICENSE and NOTICE).
-- Corrections to the generated data, from the game itself and the classic world
-- database (VMaNGOS, GPL-2.0). Kept apart so a data rebuild doesn't wipe them. Each one says where it comes from.
local _, ns = ...

-- Kithas, Orgrimmar's Enchanting Supplies (world DB: 53.9, 38.0): the classic vendor list lacks his goods, but he sells the
-- same goods as the other enchanting suppliers.
if ns.NPC_PLACES and ns.VENDOR_MATS and not ns.NPC_PLACES[3346] then
    ns.NPC_PLACES[3346] = { "Kithas", "Orgrimmar", 53.9, 38.0, "H" }
    for _, v in pairs(ns.VENDOR_MATS) do
        for _, npc in ipairs(v[2]) do if npc == 3012 then table.insert(v[2], 3346); break end end -- what Nata Dawnstrider sells
    end
end

-- Cooking and First Aid: Expert (225) is a book, Artisan (300) a quest, not a trainer (classic rule, VMaNGOS vendors;
-- NPCs with their places from the world DB). { kind, what, item, cost, level, by side A/H/N = { name, zone, x, y } }
ns.RANK_SPECIAL = {
    [185] = {
        [225] = { kind = "book", what = "Expert Cookbook", item = 16072, cost = 10000,
                  H = { "Wulan", "Desolace", 26.2, 69.6 }, A = { "Shandrina", "Ashenvale", 49.5, 67.1 } },
        -- mats: what the quest wants handed in, bought before the flight
        [300] = { kind = "quest", what = "Clamlette Surprise", cost = 0, level = 35, min = 225, N = { "Dirge Quikcleave", "Tanaris", 52.6, 28.1 },
                  mats = { { 12207, 12 }, { 7974, 10 }, { 8932, 20 } } },
    },
    [129] = {
        [225] = { kind = "book", what = "Expert First Aid - Under Wraps", item = 16084, cost = 10000,
                  H = { "Balai Lok'Wein", "Dustwallow Marsh", 36.5, 30.4 }, A = { "Deneb Walker", "Arathi Highlands", 27.0, 58.8 } },
        [300] = { kind = "quest", what = "Triage", cost = 0, level = 35, min = 225,
                  H = { "Doctor Gregory Victor", "Arathi Highlands", 73.4, 36.9 }, A = { "Doctor Gustaf VanHowzen", "Dustwallow Marsh", 67.8, 49.0 } },
    },
}
function ns.RankSpecial(line, cap, side)
    local s = ns.RANK_SPECIAL[line] and ns.RANK_SPECIAL[line][cap]
    if not s then return nil end
    local p = s[side or "H"] or s.N
    return s, p and { name = p[1], zone = p[2], x = p[3], y = p[4] } or nil
end

-- First Aid 240-300 bandages: taught by the Triage doctor after the quest, not "unknown".
-- shortcut: the training costs are classic's from memory (not in the world DB); refine from the trainer window when seen.
local DOCTORS = { { "Doctor Gregory Victor", 300, "Arathi Highlands", 73.4, 36.9, "H", 12920 }, { "Doctor Gustaf VanHowzen", 300, "Dustwallow Marsh", 67.8, 49.0, "A", 12939 } }
if ns.TRAINERS and ns.TRAINERS[129] then for _, d in ipairs(DOCTORS) do d.doctor = true; table.insert(ns.TRAINERS[129], d) end end
-- Annora teaches Artisan Enchanting inside Uldaman; the world DB list left her out (an instance NPC), so the Artisan rank and
-- the 230-250 recipes had no trainer. Her place: Uldaman's back door, Badlands 66, 43
if ns.TRAINERS and ns.TRAINERS[333] and ns.RANK_TEACHERS and ns.RANK_TEACHERS[333] then
    table.insert(ns.TRAINERS[333], { "Annora", 300, "Badlands", 66.0, 43.0, "N", 11073 })
    ns.RANK_TEACHERS[333][300] = { 11073 }
end
local BANDAGE_COST = { [8545] = 10000, [14529] = 20000, [14530] = 40000 } -- by the bandage made (Heavy Mageweave, Runecloth, Heavy Runecloth)
for spell, r in pairs(ns.RECIPES or {}) do
    local cost = r[1] == 129 and BANDAGE_COST[r[2]]
    if cost then -- (the client data may already call them trainer recipes: the doctors still teach them)
        if r[8] ~= "t" then r[8], r[9] = "t", cost end
        if ns.TEACHES then ns.TEACHES[spell] = { 12920, 12939 } end
    end
    -- (Data_Recipes.lua is the Forever client's data, synced by tools/sync_recipes.py: skills, colours, sources, reagents)
    r.r4data = r[4] -- kept for the rod band of recipes the world DB doesn't know
end

-- recipes with a cooldown can't carry a skill range (Forever: Transmute: Iron to Gold is 1 hour - 78 crafts were 78 hours)
for _, spell in ipairs({ 11479, 11480, 17187, 17559, 17560, 17561, 17562, 17563, 17564, 17565, 17566, 25146, 18560, 1263004 }) do
    if ns.RECIPES and ns.RECIPES[spell] then ns.RECIPES[spell].cooldown = true end
end

-- patterns from special vendors (limited supply): priced from Data_PatternPrices.lua
-- (empty in this build: limited-supply goods are in VENDOR_MATS); the vendors the world DB places go into the vendor data
if ns.PATTERN_NPCS and ns.NPC_PLACES then
    for npc, p in pairs(ns.PATTERN_NPCS) do if not ns.NPC_PLACES[npc] then ns.NPC_PLACES[npc] = p end end
end
if ns.PATTERN_PRICE and ns.VENDOR_MATS then
    for item, v in pairs(ns.PATTERN_PRICE) do
        local placed = {}
        for _, npc in ipairs(v[3]) do if ns.NPC_PLACES and ns.NPC_PLACES[npc] then placed[#placed + 1] = npc end end
        if placed[1] and not ns.VENDOR_MATS[item] then ns.VENDOR_MATS[item] = { v[1], placed } end
    end
end

-- what a rank costs, by profession: Cooking and First Aid 1s / 5s at the trainer, then a 1g book and a quest (classic world DB)
ns.RANK_COST_BY = { [185] = { [75] = 100, [150] = 500, [225] = 10000, [300] = 0 }, [129] = { [75] = 100, [150] = 500, [225] = 10000, [300] = 0 } }
function ns.RankCost(line, cap)
    local by = ns.RANK_COST_BY[line]
    local base = (by and by[cap]) or (ns.RANK_COST and ns.RANK_COST[cap]) or 0
    return math.floor(base * (ns.TrainerFactor and ns.TrainerFactor() or 1) + 0.5) -- your trainer price (Collect.lua)
end
-- the ranks to train above the cap you have, up to the target: every money total counts them the same (engineer)
function ns.RankFees(line, max, to)
    local fee = 0
    for _, cap in ipairs(ns.RANK_CAPS) do if cap > (max or 0) and cap <= to then fee = fee + ns.RankCost(line, cap) end end
    return fee
end
function ns.AddRanks(m, line, max, to)
    m.rank = ns.RankFees(line, max, to)
    m.cash, m.net, m.worst = m.cash + m.rank, m.net + m.rank, m.worst + m.rank
    return m
end

-- Alliance First Aid manuals: Deneb Walker (Stromgarde) sells them too (world DB; engineer: Alliance stopped at 208)
if ns.NPC_PLACES and ns.VENDOR_MATS then
    ns.NPC_PLACES[2805] = ns.NPC_PLACES[2805] or { "Deneb Walker", "Arathi Highlands", 27.0, 58.8, "A" }
    for _, item in ipairs({ 16112, 16113 }) do
        local v = ns.VENDOR_MATS[item]
        if v then local has = false; for _, n in ipairs(v[2]) do has = has or n == 2805 end; if not has then table.insert(v[2], 2805) end end
    end
end

-- grey skills the game itself reports: the data had raised them to
-- the pattern's required skill (the six Slippers patterns: 150, game 145) and the Basic Campfire (20, game 5 - a starter)
for spell, grey in pairs({ [1257426] = 145, [1257427] = 145, [1257428] = 145, [1257429] = 145, [1257430] = 145, [1257431] = 145, [1229737] = 5 }) do
    local r = ns.RECIPES and ns.RECIPES[spell]
    if r then r[7] = grey; r[5], r[6] = math.min(r[5], grey), math.min(r[6], grey); if r[8] == "s" then r[4], r[5], r[6] = 1, 1, 3 end end
end

-- blacksmith plans the data filed under leatherworking (the plans need Blacksmithing in the world DB)
for _, spell in ipairs({ 16650, 16661, 16728, 16746, 23628, 23629 }) do
    local r = ns.RECIPES and ns.RECIPES[spell]
    if r then r[1] = 164 end
end

-- the tools each craft needs and the crafts with a cooldown come from the data build (Data_Tools.lua, loaded next)

-- Corrections from players' reports:
-- trainers: Alchemist Mallory stands in Goldshire (Elwynn), not Stormwind; Caryssia Moonhunter teaches Tribal
-- leatherworking only, no ranks; Finbus Geargrind teaches Journeyman Engineering
for _, list in pairs(ns.TRAINERS or {}) do
    for _, t in ipairs(list) do
        if t[7] == 1215 then t[3], t[4], t[5], t.w = "Elwynn Forest", 39.8, 48.6, nil -- map percent, not world yards (Collect.lua WorldPlaces)
        elseif t[7] == 7870 then t[2] = 0
        elseif t[7] == 1676 and t[2] < 150 then t[2] = 150 end
    end
end
if ns.RANK_TEACHERS and ns.RANK_TEACHERS[165] then
    for cap, npcs in pairs(ns.RANK_TEACHERS[165]) do
        for i = #npcs, 1, -1 do if npcs[i] == 7870 then table.remove(npcs, i) end end
    end
end
-- Gnomish Army Knife and Loot-A-Rang: not on the vendor (players' reports, 3x): not learnable until seen
for _, spell in ipairs({ 1266924, 1266925 }) do
    local r = ns.RECIPES and ns.RECIPES[spell]
    if r then r[8], r[9] = "?", 0 end
end
-- First Aid Artisan: the Triage quest needs the "Trauma" breadcrumb first (Arnok, Orgrimmar / Nissa Firestone, Ironforge)
if ns.RANK_SPECIAL and ns.RANK_SPECIAL[129] and ns.RANK_SPECIAL[129][300] then ns.RANK_SPECIAL[129][300].what = "Trauma, then Triage" end
