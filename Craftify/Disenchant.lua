-- Craftify. Copyright (c) 2026 Favoritchannel. License: GPL-2.0-or-later (see LICENSE and NOTICE).
-- Disenchanting for Enchanting skill.
-- Forever, as players report it: a disenchant of a green-or-better item gives a skill
-- point every time up to 20, then less and less often, none from 60 (classic 1.12 gave none).
-- shortcut: players' rule, not in Blizzard's notes; check it against CraftifyDB.log once the player has disenchanted a few.
-- Display only: Craftify never disenchants anything, it says which items would pay.
local _, ns = ...
local safe = ns.safe

-- the skill a disenchant needs, by item level (classic table)
local NEED = { { 20, 1 }, { 25, 25 }, { 30, 50 }, { 35, 75 }, { 40, 100 }, { 45, 125 }, { 50, 150 }, { 55, 175 }, { 60, 200 } }
function ns.DisenchantNeed(ilvl)
    for _, b in ipairs(NEED) do if ilvl <= b[1] then return b[2] end end
    return 225
end
function ns.DisenchantChance(skill)
    if skill < 20 then return 1 elseif skill < 60 then return (60 - skill) / 40 end
    return 0
end
function ns.DisenchantPoints(skill, n) -- expected points from n disenchants
    local s = skill
    for _ = 1, n do s = s + ns.DisenchantChance(s) end
    return s - skill
end
-- what one green gives (classic disenchant bands): { max item level, dust, its average count, essence, its average count }
-- chances: armour 75% dust / 20% essence / 5% shard, weapons 20 / 75 / 5; up to 15 no shard (armour 80/20, weapons 20/80);
-- armour 21-25 is the odd one: 75 / 15 / 10. Averages: 1-2 = 1.5, 2-3 = 2.5, 2-5 = 3.5, 4-6 = 5.
local BANDS = {
    { 15, 10940, 1.5, 10938, 1.5 }, { 20, 10940, 2.5, 10939, 1.5 }, { 25, 10940, 5, 10998, 1.5 }, { 30, 11083, 1.5, 11082, 1.5 },
    { 35, 11083, 3.5, 11134, 1.5 }, { 40, 11137, 1.5, 11135, 1.5 }, { 45, 11137, 3.5, 11174, 1.5 }, { 50, 11176, 1.5, 11175, 1.5 },
    { 55, 11176, 3.5, 16202, 1.5 }, { 60, 16204, 1.5, 16203, 1.5 }, { 65, 16204, 3.5, 16203, 2.5 },
}
local function chances(ilvl, weapon) -- dust, essence, shard
    if ilvl <= 15 then if weapon then return 0.2, 0.8, 0 end return 0.8, 0.2, 0 end
    if weapon then return 0.2, 0.75, 0.05 end
    if ilvl > 20 and ilvl <= 25 then return 0.75, 0.15, 0.1 end
    return 0.75, 0.2, 0.05
end

-- can this item be disenchanted? The game says so in its tooltip.
-- Asked once per item; true when the client has no tooltip data to read (offline, or not cached yet).
local noDE = {}
function ns.CanDisenchant(id)
    if not id or (ns.DE_NEVER and ns.DE_NEVER[id]) then return false end
    if noDE[id] ~= nil then return not noDE[id] end
    local tip = C_TooltipInfo and C_TooltipInfo.GetItemByID and safe(C_TooltipInfo.GetItemByID, id)
    local word = ITEM_DISENCHANT_NOT_DISENCHANTABLE or "Cannot be disenchanted"
    if type(tip) ~= "table" or type(tip.lines) ~= "table" then return true end
    local no = false
    for _, l in ipairs(tip.lines) do if l.leftText == word then no = true end end
    noDE[id] = no
    return not no
end
local function info(link)
    local _, _, _, loc, _, classID = safe(GetItemInfoInstant, link)
    local name, _, quality, ilvl, _, _, _, _, _, _, sell = safe(GetItemInfo, link)
    if C_Item and C_Item.GetDetailedItemLevelInfo then ilvl = safe(C_Item.GetDetailedItemLevelInfo, link) or ilvl end
    return name, quality, ilvl, classID, sell or 0, loc
end
ns.DE_SELL_MAX = 5000 -- a vendor price over 50s: a worthwhile item, never treated as "to disenchant" (veteran QA)
-- one item per enchant slot the route still needs stays for enchanting (QA: the bracers counted as disenchant fodder too)
local function keeper()
    local need = {}
    for _, s in ipairs(ns.plan and ns.plan.steps or {}) do
        local slot = ns.EnchantSlot and ns.EnchantSlot(s.spell)
        if slot and (ns.state and ns.state.skill or 0) < s.to and not (ns.EquippedSlot and ns.EquippedSlot(slot)) then need[slot] = true end
    end
    return function(loc)
        for slot in pairs(need) do if loc and ns.SLOT_LOCS[slot][loc] then need[slot] = nil; return true end end
        return false
    end
end

-- greens and blues in your bags you can disenchant now: armour or weapons, not a route material; least vendor loss first
function ns.DisenchantCandidates(skill)
    local out = {}
    if not (C_Container and C_Container.GetContainerNumSlots) then return out end
    local keep = keeper()
    for bag = 0, 4 do
        for slot = 1, safe(C_Container.GetContainerNumSlots, bag) or 0 do
            local it = safe(C_Container.GetContainerItemInfo, bag, slot)
            local link = type(it) == "table" and it.hyperlink
            if link and (it.quality == 2 or it.quality == 3) and not (ns.RouteNeed and ns.RouteNeed(it.itemID) > 0) and ns.CanDisenchant(it.itemID) then
                local name, _, ilvl, classID, sell, loc = info(link)
                if (classID == 2 or classID == 4) and type(ilvl) == "number" and ns.DisenchantNeed(ilvl) <= math.max(skill, 1)
                    and sell <= ns.DE_SELL_MAX and not keep(loc) then
                    out[#out + 1] = { id = it.itemID, name = name or "?", ilvl = ilvl, sell = sell, bag = bag, slot = slot }
                end
            end
        end
    end
    table.sort(out, function(a, b) return a.sell < b.sell end)
    return out
end

-- an item's auction price: the plan's prices (your check, Auctionator, else the snapshot), else the snapshot alone
local function ahPrice(id)
    local c = ns.plan and ns.plan.ctx
    local p = c and c.auctionPrice and c.auctionPrice(id)
    if type(p) ~= "number" or p <= 0 then local it = ns.ITEMS[id]; p = it and it[3] > 0 and it[3] or nil end
    return p
end
-- the item tooltip (characters with Enchanting; the others with the setting "Disenchant info without Enchanting"): every outcome with its chance, count and unit
-- price (auction, else vendor), what a disenchant is worth on average against the vendor and the auction, the skill it
-- needs and whether you can now. Lines only, through AddLine / AddDoubleLine.
function ns.DisenchantTip(tt, id)
    if type(id) ~= "number" or (issecretvalue and issecretvalue(id)) then return end
    local skill = ns.Skill and ns.Skill(333) or 0
    if skill <= 0 and not (CraftifyDB and CraftifyDB.deTipsAll) then return end -- Enchanting = always; others: the setting
    local _, quality, ilvl, classID, sell = info(id)
    if not ((quality == 2 or quality == 3) and (classID == 2 or classID == 4) and type(ilvl) == "number") then return end
    if not ns.CanDisenchant(id) then return end -- the game says it can't be (the wands)
    local need = ns.DisenchantNeed(ilvl)
    local can = skill >= need
    local state = skill <= 0 and ns.Tr("you don't know Enchanting") or can and ns.Tr("you can") or string.format(ns.Tr("you have %d"), skill)
    tt:AddDoubleLine(string.format(ns.Tr("Craftify: disenchant (Enchanting %d)"), need), state, 0.4, 1, 0.45, can and 0.4 or 1, can and 1 or 0.45, can and 0.45 or 0.4)
    local ev = 0
    for _, o in ipairs(ns.DEOutcomes(ilvl, classID == 2, quality) or {}) do -- "75% Strange Dust ×4-6"
        local it = ns.ITEMS[o[1]]
        local unit = ahPrice(o[1]) or (it and it[2]) or 0
        ev = ev + o[2] * o[3] * unit
        local icon = C_Item and C_Item.GetItemIconByID and ns.safe(C_Item.GetItemIconByID, o[1]) -- a small icon per reagent
        tt:AddDoubleLine(string.format("  %s%d%% %s ×%s", icon and ("|T" .. icon .. ":14:14:0:0|t ") or "", math.floor(o[2] * 100 + 0.5), ns.ItemName and ns.ItemName(o[1]) or tostring(o[1]), ns.DERange(o[3])),
            unit > 0 and string.format(ns.Tr("%s each"), ns.Money(unit)) or "?", 0.85, 0.85, 0.85, 1, 1, 1)
    end
    local ah = ahPrice(id)
    -- the best of the three (disenchant, vendor, auction) in green
    local best = math.max(ev, sell or 0, ah or 0)
    local function line(label, v)
        local top = v > 0 and v >= best
        tt:AddDoubleLine("  " .. ns.Tr(label), ns.Money(v), 1, 0.82, 0, top and 0.4 or 1, 1, top and 0.4 or 1)
    end
    line("Disenchant, on average ~", ev)
    if (sell or 0) > 0 then line("Sell to a vendor", sell) end
    if ah then line("Auction", ah) end
    local ch = can and math.floor(ns.DisenchantChance(skill) * 100 + 0.5) or 0
    if ch > 0 then tt:AddLine("  " .. string.format(ns.Tr("+1 Enchanting (chance %d%%)"), ch), 0.4, 1, 0.45) end
end

assert(ns.DisenchantChance(5) == 1 and ns.DisenchantChance(40) == 0.5 and ns.DisenchantChance(60) == 0)
assert(ns.DisenchantNeed(18) == 1 and ns.DisenchantNeed(23) == 25 and ns.DisenchantNeed(61) == 225)
assert(math.abs(ns.DisenchantPoints(1, 5) - 5) < 1e-9)

-- ---------- disenchanting inside the route ----------
-- Each band is a recipe of Enchanting for the planner: its reagent is "any green of item level lo-max" (a stand-in item
-- with a negative id, priced from the 10 cheapest of that band at today's prices), its product "the dust and essences"
-- (valued at their market price). The skill-up chance is Forever's rule: always below 20, then less, none from 60.
-- So the route itself decides where disenchanting beats crafting, and the quest says what to buy, like any material.
ns.DE_BANDS = {
    { max = 20, lo = 5, need = 1, spell = 13262, shard = 10978 },   -- 13262: the game's own Disenchant
    { max = 25, lo = 21, need = 25, spell = 1326225, shard = 10978 },
    { max = 30, lo = 26, need = 50, spell = 1326230, shard = 11084 },
}
ns.DE_SAMPLE = 10 -- a band's price: the average of its cheapest 10 (you need many different items: the next ones cost more)
local byId = {}
function ns.DEBand(id) return byId[id] end
for _, b in ipairs(ns.DE_BANDS) do
    b.vid, b.oid = -b.max, -1000 - b.max
    byId[b.vid], byId[b.oid] = b, b
    ns.RECIPES[b.spell] = { 333, b.oid, 1, b.need, 20, 20, 60, "s", 0, { b.vid, 1 }, de = b }
    ns.ITEMS[b.vid] = { string.format("Green gear to disenchant (item level %d-%d)", b.lo, b.max), 0, 0, 0, 2, 0 }
    ns.ITEMS[b.oid] = { "Dust and essences from disenchanting", 0, 0, 0, 1, 0 }
end

-- the rule above 20 ("less and less often until 60") is confirmed in game: the player levelled Enchanting to 60 by disenchanting
-- the cheapest greens, so it is planned from the start
local function yieldValue(row, matValue) -- the average worth of one disenchant (ns.DEOutcomes below)
    local v = 0
    for _, o in ipairs(ns.DEOutcomes(row.ilvl, row.weapon, row.q) or {}) do v = v + o[2] * o[3] * (matValue(o[1]) or 0) end
    return v
end
-- the band's items at today's prices, least loss first (price minus what its dust is worth); price(id) = live price or nil
-- (then the bundled snapshot); vendorOnly: the "vendor only" setting - dust counts only at the vendor's price
-- a plan asks the same band ~50 times (Prices.lua DEPrice/DEYield): one table per price function, band and setting until
-- prices change (ns.pricesVersion). Callers only read the rows.
local deMemo = setmetatable({}, { __mode = "k" })
function ns.DERows(b, price, vendorOnly)
    local m = price and deMemo[price]
    if price and not (m and m.v == ns.pricesVersion) then m = { v = ns.pricesVersion }; deMemo[price] = m end
    local key = b.max .. (vendorOnly and "v" or "")
    if m and m[key] then return m[key] end
    local rows = ns.DERowsFresh(b, price, vendorOnly)
    if m then m[key] = rows end
    return rows
end
function ns.DERowsFresh(b, price, vendorOnly)
    local function matValue(m) -- materials at 90% of the market: you use them on the route or sell them
        local it = ns.ITEMS[m]
        if vendorOnly then return it and it[2] or 0 end
        local p = price and price(m)
        p = (type(p) == "number" and p > 0) and p or (it and it[3] > 0 and it[3]) or nil
        return p and p * 0.9 or nil
    end
    local rows = {}
    for _, r in ipairs(ns.DE_ITEMS and ns.DE_ITEMS[b.max] or {}) do
        local p = price and price(r[1])
        local row = { id = r[1], ilvl = r[2], weapon = r[3] == 2, q = r[4], price = (type(p) == "number" and p > 0) and p or r[5], live = p ~= nil,
                      sold = r[6], name = r[7], shard = b.shard }
        row.yield = yieldValue(row, matValue)
        row.net = row.price - row.yield
        if ns.CanDisenchant(r[1]) then rows[#rows + 1] = row end
    end
    table.sort(rows, function(a, c) if a.net ~= c.net then return a.net < c.net end return a.id < c.id end)
    return rows
end
local function sample(rows, key) -- rows: ns.DERows of the band
    local sum, n = 0, 0
    for i = 1, math.min(ns.DE_SAMPLE, #rows) do sum, n = sum + rows[i][key], n + 1 end
    return n > 0 and math.floor(sum / n + 0.5) or nil
end
-- one green of the band: what it costs (the stand-in reagent) and what disenchanting it gives back (the product); both from
-- the same 10 least-loss items
function ns.DEPrice(id, price, vendorOnly) local b = byId[id]; return b and b.vid == id and sample(ns.DERows(b, price, vendorOnly), "price") or nil end
function ns.DEYield(id, price, vendorOnly) local b = byId[id]; return b and b.oid == id and sample(ns.DERows(b, price, vendorOnly), "yield") or nil end
-- the most worth paying for one item of the band on Auctionator's list: its dust plus the band's usual loss, with room
local function capOf(rows)
    local p, y = sample(rows, "price") or 0, sample(rows, "yield") or 0
    return math.ceil(math.max(p, y + math.max(30, (p - y) * 1.5)))
end
function ns.DECap(id, price, vendorOnly) return capOf(ns.DERows(byId[id], price, vendorOnly)) end

-- greens of a band in your bags (what the quest's "buy" objective counts); cached until the bags change
local counts, countsAt = {}, -1
local function bagCounts()
    local now = GetTime and GetTime() or 0
    if countsAt >= 0 and now - countsAt < 5 then return counts end -- until the bags change (event below) or 5 s
    counts, countsAt = {}, now
    if not (C_Container and C_Container.GetContainerNumSlots) then return counts end
    local keep = keeper()
    for bag = 0, 4 do
        for slot = 1, safe(C_Container.GetContainerNumSlots, bag) or 0 do
            local it = safe(C_Container.GetContainerItemInfo, bag, slot)
            local link = type(it) == "table" and it.hyperlink
            if link and (it.quality == 2 or it.quality == 3) and not (ns.RouteNeed and ns.RouteNeed(it.itemID) > 0) and ns.CanDisenchant(it.itemID) then
                local _, _, ilvl, classID, sell, loc = info(link)
                if (classID == 2 or classID == 4) and type(ilvl) == "number" and (sell or 0) <= ns.DE_SELL_MAX and not keep(loc) then
                    for _, b in ipairs(ns.DE_BANDS) do
                        if ilvl >= (b.lo == 5 and 1 or b.lo) and ilvl <= b.max then counts[b.vid] = (counts[b.vid] or 0) + (it.stackCount or 1) end
                    end
                end
            end
        end
    end
    return counts
end
-- ---------- the buy plan: which greens, how many, at most what price ----------
local deItem
function ns.IsDEItem(id)
    if not deItem then
        deItem = {}
        for _, list in pairs(ns.DE_ITEMS or {}) do for _, r in ipairs(list) do deItem[r[1]] = true end end
    end
    return deItem[id] == true
end
-- n items of the band: the cheapest real lots by what they lose (price minus dust), never above the cap. Lots come from
-- Craftify's own check at the auction (price and quantity per lot, fresh); an item only Auctionator priced counts as one
-- lot of one. { items = { { row, count, maxUnit } }, got, cost, cap }
function ns.DEBuyPlan(id, n, price, vendorOnly)
    local b = byId[id]
    local plan = { items = {}, got = 0, cost = 0 }
    if not b or n <= 0 then return plan end
    local rows = ns.DERows(b, price, vendorOnly)
    local cap = capOf(rows)
    plan.cap = cap
    local lots = {}
    local scanned = CraftifyDB and CraftifyDB.scanned or {}
    local now = time and time() or 0
    for _, row in ipairs(rows) do
        local s = scanned[row.id]
        local own = type(s) == "table" and type(s[4]) == "table" and now - (s[2] or 0) <= (ns.FRESH or 86400) and s[4]
        if own then
            for _, l in ipairs(own) do lots[#lots + 1] = { row = row, unit = l[1], qty = l[2] or 1 } end
        elseif row.live then
            lots[#lots + 1] = { row = row, unit = row.price, qty = 1 }
        end
    end
    table.sort(lots, function(a, c)
        local na, nc = a.unit - a.row.yield, c.unit - c.row.yield
        if na ~= nc then return na < nc end
        return a.unit < c.unit
    end)
    local byItem = {}
    for _, l in ipairs(lots) do
        if plan.got >= n then break end
        if l.unit <= cap then
            local take = math.min(l.qty, n - plan.got)
            local it = byItem[l.row.id]
            if not it then it = { row = l.row, count = 0, maxUnit = 0 }; byItem[l.row.id] = it; plan.items[#plan.items + 1] = it end
            it.count, it.maxUnit = it.count + take, math.max(it.maxUnit, l.unit)
            plan.got, plan.cost = plan.got + take, plan.cost + take * l.unit
        end
    end
    return plan
end

-- ---------- something to put the enchants on ----------
-- An enchant needs an item of its slot, but the same item takes enchant after enchant (the new one replaces the old), so
-- one cheap item of that slot in your bags is enough for the whole step. Slot from the spell's name (English or Russian).
local SLOT_WORDS = {
    { "2h weapon", "2h" }, { "двуруч", "2h" }, { "weapon", "weapon" }, { "оруж", "weapon" }, { "bracer", "bracer" }, { "наруч", "bracer" },
    { "chest", "chest" }, { "груд", "chest" }, { "cloak", "cloak" }, { "плащ", "cloak" }, { "boots", "boots" }, { "обув", "boots" }, { "сапог", "boots" },
    { "gloves", "gloves" }, { "перчат", "gloves" }, { "shield", "shield" }, { "щит", "shield" },
}
ns.SLOT_LOCS = {
    bracer = { INVTYPE_WRIST = true }, chest = { INVTYPE_CHEST = true, INVTYPE_ROBE = true }, cloak = { INVTYPE_CLOAK = true },
    boots = { INVTYPE_FEET = true }, gloves = { INVTYPE_HAND = true }, shield = { INVTYPE_SHIELD = true },
    weapon = { INVTYPE_WEAPON = true, INVTYPE_WEAPONMAINHAND = true, INVTYPE_WEAPONOFFHAND = true, INVTYPE_2HWEAPON = true }, ["2h"] = { INVTYPE_2HWEAPON = true },
}
ns.SLOT_NAMES = { bracer = "bracers", chest = "a chest piece or robe", cloak = "a cloak", boots = "boots", gloves = "gloves", shield = "a shield", weapon = "any weapon", ["2h"] = "a two-handed weapon" }
ns.SLOT_ICONS = { bracer = "Interface\\Icons\\INV_Bracer_07", chest = "Interface\\Icons\\INV_Chest_Cloth_17", cloak = "Interface\\Icons\\INV_Misc_Cape_01",
                  boots = "Interface\\Icons\\INV_Boots_05", gloves = "Interface\\Icons\\INV_Gauntlets_04", shield = "Interface\\Icons\\INV_Shield_04",
                  weapon = "Interface\\Icons\\INV_Sword_04", ["2h"] = "Interface\\Icons\\INV_Axe_09" }
local slotMemo = {}
function ns.EnchantSlotReset() slotMemo = {} end -- the offline test
function ns.EnchantSlot(spell)
    local r = ns.RECIPES[spell]
    if not r or r[1] ~= 333 or (r[2] or 0) ~= 0 then return nil end -- enchants make no item
    if slotMemo[spell] ~= nil then return slotMemo[spell] or nil end
    local n = safe(C_Spell.GetSpellName, spell)
    local slot = false
    if type(n) == "string" then
        local low = n:lower()
        for _, w in ipairs(SLOT_WORDS) do if low:find(w[1], 1, true) or n:find(w[1], 1, true) then slot = w[2]; break end end
    end
    slotMemo[spell] = slot
    return slot or nil
end
local SLOT_INV = { bracer = { 9 }, chest = { 5 }, cloak = { 15 }, boots = { 8 }, gloves = { 10 }, shield = { 17 }, weapon = { 16, 17 }, ["2h"] = { 16 } }
function ns.EquippedSlot(slot) -- you wear an item of that slot (it works too; its enchant gets replaced)
    local locs = ns.SLOT_LOCS[slot]
    for _, inv in ipairs(locs and SLOT_INV[slot] or {}) do
        local id = GetInventoryItemID and safe(GetInventoryItemID, "player", inv)
        local loc
        if id then loc = select(4, safe(GetItemInfoInstant, id)) end -- (an "a and f()" keeps only f's first value)
        if loc and locs[loc] then return true end
    end
    return false
end
function ns.HasSlotItem(slot) -- an item of that slot in your bags or on you
    local locs = ns.SLOT_LOCS[slot]
    if ns.EquippedSlot(slot) then return true end
    if not (locs and C_Container and C_Container.GetContainerNumSlots) then return false end
    for bag = 0, 4 do
        for s = 1, safe(C_Container.GetContainerNumSlots, bag) or 0 do
            local it = safe(C_Container.GetContainerItemInfo, bag, s)
            if type(it) == "table" and it.itemID then
                local _, _, _, loc = safe(GetItemInfoInstant, it.itemID)
                if loc and locs[loc] then return true end
            end
        end
    end
    return false
end

function ns.DECount(id) local b = byId[id]; return (b and b.vid == id) and (bagCounts()[id] or 0) or 0 end
function ns.DECountsReset() countsAt = -1 end
if CreateFrame then
    local ev = CreateFrame("Frame")
    pcall(ev.RegisterEvent, ev, "BAG_UPDATE_DELAYED"); pcall(ev.RegisterEvent, ev, "GET_ITEM_INFO_RECEIVED")
    ev:SetScript("OnEvent", function() countsAt = -1 end) -- bought or disenchanted: count again
end
local baseHave, baseInBags, baseInMail = ns.Have, ns.InBags, ns.InMail
function ns.InMail(id)
    if type(id) ~= "number" or id >= 0 then return baseInMail(id) end
    local b = byId[id]
    if not (b and b.vid == id) then return 0 end
    local m, n = CraftifyCharDB and CraftifyCharDB.mail and CraftifyCharDB.mail.items, 0
    for itemId, c in pairs(m or {}) do
        local _, q, ilvl, classID, sell = info(itemId)
        if (q == 2 or q == 3) and (classID == 2 or classID == 4) and type(ilvl) == "number" and ilvl <= b.max and ilvl >= (b.lo == 5 and 1 or b.lo)
            and (sell or 0) <= ns.DE_SELL_MAX then n = n + c end
    end
    return n
end
-- (the game counts 0 for a stand-in id; the offline simulator puts what it "bought" there, so both are added)
function ns.Have(id) if type(id) == "number" and id < 0 then return ns.DECount(id) + baseHave(id) end return baseHave(id) end
function ns.InBags(id) if type(id) == "number" and id < 0 then return ns.DECount(id) + baseInBags(id) end return baseInBags(id) end

assert(ns.RECIPES[13262].de and ns.Chance(ns.RECIPES[13262], 10) == 1 and ns.Chance(ns.RECIPES[13262], 40) == 0.5 and ns.Chance(ns.RECIPES[13262], 60) == 0)

-- what disenchanting this item gives (market value) and the skill it needs; nil when it can't be disenchanted
function ns.DEValueOf(id)
    if not ns.CanDisenchant(id) then return nil end -- (it excludes ns.DE_NEVER too)
    local _, q, ilvl, classID = info(id)
    if not ((q == 2 or q == 3) and (classID == 2 or classID == 4) and type(ilvl) == "number") then return nil end
    local row = { ilvl = ilvl, weapon = classID == 2, q = q }
    return yieldValue(row, function(m) local it = ns.ITEMS[m]; return it and it[3] > 0 and it[3] * 0.9 or 0 end), ns.DisenchantNeed(ilvl)
end
-- what disenchanting low greens makes (the leftovers the quest says to sell when the route doesn't use them)
ns.DE_MATS = { 10940, 10938, 10939, 10998, 11083, 11082, 11134, 10978, 11084 }

-- what one disenchant can give, with the chance of each: { { id, chance 0..1, average count } } (classic tables)
local SHARD_BY = { { 20, 10978 }, { 25, 10978 }, { 30, 11084 }, { 35, 11138 }, { 40, 11139 }, { 45, 11177 }, { 50, 11178 }, { 55, 14343 }, { 65, 14344 } }
local function shardOf(ilvl) for _, b in ipairs(SHARD_BY) do if ilvl <= b[1] then return b[2] end end end
function ns.DEOutcomes(ilvl, weapon, quality)
    if quality == 3 then return { { shardOf(ilvl), 1, 1 } } end
    for _, b in ipairs(BANDS) do
        if ilvl <= b[1] then
            local pd, pe, ps = chances(ilvl, weapon)
            local out = { { b[2], pd, b[3] }, { b[4], pe, b[5] } }
            if ps > 0 then out[3] = { shardOf(ilvl), ps, 1 } end
            table.sort(out, function(a, c) return a[2] > c[2] end)
            return out
        end
    end
end
local RANGES = { [1.5] = "1-2", [2.5] = "2-3", [3.5] = "2-5", [5] = "4-6" } -- the averages BANDS uses
local function range(avg) return avg <= 1 and "1" or RANGES[avg] or string.format("~%.1f", avg) end
ns.DERange = range
assert(range(1.5) == "1-2" and range(2.5) == "2-3" and range(3.5) == "2-5" and range(5) == "4-6")
for _, b in ipairs(BANDS) do -- every band's chances sum to 100%, armour and weapons
    for _, w in ipairs({ false, true }) do
        local s = 0
        for _, o in ipairs(ns.DEOutcomes(b[1], w, 2)) do s = s + o[2] end
        assert(math.abs(s - 1) < 1e-9, "disenchant chances of band " .. b[1])
    end
end
-- the greens worth disenchanting FOR a material
-- : each row with its chance, count and the price of one unit of that material through it
function ns.DEMatSources(mat, price, vendorOnly)
    -- the same price version: the same answer (every redraw of the Shopping tab asked for each auction row: ~2.5 MB a redraw)
    local m = price and deMemo[price]
    local key = "src" .. tostring(mat) .. (vendorOnly and "v" or "")
    if m and m.v == ns.pricesVersion and m[key] then return m[key] end
    local out = ns.DEMatSourcesFresh(mat, price, vendorOnly)
    m = price and deMemo[price] -- (DERows set it up for this version)
    if m and m.v == ns.pricesVersion then m[key] = out end
    return out
end
function ns.DEMatSourcesFresh(mat, price, vendorOnly)
    local out = {}
    local it, p = ns.ITEMS[mat], price and price(mat)
    local unit = (p or (it and it[3]) or 0) * 0.9 -- one unit of the material at 90% of the market
    for _, b in ipairs(ns.DE_BANDS) do
        for _, row in ipairs(ns.DERows(b, price, vendorOnly)) do
            for _, o in ipairs(ns.DEOutcomes(row.ilvl, row.weapon, row.q) or {}) do
                if o[1] == mat and o[2] >= 0.5 then -- only a likely outcome (75-100%): a 20% one is a lottery
                    local units = o[2] * o[3]
                    local other = row.yield - units * unit
                    out[#out + 1] = { row = row, chance = o[2], avg = o[3], per = math.max(0, (row.price - math.max(0, other)) / units) }
                end
            end
        end
    end
    table.sort(out, function(a, c) return a.per < c.per end)
    return out
end

-- the enchanters' wands can never be disenchanted (world DB disenchant_id 0; the game says so in their tooltip)
ns.DE_NEVER = { [11287] = true, [11288] = true, [11289] = true, [11290] = true }
