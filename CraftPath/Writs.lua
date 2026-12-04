-- Craftsman's Writs board: which orders are worth doing today. For each order of your side's supply faction:
-- the writ on the auction + the item it asks for (bought, or crafted if your profession makes it, whichever is cheaper)
-- - the coin pouch it pays, per point of reputation. Each order can be handed in once a day (seen in game,
-- 2026-11), so "today" = the orders you haven't done yet that have a writ on the auction. Information only.
local _, ns = ...
local safe = ns.safe

-- coin pouch per order rank (by its reputation), average of the ranges in the guide: 22-45s, 50-90s, ~75s
ns.WRIT_POUCH = { [75] = 3500, [125] = 7500, [200] = 15000 } -- Coin Pouch looter averages 34s92/74s95/1g50s19 (research 2026-12-03)
ns.SEALED_WRITS = { { 262888, "Sealed Journeyman's Writ", 75 }, { 262889, "Sealed Expert's Writ", 125 }, { 262890, "Sealed Artisan's Writ", 200 } }

local makes -- item -> recipe spell that makes it
local function makerOf(id)
    if not makes then
        makes = {}
        for spell, r in pairs(ns.RECIPES) do if r[2] and r[2] > 0 and not makes[r[2]] then makes[r[2]] = spell end end
    end
    return makes[id]
end
ns.WritMaker = makerOf

local function supplyFaction(side) return side == "A" and 2586 or 2587 end

-- the writ's auction state from your own check: price, or false = nobody sells it, or nil = not checked
local function writOnAH(id)
    local s = CraftPathDB.scanned[id]
    if s and time() - s[2] <= 12 * 3600 then return s[1], "check" end -- writs come and go every day: half a day at most
    local a = ns.AuctionatorRecent and ns.AuctionatorRecent(id) -- else Auctionator's full scan, if it saw it today/yesterday
    if a then return a, "auctionator" end
    return nil
end
ns.WritOnAH = writOnAH

-- me = { side = "A"/"H", skills = { [line] = skill } }; returns rows (best first) and a summary for today
function ns.WritBoard(ctx, me)
    local rows = {}
    local list = ns.REP_QUESTS and (ns.REP_QUESTS[supplyFaction(me.side)] or ns.REP_QUESTS[2586]) or {}
    for _, q in ipairs(list) do
        local w = ns.WRITS and ns.WRITS[q[1]]
        if w and w[1] > 0 and w[2] > 0 then
            local row = { quest = q, w = w, rep = q[3], place = w[4] }
            row.writ, row.writSrc = writOnAH(w[1])
            local buy, bsrc = ctx.buy(w[2])
            local spell = makerOf(w[2])
            local r = spell and ns.RECIPES[spell]
            local craft
            local known = ctx.known and ctx.known[spell]
            -- your profession and enough skill; a recipe item you must already have, a trainer recipe you can learn
            if r and (me.skills[r[1]] or 0) >= r[4] and (known or r[8] ~= "i") then
                local c, _, missing = ns.RecipeCost(r, ctx)
                if not missing then craft = c / math.max(1, r[3]) end
                if not known and r[8] == "t" then row.learnFirst = r[9] end
            end
            row.mine = craft ~= nil
            row.buy, row.craft = buy, craft -- both shown on the item icon
            if craft and (not buy or craft <= buy) then row.item, row.itemSrc = craft, "craft" elseif buy then row.item, row.itemSrc = buy, bsrc end
            row.pouch = ns.WRIT_POUCH[q[3]] or 0
            if row.writ and row.item then
                row.net = row.writ + row.item * w[3] - row.pouch
                row.perRep = row.net / math.max(1, q[3])
            end
            -- always an estimate, writ or not (the author: an unchecked 18g key sat at the top because it gives 200 rep):
            -- item - pouch (+ the writ once checked); "at least" while the writ price is unknown
            if row.item then
                row.est = (row.writ or 0) + row.item * w[3] - row.pouch
                row.estPerRep = row.est / math.max(1, q[3])
                row.pricey = row.estPerRep > 200 -- over 2g per 100 reputation: not worth it
            end
            row.done = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and safe(C_QuestLog.IsQuestFlaggedCompleted, q[1]) == true
            rows[#rows + 1] = row
        end
    end
    table.sort(rows, function(a, b)
        if a.done ~= b.done then return not a.done end
        local na, nb = a.writ == false, b.writ == false -- no writ on the auction today: can't be done now
        if na ~= nb then return nb end
        if (a.estPerRep ~= nil) ~= (b.estPerRep ~= nil) then return a.estPerRep ~= nil end
        if a.estPerRep and a.estPerRep ~= b.estPerRep then return a.estPerRep < b.estPerRep end
        if a.rep ~= b.rep then return a.rep > b.rep end
        return a.quest[1] < b.quest[1]
    end)
    local sum = { orders = 0, rep = 0, net = 0, done = 0, total = #rows, checked = false }
    for _, row in ipairs(rows) do
        if row.done then sum.done = sum.done + 1 end
        if row.writ ~= nil then sum.checked = true end
        if row.net and not row.done then sum.orders = sum.orders + 1; sum.rep = sum.rep + row.rep; sum.net = sum.net + row.net end
    end
    return rows, sum
end

-- items to check at the auction for the board: the writs, the items they ask for, the materials of the ones you can
-- craft, and the sealed writs
function ns.WritScanList(ctx, me)
    local ids, need, seen = {}, {}, {}
    local function add(id, n) if id and id > 0 and not seen[id] then seen[id] = true; ids[#ids + 1] = id; need[id] = n or 1 end end
    for _, s in ipairs(ns.SEALED_WRITS) do add(s[1]) end
    local list = ns.REP_QUESTS and (ns.REP_QUESTS[supplyFaction(me.side)] or ns.REP_QUESTS[2586]) or {}
    for _, q in ipairs(list) do
        local w = ns.WRITS and ns.WRITS[q[1]]
        if w and w[1] > 0 then
            add(w[1]); add(w[2], w[3])
            local spell = makerOf(w[2])
            local r = spell and ns.RECIPES[spell]
            if r and (me.skills[r[1]] or 0) >= r[4] then
                for i = 1, #r[10], 2 do if not ns.Vendor(r[10][i], me.side) then add(r[10][i], r[10][i + 1]) end end
            end
        end
    end
    return ids, need
end
