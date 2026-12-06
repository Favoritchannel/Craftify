-- Craftsman's Writs board v2 (route v2 steps 12, 15, 20): every writ known (Data_Writs.lua: the author's own auction scan, plus what
-- Collect.lua learns in game), grouped by the profession that makes the item, one state per writ (turn in / craft / learn /
-- recipe / skill / buy / done), buy vs craft, "craft it myself" orders for the Purchases tab, and Waylaid Crates with their
-- bundles priced. Rewards (reputation, pouch) only from what you actually received (D3: "?" until then). Information only.
local _, ns = ...
local safe = ns.safe

-- names and ids from the author's auction scan 2026-12-05 (the opened writ is a random order)
ns.SEALED_WRITS = { { 262888, "Sealed Journeyman's Writ" }, { 262889, "Sealed Expert's Writ" }, { 262890, "Sealed Artisan's Writ" } }
ns.SEALED_IDS = { [262888] = true, [262889] = true, [262890] = true, [22568] = true }
-- where filled crates go (the author 2026-12-05): your side's supply camp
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
    local c = CraftPathDB and CraftPathDB.collect
    for id, r in pairs(c and c.writs or {}) do
        if type(id) == "number" and type(r) == "table" then
            local w = byId[id] or { id, 0, 1 }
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
    local s = CraftPathDB.scanned[id]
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
    local n = 0
    for bag = 0, 4 do
        for slot = 1, safe(api.GetContainerNumSlots, bag) or 0 do
            local info = safe(api.GetContainerItemInfo, bag, slot)
            if type(info) == "table" and info.itemID == id and not info.isBound then n = n + (info.stackCount or 1) end
        end
    end
    return n
end

local function orders() CraftPathCharDB.orders = CraftPathCharDB.orders or {}; return CraftPathCharDB.orders end
local STATE_RANK = { ready = 1, craft = 2, learn = 3, recipe = 4, skill = 5, buy = 6, done = 7 }
ns.WRIT_STATE_RANK = STATE_RANK

-- me = { side, skills = { [line] = skill } }; one row per writ, best first inside each state
function ns.WritBoard(ctx, me)
    local rows, mine = {}, orders()
    local done = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted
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
        row.pricey = ns.WritPricey(row) -- W19: only with a collected receipt path
        rows[#rows + 1] = row
    end
    table.sort(rows, function(a, b)
        if a.order ~= b.order then return a.order end -- your orders pinned on top (W24)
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
function ns.WritStateDetail(row)
    local s, lineName = row.state, ns.Tr(ns.LINE_NAMES[row.line or 0] or "")
    if s == "skill" then return string.format(ns.Tr("Needs %s %d (you %d)."), lineName, row.needSkill or 0, (ns.Skill(row.line)) or 0)
    elseif s == "learn" then return string.format(ns.Tr("Learn it at a %s trainer first (%s)."), lineName, ns.Money(row.fee or 0, true))
    elseif s == "recipe" then return ns.Tr("You don't know its recipe: buy the item, or find the recipe (Rare tab).")
    elseif s == "craft" then return ns.Tr("You know the recipe and have the skill.")
    elseif s == "ready" then return ns.Tr("The item is in your bags: bring it and the writ to the customer.")
    elseif s == "done" then return ns.Tr("Handed in today. Again after the daily reset.") end
    return ns.Tr("Not your profession: buy the item at the auction.")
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
local function writOf(id) for _, w in pairs(ns.WRITS or {}) do if w[1] == id then return w end end end
-- what an order still needs: { { id, need } } for its recipe's crafts (the item in your bags counts)
function ns.OrderMats(w)
    local spell = w and makerOf(w[2] or 0)
    local r = spell and ns.RECIPES[spell]
    if not r then return {} end
    local left = math.max(0, (w[3] or 1) - ns.HaveUnbound(w[2]))
    local crafts = math.ceil(left / math.max(1, r[3] or 1))
    local out = {}
    for i = 1, #r[10], 2 do if crafts > 0 then out[#out + 1] = { id = r[10][i], need = r[10][i + 1] * crafts } end end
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
-- the Purchases tab's "Orders" section (UI.lua shopItems), before the route's lists
function ns.OrderShopRows(out)
    local list = ns.OrderList()
    if not list[1] then return end
    local ctx = ns.plan and ns.plan.ctx or ns.Ctx()
    local names = {}
    for _, w in ipairs(list) do names[#names + 1] = ns.ClientItemName(w[2]) .. ((w[3] or 1) > 1 and (" ×" .. w[3]) or "") end
    out[#out + 1] = { kind = "head", text = "Orders", tipTitle = "Orders",
        tipText = ns.Tr("Craftsman's Writs you craft yourself. Kept apart from the leveling route: buying these never changes or fixes the route; the counts come on top of what the route keeps.") }
    out[#out + 1] = { kind = "hint", text = table.concat(names, "  ·  ") }
    for _, m in ipairs(ns.OrderNeeds()) do
        local price = ctx.buy(m.id) or 0
        local split = string.format(ns.Tr("route %d · orders %d"), m.route, m.need)
        local more = math.max(0, m.route + m.need - ns.Have(m.id)) -- W15: the exact top-up for the orders
        out[#out + 1] = { kind = "shop", id = m.id, count = m.route + m.need, price = price, ah = true, order = true, source = split,
            sub = function() return split .. (more > 0 and ("  · " .. string.format(ns.Tr("%d more"), more)) or "") .. (price > 0 and ("  · ~" .. ns.Money(price, true)) or "") end }
    end
    for _, w in ipairs(list) do -- W15: a material sold out after your check: the finished item instead, when it has a price
        local out1
        for _, m in ipairs(ns.OrderMats(w)) do if ns.SoldOut(m.id, ctx) then out1 = m.id end end
        local p = out1 and ctx.buy(w[2])
        if p then out[#out + 1] = { kind = "hint", text = string.format(ns.Tr("%s: none on the auction, buy the finished item instead (~%s)"), ns.ClientItemName(out1), ns.Money(p * (w[3] or 1), true)) } end
    end
end

-- ---------- Waylaid Crates (W18): filled with ONE bundle from the list on the crate ----------
-- every crate known: the shipped ids and the ones you saw
function ns.CrateIds()
    local set, out = {}, {}
    for id in pairs(ns.CRATE_IDS or {}) do set[id] = true end
    local c = CraftPathDB and CraftPathDB.collect
    for id in pairs(c and c.crates or {}) do if type(id) == "number" then set[id] = true end end
    for id in pairs(set) do out[#out + 1] = id end
    table.sort(out)
    return out
end
-- the crate's bundles: what your client showed (collected), else the ones seen in game 2026-12-05 (Data_Writs.lua)
function ns.CrateBundles(id)
    local c = CraftPathDB and CraftPathDB.collect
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
-- "Fill with: 6 Small Glimmering Shard ≈ 29s"
function ns.CrateFillText(id, ctx)
    local list, best = ns.CratePrices(id, ctx or priceCtx())
    if not (list and best) then return nil end
    return string.format(ns.Tr("Fill with: %s ≈ %s"), bundleText(list[best]), ns.Money(list[best].cost, true)), list, best
end
function ns.CrateCampText()
    local c = ns.CRATE_CAMP[ns.Faction()]
    return c[1] .. ", " .. ns.ZoneName(c[2]) .. (c[3] and string.format(" (%d, %d)", c[3], c[4]) or "") .. (c[5] and (" — " .. c[5]) or "")
end
-- the crate's tooltip lines (UI.lua item tooltips)
function ns.CrateTip(tt, id)
    if not (id and ns.CrateBundles(id)) then return end
    local ctx = priceCtx()
    local list, best = ns.CratePrices(id, ctx)
    local fill = best and ns.CrateFillText(id, ctx)
    tt:AddLine("Craftify: " .. (fill or ns.Tr("Fill with ONE bundle (no prices yet: Check prices at the auction)")), 1, 0.82, 0, true)
    for i, b in ipairs(list) do
        local g = i == best
        tt:AddDoubleLine((g and "> " or "  ") .. bundleText(b) .. (b.have >= b.n and (" " .. ns.Tr("(in bags)")) or ""), b.cost and ns.Money(b.cost, true) or "?",
            g and 0.5 or 0.9, g and 1 or 0.9, g and 0.5 or 0.9, 1, 1, 1)
    end
    local own = writOnAH(id)
    if own then tt:AddDoubleLine(ns.Tr("Empty crate on the auction"), ns.Money(own, true), 1, 1, 1, 1, 1, 1) end
    tt:AddLine(ns.Tr("Hand in at: ") .. ns.CrateCampText(), 0.8, 0.8, 0.8, true)
end
-- the Writs tab's crate rows (UI.lua writItems)
function ns.CrateRows(out)
    local ids = ns.CrateIds()
    if not ids[1] then return end
    out[#out + 1] = { kind = "head", text = "Waylaid Crates", tipTitle = "Waylaid Crates", tipText = ns.Tr("Fill a crate with ONE bundle from its list and hand it in at your side's supply camp: ") .. ns.CrateCampText() }
    local ctx = priceCtx()
    for _, id in ipairs(ids) do
        local c = CraftPathDB and CraftPathDB.collect and CraftPathDB.collect.crates and CraftPathDB.collect.crates[id]
        local name = (c and c.name) or (C_Item and C_Item.GetItemNameByID and safe(C_Item.GetItemNameByID, id)) or ("Waylaid Crate (" .. (ns.CRATE_IDS[id] or id) .. ")")
        local own = writOnAH(id)
        local fill = ns.CrateFillText(id, ctx)
        out[#out + 1] = { kind = "hint", text = name .. "\n" .. (own and (ns.Tr("crate") .. " ~" .. ns.Money(own, true) .. "  ·  ") or "")
            .. (fill or (ns.CrateBundles(id) and ns.Tr("bundles known, no prices yet") or ns.Tr("hover the crate once to learn its bundles"))),
            tip = function() ns.CrateTip(GameTooltip, id) end }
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
-- customer (W4). The run is a zone order kept in CraftPathCharDB.writs.run (W23): a held writ's new zone goes in at its
-- cheapest place after the current stop, a finished zone leaves in place; a full re-order only at a new writV (a finished
-- sweep or "Recalculate").
local function onQuest(w)
    local f = C_QuestLog and C_QuestLog.IsOnQuest
    return w.quest ~= nil and f ~= nil and safe(f, w.quest) == true
end
function ns.WritHeld(rows)
    local out = {}
    for _, row in ipairs(rows) do
        if not row.done and (row.order or ns.Have(row.id) > 0 or onQuest(row.w)) then out[#out + 1] = row end
    end
    return out
end
local function here() local z = ns.HereZone and ns.HereZone(); return z ~= "" and z or nil end
-- the stop zones in run order, the seconds, whether a time was estimated, and the first stop's AH (buying first, T9)
function ns.WritRun(rows)
    local held, zones, set, buy = ns.WritHeld(rows), {}, {}, false
    for _, row in ipairs(held) do
        local z = row.place and row.place[2]
        if z and not set[z] then set[z] = true; zones[#zones + 1] = z end
        if row.state ~= "ready" then buy = true end
    end
    table.sort(zones)
    CraftPathCharDB.writs = CraftPathCharDB.writs or {}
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
    local run = CraftPathCharDB.writs.run
    if type(run) ~= "table" or run.v ~= v or type(run.order) ~= "table" then
        run = { v = v, order = (ns.OrderStops(zones, start, { side = side, first = first })) }
    else -- W23: insert / remove in place, never a re-order; the auction joins first
        local want = { first }
        for _, z in ipairs(zones) do want[#want + 1] = z end
        run.order = ns.TourKeep(first and run.order[1] ~= first and { first, unpack(run.order) } or run.order, want, side)
    end
    CraftPathCharDB.writs.run = run
    local sec, est, at = 0, false, start
    for _, z in ipairs(run.order) do local s, e = ns.LegSec(at, z, side); sec, est, at = sec + s, est or e, z end
    return run.order, sec, est, held
end
-- the Writs tab's run block (UI.lua writItems): one line with the order and time, then who to see per zone
function ns.WritRunRows(out, rows)
    local order, sec, est, held = ns.WritRun(rows)
    if not held[1] then return end
    local names = {}
    for i, z in ipairs(order) do names[i] = ns.ZoneName(z) end
    if names[1] then
        out[#out + 1] = { kind = "head", text = string.format(ns.Tr("Turn-in run · ~%d min"), math.max(1, math.floor(sec / 60 + 0.5))) .. (est and (" " .. ns.Tr("(time estimated)")) or "") }
        out[#out + 1] = { kind = "hint", text = table.concat(names, " > ") }
    end
    for _, g in ipairs(ns.WritTurnIns(held)) do
        local who = {}
        for npc, k in pairs(g.npcs) do who[#who + 1] = npc .. (k > 1 and (" ×" .. k) or "") end
        table.sort(who)
        out[#out + 1] = { kind = "hint", text = string.format(ns.Tr("Hand in · %s: %s"), g.zone == "?" and ns.Tr("place not known yet (open the writ)") or ns.ZoneName(g.zone), table.concat(who, ", ")) }
    end
end
-- the author 2026-12-06: every held writ is its own quest in the Quest tab (apart from the leveling quest): get the item, go to the
-- customer (click: map pin), turn in; several form the run above in that order. Done today folds into one line.
function ns.WritQuestRows(out)
    if not (ns.WRITS and next(ns.WRITS)) then return end
    local any = next(CraftPathCharDB.orders or {}) ~= nil -- the board only when you hold or ordered one (it prices every writ)
    for _, w in pairs(ns.WRITS) do if any then break end; any = ns.Have(w[1]) > 0 or onQuest(w) end
    if not any then return end
    local rows = ns.WritBoard(ns.plan and ns.plan.ctx or ns.Ctx(), ns.WritMe())
    local held = ns.WritHeld(rows)
    local doneN = 0
    for _, row in ipairs(rows) do if row.done and (row.order or ns.Have(row.id) > 0) then doneN = doneN + 1 end end
    if not held[1] and doneN == 0 then return end
    local order = held[1] and ns.WritRun(rows) or {}
    local pos = {}
    for i, z in ipairs(order) do pos[z] = i end
    table.sort(held, function(a, b)
        local pa, pb = pos[a.place and a.place[2] or ""] or math.huge, pos[b.place and b.place[2] or ""] or math.huge
        if pa ~= pb then return pa < pb end
        return a.id < b.id
    end)
    out[#out + 1] = { kind = "head", text = string.format(ns.Tr("Writs · %d to hand in"), #held) }
    for _, row in ipairs(held) do
        local item = row.item > 0 and ns.ClientItemName(row.item) or ns.WritName(row)
        local have = row.item > 0 and ns.HaveUnbound(row.item) or 0
        local get
        if row.item > 0 and have >= row.n then get = "|cff7fd17f" .. ns.Tr("item ready") .. "|r"
        elseif row.state == "craft" or row.state == "learn" then get = string.format(ns.Tr("craft it: %d/%d"), have, row.n)
        else get = ns.Tr("buy the item") .. (row.buy and (" ~" .. ns.Money(row.buy * row.n, true)) or "") end
        local p = row.place
        local where = p and p[2] and (p[1] .. ", " .. ns.ZoneName(p[2])) or ns.Tr("place not known yet (open the writ)")
        local click = p and p[2] and p[3] and ns.Pin and function() ns.Pin(p[2], p[3], p[4], p[1], false, "writ") end or nil
        out[#out + 1] = { kind = "hint", text = item .. (row.n > 1 and (" ×" .. row.n) or "") .. ": " .. get .. "\n" .. ns.Tr("Turn in: ") .. where,
            onClick = click, tip = function() GameTooltip:AddLine(ns.WritName(row)); GameTooltip:AddLine(ns.WritStateDetail(row), 1, 1, 1, true) end }
    end
    if doneN > 0 then out[#out + 1] = { kind = "hint", text = string.format(ns.Tr("Done today (%d)"), doneN) } end
end

-- ---------- route v2 W19: receipts vs writs (collected values only; D3: favor stays "?" until then) ----------
-- receiptRep = copper per reputation point the receipt path costs: (favor per receipt x copper per favor + an empty crate)
-- / rep per receipt, only when every part was collected (CraftPathDB.collect.receipt = { favor, rep }, .favorCopper);
-- else nil and the receipt path is not shown. REP_VALUE: receiptRep, else 200 c/rep (our own valuation, not a game fact).
ns.REP_VALUE = 200
function ns.ReceiptRep()
    local c = CraftPathDB and CraftPathDB.collect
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
function ns.WritPricey(row)
    local rr = ns.ReceiptRep()
    if not (rr and row.est and type(row.rep) == "number" and row.rep > 0) then return false end
    CraftPathCharDB.writPricey = CraftPathCharDB.writPricey or {}
    local m, v = CraftPathCharDB.writPricey, ns.Ver().writ
    local old = m[row.id]
    if type(old) == "table" and old.v == v then return old.on end
    local per = row.est / row.rep
    local on = (old and old.on) and per >= rr or per > 1.1 * rr
    m[row.id] = { on = on, v = v }
    return on
end
local stateDetail = ns.WritStateDetail
function ns.WritStateDetail(row)
    local t = stateDetail(row)
    if row.pricey then t = t .. " " .. ns.Tr("Pricey: receipts give this reputation cheaper today.") end
    return t
end
