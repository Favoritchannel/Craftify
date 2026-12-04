-- CraftPath's own data, collected in game (information only: it reads what the game shows in windows you open
-- yourself, never clicks, buys or trains). The source for CraftPath's clean-room database (<project>\db, the author 2026-12-03):
--   profession window: every recipe of that profession, learned or not: output, reagents, grey skill, colour at your skill
--   trainer window:    every service with its skill requirement, cost and rank; the trainer and where it stands
--   merchant window:   every item with its price and stock; the vendor and where it stands
-- Saved in CraftPathDB.collect (SavedVariables); tools/sv_to_json.lua + build_db.py read it out of the game folder.
local _, ns = ...
local safe = ns.safe

local function store()
    CraftPathDB.collect = CraftPathDB.collect or {}
    local c = CraftPathDB.collect
    c.v = 1
    c.recipes, c.trainers, c.vendors, c.items = c.recipes or {}, c.trainers or {}, c.vendors or {}, c.items or {}
    return c
end

-- where you stand: the map id (language-free) and percent coordinates; nil inside instances
local function here()
    local map = C_Map and safe(C_Map.GetBestMapForUnit, "player")
    local pos = map and safe(C_Map.GetPlayerMapPosition, map, "player")
    if not pos then return map and { map } or nil end
    local x, y
    if pos.GetXY then x, y = pos:GetXY() end -- not `pos.GetXY and pos:GetXY()`: `and` keeps only the first value (y was lost)
    if not x then x, y = pos.x, pos.y end
    return { map, x and math.floor(x * 1000 + 0.5) / 10, y and math.floor(y * 1000 + 0.5) / 10 }
end

-- where you stood when a trainer's or vendor's window opened beats the shipped coordinates (the author: the minimap "?" for an
-- Undercity trainer sat away from him): same zone only, so a sub-map reading never moves an NPC across the world
function ns.ApplyCollectedPlaces()
    local c = CraftPathDB and CraftPathDB.collect
    if not c then return end
    local zoneOf = {}
    for name, id in pairs(ns.ZONE_MAP or {}) do zoneOf[id] = name end
    local function fix(npc, v)
        local at = type(v) == "table" and v.at
        local zone = type(at) == "table" and zoneOf[at[1]]
        if not (zone and type(at[2]) == "number" and type(at[3]) == "number") then return end
        for _, list in pairs(ns.TRAINERS or {}) do
            for _, t in ipairs(list) do if t[7] == npc and t[3] == zone then t[4], t[5] = at[2], at[3] end end
        end
        local p = ns.NPC_PLACES and ns.NPC_PLACES[npc]
        if p and p[2] == zone then p[3], p[4] = at[2], at[3] end
    end
    for npc, v in pairs(c.trainers or {}) do fix(npc, v) end
    for npc, v in pairs(c.vendors or {}) do fix(npc, v) end
end

-- name, quality and vendor sell price of an item the game has in its cache (asked again next time if not yet)
local function item(c, id)
    if not id or c.items[id] then return end
    local name, _, quality, _, _, _, _, _, _, _, sell = safe(GetItemInfo, id)
    if name then c.items[id] = { name, quality, sell or 0 } end
end

-- ---- profession window
function ns.CollectProfession()
    local api = C_TradeSkillUI
    if not api or not api.GetAllRecipeIDs then return 0 end
    if (api.IsTradeSkillLinked and safe(api.IsTradeSkillLinked)) or (api.IsTradeSkillGuild and safe(api.IsTradeSkillGuild)) then return 0 end
    local base = safe(api.GetBaseProfessionInfo)
    local line, skill = base and base.professionID, base and base.skillLevel
    if not line then return 0 end
    -- your skill from your profession list: switching professions in the window, the window's own info can briefly carry
    -- the other profession's skill (Tailoring recipes were seen "at 76", the Enchanting skill)
    local own = ns.Skill and ns.Skill(line)
    if type(own) == "number" and own > 0 then skill = own end
    local c, n = store(), 0
    for _, id in ipairs(safe(api.GetAllRecipeIDs) or {}) do
        local info = safe(api.GetRecipeInfo, id)
        if info then
            local r = c.recipes[id] or {}
            c.recipes[id] = r
            r.line, r.name, r.learned, r.grey, r.cat, r.ups = line, info.name, info.learned and true or nil, info.maxTrivialLevel, info.categoryID, info.numSkillUps
            local known = ns.RECIPES and ns.RECIPES[id]
            if skill and type(info.relativeDifficulty) == "number" and (not known or known[1] == line) then -- the colour at this skill (0 orange .. 3 grey): narrows the yellow/green skills
                r.seen = r.seen or {}
                r.seen[skill] = info.relativeDifficulty
            end
            if not r.regs and api.GetRecipeSchematic then -- reagents and output, once per recipe
                local s = safe(api.GetRecipeSchematic, id, false)
                if type(s) == "table" then
                    r.out, r.qmin, r.qmax = s.outputItemID, s.quantityMin, s.quantityMax
                    local regs = {}
                    for _, slot in ipairs(s.reagentSlotSchematics or {}) do
                        local first = slot.reagents and slot.reagents[1]
                        if first and first.itemID then regs[#regs + 1] = first.itemID; regs[#regs + 1] = slot.quantityRequired or 1; item(c, first.itemID) end
                    end
                    r.regs = regs
                    item(c, r.out)
                end
            end
            r.t = time()
            n = n + 1
        end
    end
    return n
end

-- ---- trainer window
function ns.CollectTrainer()
    local n = safe(GetNumTrainerServices) or 0
    local npc = ns.NpcID and ns.NpcID("npc")
    if n == 0 or not npc then return 0 end
    local c = store()
    local list = {}
    for i = 1, n do
        local name, sub, category = safe(GetTrainerServiceInfo, i)
        if type(name) == "string" and category ~= "header" then
            local skillName, skillRank = safe(GetTrainerServiceSkillReq, i)
            list[#list + 1] = { name, sub ~= "" and sub or nil, skillRank, safe(GetTrainerServiceCost, i), safe(GetTrainerServiceLevelReq, i), skillName }
        end
    end
    c.trainers[npc] = { name = safe(UnitName, "npc"), at = here(), services = list, t = time() }
    -- your price factor at trainers (reputation discounts, perks): a rank's price against its base (the author pays 0.9x)
    local ratios = {}
    for _, sv in ipairs(list) do
        for cap, word in pairs(ns.RANK_NAME or {}) do
            local base = ns.RANK_COST and ns.RANK_COST[cap]
            if base and base > 0 and type(sv[4]) == "number" and sv[4] > 0 and (sv[1]:find(word, 1, true) or sv[1]:find(ns.Tr(word), 1, true)) then
                ratios[#ratios + 1] = sv[4] / base
            end
        end
    end
    if ratios[1] then -- per character (each pays his own: the author's main 0.9x, his alt full price) and per trainer, for the database
        table.sort(ratios)
        local f = ratios[math.ceil(#ratios / 2)]
        CraftPathCharDB.trainerFactor, c.trainers[npc].f = f, f
    end
    ns.ApplyCollectedPlaces()
    return #list
end

-- the rank a trainer service teaches (the cap it raises to), or nil (review #13: by what it requires, not by English words
-- like "Journeyman"): not one of our recipes, and the skill it needs (50/125/200) or the character level (5/10/20/35;
-- Apprentice = skill 0, level 5 -> 75, QA 12-05: without it no opened trainer ever counted as teaching the profession)
local RANK_BY_SKILL, RANK_BY_LEVEL = { [50] = 150, [125] = 225, [200] = 300 }, { [5] = 75, [10] = 150, [20] = 225, [35] = 300 }
function ns.TrainerRankCap(i, isRecipe)
    if isRecipe then return nil end
    local _, skill = safe(GetTrainerServiceSkillReq, i)
    local level = GetTrainerServiceLevelReq and safe(GetTrainerServiceLevelReq, i)
    skill = tonumber(skill) or 0
    if skill > 0 then return RANK_BY_SKILL[skill] end -- a recipe we don't have data for needs some other skill
    return RANK_BY_LEVEL[tonumber(level) or -1]
end

-- ---- merchant window
function ns.CollectMerchant()
    local n = safe(GetMerchantNumItems) or 0
    local npc = ns.NpcID and ns.NpcID("npc")
    if n == 0 or not npc then return 0 end
    local c = store()
    local goods = {}
    for i = 1, n do
        local id = GetMerchantItemID and safe(GetMerchantItemID, i)
        if not id then
            local link = safe(GetMerchantItemLink, i)
            id = link and tonumber(link:match("item:(%d+)"))
        end
        local price, quantity, available, extended
        local info = C_MerchantFrame and C_MerchantFrame.GetItemInfo and safe(C_MerchantFrame.GetItemInfo, i) -- the modern API: a table
        if type(info) == "table" then
            price, quantity, available, extended = info.price, info.stackCount, info.numAvailable, info.hasExtendedCost
        elseif GetMerchantItemInfo then
            local _
            _, _, price, quantity, available, _, _, extended = safe(GetMerchantItemInfo, i)
        end
        if id and price then
            goods[id] = { price, quantity or 1, available or -1, extended and true or nil } -- price for `quantity` units; -1 = unlimited
            item(c, id)
        end
    end
    c.vendors[npc] = { name = safe(UnitName, "npc"), at = here(), goods = goods, t = time() }
    ns.ApplyCollectedPlaces()
    if ns.LimitedReset then ns.LimitedReset() end -- what's limited may have changed
    -- your price factor at vendors (reputation discount): unit price against the data's base price (the author pays 0.9x)
    local ratios = {}
    for id, g in pairs(goods) do
        local base = ns.VENDOR_MATS and ns.VENDOR_MATS[id] and ns.VENDOR_MATS[id][1]
        if base and base > 0 and not g[4] then ratios[#ratios + 1] = (g[1] / math.max(1, g[2])) / base end
    end
    if #ratios >= 3 then
        table.sort(ratios)
        local f = ratios[math.ceil(#ratios / 2)]
        CraftPathCharDB.vendorFactor, c.vendors[npc].f = f, f
    end
    return n
end

-- limited supply ("(3)" in the merchant window): never planned as a vendor source; crafted or bought at the auction
-- instead, a vendor's few are a bonus the merchant glow points at (the author: "0/153 from Sovik", who has 3)
ns.LIMITED = { [4357] = true, [4364] = true } -- Rough / Coarse Blasting Powder (Sovik, seen in game)
-- limited only when EVERY vendor seen with it sells it limited (review: one limited seller hid the unlimited ones);
-- memoized until a merchant window is read again
local limMemo = {}
function ns.LimitedVendor(id)
    if ns.LIMITED[id] then return true end
    local m = limMemo[id]
    if m ~= nil then return m end
    local c = CraftPathDB and CraftPathDB.collect
    local limited, unlimited = false, false
    for _, v in pairs(c and c.vendors or {}) do
        local g = v.goods and v.goods[id]
        if g then if (g[3] or -1) >= 0 then limited = true else unlimited = true end end
    end
    limMemo[id] = limited and not unlimited
    return limMemo[id]
end
function ns.LimitedReset() limMemo = {} end
-- what trainers charge you against their base price (1 until a trainer window was seen)
function ns.TrainerFactor()
    local f = CraftPathCharDB and CraftPathCharDB.trainerFactor
    return (type(f) == "number" and f > 0.5 and f <= 1.2) and f or 1
end

-- what vendors charge you against the base price (1 until a vendor window was seen)
function ns.VendorFactor()
    local f = CraftPathCharDB and CraftPathCharDB.vendorFactor
    return (type(f) == "number" and f > 0.5 and f <= 1.2) and f or 1
end

function ns.CollectStats()
    local c = CraftPathDB and CraftPathDB.collect
    local function count(t) local k = 0; for _ in pairs(t or {}) do k = k + 1 end; return k end
    return c and count(c.recipes) or 0, c and count(c.trainers) or 0, c and count(c.vendors) or 0, c and count(c.items) or 0
end

-- the windows: read once they've filled (their list arrives a moment after the open event); a burst counts once
local pending = {}
local function soon(key, fn)
    if pending[key] then return end
    pending[key] = true
    C_Timer.After(0.5, function() pending[key] = nil; pcall(fn) end)
end
local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRAINER_SHOW", "TRAINER_UPDATE", "MERCHANT_SHOW", "MERCHANT_UPDATE" }) do
    pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(...) ns.Try("collect event", ns.CollectOnEvent, ...) end) -- errors logged (review #11)
ns.CollectOnEvent = (function(_, e)
    if not CraftPathDB then return end
    if e == "PLAYER_LOGIN" then ns.ApplyCollectedPlaces()
    elseif e == "TRADE_SKILL_SHOW" or e == "TRADE_SKILL_LIST_UPDATE" then soon("prof", ns.CollectProfession)
    elseif e == "TRAINER_SHOW" or e == "TRAINER_UPDATE" then soon("trainer", ns.CollectTrainer)
    else soon("merchant", ns.CollectMerchant) end
end)
