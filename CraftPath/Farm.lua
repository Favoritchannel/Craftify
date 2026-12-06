-- CraftPath "own farm" path (the author's "Jedi path"): farm the materials yourself, buy only what vendors sell (thread, dye).
-- Data_Farm.lua says who drops / skins into / gathers each material; here we pick what YOU can farm now (your level,
-- your side, your skinning/mining/herbalism) and what a material costs in time, so the route prefers easy farms.
-- Information only: CraftPath never moves you, attacks or loots.
local _, ns = ...
local safe = ns.safe

ns.FARM_KILL = 25 -- copper-equivalent of one kill or node (time spent) when choosing what to farm
local MINING, HERB, SKINNING = 186, 182, 393

local function profSkill(line)
    local slots = { safe(GetProfessions) }
    for i = 1, 6 do
        local idx = slots[i]
        if idx then
            local _, _, skill, _, _, _, l = safe(GetProfessionInfo, idx)
            if l == line then return skill or 0 end
        end
    end
    return 0
end
-- skinning skill a beast of this level needs (classic rule)
function ns.SkinReq(level)
    if level <= 10 then return 1 elseif level <= 20 then return (level - 10) * 10 end
    return level * 5
end

local zoneCont
function ns.FarmMe()
    if not zoneCont then zoneCont = {}; for _, z in pairs(ns.FISH_ZONES or {}) do zoneCont[z[1]] = z[3] end end
    return { level = safe(UnitLevel, "player") or 1, side = ns.Faction(), zone = safe(GetRealZoneText) or "",
             map = C_Map and safe(C_Map.GetBestMapForUnit, "player") or nil, -- zone names are localized, map ids aren't (QA)
             cont = ns.FishContinent and ns.FishContinent() or nil,
             skinning = profSkill(SKINNING), mining = profSkill(MINING), herb = profSkill(HERB) }
end

-- where you can farm an item now, best first:
-- { src, name, chance (%), lo, hi, kind d/s/n, elite, spot = { zone, x, y, spawns, "x,y ..." }, score }
function ns.FarmSources(id, me)
    me = me or ns.FarmMe()
    local out = {}
    for _, s in ipairs(ns.FARM and ns.FARM[id] or {}) do
        local src, ch, lo, hi, kind, side, elite = s[1], s[2] / 10, s[3], s[4], s[5], s[6], s[7]
        local ok, fit = side == "B" or side == me.side, 1
        if kind == "d" then
            if lo > me.level + 2 then ok = false end
            if elite == 1 then fit = fit * 0.3 end
            if hi < me.level - 12 then fit = fit * 0.8 end -- grey: quick kills but often fewer of them around
        elseif kind == "s" then
            ok = ok and me.skinning >= ns.SkinReq(hi) and lo <= me.level + 2
        else
            local name = ns.FARM_NAMES[src] or ""
            local mining = name:find("Vein") or name:find("Deposit")
            ok = ok and ((mining and me.mining > 0) or (not mining and me.herb > 0))
        end
        local spots = ok and ns.FARM_SPOTS and ns.FARM_SPOTS[src]
        if spots and spots[1] then
            local spot = spots[1]
            local function here(sp) return sp[1] == me.zone or (me.map ~= nil and ns.ZONE_MAP and ns.ZONE_MAP[sp[1]] == me.map) end
            for _, sp in ipairs(spots) do if here(sp) then spot = sp end end
            local near = here(spot) and 1.6 or (zoneCont and zoneCont[spot[1]] == me.cont) and 1.25 or 1
            out[#out + 1] = { src = src, name = ns.FARM_NAMES[src] or ("#" .. src), chance = ch, lo = lo, hi = hi, kind = kind, elite = elite,
                              spot = spot, near = near, score = ch * math.log(1 + math.min(spot[4], 40)) * fit * near }
        end
    end
    table.sort(out, function(a, b) return a.score > b.score end)
    for k = 1, math.min(3, #out) do -- the ones we show: the zone the client says they stand in (FishMap.lua), yours first
        local ok2, groups = pcall(function() return ns.FarmPlace and ns.FarmPlace(out[k].src) end) -- display only: never breaks the plan
        if ok2 and groups and groups[1] then
            local g = groups[1]
            for _, x in ipairs(groups) do if me.map and x.map == me.map then g = x end end
            out[k].spot = g
            -- the "near you" bonus by the client's zone, not the data's guess (QA: Felwood mobs counted as Darkshore)
            if me.map and out[k].near ~= 1.25 then
                local nearNow = g.map == me.map and 1.6 or 1
                out[k].score, out[k].near = out[k].score / out[k].near * nearNow, nearNow
            end
        end
    end
    table.sort(out, function(a, b) return a.score > b.score end)
    return out
end

-- the planning price of farming one: kills (or nodes) per item x a kill's worth of time; nil = you can't farm it now
function ns.FarmPrice(id, me)
    local s = ns.FarmSources(id, me)[1]
    if not s or s.chance <= 0 then return nil end
    return math.floor(100 / s.chance * ns.FARM_KILL + 0.5)
end

-- what the current quest wants, by monster: npc -> { { item, chance, left } }; for tooltips and name plates.
-- Farming and buying alike (the author: a bag over any mob that drops what the route needs, even if the plan buys it)
ns.farmNeed = {}
function ns.FarmNeedUpdate(q)
    local need = {}
    if q then
        local me = ns.FarmMe()
        for _, o in ipairs(q.objectives) do -- this stage's materials and what later stages want ("on the way")
            if (o.kind == "farm" or o.kind == "collect" or o.kind == "ah") and not o.done and (o.need or 0) > (o.got or 0) then
                for _, s in ipairs(ns.FarmSources(o.id, me)) do
                    need[s.src] = need[s.src] or {}
                    table.insert(need[s.src], { item = o.id, chance = s.chance, left = o.need - o.got, skin = s.kind == "s", buy = o.kind == "ah" })
                end
            end
        end
    end
    ns.farmNeed = need
end

-- the creature id inside a unit's GUID ("Creature-0-…-npcId-…"); nil for players, pets, or a hidden value
function ns.NpcID(unit)
    local ok, guid = pcall(UnitGUID, unit)
    if not ok or type(guid) ~= "string" or (issecretvalue and issecretvalue(guid)) then return nil end -- hidden in instances (Forever)
    local kind, _, _, _, _, id = strsplit("-", guid)
    if kind ~= "Creature" then return nil end
    return tonumber(id)
end

-- a monster's tooltip: what it drops for your quest
local function tooltipLines(tt, unit)
    local id = unit and ns.NpcID(unit)
    local list = id and ns.farmNeed[id]
    if not list then return end
    local line = ns.plan and ns.LINE_NAMES and ns.LINE_NAMES[ns.plan.line]
    for _, n in ipairs(list) do
        local item, ch = ns.ItemName and ns.ItemName(n.item) or n.item, math.floor(n.chance + 0.5)
        local fmt = n.skin and "Craftify: skin it for %s, chance %d%% (%s: need %d more)" or "Craftify: drops %s, chance %d%% (%s: need %d more)"
        tt:AddLine(string.format(ns.Tr(fmt), item, ch, ns.Tr(line or "the profession"), n.left), 0.4, 1, 0.45, true)
        if n.buy then tt:AddLine(ns.Tr("The plan buys it at the auction; farming it yourself saves gold."), 0.7, 0.7, 0.7, true) end
    end
end
if TooltipDataProcessor and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Unit then
    pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Unit, function(tt)
        if tt ~= GameTooltip then return end
        local ok, _, unit = pcall(tt.GetUnit, tt)
        if ok then pcall(tooltipLines, tt, unit) end
    end)
elseif GameTooltip and GameTooltip.HookScript then
    pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetUnit", function(tt) local _, unit = tt:GetUnit(); pcall(tooltipLines, tt, unit) end)
end

-- a small bag over the name plate of monsters that drop what your quest needs
local plates = {}
local function plateIcon(unit)
    local plate = C_NamePlate and C_NamePlate.GetNamePlateForUnit and safe(C_NamePlate.GetNamePlateForUnit, unit)
    if not plate or (plate.IsForbidden and plate:IsForbidden()) then return end
    local id = ns.NpcID(unit)
    local f = plates[plate]
    if id and ns.farmNeed[id] then
        if not f then
            -- our own frame on UIParent, only anchored to the plate: never a child of Blizzard's name plates (taint, as Nav.lua)
            f = CreateFrame("Frame", nil, UIParent); f:SetSize(18, 18); f:SetPoint("BOTTOM", plate, "TOP", 0, 2)
            f.t = f:CreateTexture(nil, "OVERLAY"); f.t:SetAllPoints(); f.t:SetTexture("Interface\\Icons\\INV_Misc_Bag_10")
            plates[plate] = f
        end
        f:Show()
    elseif f then f:Hide() end
end
local ev = CreateFrame("Frame")
pcall(ev.RegisterEvent, ev, "NAME_PLATE_UNIT_ADDED"); pcall(ev.RegisterEvent, ev, "NAME_PLATE_UNIT_REMOVED")
ev:SetScript("OnEvent", function(...) ns.Try("farm event", ns.FarmOnEvent, ...) end) -- errors logged (review #11)
ns.FarmOnEvent = (function(_, e, unit)
    if e == "NAME_PLATE_UNIT_ADDED" then pcall(plateIcon, unit)
    else
        local plate = C_NamePlate and C_NamePlate.GetNamePlateForUnit and safe(C_NamePlate.GetNamePlateForUnit, unit)
        if plate and plates[plate] then plates[plate]:Hide() end
    end
end)
function ns.FarmPlatesRefresh()
    for _, plate in ipairs(C_NamePlate and safe(C_NamePlate.GetNamePlates) or {}) do
        local u = rawget(plate, "namePlateUnitToken")
        if u then pcall(plateIcon, u) end
    end
end
