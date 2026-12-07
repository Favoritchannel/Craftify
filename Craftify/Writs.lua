-- Craftify. Copyright (c) 2026 Favoritchannel. License: GPL-2.0-or-later (see LICENSE and NOTICE).
-- Craftsman's Writs board v2 (route v2 steps 12, 15, 20): every writ known
-- grouped by the profession that makes the item, one state per writ (turn in / craft / learn /
-- recipe / skill / buy / done), buy vs craft, "craft it myself" orders for the Purchases tab, and Waylaid Crates with their
-- bundles priced. Rewards (reputation, pouch) only from what you actually received (D3: "?" until then). Information only.
local _, ns = ...
local safe = ns.safe

-- names and ids from the player's auction scan (the opened writ is a random order)
ns.SEALED_WRITS = { { 262888, "Sealed Journeyman's Writ" }, { 262889, "Sealed Expert's Writ" }, { 262890, "Sealed Artisan's Writ" } }
ns.SEALED_IDS = { [262888] = true, [262889] = true, [262890] = true, [22568] = true }
-- where filled crates go: your side's supply camp
ns.CRATE_CAMP = { H = { "Durotar Supply and Logistics", "The Barrens", 42, 34 }, A = { "Azeroth Commerce Authority", "Redridge Mountains", nil, nil, "Three Corners" } }

local makes -- item -> recipe spell that makes it
local function makerOf(id)
    if not makes then
        makes = {}
        for spell, r in pairs(ns.RECIPES) do if r[2] and r[2] > 0 and (not makes[r[2]] or spell < makes[r[2]]) then makes[r[2]] = spell end end
    end
    return makes[id]
end
ns.WritMaker = makerOf

-- the shipped list, kept: BuildWrits lays what you collected over it (Data_Writs.lua loads first)
local seed = ns.WRITS or {}
local seedIds
function ns.WritSeedIds()
    if not seedIds then seedIds = {}; for _, w in pairs(seed) do seedIds[w[1]] = true end end
    return seedIds
end
-- ns.WRITS[quest or -writ] = { writ, item (0 = not known yet), count, place {npc, zone, x, y}, rep seen, line, npc }
function ns.BuildWrits()
    local byId = {}
    for _, w in pairs(seed) do byId[w[1]] = { w[1], w[2] or 0, w[3] or 1 } end
    local c = CraftifyDB and CraftifyDB.collect
    for id, r in pairs(c and c.writs or {}) do
        if type(id) == "number" and type(r) == "table" then
            local w = byId[id] or { id, 0, 1 }
            if (r.item or 0) == 0 and (w[2] or 0) == 0 and r.name and ns.ProductNear then -- seen before its item could be named: the name says it
                local rest = r.name:match(":%s*(.+)$")
                r.item = rest and (ns.ProductByName(rest) or ns.ItemByName(rest) or ns.ProductNear(rest)) or r.item
            end
            if (r.item or 0) > 0 then w[2] = r.item end
            if r.n then w[3] = r.n end
            if r.zone or r.npcName then w[4] = { r.npcName or "?", r.zone, r.at and r.at[2], r.at and r.at[3] } end
            w[5], w[7], w.quest, w.name, w.task = r.rep, r.npc, r.quest, r.name, r.task
            byId[id] = w
        end
    end
    local all = {}
    for id, w in pairs(byId) do w[6] = ns.ProductLine and ns.ProductLine(w[2]); all[w.quest or -id] = w end
    ns.WRITS = all
    return all
end
ns.BuildWrits()

-- the writ's auction state from your own check: price, or nil = not seen today
local function writOnAH(id)
    local s = CraftifyDB.scanned[id]
    if s and time() - s[2] <= 12 * 3600 then return s[1], "check" end -- writs come and go every day: half a day at most
    local a = ns.AuctionatorRecent and ns.AuctionatorRecent(id) -- else Auctionator's full scan, if it saw it today/yesterday
    if a then return a, "auctionator" end
    return nil
end
ns.WritOnAH = writOnAH

-- copies you can hand in: bound ones are refused by the customer (W10); without the bag API every copy counts
function ns.HaveUnbound(id)
    local api = C_Container
    if not (api and api.GetContainerNumSlots and api.GetContainerItemInfo) then return ns.Have(id) end
    if ns.Have(id) <= 0 then return 0 end -- none in bags or bank: skip the bag walk
    local n = 0
    for bag = 0, 4 do
        for slot = 1, safe(api.GetContainerNumSlots, bag) or 0 do
            local info = safe(api.GetContainerItemInfo, bag, slot)
            if type(info) == "table" and info.itemID == id and not info.isBound then n = n + (info.stackCount or 1) end
        end
    end
    return n
end

local function orders() CraftifyCharDB.orders = CraftifyCharDB.orders or {}; return CraftifyCharDB.orders end
local WRIT_RANK_REP = { 75, 75, 125, 200 } -- by the item's skill band: <75, 75-149, 150-224, 225+ (public guides)
local STATE_RANK = { ready = 1, craft = 2, learn = 3, recipe = 4, skill = 5, buy = 6, done = 7 }

-- me = { side, skills = { [line] = skill } }; one row per writ, best first inside each state
function ns.WritBoard(ctx, me)
    local rows, mine = {}, orders()
    local done = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted
    local rr = ns.ReceiptRep() or false -- once per board (false = no receipt path)
    for key, w in pairs(ns.WRITS or {}) do
        local id, item, n = w[1], w[2] or 0, w[3] or 1
        local row = { key = key, w = w, id = id, item = item, n = n, rep = w[5], place = w[4], order = mine[id] ~= nil, state = "buy" }
        row.writ, row.writSrc = writOnAH(id)
        if item > 0 then
            row.buy = ctx.buy(item)
            local spell = makerOf(item)
            local r = spell and ns.RECIPES[spell]
            if r then
                row.spell, row.line = spell, r[1]
                local c, _, missing = ns.RecipeCost(r, ctx)
                if not missing then row.craft = c / math.max(1, r[3] or 1) end
                local skill = me.skills[r[1]]
                if skill and skill > 0 then
                    local known = ctx.known and ctx.known[spell]
                    if skill < r[4] then row.state, row.needSkill = "skill", r[4]
                    elseif known or r[8] == "s" then row.state = "craft"
                    elseif r[8] == "t" then row.state, row.fee = "learn", r[9]
                    else row.state = "recipe" end
                end
            end
            if ns.Have(item) >= n and ns.HaveUnbound(item) >= n then row.state = "ready" end -- the bag walk only when you hold some
        end
        row.done = w.quest ~= nil and done ~= nil and safe(done, w.quest) == true
        if row.done then row.state = "done" end
        local canCraft = row.craft and (row.state == "craft" or row.state == "learn")
        if canCraft and (not row.buy or row.craft <= row.buy) then row.cost, row.costSrc = row.craft, "craft"
        elseif row.buy then row.cost, row.costSrc = row.buy, "buy" end
        if row.cost then row.est = (row.writ or 0) + row.cost * n end
        row.pricey = ns.WritPricey(row, rr) -- W19: only with a collected receipt path
        rows[#rows + 1] = row
    end
    -- an unknown writ's reputation, estimated from the writs of the same rank you turned in (the game's rank bands
    -- by the item's skill: 75 / 150 / 225). Only your own hand-ins count; none in that rank yet = "rep ?"
    -- no hand-in of that rank yet: the rank's base reward from public guides, Journeyman 75 / Expert 125 /
    -- Artisan 200
    local function band(row) local r = row.spell and ns.RECIPES[row.spell]; return r and math.min(4, math.floor((r[4] or 0) / 75) + 1) end
    local seen = {}
    for _, row in ipairs(rows) do local b = band(row); if b and row.rep then seen[b] = seen[b] or {}; seen[b][row.rep] = (seen[b][row.rep] or 0) + 1 end end
    for _, row in ipairs(rows) do
        local s = not row.rep and seen[band(row) or 0]
        if s then local best; for v, k in pairs(s) do if not best or k > s[best] or (k == s[best] and v < best) then best = v end end; row.repEst = best
        elseif not row.rep and band(row) then row.repEst, row.repPublic = WRIT_RANK_REP[band(row)], true end
    end
    -- the player's order (CraftifyDB.writSort): nil = cheapest first; "value" = least gold per reputation point; "rep" = most
    -- reputation first, whatever it costs. Unknown price or reputation goes last; ties fall through to the cheapest order.
    local mode = CraftifyDB and CraftifyDB.writSort
    local function metric(r)
        local rep = r.rep or r.repEst
        if mode == "value" then return r.est and rep and rep > 0 and r.est / rep or nil end
        if mode == "rep" then return rep and -rep or nil end
    end
    table.sort(rows, function(a, b)
        if a.order ~= b.order then return a.order end -- your orders pinned on top (W24)
        if mode and (a.state == "done") ~= (b.state == "done") then return b.state == "done" end
        local ma, mb = mode and metric(a), mode and metric(b)
        if mode and (ma ~= nil) ~= (mb ~= nil) then return ma ~= nil end
        if ma and ma ~= mb then return ma < mb end
        local sa, sb = STATE_RANK[a.state], STATE_RANK[b.state]
        if sa ~= sb then return sa < sb end
        if (a.writ ~= nil) ~= (b.writ ~= nil) then return a.writ ~= nil end -- on the auction today first
        if (a.est ~= nil) ~= (b.est ~= nil) then return a.est ~= nil end
        if a.est and a.est ~= b.est then return a.est < b.est end
        return a.id < b.id
    end)
    local sum = { total = #rows, onAH = 0, done = 0, checked = false }
    for _, row in ipairs(rows) do
        if row.done then sum.done = sum.done + 1 end
        if row.writ then sum.onAH = sum.onAH + 1; sum.checked = true end
    end
    return rows, sum
end

-- the writ's name in your client (collected or cached), else the item's: an auction search finds the writ by it too
function ns.WritName(row)
    local n = row.w and row.w.name or (C_Item and C_Item.GetItemNameByID and safe(C_Item.GetItemNameByID, row.id))
    if type(n) == "string" and n ~= "" then return n end
    return row.item > 0 and ns.ClientItemName(row.item) or ("item " .. row.id)
end
-- one short tag per state for the row, and the tooltip's longer line
function ns.WritStateText(row)
    local s = row.state
    if s == "ready" then return "|cff7fd17f" .. ns.Tr("can turn in") .. "|r"
    elseif s == "craft" then return "|cff7fd17f" .. ns.Tr("craft it (your skill)") .. "|r"
    elseif s == "learn" then return "|cffffd100" .. ns.Tr("learn the recipe first") .. "|r"
    elseif s == "recipe" then return "|cffff8c4d" .. ns.Tr("missing recipe") .. "|r"
    elseif s == "skill" then return "|cffff8c4d" .. string.format(ns.Tr("needs skill %d"), row.needSkill or 0) .. "|r"
    elseif s == "done" then return "|cff7fd17f" .. ns.Tr("done today") .. "|r" end
    return ns.Tr("buy the item")
end
local function stateDetail(row)
    local s, lineName = row.state, ns.Tr(ns.LINE_NAMES[row.line or 0] or "")
    if s == "skill" then return string.format(ns.Tr("Needs %s %d (you %d)."), lineName, row.needSkill or 0, (ns.Skill(row.line)) or 0)
    elseif s == "learn" then return string.format(ns.Tr("Learn it at a %s trainer first (%s)."), lineName, ns.Money(row.fee or 0, true))
    elseif s == "recipe" then return ns.Tr("You don't know its recipe: buy the item, or find the recipe (Rare tab).")
    elseif s == "craft" then return ns.Tr("You know the recipe and have the skill.")
    elseif s == "ready" then return ns.Tr("The item is in your bags: bring it and the writ to the customer.")
    elseif s == "done" then return ns.Tr("Handed in today. Again after the daily reset.") end
    return ns.Tr("Not your profession: buy the item at the auction.")
end
function ns.WritStateDetail(row)
    local t = stateDetail(row)
    if row.pricey then t = t .. " " .. ns.Tr("Pricey: receipts give this reputation cheaper today.") end
    return t
end

-- sections: your professions first (open), then the others, then writs whose item we can't name or craft
function ns.WritGroups(rows, me)
    local by, list = {}, {}
    for _, row in ipairs(rows) do
        local k = row.line or 0
        local g = by[k]
        if not g then g = { key = k, rows = {}, craft = 0, mine = k > 0 and (me.skills[k] or 0) > 0 }; by[k] = g; list[#list + 1] = g end
        g.rows[#g.rows + 1] = row
        if row.state == "craft" or row.state == "ready" then g.craft = g.craft + 1 end
    end
    table.sort(list, function(a, b)
        if a.mine ~= b.mine then return a.mine end
        if (a.key == 0) ~= (b.key == 0) then return b.key == 0 end
        return (ns.LINE_NAMES[a.key] or "") < (ns.LINE_NAMES[b.key] or "")
    end)
    return list
end

-- items to check at the auction for the board: writs, the items they ask for, materials of the ones you craft, sealed
-- writs, crates and their bundles
function ns.WritScanList(ctx, me)
    local ids, need, seen = {}, {}, {}
    local function add(id, n) if id and id > 0 and not seen[id] then seen[id] = true; ids[#ids + 1] = id; need[id] = n or 1 end end
    for _, s in ipairs(ns.SEALED_WRITS) do add(s[1]) end
    local keys = {}
    for k in pairs(ns.WRITS or {}) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do
        local w = ns.WRITS[k]
        add(w[1]); add(w[2], w[3])
        local spell = makerOf(w[2] or 0)
        local r = spell and ns.RECIPES[spell]
        if r and (me.skills[r[1]] or 0) >= r[4] then
            for i = 1, #r[10], 2 do if not ns.Vendor(r[10][i], me.side) then add(r[10][i], r[10][i + 1]) end end
        end
    end
    for _, id in ipairs(ns.CrateIds()) do
        add(id)
        for _, b in ipairs(ns.CrateBundles(id) or {}) do add(b.id, b.n) end
    end
    return ids, need
end

-- ---------- "craft it myself": orders, kept apart from the leveling route (W11-W14) ----------
function ns.ToggleOrder(writ)
    local o = orders()
    if o[writ] then o[writ] = nil else o[writ] = { t = time() } end
    ns.Changed() -- a redraw only: never a re-plan, never a commitment (W14)
    return o[writ] ~= nil
end
-- how many items an order makes: the writ's count until you change it
function ns.OrderCount(w) local o = orders()[w[1]]; return o and o.n or w[3] or 1 end
function ns.SetOrderCount(writ, n)
    local o = orders()[writ]
    if not o then return end
    o.n = math.max(1, math.min(999, math.floor(n)))
    ns.Changed()
end
-- the writ was turned in (Collect.lua QUEST_TURNED_IN): its order is finished, its materials leave Purchases
function ns.OrderDone(quest)
    local w = type(quest) == "number" and ns.WRITS and ns.WRITS[quest]
    if w and orders()[w[1]] then orders()[w[1]] = nil; ns.Changed() end
end
local function writOf(id) for _, w in pairs(ns.WRITS or {}) do if w[1] == id then return w end end end
-- what an order still needs: { { id, need } } for its recipe's crafts (the item in your bags counts)
function ns.OrderMats(w)
    local spell = w and makerOf(w[2] or 0)
    local r = spell and ns.RECIPES[spell]
    if not r then return {} end
    local left = math.max(0, ns.OrderCount(w) - ns.HaveUnbound(w[2]))
    local crafts = math.ceil(left / math.max(1, r[3] or 1))
    if crafts <= 0 then return {} end
    local out = {}
    for i = 1, #r[10], 2 do out[#out + 1] = { id = r[10][i], need = r[10][i + 1] * crafts } end
    return out
end
function ns.OrderList()
    local out = {}
    for id in pairs(orders()) do local w = writOf(id); if w then out[#out + 1] = w end end
    table.sort(out, function(a, b) return a[1] < b[1] end)
    return out
end
-- order materials summed per item, on top of what the route keeps (S9): { id, need (orders), route }
function ns.OrderNeeds()
    local by, list = {}, {}
    for _, w in ipairs(ns.OrderList()) do
        for _, m in ipairs(ns.OrderMats(w)) do
            if not by[m.id] then by[m.id] = { id = m.id, need = 0, route = ns.RouteNeed and ns.RouteNeed(m.id) or 0 }; list[#list + 1] = by[m.id] end
            by[m.id].need = by[m.id].need + m.need
        end
    end
    table.sort(list, function(a, b) return a.id < b.id end)
    return list
end
-- a purchase for your orders only (the route already has what it needs): never commits or re-plans (S2, W14).
-- counted = how many of this purchase the counts already include
function ns.OrderBuy(id, counted)
    local wanted = false
    for _, w in ipairs(ns.OrderList()) do
        if w[1] == id or w[2] == id then wanted = true end
        for _, m in ipairs(ns.OrderMats(w)) do if m.id == id then wanted = true end end
    end
    if not wanted then return false end
    return (ns.Owned(id) - (counted or 0)) >= (ns.RouteNeed and ns.RouteNeed(id) or 0)
end
-- what orders still need from the auction on top of the route: { [id] = count } (UI.lua ToAuctionator merges it per item)
function ns.OrderMore()
    local more = {}
    for _, m in ipairs(ns.OrderNeeds()) do
        local k = math.max(0, m.route + m.need - ns.Have(m.id))
        if k > 0 then more[m.id] = k end
    end
    for _, w in ipairs(ns.OrderList()) do
        local sp = makerOf(w[2] or 0)
        local rr = sp and ns.RECIPES[sp]
        if rr and rr[8] == "i" and not (CraftifyCharDB.known and CraftifyCharDB.known[sp]) and ns.Have(rr[9]) == 0 and not ns.Vendor(rr[9], ns.Faction()) then more[rr[9]] = 1 end
    end
    return more
end
-- the Purchases tab's "Orders" section (UI.lua shopItems), before the route's lists
function ns.OrderShopRows(out)
    local list = ns.OrderList()
    if not list[1] then -- the section is there while you hold a writ, with how to fill it
        for _, w in pairs(ns.WRITS or {}) do
            if ns.Have(w[1]) > 0 then
                out[#out + 1] = { kind = "head", text = "Orders" }
                out[#out + 1] = { kind = "hint", text = ns.Tr("Press Craft on a writ in the Writs tab: its materials come here.") }
                return
            end
        end
        return
    end
    local ctx = ns.plan and ns.plan.ctx or ns.Ctx()
    -- one group per ordered item with its cost and a Remove button, and Clear all on the section
    out[#out + 1] = { kind = "head", text = "Orders", tipTitle = "Orders", button = "Clear all", buttonW = 90,
        onButton = function() CraftifyCharDB.orders = {}; ns.Changed() end,
        tipText = ns.Tr("Craftsman's Writs you craft yourself. Kept apart from the leveling route: buying these never changes or fixes the route; the counts come on top of what the route keeps.") }
    local total = {}
    for _, m in ipairs(ns.OrderNeeds()) do total[m.id] = m end
    for _, w in ipairs(list) do
        local mats, cost = ns.OrderMats(w), 0
        for _, m in ipairs(mats) do cost = cost + (ctx.buy(m.id) or 0) * m.need end
        local n = ns.OrderCount(w)
        local icon = safe(C_Item.GetItemIconByID, w[2]) -- the item's icon and tooltip, so you see it's the right one
        out[#out + 1] = { kind = "head", item = w[2], text = (icon and ("|T" .. icon .. ":16:16|t ") or "") .. ns.ClientItemName(w[2]) .. (n > 1 and (" ×" .. n) or "") .. (cost > 0 and ("  ~" .. ns.Money(cost, true)) or ""),
            button = "Remove", buttonW = 80, onButton = function() ns.ToggleOrder(w[1]) end }
        out[#out + 1] = { kind = "qty", n = n, set = function(v) ns.SetOrderCount(w[1], v) end }
        local sp = makerOf(w[2] or 0)
        local rr = sp and ns.RECIPES[sp]
        if rr and rr[8] == "i" and not (CraftifyCharDB.known and CraftifyCharDB.known[sp]) and ns.Have(rr[9]) == 0 then -- the pattern you still need
            local pp = ctx.buy(rr[9]) or 0
            out[#out + 1] = { kind = "shop", id = rr[9], count = 1, price = pp, ah = true, order = true, recipeFor = w[1], source = ns.Tr("the recipe, learn it once"),
                sub = function() return ns.Tr("the recipe, learn it once") .. (pp > 0 and ("  · ~" .. ns.Money(pp, true)) or "") end }
        end
        local out1
        for _, m0 in ipairs(mats) do
            local m = total[m0.id] or { id = m0.id, need = m0.need, route = 0 }
            local price = ctx.buy(m.id) or 0
            local split = string.format(ns.Tr("route %d · orders %d"), m.route, m.need)
            local more = math.max(0, m.route + m.need - ns.Have(m.id)) -- W15: the exact top-up for the orders
            out[#out + 1] = { kind = "shop", id = m.id, count = m.route + m.need, price = price, ah = true, order = true, source = split,
                sub = function() return split .. (more > 0 and ("  · " .. string.format(ns.Tr("%d more"), more)) or "") .. (price > 0 and ("  · ~" .. ns.Money(price, true)) or "") end }
            if ns.SoldOut(m.id, ctx) then out1 = m.id end
        end
        local p = out1 and ctx.buy(w[2]) -- W15: a material sold out after your check: the finished item instead, when it has a price
        if p then out[#out + 1] = { kind = "hint", text = string.format(ns.Tr("%s: none on the auction, buy the finished item instead (~%s)"), ns.ClientItemName(out1), ns.Money(p * ns.OrderCount(w), true)) } end
    end
end

-- ---------- Waylaid Crates (W18): filled with ONE bundle from the list on the crate ----------
-- every crate known: the shipped ids and the ones you saw
function ns.CrateIds()
    local set, out = {}, {}
    for id in pairs(ns.CRATE_IDS or {}) do set[id] = true end
    local c = CraftifyDB and CraftifyDB.collect
    for id in pairs(c and c.crates or {}) do if type(id) == "number" then set[id] = true end end
    for id in pairs(set) do out[#out + 1] = id end
    table.sort(out)
    return out
end
-- the crate's bundles: what your client showed (collected), else the ones seen in game (Data_Writs.lua)
function ns.CrateBundles(id)
    local c = CraftifyDB and CraftifyDB.collect
    local r = c and c.crates and c.crates[id]
    if r and r.bundles and r.bundles[1] then
        for _, b in ipairs(r.bundles) do if not b.id and b.name and ns.ItemByName then b.id = ns.ItemByName(b.name) end end
        return r.bundles, "seen"
    end
    local s = ns.CRATE_SEEN and ns.CRATE_SEEN[(ns.CRATE_IDS or {})[id] or (r and r.suffix) or ""]
    if not s then return nil end
    local out = {}
    for i = 1, #s, 2 do out[#out + 1] = { id = s[i], n = s[i + 1] } end
    return out, "seed"
end
-- each bundle at today's prices; best = the cheapest priced one (nil when none has a price)
function ns.CratePrices(id, ctx)
    local list = ns.CrateBundles(id)
    if not list then return nil end
    local out, best = {}, nil
    for i, b in ipairs(list) do
        local p = b.id and ctx.buy(b.id)
        out[i] = { id = b.id, n = b.n, name = b.name, cost = p and p * b.n or nil, have = b.id and ns.Have(b.id) or 0 }
        if out[i].cost and (not best or out[i].cost < out[best].cost) then best = i end
    end
    return out, best
end
local function bundleText(b) return b.n .. " " .. (b.id and ns.ClientItemName(b.id) or b.name or "?") end
local tipCtx, tipV
local function priceCtx()
    if ns.plan and ns.plan.ctx then return ns.plan.ctx end
    if not tipCtx or tipV ~= ns.pricesVersion then tipCtx, tipV = ns.Ctx(), ns.pricesVersion end
    return tipCtx
end
-- "Fill with: 6 Small Glimmering Shard ~29s"
function ns.CrateFillText(id, ctx)
    local list, best = ns.CratePrices(id, ctx or priceCtx())
    if not (list and best) then return nil, list, best end -- (CrateTip reuses list and best)
    return string.format(ns.Tr("Fill with: %s ~%s"), bundleText(list[best]), ns.Money(list[best].cost, true)), list, best
end
function ns.CrateCampText()
    local c = ns.CRATE_CAMP[ns.Faction()]
    return c[1] .. ", " .. ns.ZoneName(c[2]) .. (c[3] and string.format(" (%d, %d)", c[3], c[4]) or "") .. (c[5] and (" — " .. c[5]) or "")
end
-- the crate's tooltip lines (UI.lua item tooltips)
function ns.CrateTip(tt, id)
    if not (id and ns.CrateBundles(id)) then return end
    local fill, list, best = ns.CrateFillText(id, priceCtx())
    tt:AddLine("Craftify: " .. (fill or ns.Tr("Fill with ONE bundle (no prices yet: Check prices at the auction)")), 1, 0.82, 0, true)
    for i, b in ipairs(list) do
        local g = i == best
        tt:AddDoubleLine((g and "> " or "  ") .. bundleText(b) .. (b.have >= b.n and (" " .. ns.Tr("(in bags)")) or ""), b.cost and ns.Money(b.cost, true) or "?",
            g and 0.5 or 0.9, g and 1 or 0.9, g and 0.5 or 0.9, 1, 1, 1)
    end
    local own = writOnAH(id)
    if own then
        tt:AddDoubleLine(ns.Tr("Empty crate on the auction"), ns.Money(own, true), 1, 1, 1, 1, 1, 1)
        if best then tt:AddDoubleLine(ns.Tr("Crate and the cheapest fill"), ns.Money(own + list[best].cost, true), 1, 0.82, 0, 1, 1, 1) end
    else tt:AddLine(ns.Tr("No empty crate on the auction at your last check."), 0.8, 0.8, 0.8, true) end
    tt:AddLine(ns.Tr("Hand in at: ") .. ns.CrateCampText(), 0.8, 0.8, 0.8, true)
end
-- the Writs tab's crate rows (UI.lua writItems)
function ns.CrateRows(out)
    local ids = ns.CrateIds()
    if not ids[1] then return end
    out[#out + 1] = { kind = "head", text = "Waylaid Crates", tipTitle = "Waylaid Crates", tipText = ns.Tr("Fill a crate with ONE bundle from its list and hand it in at your side's supply camp: ") .. ns.CrateCampText() }
    local ctx = priceCtx()
    -- the crates on the auction now come first, the cheapest to buy and fill on top; the ones not listed today after them
    local rows = {}
    for _, id in ipairs(ids) do
        local own = writOnAH(id)
        local fill, list, best = ns.CrateFillText(id, ctx)
        rows[#rows + 1] = { id = id, own = own, fill = fill, total = own and best and own + list[best].cost or nil, best = best and list[best].id and list[best] or nil }
    end
    table.sort(rows, function(a, b)
        if (a.own ~= nil) ~= (b.own ~= nil) then return a.own ~= nil end
        if (a.total ~= nil) ~= (b.total ~= nil) then return a.total ~= nil end
        if a.total and a.total ~= b.total then return a.total < b.total end
        return a.id < b.id
    end)
    local camp = ns.CRATE_CAMP[ns.Faction()]
    for _, r in ipairs(rows) do
        local id = r.id
        local c = CraftifyDB and CraftifyDB.collect and CraftifyDB.collect.crates and CraftifyDB.collect.crates[id]
        local name = (c and c.name) or (C_Item and C_Item.GetItemNameByID and safe(C_Item.GetItemNameByID, id)) or ("Waylaid Crate (" .. (ns.CRATE_IDS[id] or id) .. ")")
        out[#out + 1] = { kind = "crate", id = id, name = name, fill = r.best, text = name .. "\n" .. (r.own and (ns.Tr("crate") .. " ~" .. ns.Money(r.own, true)) or ns.Tr("not on the auction now")) .. "  ·  "
            .. (r.fill or (ns.CrateBundles(id) and ns.Tr("bundles known, no prices yet") or ns.Tr("hover the crate once to learn its bundles")))
            .. (r.total and ("  ·  " .. ns.Tr("in all") .. " ~" .. ns.Money(r.total, true)) or ""),
            tip = function()
                ns.CrateTip(GameTooltip, id)
                local atAH = AuctionHouseFrame and AuctionHouseFrame:IsShown()
                if atAH or camp[3] then GameTooltip:AddLine(ns.Tr(atAH and "Click: search it at the auction." or "Click: the supply camp on the map."), 0.5, 1, 0.5, true) end
            end,
            onClick = function() -- at the auction: find the crate; anywhere else: where to hand it in
                if AuctionHouseFrame and AuctionHouseFrame:IsShown() then ns.SearchAuction(name)
                elseif camp[3] and ns.Pin then ns.Pin(camp[2], camp[3], camp[4], camp[1]) end
            end }
    end
end

-- ---------- hand-in places of the writs you hold or ordered, by zone (the flight-path run is step 17) ----------
function ns.WritTurnIns(rows)
    local by, list = {}, {}
    for _, row in ipairs(rows) do
        if not row.done and (row.order or (row.id and ns.Have(row.id) > 0)) then
            local p = row.place
            local zone = p and p[2] or "?"
            local g = by[zone]
            if not g then g = { zone = zone, npcs = {}, n = 0 }; by[zone] = g; list[#list + 1] = g end
            g.n = g.n + 1
            local who = p and p[1] or "?"
            g.npcs[who] = (g.npcs[who] or 0) + 1
        end
    end
    table.sort(list, function(a, b) if (a.zone == "?") ~= (b.zone == "?") then return b.zone == "?" end return a.zone < b.zone end)
    return list
end

-- ---------- route v2 step 19 (W20-W24): the turn-in run for the writs you hold, and one quest per held writ ----------
-- held = the writ in your bags, its quest in your log, or a "craft it myself" order; a place is known once you saw the
-- customer (W4). The run is a zone order kept in CraftifyCharDB.writs.run (W23): a held writ's new zone goes in at its
-- cheapest place after the current stop, a finished zone leaves in place; a full re-order only at a new writV (a finished
-- sweep or "Recalculate").
local function onQuest(w)
    local f = C_QuestLog and C_QuestLog.IsOnQuest
    return w.quest ~= nil and f ~= nil and safe(f, w.quest) == true
end
-- an order's materials with what your bags hold: { { id, need, got } }, and whether all are there
local function matsHave(w)
    local list, ok = ns.OrderMats(w), true
    for _, m in ipairs(list) do m.got = math.min(ns.Have(m.id), m.need); ok = ok and m.got >= m.need end
    return list, ok
end
function ns.WritHeld(rows)
    local out = {}
    for _, row in ipairs(rows) do
        if not row.done and (row.order or ns.Have(row.id) > 0 or onQuest(row.w)) then out[#out + 1] = row end
    end
    return out
end
local function here() local z = ns.HereZone and ns.HereZone(); return z ~= "" and z or nil end
-- ---------- the orders as one run: learn the recipes, buy at the auction, craft, hand in ----------
-- Only your own professions reach "learn" / "recipe" (WritBoard), so nothing here sends you to a trainer you can't use.
-- A recipe is learned in as few cities as teach them all; the auction city is the capital that makes the whole trip
-- (learning, then the hand-ins) the shortest. Kept in CraftifyCharDB.writs.plan: a recipe stays with its city and the
-- city order changes only when a new city joins (or at a new writV: a finished price check, "Recalculate").
local function learnPlaces(row) -- { zone = { who, x, y } }: every trainer who teaches it, or the vendor who sells its recipe
    local r, out = ns.RECIPES[row.spell], {}
    if row.state == "learn" and ns.NearestTrainers then
        for _, t in ipairs(ns.NearestTrainers(r[1], r[4], 99, row.spell)) do if t[3] and not out[t[3]] then out[t[3]] = { t[1], t[4], t[5] } end end
    elseif row.state == "recipe" and r[8] == "i" and ns.Vendor then
        local _, npc = ns.Vendor(r[9], ns.Faction())
        local p = npc and ns.NPC_PLACES and ns.NPC_PLACES[npc]
        if p and p[2] then out[p[2]] = { p[1], p[3], p[4] } end
    end
    return out
end
-- { learn = { { zone, who, x, y, rows } in visiting order }, ah = the auction city (nil: nothing to buy), stops = the
--   cities before the hand-ins, craftN = orders you craft, buy = something is still to buy }
function ns.WritPlan(rows, held)
    held = held or ns.WritHeld(rows)
    local side, start = ns.Faction(), here() or "Orgrimmar"
    local caps = ns.CAPITALS[side] or {}
    local tasks, craftN, buy, hand = {}, 0, false, {}
    for _, row in ipairs(held) do
        local z = row.place and row.place[2]
        if z then hand[z] = true end
        if not (row.state == "ready" or (row.item > 0 and ns.HaveUnbound(row.item) >= row.n)) then
            if row.spell and (row.order or row.costSrc == "craft") and (row.state == "craft" or row.state == "learn" or row.state == "recipe") then
                craftN = craftN + 1
                local _, ok = matsHave(row.w)
                buy = buy or not ok
                if row.state ~= "craft" then
                    local pl = learnPlaces(row)
                    if next(pl) then tasks[#tasks + 1] = { row = row, places = pl } else buy = true end -- a recipe nobody sells: the auction
                end
            else buy = true end -- the finished item is bought
        end
    end
    CraftifyCharDB.writs = CraftifyCharDB.writs or {}
    local v, plan = ns.Ver().writ, CraftifyCharDB.writs.plan
    if type(plan) ~= "table" or plan.v ~= v or type(plan.at) ~= "table" or type(plan.order) ~= "table" then plan = { v = v, at = {}, order = {} } end
    local at, used = {}, {}
    for _, t in ipairs(tasks) do local z = plan.at[t.row.id]; if z and t.places[z] then at[t.row.id] = z; used[z] = true end end
    while true do -- a recipe without a city yet: a city already on the way, else the one teaching the most of what's left
        local left, count, bz, bc = {}, {}, nil, nil
        for _, t in ipairs(tasks) do if not at[t.row.id] then left[#left + 1] = t end end
        if not left[1] then break end
        for _, t in ipairs(left) do for z in pairs(t.places) do count[z] = (count[z] or 0) + 1 end end
        for z, n in pairs(count) do -- then: where you stand, a capital (the auction is there), the name
            local c = (used[z] and 4000 or 0) + n * 4 + (z == start and 2 or 0) + (caps[z] and 1 or 0)
            if not bz or c > bc or (c == bc and z < bz) then bz, bc = z, c end
        end
        for _, t in ipairs(left) do if t.places[bz] then at[t.row.id] = bz end end
        used[bz] = true
    end
    local zones, kept, old, new = {}, {}, {}, false
    for z in pairs(used) do zones[#zones + 1] = z end
    table.sort(zones)
    for _, z in ipairs(plan.order) do if used[z] and not old[z] then kept[#kept + 1] = z; old[z] = true end end
    for _, z in ipairs(zones) do if not old[z] then new = true end end
    local ah = buy and plan.ah or nil
    if buy and not (ah and caps[ah]) then new = true end
    if new then
        local handList = {}
        for z in pairs(hand) do handList[#handList + 1] = z end
        local function tour(c) -- the learning cities (c last), then the hand-ins from there
            local list = {}
            for _, z in ipairs(zones) do if z ~= c then list[#list + 1] = z end end
            local o, sec = ns.OrderStops(list, start, { side = side, backs = c and { c } or nil })
            if used[start] and start ~= c then table.insert(o, 1, start) end -- you stand in one of them: it is the first stop
            if c and used[c] then o[#o + 1] = c end
            local _, sec2 = ns.OrderStops(handList, c or o[#o] or start, { side = side })
            return o, sec + sec2
        end
        local names, best = {}, nil
        for z in pairs(caps) do names[#names + 1] = z end
        table.sort(names)
        if not buy then names = { false } end
        kept, ah = nil, nil
        for _, c in ipairs(names) do
            local o, sec = tour(c or nil)
            if not best or sec < best then best, kept, ah = sec, o, c or nil end
        end
    end
    plan.at, plan.order, plan.ah = at, kept, ah
    CraftifyCharDB.writs.plan = plan
    local learn, by, stops = {}, {}, {}
    for _, z in ipairs(kept) do by[z] = { zone = z, rows = {} }; learn[#learn + 1] = by[z]; stops[#stops + 1] = z end
    for _, t in ipairs(tasks) do
        local g, p = by[at[t.row.id]], t.places[at[t.row.id]]
        if not g.who then g.who, g.x, g.y = p[1], p[2], p[3] end
        g.rows[#g.rows + 1] = t.row
    end
    if ah and stops[#stops] ~= ah and learn[1] then stops[#stops + 1] = ah end
    return { learn = learn, ah = ah, stops = stops, craftN = craftN, buy = buy }
end
-- the plan's steps, numbered from what is next; each answers a click (UI.lua: the Quest tab and the Writs tab)
function ns.WritPlanRows(out, plan, order)
    if not (plan.learn[1] or plan.craftN > 0) then return end
    local P, n = ns.Panel, 0
    local function go(tab) return function() if P then P.tab, P.offset = tab, 0; P.Render() end end end
    local function add(text, onClick, tipText)
        n = n + 1
        out[#out + 1] = { kind = "hint", text = n .. ". " .. text, onClick = onClick,
            tip = tipText and function() GameTooltip:AddLine(ns.Tr(tipText), 0.5, 1, 0.5, true) end or nil }
    end
    for _, g in ipairs(plan.learn) do
        local names = {}
        for _, row in ipairs(g.rows) do names[#names + 1] = row.item > 0 and ns.ClientItemName(row.item) or ns.WritName(row) end
        add(string.format(ns.Tr("Learn · %s, %s: %s"), g.who, ns.ZoneName(g.zone), table.concat(names, ", ")),
            g.x and ns.Pin and function() ns.Pin(g.zone, g.x, g.y, g.who) end or nil, g.x and "Click: map pin and a skull over them." or nil)
    end
    if plan.buy then
        add(plan.learn[1] and plan.ah and string.format(ns.Tr("Auction · %s: buy what the orders need"), ns.ZoneName(plan.ah)) or ns.Tr("Auction: buy what the orders need"),
            go("shop"), "Click: the shopping list.")
    end
    if plan.craftN > 0 then add(string.format(ns.Tr("Craft: %d orders"), plan.craftN), go("route"), "Click: the crafts of your orders.") end
    local names = {}
    for i = #plan.stops + 1, #(order or {}) do names[#names + 1] = ns.ZoneName(order[i]) end
    if names[1] then add(ns.Tr("Hand in: ") .. table.concat(names, " > ")) end
end
-- the stop zones in run order, the seconds, whether a time was estimated, and the first stop's AH (buying first, T9)
function ns.WritRun(rows)
    local held, zones, set, buy = ns.WritHeld(rows), {}, {}, false
    for _, row in ipairs(held) do
        local z = row.place and row.place[2]
        if z and not set[z] then set[z] = true; zones[#zones + 1] = z end
        if row.state ~= "ready" then buy = true end
    end
    table.sort(zones)
    CraftifyCharDB.writs = CraftifyCharDB.writs or {}
    local side, start = ns.Faction(), here() or "Orgrimmar"
    local caps = ns.CAPITALS[side] or {}
    local first
    if buy and not caps[start] then -- the auction first when something is still to buy: your side's capital nearest to you
        local bs, names = nil, {}
        for z in pairs(caps) do names[#names + 1] = z end
        table.sort(names)
        for _, z in ipairs(names) do local s = ns.LegSec(start, z, side); if not bs or s < bs then bs, first = s, z end end
    end
    local v = ns.Ver().writ
    local run = CraftifyCharDB.writs.run
    local plan = ns.WritPlan(rows, held)
    local pre = plan.stops -- recipes to learn first: those cities, then the auction; the hand-ins start from the last of them
    if pre[1] then
        local from, want = pre[#pre], {}
        for _, z in ipairs(zones) do if z ~= from then want[#want + 1] = z end end
        if type(run) ~= "table" or run.v ~= v or run.from ~= from or type(run.order) ~= "table" then
            run = { v = v, from = from, order = (ns.OrderStops(want, from, { side = side })) }
        else run.order = ns.TourKeep(run.order, want, side) end
        CraftifyCharDB.writs.run = run
        local order, sec, est, at = { unpack(pre) }, 0, false, start
        for _, z in ipairs(run.order) do order[#order + 1] = z end
        for _, z in ipairs(order) do local s, e = ns.LegSec(at, z, side); sec, est, at = sec + s, est or e, z end
        return order, sec, est, held, plan
    end
    if type(run) ~= "table" or run.v ~= v or type(run.order) ~= "table" then
        run = { v = v, order = (ns.OrderStops(zones, start, { side = side, first = first })) }
    else -- W23: insert / remove in place, never a re-order; the auction joins first
        local want = { first }
        for _, z in ipairs(zones) do want[#want + 1] = z end
        run.order = ns.TourKeep(first and run.order[1] ~= first and { first, unpack(run.order) } or run.order, want, side)
    end
    CraftifyCharDB.writs.run = run
    local sec, est, at = 0, false, start
    for _, z in ipairs(run.order) do local s, e = ns.LegSec(at, z, side); sec, est, at = sec + s, est or e, z end
    return run.order, sec, est, held, plan
end
-- the Writs tab's run block (UI.lua writItems): one line with the order and time, then who to see per zone
function ns.WritRunRows(out, rows)
    local order, sec, est, held, plan = ns.WritRun(rows)
    if not held[1] then return end
    local names = {}
    for i, z in ipairs(order) do names[i] = ns.ZoneName(z) end
    if names[1] then
        out[#out + 1] = { kind = "head", text = string.format(ns.Tr("Turn-in run · ~%d min"), math.max(1, math.floor(sec / 60 + 0.5))) .. (est and (" " .. ns.Tr("(time estimated)")) or "") }
        out[#out + 1] = { kind = "hint", text = table.concat(names, " > ") }
    end
    ns.WritPlanRows(out, plan, order)
    for _, g in ipairs(ns.WritTurnIns(held)) do
        local who = {}
        for npc, k in pairs(g.npcs) do who[#who + 1] = npc .. (k > 1 and (" ×" .. k) or "") end
        table.sort(who)
        out[#out + 1] = { kind = "hint", text = string.format(ns.Tr("Hand in · %s: %s"), g.zone == "?" and ns.Tr("place not known yet (open the writ)") or ns.ZoneName(g.zone), table.concat(who, ", ")) }
    end
end
-- an order's step before crafting: learn the recipe (the nearest trainer who teaches it), get the recipe item,
-- or reach the skill. Returns the line and what a click does (map pin / auction search), or nil when you can craft it now
function ns.OrderLearnStep(row)
    local r = row.spell and ns.RECIPES[row.spell]
    if not r or row.state == "craft" or row.state == "ready" or row.state == "done" then return nil end
    local _, act = nil, nil
    if ns.RecipeWhere then _, act = ns.RecipeWhere(row.spell) end
    if row.state == "learn" then
        local t = ns.NearestTrainers and ns.NearestTrainers(r[1], r[4], 1, row.spell)[1]
        local fee = ns.Money(r[9] or 0, true)
        return "|cffffd100" .. (t and string.format(ns.Tr("Learn the recipe: %s, %s (~%s)"), t[1], ns.ZoneName(t[3]), fee)
            or string.format(ns.Tr("Learn the recipe at a %s trainer (~%s)"), ns.Tr(ns.LINE_NAMES[r[1]] or ""), fee)) .. "|r", act
    elseif row.state == "recipe" then
        -- a recipe a vendor sells is a task like a trainer: who, where, how much (click: the map pin)
        local price, npc = nil, nil
        if r[8] == "i" and ns.Vendor then price, npc = ns.Vendor(r[9], ns.Faction()) end
        local pl = npc and ns.NPC_PLACES and ns.NPC_PLACES[npc]
        if pl and pl[2] then
            return "|cffffd100" .. string.format(ns.Tr("Buy %s at %s, %s (~%s)"), ns.ClientItemName(r[9]), pl[1], ns.ZoneName(pl[2]), ns.Money(price or 0, true)) .. "|r",
                act or (pl[3] and ns.Pin and function() ns.Pin(pl[2], pl[3], pl[4], pl[1]) end)
        end
        return "|cffff8c4d" .. (r[8] == "i" and string.format(ns.Tr("Get the recipe: %s"), ns.ClientItemName(r[9])) or ns.Tr("Find the recipe (Rare tab)")) .. "|r", act
    end
    return "|cffff8c4d" .. ns.WritStateDetail(row) .. "|r", nil -- the skill is too low, or not your profession
end
-- a writ row's click does its next step: a recipe you know opens in your profession window (a shut window is
-- opened by the secure cover, ProfOpen.lua, via craftSpell), else learnAct (trainer pin / recipe search), else fallback
function ns.OrderClick(row, learnAct, fallback)
    if row.spell and row.state == "craft" then
        return function() if ns.SelectRecipe then ns.SelectRecipe(row.spell) end end, row.spell
    end
    return learnAct or fallback, nil
end
-- its tooltip: the game's item tooltip, then how to get the recipe, the materials in your bags and what a click does
function ns.OrderTip(row)
    if row.item > 0 then pcall(GameTooltip.SetItemByID, GameTooltip, row.item) else GameTooltip:AddLine(ns.WritName(row)) end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(ns.WritStateDetail(row), 1, 0.82, 0, true)
    if row.spell and ns.RecipeWhere and row.state ~= "craft" then
        for _, l in ipairs((ns.RecipeWhere(row.spell))) do GameTooltip:AddLine(l, 1, 1, 1, true) end
    end
    local mats = ns.OrderMats(row.w)
    if mats[1] then
        GameTooltip:AddLine(ns.Tr("Materials: "), 1, 0.82, 0)
        for _, m in ipairs(mats) do GameTooltip:AddDoubleLine(ns.ClientItemName(m.id), math.min(ns.Have(m.id), m.need) .. "/" .. m.need, 1, 1, 1, 1, 1, 1) end
    end
    GameTooltip:AddLine(row.state == "craft" and ns.Tr("Click: open the recipe in your profession window.") or ns.Tr("Click: the next step (trainer, recipe or customer on the map)."), 0.5, 1, 0.5, true)
end
-- Leveling shows what your orders need you to craft, with the recipe step first when you don't know it
function ns.OrderCraftRows(out)
    if not next(CraftifyCharDB.orders or {}) then return end
    local rows = ns.WritBoard(ns.plan and ns.plan.ctx or ns.Ctx(), ns.WritMe())
    local head
    for _, row in ipairs(rows) do
        if row.order and not row.done and row.state ~= "ready" then
            if not head then head = true; out[#out + 1] = { kind = "head", text = "Orders: craft" } end
            local learn, act = ns.OrderLearnStep(row)
            local click, craft = ns.OrderClick(row, act)
            -- the item's icon, and a second line: materials in your bags, cost, reputation, customer
            local n = row.w and ns.OrderCount(row.w) or row.n
            local icon = row.item > 0 and safe(C_Item.GetItemIconByID, row.item)
            local got, all = 0, 0
            for _, m in ipairs(row.w and ns.OrderMats(row.w) or {}) do all = all + m.need; got = got + math.min(ns.Have(m.id), m.need) end
            local bits = {}
            if all > 0 then bits[#bits + 1] = string.format(ns.Tr("materials %d/%d"), got, all) end
            if row.cost then bits[#bits + 1] = "~" .. ns.Money(row.cost * n) end
            if row.rep or row.repEst then bits[#bits + 1] = row.rep and ("+" .. row.rep .. " " .. ns.Tr("rep")) or ("~+" .. row.repEst .. " " .. ns.Tr("rep")) end
            if row.place then bits[#bits + 1] = string.format(ns.Tr("customer: %s"), row.place[2] and ns.ZoneName(row.place[2]) or row.place[1]) end
            out[#out + 1] = { kind = "hint", text = (icon and ("|T" .. icon .. ":20:20|t ") or "") .. (row.item > 0 and ns.ClientItemName(row.item) or ns.WritName(row)) .. (n > 1 and (" ×" .. n) or "")
                .. ": " .. (learn or ("|cff7fd17f" .. ns.Tr("craft it (your skill)") .. "|r"))
                .. (bits[1] and ("\n|cffa8977a" .. table.concat(bits, "  ·  ") .. "|r") or ""), onClick = click, craftSpell = craft, tip = function() ns.OrderTip(row) end }
        end
    end
end
-- every held writ is its own quest in the Quest tab (apart from the leveling quest): get the item, go to the
-- customer (click: map pin), turn in; several form the run above in that order. Done today folds into one line.
function ns.WritQuestRows(out)
    if not (ns.WRITS and next(ns.WRITS)) then return end
    local any = next(CraftifyCharDB.orders or {}) ~= nil -- the board only when you hold or ordered one (it prices every writ)
    for _, w in pairs(ns.WRITS) do if any then break end; any = ns.Have(w[1]) > 0 or onQuest(w) end
    if not any then return end
    local rows = ns.WritBoard(ns.plan and ns.plan.ctx or ns.Ctx(), ns.WritMe())
    local held = ns.WritHeld(rows)
    local doneN = 0
    for _, row in ipairs(rows) do if row.done then doneN = doneN + 1 end end -- its daily quest is flagged done: you turned it in today
    if not held[1] and doneN == 0 then return end
    local order, plan = {}, nil
    if held[1] then local o, _, _, _, p = ns.WritRun(rows); order, plan = o, p end
    local pos = {}
    for i, z in ipairs(order) do pos[z] = i end
    table.sort(held, function(a, b)
        local pa, pb = pos[a.place and a.place[2] or ""] or math.huge, pos[b.place and b.place[2] or ""] or math.huge
        if pa ~= pb then return pa < pb end
        return a.id < b.id
    end)
    out[#out + 1] = { kind = "head", text = string.format(ns.Tr("Writs · %d to hand in"), #held) }
    if plan then ns.WritPlanRows(out, plan, order) end -- learn, buy, craft, hand in: the steps in order
    for _, row in ipairs(held) do
        local item = row.item > 0 and ns.ClientItemName(row.item) or ns.WritName(row)
        local have = row.item > 0 and ns.HaveUnbound(row.item) or 0
        local get
        if row.item > 0 and have >= row.n then get = "|cff7fd17f" .. ns.Tr("item ready") .. "|r"
        elseif row.state == "craft" or row.state == "learn" then get = string.format(ns.Tr("craft it: %d/%d"), have, row.n)
        else get = ns.Tr("buy the item") .. (row.buy and (" ~" .. ns.Money(row.buy * row.n, true)) or "") end
        local mats, learn, learnAct = "", nil, nil
        if row.order and not (row.item > 0 and have >= row.n) then -- you craft it (Craft / Craft myself): a small quest, steps in order
            learn, learnAct = ns.OrderLearnStep(row)
            local list, ok = matsHave(row.w)
            local parts = {}
            for _, m in ipairs(list) do parts[#parts + 1] = ns.ClientItemName(m.id) .. " " .. m.got .. "/" .. m.need end
            if parts[1] then mats = "\n" .. (ok and "|cff7fd17f" or "") .. ns.Tr("Materials: ") .. table.concat(parts, ", ") .. (ok and "|r" or "") end
            get = string.format(ns.Tr("craft it: %d/%d"), have, row.n)
        end
        if learn then mats = "\n" .. learn .. mats end
        local p = row.place
        local where = p and p[2] and (p[1] .. ", " .. ns.ZoneName(p[2])) or ns.Tr("place not known yet (open the writ)")
        local click = p and p[2] and p[3] and ns.Pin and function() ns.Pin(p[2], p[3], p[4], p[1], false, "writ") end or nil
        local craftSp
        if not (row.item > 0 and have >= row.n) and row.spell then -- the next step: learn / craft, else the customer
            if not row.order then learnAct = select(2, ns.OrderLearnStep(row)) end -- (an order's step was worked out above)
            click, craftSp = ns.OrderClick(row, learnAct, click)
        end
        out[#out + 1] = { kind = "hint", text = item .. (row.n > 1 and (" ×" .. row.n) or "") .. ": " .. get .. mats .. "\n" .. ns.Tr("Turn in: ") .. where,
            onClick = click, craftSpell = craftSp, tip = function() ns.OrderTip(row) end }
    end
    if doneN > 0 then out[#out + 1] = { kind = "hint", text = string.format(ns.Tr("Done today (%d)"), doneN) } end
end
-- the tracker carries each held writ as a small daily quest: its next step (materials, craft, turn in), at most 3.
-- No pricing here (the tracker redraws often): bag counts and the quest log only
-- an ordered writ's recipe step without the priced board (the tracker redraws often): known = nil, else the learn line
local function orderLearnLine(w)
    local sp = makerOf(w[2] or 0)
    local r = sp and ns.RECIPES[sp]
    if not r or r[8] == "s" or (CraftifyCharDB.known and CraftifyCharDB.known[sp]) then return nil end
    local skill = ns.Skill and ns.Skill(r[1]) or 0
    local row = { spell = sp, line = r[1], needSkill = r[4], item = w[2] or 0, w = w, id = w[1],
                  state = skill <= 0 and "buy" or skill < r[4] and "skill" or r[8] == "t" and "learn" or "recipe" }
    local s = ns.OrderLearnStep(row)
    return s and s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") or nil
end
function ns.WritTrackerLines(lines)
    local o, done, held = orders(), C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted, {}
    for _, w in pairs(ns.WRITS or {}) do
        local isDone = w.quest ~= nil and done ~= nil and safe(done, w.quest) == true
        if not isDone and (o[w[1]] or ns.Have(w[1]) > 0 or onQuest(w)) then held[#held + 1] = w end
    end
    table.sort(held, function(a, b) return a[1] < b[1] end)
    for i, w in ipairs(held) do
        if i > 3 then lines[#lines + 1] = "|cffa8977a" .. string.format(ns.Tr("+%d more writs"), #held - 3) .. "|r"; break end
        local item, n = w[2] or 0, w[3] or 1
        local have = item > 0 and ns.HaveUnbound(item) or 0
        local ready = item > 0 and have >= n
        local step, learn
        if not ready and o[w[1]] then learn = orderLearnLine(w) end
        if ready then
            local p = w[4]
            step = string.format(ns.Tr("turn in: %s"), p and p[2] and (p[1] .. ", " .. ns.ZoneName(p[2])) or ns.Tr("place not known yet (open the writ)"))
        elseif learn then step = learn -- the recipe first (trainer or vendor)
        elseif o[w[1]] then
            local list, ok = matsHave(w)
            local g, t = 0, 0
            for _, m in ipairs(list) do g, t = g + m.got, t + m.need end
            step = ok and string.format(ns.Tr("craft it: %d/%d"), have, n) or string.format(ns.Tr("buy materials %d/%d"), g, t)
        else step = string.format(ns.Tr("get the item %d/%d"), have, n) end
        lines[#lines + 1] = "|cff7fd17f" .. ns.Tr("Writ") .. "|r " .. (item > 0 and ns.ClientItemName(item) or ns.WritName({ w = w, id = w[1], item = item })) .. ": " .. step
    end
end

-- ---------- route v2 W19: receipts vs writs (collected values only; D3: favor stays "?" until then) ----------
-- receiptRep = copper per reputation point the receipt path costs: (favor per receipt x copper per favor + an empty crate)
-- / rep per receipt, only when every part was collected (CraftifyDB.collect.receipt = { favor, rep }, .favorCopper);
-- else nil and the receipt path is not shown. REP_VALUE: receiptRep, else 200 c/rep (our own valuation, not a game fact).
ns.REP_VALUE = 200
function ns.ReceiptRep()
    local c = CraftifyDB and CraftifyDB.collect
    local r, fc = c and c.receipt, c and c.favorCopper
    if not (type(r) == "table" and type(r.favor) == "number" and type(r.rep) == "number" and r.rep > 0 and type(fc) == "number") then return nil end
    local crate
    for _, id in ipairs(ns.CrateIds()) do local p = writOnAH(id); if p and (not crate or p < crate) then crate = p end end
    if not crate then return nil end
    return (r.favor * fc + crate) / r.rep
end
function ns.RepValue() return ns.ReceiptRep() or ns.REP_VALUE end
-- "pricey": a writ's copper per rep enters at > 1.1 x receiptRep and leaves below 1.0 x; the flag is kept per writ and
-- re-judged only at a new writV (frozen between). No receiptRep: never pricey.
function ns.WritPricey(row, rr) -- rr: ns.ReceiptRep() computed by the caller (false = none)
    if rr == nil then rr = ns.ReceiptRep() end
    if not (rr and row.est and type(row.rep) == "number" and row.rep > 0) then return false end
    CraftifyCharDB.writPricey = CraftifyCharDB.writPricey or {}
    local m, v = CraftifyCharDB.writPricey, ns.Ver().writ
    local old = m[row.id]
    if type(old) == "table" and old.v == v then return old.on end
    local per = row.est / row.rep
    local on = (old and old.on) and per >= rr or per > 1.1 * rr
    m[row.id] = { on = on, v = v }
    return on
end
