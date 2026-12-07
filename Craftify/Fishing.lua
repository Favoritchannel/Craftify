-- Craftify. Copyright (c) 2026 Favoritchannel. License: GPL-2.0-or-later (see LICENSE and NOTICE).
-- Fishing: where to fish at your skill, what you catch there all the time, and where to go next.
-- Formulas (VMaNGOS core: 100% at zone skill + 95):
--   catch chance = skill (with pole/lure) - zone skill + 5, nothing below the zone skill;
--   skill-up per caught fish = 100% below 75, then 2500 / (skill - 50) %.
-- Information only: never casts, equips or applies a lure.
local _, ns = ...
local safe = ns.safe

ns.FISHING = 356
ns.FISH_RANKS = { -- the next rank: what it takes
    { cap = 75, text = "Journeyman: any fishing trainer (level 10)" },
    { cap = 150, text = "Expert: the book from Old Man Heming in Booty Bay (level 10)" },
    { cap = 225, text = "Artisan: Nat Pagle's quest in Dustwallow Marsh (level 35, four rare fish); no skill-ups at 225 until it's done" },
}

function ns.FishChance(skill, zoneSkill)
    if skill < zoneSkill then return 0 end
    return math.min(100, skill - zoneSkill + 5)
end

function ns.FishSkillUp(skill) -- chance per caught fish, 0..1
    if skill < 75 then return 1 end
    return math.min(1, 25 / (skill - 50))
end

function ns.FishCatches(from, to) -- fish to catch from one skill to another (on average)
    local n = 0
    for s = from, to - 1 do n = n + 1 / ns.FishSkillUp(s) end
    return math.ceil(n)
end

-- skill, cap and the bonus from pole/lure/gear (the game's skill modifier)
function ns.FishSkill()
    local slots = { safe(GetProfessions) }
    for i = 1, 6 do
        local index = slots[i]
        if index then
            local _, _, skill, max, _, _, line, mod = safe(GetProfessionInfo, index)
            if line == ns.FISHING then return skill or 0, max or 0, mod or 0 end
        end
    end
    return 0, 0, 0
end

-- what a fish is worth to you: its price, and more when it levels your cooking now
local function fishValue(id, cookSkill)
    local it = ns.ITEMS[id]
    local v = it and math.max(it[2] or 0, (it[4] or 0) >= 2 and (it[3] or 0) * 0.8 or 0) or 0
    local cook = ns.FishCooking(id, cookSkill)
    if cook then v = v + 50 end -- a skill-up for cooking is worth more than a few coppers
    return v, cook
end

-- the cooking recipe this fish levels right now (orange/yellow at your cooking skill), if any
local cookIndex -- cookIndex[fish] = { cooking recipe spells that use it }
function ns.FishCooking(id, cookSkill)
    if not cookSkill or cookSkill <= 0 then return nil end
    if not cookIndex then
        cookIndex = {}
        for spell, r in pairs(ns.RECIPES) do
            if r[1] == 185 and r[10] then
                for k = 1, #r[10], 2 do
                    local list = cookIndex[r[10][k]] or {}
                    list[#list + 1] = spell
                    cookIndex[r[10][k]] = list
                end
            end
        end
    end
    for _, spell in ipairs(cookIndex[id] or {}) do
        local col = ns.Colour(ns.RECIPES[spell], cookSkill)
        if col == "orange" or col == "yellow" then return spell end
    end
end

-- zones to fish at a skill, best first. me = { skill, mod, side "A"/"H", cont 0/1, cook }
function ns.FishZones(me)
    local out = {}
    for id, z in pairs(ns.FISH_ZONES) do
        local chance = ns.FishChance(me.skill + (me.mod or 0), z[5])
        if chance > 0 then
            local value, cook = 0, nil
            for k = 1, #z[6], 2 do
                local v, c = fishValue(z[6][k], me.cook)
                value = value + v * z[6][k + 1] / 1000
                cook = cook or c
            end
            local score = chance * 10 + value + z[5] * 1.5 -- among 100% zones the highest tier: better fish
            if z[4] and z[4] ~= me.side then score = score - 2000 end -- the other side's land
            if z[3] ~= me.cont then score = score - 400 end -- another continent: a boat or a portal away
            if #z[6] == 0 then score = score - 3000 end -- no catch data (new Forever zones)
            out[#out + 1] = { id = id, zone = z, chance = chance, value = value, cook = cook, score = score }
        end
    end
    table.sort(out, function(a, b) if a.score ~= b.score then return a.score > b.score end return a.id < b.id end)
    return out
end

-- the route: from your skill to 300 in segments that change where the fishing is best
function ns.FishRoute(me)
    local steps, s = {}, math.max(1, me.skill)
    local marks = { 75, 150, 225, 300 } -- a new tier of zones reaches 100% at 75 (-20 + 95), 150, 225, 300
    while s < 300 do
        local nextMark = 300
        for _, m in ipairs(marks) do if m > s then nextMark = m; break end end
        local best = ns.FishZones({ skill = s, mod = me.mod, side = me.side, cont = me.cont, cook = me.cook })[1]
        if not best then break end
        steps[#steps + 1] = { from = s, to = nextMark, zone = best, catches = ns.FishCatches(s, nextMark) }
        s = nextMark
    end
    return steps
end

-- where a fish is caught, best zones first: { { zone id, chance x10 } }
local whereCache
function ns.FishWhere(item)
    if not whereCache then
        whereCache = {}
        for id, z in pairs(ns.FISH_ZONES) do
            for k = 1, #z[6], 2 do
                local list = whereCache[z[6][k]] or {}
                list[#list + 1] = { id, z[6][k + 1] }
                whereCache[z[6][k]] = list
            end
        end
        for _, list in pairs(whereCache) do table.sort(list, function(a, b) return a[2] > b[2] end) end
    end
    return whereCache[item]
end

-- the continent you're on, as the world map id the data uses: 0 Eastern Kingdoms, 1 Kalimdor
function ns.FishContinent()
    local id = safe(C_Map.GetBestMapForUnit, "player")
    for _ = 1, 6 do
        if not id then break end
        if id == 1414 then return 1 elseif id == 1415 then return 0 end
        local info = safe(C_Map.GetMapInfo, id)
        id = info and info.parentMapID
    end
    return ns.Faction() == "H" and 1 or 0
end

function ns.FishZoneByMap(uiMap)
    for id, z in pairs(ns.FISH_ZONES) do if z[2] == uiMap then return id, z end end
end
