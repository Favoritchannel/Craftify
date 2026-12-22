-- Craftify. Copyright (c) 2026 Favoritchannel. License: GPL-2.0-or-later (see LICENSE and NOTICE).
-- Craftify's own data, collected in game (information only: it reads what the game shows in windows you open
-- yourself, never clicks, buys or trains). The source for Craftify's clean-room database:
--   profession window: every recipe of that profession, learned or not: output, reagents, grey skill, colour at your skill
--   trainer window:    every service with its skill requirement, cost and rank; the trainer and where it stands
--   merchant window:   every item with its price and stock; the vendor and where it stands
-- Saved in CraftifyDB.collect (SavedVariables); tools/sv_to_json.lua reads it out of the game folder.
-- The full collection is a developer switch (/craftify dev collect on): players keep only what Craftify reads back
-- (trainer and vendor spots, limited stock, your loot, writs, the game's text for recipes our data has no source for);
-- everything else comes from the shipped Data_*.lua tables. A big saved file slows every login, /reload and logout.
local _, ns = ...
local safe = ns.safe

function ns.DevCollect() return CraftifyDB and CraftifyDB.devCollect == true end
local function store()
    CraftifyDB.collect = CraftifyDB.collect or {}
    local c = CraftifyDB.collect
    c.v = c.v or 2
    c.recipes, c.trainers, c.vendors, c.items = c.recipes or {}, c.trainers or {}, c.vendors or {}, c.items or {}
    return c
end
-- the colours a recipe was seen in: col[colour + 1] = { lowest skill, highest skill } (0 orange .. 3 grey); was a
-- seen[skill] = colour list of up to 300 entries per recipe
local function sawColour(r, skill, colour)
    r.col = r.col or {}
    local k = colour + 1
    local x = r.col[k]
    if not x then r.col[k] = { skill, skill }
    else x[1], x[2] = math.min(x[1], skill), math.max(x[2], skill) end
end
-- once per load (ADDON_LOADED): old seen lists become col; without the developer switch only what the add-on reads stays
function ns.CompactCollect()
    local c = CraftifyDB and CraftifyDB.collect
    if type(c) ~= "table" then return end
    local dev = ns.DevCollect()
    if c.v == 2 and c.dev == dev then return end
    for id, r in pairs(c.recipes or {}) do
        if type(r) ~= "table" then c.recipes[id] = nil
        elseif dev then
            for sk, colour in pairs(r.seen or {}) do if type(sk) == "number" and type(colour) == "number" then sawColour(r, sk, colour) end end
            r.seen, r.t, r.cat, r.ups = nil, nil, nil, nil
        elseif type(r.src) == "string" then c.recipes[id] = { src = r.src } -- CollectedSource
        else c.recipes[id] = nil end
    end
    if not dev then
        c.items, c.mapBounds, c.taxi, c.catch = {}, nil, nil, nil
        for _, t in pairs(c.trainers or {}) do if type(t) == "table" then t.services = nil end end
        for _, v in pairs(c.vendors or {}) do if type(v) == "table" then v.goods = ns.KeepGoods(v.goods) end end
    end
    c.v, c.dev = 2, dev
end
-- a player's vendor record keeps only the stock of what LimitedVendor is asked about (vendor materials, limited herbs)
function ns.KeepGoods(goods)
    if type(goods) ~= "table" then return nil end
    local out
    for id, g in pairs(goods) do
        if (ns.VENDOR_MATS and ns.VENDOR_MATS[id]) or (ns.VENDOR_LIMITED and ns.VENDOR_LIMITED[id]) or ns.LIMITED[id] then out = out or {}; out[id] = g end
    end
    return out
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

-- shipped VMaNGOS positions are world yards (rows marked w = continent 0/1); the client turns them into the zone map's
-- percent (no zone-bounds table ships). Without map data the spot is the zone's middle (approx) until
-- the next pass (login, a trainer/vendor window). The world point is kept in row.wx/wy, so a pass can always redo it.
local PLACE_XY = { TRAINERS = 4, NPC_PLACES = 3, FISH_PLACES = 4, DOORS = 2 } -- index of x; zone is the field before it
function ns.WorldPlaces()
    local function one(r, i)
        if r.w == nil then return end
        r.wx, r.wy = r.wx or r[i], r.wy or r[i + 1]
        local ui = ns.ZONE_MAP and ns.ZONE_MAP[r[i - 1]]
        local _, pos = nil, nil
        if ui and C_Map and C_Map.GetMapPosFromWorldPos and CreateVector2D then
            _, pos = safe(C_Map.GetMapPosFromWorldPos, r.w, CreateVector2D(r.wx, r.wy), ui)
        end
        local x, y = type(pos) == "table" and pos.x, type(pos) == "table" and pos.y
        if x and y and not ns.Secret(x, y) and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
            r[i], r[i + 1], r.approx, r.ok = math.floor(x * 1000 + 0.5) / 10, math.floor(y * 1000 + 0.5) / 10, nil, true
        elseif not (r.ok or r.approx) then
            r[i], r[i + 1], r.approx = 50, 50, true
        end
    end
    for key, i in pairs(PLACE_XY) do
        local t = ns[key]
        if key == "TRAINERS" then
            for _, list in pairs(t or {}) do for _, r in ipairs(list) do one(r, i) end end
        else
            for _, r in pairs(t or {}) do one(r, i) end
        end
    end
end

-- uiMap bounds of every zone, from the client (for the data build: zone names of world points without any
-- third-party table); read-only C_Map calls, once per login
function ns.CollectMapBounds()
    if not ns.DevCollect() or not (C_Map and C_Map.GetMapChildrenInfo and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return end
    local o = {}
    for _, cont in ipairs({ 1414, 1415 }) do
        for _, m in ipairs(safe(C_Map.GetMapChildrenInfo, cont, nil, true) or {}) do
            local a, p = safe(C_Map.GetWorldPosFromMapPos, m.mapID, CreateVector2D(0, 0))
            local _, q = safe(C_Map.GetWorldPosFromMapPos, m.mapID, CreateVector2D(1, 1))
            if type(p) == "table" and type(q) == "table" and p.x and q.x and not ns.Secret(p.x, p.y, q.x, q.y) then
                o[m.mapID] = { m.name, a, p.x, p.y, q.x, q.y }
            end
        end
    end
    if next(o) then store().mapBounds = o end
end

-- where you stood when a trainer's or vendor's window opened beats the shipped coordinates:
-- same zone only, so a sub-map reading never moves an NPC across the world
function ns.ApplyCollectedPlaces()
    ns.WorldPlaces()
    local c = CraftifyDB and CraftifyDB.collect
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
    if not id or c.items[id] or not ns.DevCollect() then return end
    local name, _, quality, _, _, _, _, _, _, _, sell = safe(GetItemInfo, id)
    if name then c.items[id] = { name, quality, sell or 0 } end
end

-- developer: ask the game for every item in the shipped table (name, quality, vendor sell price; the shipped prices of
-- Forever's own items can be wrong), STEP items every 0.5 s (gentle on the server's item queries, like browsing a loot
-- list); up to 3 more passes get the items the server had to send
local STEP = 40
function ns.SweepItems(done)
    if not ns.DevCollect() then print(ns.CHAT .. ns.Tr("turn on /craftify dev collect on first.")); return end
    local c, ids = store(), {}
    for id in pairs(ns.ITEMS or {}) do if id > 0 then ids[#ids + 1] = id end end -- real items only
    table.sort(ids)
    local i, pass, missed, wrong, read = 1, 1, {}, 0, 0
    local function step()
        for _ = 1, STEP do
            local id = ids[i]
            if not id then break end
            i = i + 1
            local name, _, quality, _, _, _, _, _, _, _, sell = safe(GetItemInfo, id)
            if name then
                c.items[id] = { name, quality, sell or 0 }; read = read + 1
                if (sell or 0) ~= ns.ITEMS[id][2] then wrong = wrong + 1 end
            else
                missed[#missed + 1] = id
                if C_Item and C_Item.RequestLoadItemDataByID then safe(C_Item.RequestLoadItemDataByID, id) end
            end
        end
        if ids[i] then C_Timer.After(0.5, step); return end
        if pass < 4 and #missed > 0 then
            print(ns.CHAT .. string.format(ns.Tr("pass %d: %d items still loading from the server, asking again in 5 s."), pass, #missed))
            ids, i, pass, missed = missed, 1, pass + 1, {}; C_Timer.After(5, step); return
        end -- the server sends rare items slowly
        print(ns.CHAT .. string.format(ns.Tr("items read: %d, vendor price differs from our data: %d, not loaded: %d."), read, wrong, #missed))
        if done then done(wrong, #missed) end
    end
    print(ns.CHAT .. string.format(ns.Tr("reading the vendor price of %d items, about %d s. Keep playing, a line here says when it's done."), #ids, math.ceil(#ids / STEP * 0.5)))
    step()
end

-- ---- profession window
-- players: only recipes the shipped data has no source for, the game's "where from" text, each asked once a session.
-- Developer switch: every recipe once per profession and skill, PER_FRAME recipes a frame (a full read froze the game).
local askedSrc, collectedAt, PER_FRAME = {}, {}, 40
function ns.CollectProfession()
    local api = C_TradeSkillUI
    if not api or not api.GetAllRecipeIDs then return 0 end
    if (api.IsTradeSkillLinked and safe(api.IsTradeSkillLinked)) or (api.IsTradeSkillGuild and safe(api.IsTradeSkillGuild)) then return 0 end
    local base = safe(api.GetBaseProfessionInfo)
    local line, skill = base and base.professionID, base and base.skillLevel
    if not line or line == 0 then return 0 end -- 0: the client briefly reports no profession
    -- your skill from your profession list: switching professions in the window, the window's own info can briefly carry
    -- the other profession's skill (Tailoring recipes were seen "at 76", the Enchanting skill)
    local own = ns.Skill and ns.Skill(line)
    if type(own) == "number" and own > 0 then skill = own end
    local c, n = store(), 0
    local ids = safe(api.GetAllRecipeIDs) or {}
    if not ns.DevCollect() then
        for _, id in ipairs(ids) do
            local known = ns.RECIPES and ns.RECIPES[id]
            if not askedSrc[id] and (not known or known[8] == "?") and not (c.recipes[id] and c.recipes[id].src) and api.GetRecipeSourceText then
                askedSrc[id] = true
                local t = safe(api.GetRecipeSourceText, id)
                if type(t) == "string" and t ~= "" and not ns.Secret(t) then c.recipes[id] = { src = t }; n = n + 1 end
            end
        end
        return n
    end
    if collectedAt[line] == skill then return 0 end
    collectedAt[line] = skill
    local i = 0
    local function chunk()
        for _ = 1, PER_FRAME do
            i = i + 1
            local id = ids[i]
            if not id then return end
            ns.CollectRecipe(c, api, id, line, skill)
        end
        C_Timer.After(0, function() ns.Try("collect recipes", chunk) end)
    end
    chunk()
    return #ids
end
function ns.CollectRecipe(c, api, id, line, skill)
    do
        local info = safe(api.GetRecipeInfo, id)
        if info then
            local r = c.recipes[id] or {}
            c.recipes[id] = r
            r.line, r.name, r.learned, r.grey = line, info.name, info.learned and true or nil, info.maxTrivialLevel
            local known = ns.RECIPES and ns.RECIPES[id]
            if skill and type(info.relativeDifficulty) == "number" and (not known or known[1] == line) then -- the colour at this skill (0 orange .. 3 grey): narrows the yellow/green skills
                sawColour(r, skill, info.relativeDifficulty)
            end
            if (not r.regs or time() - (r.regsT or 0) > 86400) and api.GetRecipeSchematic then -- reagents and output, re-read once a day: a hotfix can change them
                r.regsT = time()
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
            if not r.src and not info.learned and api.GetRecipeSourceText then -- where the game says the recipe comes from
                local t = safe(api.GetRecipeSourceText, id)
                if type(t) == "string" and t ~= "" and not ns.Secret(t) then r.src = t end
            end
        end
    end
end

-- the game's own "where from" text of a recipe (collected above), one line without colour codes; nil if never seen
function ns.CollectedSource(spell)
    local r = CraftifyDB and CraftifyDB.collect and CraftifyDB.collect.recipes and CraftifyDB.collect.recipes[spell]
    local t = r and type(r.src) == "string" and r.src
    if not t then return nil end
    t = t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|n", " · "):gsub("\n", " · ")
    t = t:gsub("^[%s·]+", ""):gsub("[%s·]+$", "")
    return t ~= "" and t or nil
end

local function median(t) table.sort(t); return t[math.ceil(#t / 2)] end -- the lower middle (price factors)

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
    c.trainers[npc] = { name = safe(UnitName, "npc"), at = here(), services = ns.DevCollect() and list or nil, t = time() }
    -- your price factor at trainers (reputation discounts, perks): a rank's price against its base
    local ratios = {}
    for _, sv in ipairs(list) do
        for cap, word in pairs(ns.RANK_NAME or {}) do
            local base = ns.RANK_COST and ns.RANK_COST[cap]
            if base and base > 0 and type(sv[4]) == "number" and sv[4] > 0 and (sv[1]:find(word, 1, true) or sv[1]:find(ns.Tr(word), 1, true)) then
                ratios[#ratios + 1] = sv[4] / base
            end
        end
    end
    if ratios[1] then -- per character and per trainer, for the database
        local f = median(ratios)
        CraftifyCharDB.trainerFactor, c.trainers[npc].f = f, f
        CraftifyCharDB.npcFactor = CraftifyCharDB.npcFactor or {}
        CraftifyCharDB.npcFactor[npc] = f
    end
    ns.ApplyCollectedPlaces()
    return #list
end

-- the rank a trainer service teaches (the cap it raises to), or nil (by what it requires, not by English words
-- like "Journeyman"): not one of our recipes, and the skill it needs (50/125/200) or the character level (5/10/20/35;
-- Apprentice = skill 0, level 5 -> 75: without it no opened trainer would count as teaching the profession)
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
-- one merchant item: price (for `quantity` units), quantity, stock (-1 = unlimited), extended cost, name; the modern table
-- API where the client has it (also the bulk buy in ProfOpen.lua)
function ns.MerchantInfo(i)
    local info = C_MerchantFrame and C_MerchantFrame.GetItemInfo and safe(C_MerchantFrame.GetItemInfo, i)
    if type(info) == "table" then return info.price, info.stackCount, info.numAvailable, info.hasExtendedCost, info.name end
    if GetMerchantItemInfo then
        local name, _, price, quantity, available, _, _, extended = safe(GetMerchantItemInfo, i)
        return price, quantity, available, extended, name
    end
end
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
        local price, quantity, available, extended = ns.MerchantInfo(i)
        if id and price then
            goods[id] = { price, quantity or 1, available or -1, extended and true or nil } -- price for `quantity` units; -1 = unlimited
            item(c, id)
        end
    end
    c.vendors[npc] = { name = safe(UnitName, "npc"), at = here(), goods = ns.DevCollect() and goods or ns.KeepGoods(goods), t = time() }
    ns.ApplyCollectedPlaces()
    if ns.LimitedReset then ns.LimitedReset() end -- what's limited may have changed
    -- your price factor at vendors (reputation discount): unit price against the data's base price
    local ratios = {}
    for id, g in pairs(goods) do
        local base = ns.VENDOR_MATS and ns.VENDOR_MATS[id] and ns.VENDOR_MATS[id][1]
        if base and base > 0 and not g[4] then ratios[#ratios + 1] = (g[1] / math.max(1, g[2])) / base end
    end
    if #ratios >= 3 then
        local f = median(ratios)
        CraftifyCharDB.vendorFactor, c.vendors[npc].f = f, f
        CraftifyCharDB.npcFactor = CraftifyCharDB.npcFactor or {}
        CraftifyCharDB.npcFactor[npc] = f
    end
    return n
end

-- limited supply ("(3)" in the merchant window): never planned as a vendor source; crafted or bought at the auction
-- instead, a vendor's few are a bonus the merchant glow points at
ns.LIMITED = { [4357] = true, [4364] = true } -- Rough / Coarse Blasting Powder (Sovik, seen in game)
-- limited only when EVERY vendor seen with it sells it limited (one limited seller must not hide the unlimited ones);
-- memoized until a merchant window is read again
local limMemo = {}
function ns.LimitedVendor(id)
    if ns.LIMITED[id] then return true end
    local m = limMemo[id]
    if m ~= nil then return m end
    local c = CraftifyDB and CraftifyDB.collect
    local limited, unlimited = false, false
    for _, v in pairs(c and c.vendors or {}) do
        local g = v.goods and v.goods[id]
        if g then if (g[3] or -1) >= 0 then limited = true else unlimited = true end end
    end
    if not limited and not unlimited then limited = ns.VENDOR_LIMITED and ns.VENDOR_LIMITED[id] or false end -- no window seen: the world data (herbs: 1-4)
    limMemo[id] = limited and not unlimited
    return limMemo[id]
end
function ns.LimitedReset() limMemo = {} end
-- what trainers / vendors charge you against their base price (1 until such a window was seen). Discounts follow each
-- NPC's faction reputation, so an NPC you opened keeps its own factor; any other gets the last one seen
local function valid(f) return type(f) == "number" and f > 0.5 and f <= 1.2 end
local function factor(k, npc)
    local own = npc and CraftifyCharDB and CraftifyCharDB.npcFactor and CraftifyCharDB.npcFactor[npc]
    if valid(own) then return own end
    local f = CraftifyCharDB and CraftifyCharDB[k]
    return valid(f) and f or 1
end
function ns.TrainerFactor(npc) return factor("trainerFactor", npc) end
function ns.VendorFactor(npc) return factor("vendorFactor", npc) end

-- ---- Craftsman's Writs and Waylaid Crates. What you see in bags, auction results and
-- tooltips, the writ quest and its hand-in, and the rewards you actually got: nothing is guessed.
local function wstore()
    local c = store()
    c.writs, c.crates, c.writPrefix, c.cratePrefix = c.writs or {}, c.crates or {}, c.writPrefix or {}, c.cratePrefix or {}
    return c
end
local function locale() return (GetLocale and safe(GetLocale)) or "enUS" end
local function zoneKey(map)
    for name, id in pairs(ns.ZONE_MAP or {}) do if id == map then return name end end
end
local function clean(t)
    if type(t) ~= "string" or (issecretvalue and issecretvalue(t)) then return nil end
    return (t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end
-- a crafted item by a name spelled a little differently (a writ says "Elixir of Ogre's Strength", the item is
-- "Elixir of Ogre Strength"): the same letters with spaces and punctuation dropped, else at most 2 letters apart and
-- the only one that close. Asked once per name.
local nearOf, nearList = {}, nil
local function squash(s) return (s:lower():gsub("[%s%p]", "")) end
local function apart(a, b, max) -- edit distance, given up above max
    if math.abs(#a - #b) > max then return max + 1 end
    local prev = {}
    for j = 0, #b do prev[j] = j end
    for i = 1, #a do
        local cur, low = { [0] = i }, i
        for j = 1, #b do
            cur[j] = math.min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a:byte(i) == b:byte(j) and 0 or 1))
            if cur[j] < low then low = cur[j] end
        end
        if low > max then return max + 1 end
        prev = cur
    end
    return prev[#b]
end
function ns.ProductNear(name)
    if type(name) ~= "string" or name == "" then return nil end
    if nearOf[name] ~= nil then return nearOf[name] or nil end
    if not nearList then
        nearList = {}
        for _, r in pairs(ns.RECIPES or {}) do
            local id = r[2] or 0
            if id > 0 and not nearList[id] then
                local n = (C_Item and C_Item.GetItemNameByID and safe(C_Item.GetItemNameByID, id)) or (ns.ITEMS and ns.ITEMS[id] and ns.ITEMS[id][1])
                if type(n) == "string" and n ~= "" then nearList[id] = squash(n) end
            end
        end
    end
    local key, best, bestD, tie = squash(name), nil, 3, false
    for id, n in pairs(nearList) do
        local d = n == key and 0 or (#key >= 6 and apart(key, n, 2) or 3)
        if d < bestD or (d == bestD and best and id < best and d == 0) then best, bestD, tie = id, d, false
        elseif d == bestD and d < 3 and d > 0 then tie = true end
    end
    if tie then best = nil end
    nearOf[name] = best or false
    return best
end
-- an item by its name in your client (or our English name): the client's cache first, then our items and the recipes'
-- materials and products by their client names (rebuilt at most every 30 s on a miss, names arrive late)
local nameIdx, nameAt
function ns.ItemByName(name)
    if type(name) ~= "string" or name == "" then return nil end
    local id = C_Item and C_Item.GetItemInfoInstant and safe(C_Item.GetItemInfoInstant, name)
    if type(id) == "number" and id > 0 then return id end
    local key, now = name:lower(), safe(GetTime) or 0
    if not nameIdx or (not nameIdx[key] and now - (nameAt or 0) >= 30) then
        nameIdx, nameAt = {}, now
        for iid, it in pairs(ns.ITEMS or {}) do
            local k = type(it[1]) == "string" and it[1]:lower()
            if k and (not nameIdx[k] or iid < nameIdx[k]) then nameIdx[k] = iid end
        end
        local ids = {}
        for _, r in pairs(ns.RECIPES or {}) do
            for i = 1, #(r[10] or {}), 2 do ids[r[10][i]] = true end
            if (r[2] or 0) > 0 then ids[r[2]] = true end
        end
        for iid in pairs(ids) do
            local n = C_Item and C_Item.GetItemNameByID and safe(C_Item.GetItemNameByID, iid)
            if type(n) == "string" and n ~= "" then nameIdx[n:lower()] = iid end
        end
    end
    return nameIdx[key]
end
-- the bundle lines of a crate, "- 20 Strange Dust" in any language: { { id, n, name } } (id nil until the name resolves)
function ns.ParseBundles(text)
    local out = {}
    if type(text) ~= "string" then return out end
    for line in (text .. "\n"):gmatch("([^\r\n]*)\r?\n") do
        line = (clean(line) or ""):gsub("\226\128[\147\148\162]", "-") -- en/em dash, bullet
        local n, name = line:match("^%s*%-%s*(%d+)%s*[xX]?%s+(.-)[%s%.,;]*$")
        if n and name ~= "" then out[#out + 1] = { id = ns.ItemByName(name), n = tonumber(n), name = name } end
    end
    return out
end
local batch -- SeenBags / SeenBrowse / WritNet: the writ board is built once after the whole list, not once per writ
function ns.SeenBatch(fn, force)
    batch = false
    local ok, err = pcall(fn)
    local any = batch
    batch = nil
    if any or force then ns.BuildWrits() end
    if not ok then error(err, 0) end
end
local function textOf(lines)
    if type(lines) == "function" then lines = lines() end
    if type(lines) ~= "table" then return nil end
    local t = {}
    for _, l in ipairs(lines) do t[#t + 1] = clean(type(l) == "table" and l.leftText or l) end
    return table.concat(t, "\n")
end
local function spellText(id) -- the crate's use spell description (the bundle list)
    local get = (C_Item and C_Item.GetItemSpell) or GetItemSpell
    local _, spell = get and safe(get, id)
    local d = spell and C_Spell and C_Spell.GetSpellDescription and safe(C_Spell.GetSpellDescription, spell)
    return clean(d)
end
-- a writ or crate seen (bags, auction, tooltip): recorded with what it asks for; returns "writ" / "crate" / nil.
-- lines: tooltip lines (table or a function giving them, read only for crates)
function ns.SeenItem(id, lines, src)
    if type(id) ~= "number" or ns.SEALED_IDS[id] then return nil end
    local name = clean(C_Item and C_Item.GetItemNameByID and safe(C_Item.GetItemNameByID, id))
    if not name or name == "" then return nil end
    local c, loc = wstore(), locale()
    local seedW = ns.WritSeedIds()[id]
    if seedW and not c.writPrefix[loc] then c.writPrefix[loc] = name:match("^(.-)%s*:") end -- the client's word for "Craftsman's Writ"
    local wp = c.writPrefix[loc] or "Craftsman's Writ"
    if seedW or name:find(wp, 1, true) == 1 then
        local r = c.writs[id] or {}
        c.writs[id] = r
        r.name, r.seen, r.src = name, time(), r.src or {}
        r.src[src or "tip"] = time()
        if (r.item or 0) == 0 then
            local rest = name:sub(#wp + 1):gsub("^[%s:%-]+", "")
            r.item = ns.ProductByName(rest) or ns.ItemByName(rest) or ns.ProductNear(rest) or r.item
        end
        if batch == nil then ns.BuildWrits() else batch = true end
        return "writ"
    end
    if ns.CRATE_IDS[id] and not c.cratePrefix[loc] then c.cratePrefix[loc] = name:match("^(.-)%s*:") end
    local cp = c.cratePrefix[loc] or "Waylaid"
    if ns.CRATE_IDS[id] or c.crates[id] or name:find(cp, 1, true) then
        local r = c.crates[id] or {}
        c.crates[id] = r
        r.name, r.seen, r.suffix = name, time(), r.suffix or name:match(":%s*(.+)$")
        local b = ns.ParseBundles(textOf(lines))
        if not b[1] then b = ns.ParseBundles(spellText(id)) end
        if b[1] then r.bundles = b end
        return "crate"
    end
end
function ns.SeenTip(_, data) -- any item tooltip (UI.lua)
    if type(data) == "table" then ns.SeenItem(data.id, data.lines, "tip") end
end
function ns.SeenBags()
    local api = C_Container
    if not (api and api.GetContainerNumSlots and api.GetContainerItemInfo) then return end
    if batch == nil then return ns.SeenBatch(ns.SeenBags) end
    for bag = 0, 4 do
        for slot = 1, safe(api.GetContainerNumSlots, bag) or 0 do
            local info = safe(api.GetContainerItemInfo, bag, slot)
            if type(info) == "table" and info.itemID then
                ns.SeenItem(info.itemID, function()
                    local d = C_TooltipInfo and C_TooltipInfo.GetBagItem and safe(C_TooltipInfo.GetBagItem, bag, slot)
                    return d and d.lines
                end, "bag")
            end
        end
    end
end
-- auction browse results (any search you make): writs and crates recorded, their cheapest lot kept as a price
function ns.SeenBrowse()
    if batch == nil then return ns.SeenBatch(ns.SeenBrowse) end
    local list = C_AuctionHouse and C_AuctionHouse.GetBrowseResults and safe(C_AuctionHouse.GetBrowseResults)
    for _, r in ipairs(type(list) == "table" and list or {}) do
        local id = r.itemKey and r.itemKey.itemID
        if ns.SeenItem(id, nil, "ah") and (r.minPrice or 0) > 0 then CraftifyDB.scanned[id] = { r.minPrice, time(), "b", nil, r.totalQuantity } end
    end
end
-- the writ record of a quest: by its quest id, else by its title (the quest is named like the writ)
local function writOfQuest(qid, title)
    local c = wstore()
    for _, r in pairs(c.writs) do if qid and r.quest == qid then return r end end
    title = clean(title)
    if not title then return nil end
    for id, r in pairs(c.writs) do if r.name == title then return r, id end end
    for id in pairs(ns.WritSeedIds()) do
        if C_Item and C_Item.GetItemNameByID and safe(C_Item.GetItemNameByID, id) == title then
            ns.SeenItem(id, nil, "quest")
            return c.writs[id], id
        end
    end
end
-- the hand-in zone named in the quest text: the longest client zone name found in it
local function zoneIn(text)
    local best, len
    for key in pairs(ns.ZONE_MAP or {}) do
        local n = ns.ZoneName(key)
        if n and text:find(n, 1, true) and #n > (len or 0) then best, len = key, #n end
    end
    return best
end
local lastTurnIn
function ns.CollectWritQuest(e, a1, a2, a3)
    if e == "QUEST_DETAIL" then -- the writ was opened: its quest, the task text and the hand-in zone
        local qid = GetQuestID and safe(GetQuestID)
        local r = writOfQuest(qid, GetTitleText and safe(GetTitleText))
        if not r then return end
        local qt = clean(GetQuestText and safe(GetQuestText)) or ""
        local obj = clean(GetObjectiveText and safe(GetObjectiveText)) or ""
        local text = qt .. "\n" .. obj
        r.quest = qid or r.quest
        r.zone = r.at and r.zone or zoneIn(text) or r.zone
        r.task = obj:sub(1, 200)
        r.src.quest = time()
    elseif e == "QUEST_ACCEPTED" then -- (questID) or (logIndex, questID): the count it asks for
        local qid = type(a2) == "number" and a2 or a1
        local r = writOfQuest(qid, C_QuestLog and C_QuestLog.GetTitleForQuestID and safe(C_QuestLog.GetTitleForQuestID, qid))
        if not r then return end
        r.quest = qid
        local obj = C_QuestLog and C_QuestLog.GetQuestObjectives and safe(C_QuestLog.GetQuestObjectives, qid)
        local o = type(obj) == "table" and obj[1]
        if o and type(o.numRequired) == "number" and o.numRequired > 0 then r.n = o.numRequired end
    elseif e == "QUEST_COMPLETE" or e == "QUEST_PROGRESS" then -- at the customer: who and where
        local r = writOfQuest(GetQuestID and safe(GetQuestID))
        if not r then return end
        local at = here()
        r.npc, r.npcName, r.at = ns.NpcID and ns.NpcID("npc"), clean(safe(UnitName, "npc")), at
        r.zone = (at and zoneKey(at[1])) or r.zone
    elseif e == "QUEST_TURNED_IN" then -- the reputation message follows within a moment: what you really got
        local r = writOfQuest(a1)
        lastTurnIn = r and { r = r, t = safe(GetTime) or 0 } or nil
        if r and type(a3) == "number" and a3 > 0 then r.money = a3 end
        if ns.OrderDone then ns.OrderDone(a1) end
    elseif e == "CHAT_MSG_COMBAT_FACTION_CHANGE" then
        if lastTurnIn and (safe(GetTime) or 0) - lastTurnIn.t <= 2 then
            local n = tonumber((clean(a1) or ""):match("(%d+)"))
            if n then lastTurnIn.r.rep = n end
            lastTurnIn = nil
        end
    else return end
    ns.BuildWrits()
end

-- ---- flight paths, flight times and ground speed. Observation only: the flight map you open
-- yourself, the game's control events around a flight (no hook on TakeTaxiNode), your movement speed. New values are
-- pending: the planner's flight paths (CraftifyCharDB.taxiFrozen) change only at a breakpoint (ns.TaxiFreeze).
local function tstore()
    local c = store()
    c.taxi = c.taxi or { v = 1 }
    for _, k in ipairs({ "nodes", "hops", "fare", "timed" }) do c.taxi[k] = c.taxi[k] or {} end
    return c.taxi
end
local function num(v) return type(v) == "number" and not ns.Secret(v) and v or nil end
function ns.CollectTaxi()
    local api = C_TaxiMap
    local map = (GetTaxiMapID and num(safe(GetTaxiMapID))) or (C_Map and num(safe(C_Map.GetBestMapForUnit, "player")))
    local list = api and api.GetAllTaxiNodes and map and safe(api.GetAllTaxiNodes, map)
    if type(list) ~= "table" then return end
    local t = ns.DevCollect() and tstore() or { nodes = {}, fare = {}, hops = {} } -- players: read, not kept
    CraftifyCharDB.taxiKnown = CraftifyCharDB.taxiKnown or {}
    local known, st = CraftifyCharDB.taxiKnown, Enum and Enum.FlightPathState or {}
    local CUR, REACH = st.Current or 0, st.Reachable or 1
    local cur
    for _, n in ipairs(list) do
        local id = type(n) == "table" and num(n.nodeID)
        if id then
            local p = n.position
            local x, y = p and num(p.x), p and num(p.y)
            t.nodes[id] = { map, x and math.floor(x * 10000 + 0.5) / 10000, y and math.floor(y * 10000 + 0.5) / 10000, name = clean(n.name) }
            if n.state == CUR then cur = id end
            if n.state == CUR or n.state == REACH then known[id] = true end
        end
    end
    ns.taxiAt = cur
    if not cur then return end
    for _, n in ipairs(list) do
        local id, slot = type(n) == "table" and num(n.nodeID), type(n) == "table" and num(n.slotIndex)
        if id and slot and id ~= cur and n.state == REACH then
            local fare = TaxiNodeCost and num(safe(TaxiNodeCost, slot))
            if fare then t.fare[cur .. ":" .. id] = fare end
            if GetNumRoutes and num(safe(GetNumRoutes, slot)) == 1 then t.hops[math.min(cur, id) .. ":" .. math.max(cur, id)] = true end -- a direct hop
        end
    end
end
-- the flight paths you collected reach the planner only here (called from ns.Breakpoint)
function ns.TaxiFreeze()
    local k = type(CraftifyCharDB) == "table" and CraftifyCharDB.taxiKnown
    if type(k) ~= "table" or not next(k) then return end
    local f = {}
    for id, v in pairs(k) do f[id] = v end
    CraftifyCharDB.taxiFrozen = f
end
-- the flight node within 300 yd of where you stand (UnitPosition world yards; either axis order, nodes are far apart)
function ns.NearTaxiNode()
    local a, b, _, inst = safe(UnitPosition, "player")
    if not (num(a) and num(b) and num(inst)) then return nil end
    local best, bd = nil, 300 * 300
    for id, n in pairs(ns.TAXI_NODES or {}) do
        if n[1] == inst then
            local d = math.min((n[2] - a) ^ 2 + (n[3] - b) ^ 2, (n[2] - b) ^ 2 + (n[3] - a) ^ 2)
            if d < bd or (d == bd and best and id < best) then best, bd = id, d end
        end
    end
    return best
end
local flight
function ns.CollectFlight(e)
    local now = num(safe(GetTime)) or 0
    if e == "PLAYER_CONTROL_LOST" then
        C_Timer.After(1, function()
            if safe(UnitOnTaxi, "player") == true then flight = { t = now, from = ns.taxiAt or ns.NearTaxiNode() } end
        end)
    elseif e == "PLAYER_CONTROL_GAINED" and flight then
        local f, to = flight, ns.NearTaxiNode()
        flight = nil
        local dt = now - f.t
        if f.from and to and to ~= f.from and dt >= 20 and dt <= 1800 and ns.DevCollect() then
            local t, k = tstore(), f.from .. ">" .. to
            local r = t.timed[k] or { 0, 0 }
            t.timed[k] = { r[1] + math.floor(dt + 0.5), r[2] + 1 }
        end
    end
end
-- ground speed: the fastest you moved off a flight (yd/s, capped at an epic mount's 14)
function ns.CollectSpeed()
    if safe(UnitOnTaxi, "player") == true or (IsSwimming and safe(IsSwimming) == true) then return end
    local s = GetUnitSpeed and num(safe(GetUnitSpeed, "player"))
    if s and s > 0 then CraftifyCharDB.groundSpeed = math.min(14, math.max(CraftifyCharDB.groundSpeed or 0, math.floor(s * 10 + 0.5) / 10)) end
end

-- loot and fishing catches: what dropped from which creature or game object, and what you fish up in which zone.
-- Counted once per source (a loot window reopened is the same kill); only items Craftify knows (materials, recipes).
-- Read when the loot window opens (auto-loot empties it a moment later); never loots or clicks anything.
local lootSeen = {}
function ns.CollectLoot()
    local n = GetNumLootItems and num(safe(GetNumLootItems)) or 0
    if n <= 0 then return end
    local c = store()
    local fishing = IsFishingLoot and safe(IsFishingLoot) == true
    local zone = fishing and C_Map and safe(C_Map.GetBestMapForUnit, "player")
    local counted = {}
    for slot = 1, n do
        local link = GetLootSlotLink and safe(GetLootSlotLink, slot)
        local id = type(link) == "string" and not ns.Secret(link) and tonumber(link:match("item:(%d+)"))
        local known = id and ns.ITEMS and ns.ITEMS[id] -- counts are loots that had the item (a drop rate), not stack sizes
        if fishing then
            if known and type(zone) == "number" and ns.DevCollect() then
                c.catch = c.catch or {}
                local z = c.catch[zone] or { n = 0 }
                c.catch[zone] = z
                if not counted.fish then counted.fish = true; z.n = z.n + 1 end
                z[id] = (z[id] or 0) + 1
            end
        elseif GetLootSourceInfo then
            local src = { safe(GetLootSourceInfo, slot) }
            for k = 1, #src - 1, 2 do
                local guid = src[k]
                local kind, npc = nil, nil
                if type(guid) == "string" and not ns.Secret(guid) then kind, npc = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-") end
                npc = tonumber(npc)
                local key = npc and (kind == "GameObject" and -npc or kind == "Creature" and npc) or nil
                c.loot = c.loot or {}
                -- a source we farm (FARM_NAMES), already counted, or dropping something we know: every kill counts
                if key and not lootSeen[guid] and (known or c.loot[key] or (ns.FARM_NAMES and ns.FARM_NAMES[key])) then
                    local l = c.loot[key] or { n = 0 }
                    c.loot[key] = l
                    if not counted[guid] then counted[guid] = true; l.n = l.n + 1 end
                    if known then l[id] = (l[id] or 0) + 1 end
                end
            end
        end
    end
    for guid in pairs(counted) do lootSeen[guid] = true end
end

-- your own loot counts as drop rates for the Rare tab (UI.lua reads ns.FDROPS[item] = { { npc, name, %, loots } })
function ns.ApplyCollectedLoot()
    local loot = CraftifyDB and CraftifyDB.collect and CraftifyDB.collect.loot
    if not loot then return end
    ns.FDROPS = {}
    for npc, l in pairs(loot) do
        for id, got in pairs(l) do
            if type(id) == "number" and (l.n or 0) > 0 then
                local list = ns.FDROPS[id] or {}
                ns.FDROPS[id] = list
                local name = (ns.NPC_NAMES and ns.NPC_NAMES[npc]) or (ns.FARM_NAMES and ns.FARM_NAMES[npc]) or ("#" .. math.abs(npc))
                list[#list + 1] = { npc, name, math.min(100, got / l.n * 100), l.n }
            end
        end
    end
end

-- the windows: read once they've filled (their list arrives a moment after the open event); a burst counts once
local pending = {}
local function soon(key, fn)
    if pending[key] then return end
    pending[key] = true
    C_Timer.After(0.5, function() pending[key] = nil; ns.Try("collect " .. key, fn) end)
end
local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRAINER_SHOW", "TRAINER_UPDATE", "MERCHANT_SHOW", "MERCHANT_UPDATE",
                     "BAG_UPDATE_DELAYED", "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", "QUEST_DETAIL", "QUEST_ACCEPTED",
                     "QUEST_PROGRESS", "QUEST_COMPLETE", "QUEST_TURNED_IN", "CHAT_MSG_COMBAT_FACTION_CHANGE",
                     "TAXIMAP_OPENED", "PLAYER_CONTROL_LOST", "PLAYER_CONTROL_GAINED", "PLAYER_STARTED_MOVING", "LOOT_OPENED" }) do
    pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(...) ns.Try("collect event", ns.CollectOnEvent, ...) end) -- errors logged
ns.CollectOnEvent = (function(_, e, ...)
    if not CraftifyDB or ns.Secret(...) then return end -- quest ids, rewards and faction lines: skipped when hidden
    if e == "PLAYER_LOGIN" then -- spread over the first seconds: nothing here is needed in the first frame
        ns.ApplyCollectedPlaces(); ns.ApplyCollectedLoot()
        soon("bags", function() ns.SeenBatch(ns.SeenBags, true) end) -- the writ board, built once with what your bags hold
        C_Timer.After(2, function() ns.Try("collect places", function() ns.ApplyCollectedPlaces(); ns.CollectMapBounds() end) end) -- again once the map data is surely in
    elseif e == "BAG_UPDATE_DELAYED" then soon("bags", ns.SeenBags)
    elseif e == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or e == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then soon("browse", ns.SeenBrowse)
    elseif e:find("^QUEST_") or e == "CHAT_MSG_COMBAT_FACTION_CHANGE" then ns.CollectWritQuest(e, ...)
    elseif e == "TAXIMAP_OPENED" then soon("taxi", ns.CollectTaxi)
    elseif e == "PLAYER_CONTROL_LOST" or e == "PLAYER_CONTROL_GAINED" then ns.CollectFlight(e)
    elseif e == "PLAYER_STARTED_MOVING" then soon("speed", ns.CollectSpeed)
    elseif e == "LOOT_OPENED" then ns.CollectLoot()
    elseif e == "TRADE_SKILL_SHOW" or e == "TRADE_SKILL_LIST_UPDATE" then soon("prof", ns.CollectProfession)
    elseif e == "TRAINER_SHOW" or e == "TRAINER_UPDATE" then soon("trainer", ns.CollectTrainer)
    else soon("merchant", ns.CollectMerchant) end
end)
