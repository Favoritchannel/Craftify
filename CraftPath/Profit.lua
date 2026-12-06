-- CraftPath "Profit" (the author): what to craft for gold right now, from today's prices. Two ways to sell:
--   auction - the lowest listing minus an undercut, after the 5% cut and the deposit you lose on unsold postings,
--             capped by a realistic share of the daily sales; ranked only on fresh prices (your check or Auctionator
--             within a day); snapshot prices are shown grey, never ranked;
--   vendor  - the fixed vendor price: the safe one; shown only when it clearly pays (>= 10% of the materials, >= 5c).
-- Recipes you know, and ones you could learn now (with how many crafts pay the fee back). Information only.
-- Rules from the council's economist (2026-12-03), see notes/craftpath_plan.md.
local _, ns = ...
local safe = ns.safe

local CUT, UNDERCUT, FRESH_DAY = 0.05, 0.01, 86400

-- the product's sale price at the auction and how fresh it is: own check (lowest lot for 1) or Auctionator, else the
-- snapshot (stale)
-- Auctionator's price for any item (its public API, guarded): today's or yesterday's when it tells the age; a version
-- without the age call gives its last scan's price, counted as live (the author scans before he plays)
function ns.AuctionatorLive(id)
    local a = ns.AuctionatorRecent and ns.AuctionatorRecent(id)
    if a then return a end
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if api and api.GetAuctionPriceByItemID and not api.GetAuctionAgeByItemID then
        local v = safe(api.GetAuctionPriceByItemID, "CraftPath", id)
        if type(v) == "number" and v > 0 then return v end
    end
end
local function salePrice(id)
    local s = CraftPathDB.scanned[id]
    if type(s) == "table" and s[1] and time() - (s[2] or 0) <= FRESH_DAY then return s[1], true, s[3] == "a" and "Auctionator" or "check" end
    local a = ns.AuctionatorLive(id)
    if a then return a, true, "Auctionator" end
    local it = ns.ITEMS[id]
    if it and it[3] > 0 then return it[3], false, "snapshot" end
end

-- your share of the daily sales: the economist's middle share; our data has no listed stock to pick 25% or 5% (QA)
local SHARE = 0.10
-- one craft sold at the auction: the listing minus the undercut, the 5% cut, and a 24 h deposit lost about once per sale
local function ahNet(id, price, yield)
    return price * (1 - UNDERCUT) * (1 - CUT) * yield - ((ns.ITEMS[id] or {})[2] or 0) * 0.30 * yield
end

-- every profit idea for a profession line: { spell, id, yield, cost, mode "ah"/"vendor", each (net per craft),
-- perHour, perDay, sells (a day, upper bound), fresh, risk "safe"/"normal"/"risky", learn (fee or nil), payback,
-- levels (gives skill now), matsOld (a material priced from the snapshot) }
local cache -- the tab re-renders on every scroll: build once per profession, skill, prices and known recipes (QA)
function ns.ProfitIdeas(line, skill, ctx)
    local nKnown = 0
    for _ in pairs(CraftPathCharDB.known or {}) do nKnown = nKnown + 1 end
    local key = table.concat({ line, skill, ns.ProfitPriceAge() or 0, nKnown, CraftPathDB.sellMode or "", ns.pricesVersion or 0, ns.ExtraChance(line) }, ":")
    if not ctx and cache and cache.key == key and time() - cache.t < 60 then return cache.out end
    local out = ns.ProfitIdeasNow(line, skill, ctx)
    if not ctx then cache = { key = key, out = out, t = time() } end
    return out
end
function ns.ProfitIdeasNow(line, skill, ctx)
    ctx = ctx or ns.Memo(ns.Ctx()) -- our own throwaway ctx: prices memoized for this one pass
    local known = CraftPathCharDB.known or {}
    local out = {}
    for _, spell in ipairs(ns.LineSpells(line)) do
        local r = ns.RECIPES[spell]
        if r[2] and r[2] > 0 and r[4] <= math.max(1, skill) then
            local isKnown = known[spell] or r[8] == "s"
            local fee = not isKnown and ns.LearnCost(spell, r, ctx) or nil
            if isKnown or fee then
                local cost, parts, missing = ns.RecipeCost(r, ctx)
                if not missing and cost > 0 then
                    local yield = math.max(1, r[3] or 1) * (1 + ns.ExtraChance(line)) -- expected output: a Legacy talent's extra result
                    local matsOld = false
                    local sure = true -- "safe" only when every material has a sure price: a vendor or your own check
                    for _, p in ipairs(parts) do
                        if p.source == "snapshot" then matsOld = true end
                        if p.source ~= "vendor" and p.source ~= "ah" then sure = false end
                    end
                    local cast = ns.CastTime and ns.CastTime(spell) or 3
                    local it = ns.ITEMS[r[2]] or {}
                    local bind = select(14, safe(C_Item.GetItemInfo, r[2]))
                    if bind == nil and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, r[2]) end -- not cached yet: next time
                    local bop = bind == 1
                    local best
                    -- vendor: guaranteed
                    local vend = (it[2] or 0) * yield
                    local vProfit = vend * 0.9 - cost -- a 10% margin for the walk and price moves
                    if vend > 0 and vProfit >= math.max(cost * 0.10, 5) then
                        best = { mode = "vendor", each = vend - cost, risk = sure and "safe" or "normal" }
                    end
                    -- auction: fresh prices only, a real market, not bind-on-pickup
                    local price, fresh, src = salePrice(r[2])
                    local sold = it[4] or 0
                    local st = ns.SellThrough and ns.SellThrough(r[2]) -- your own measured sales, once there are enough (Ledger.lua)
                    local mine = st and st.enough and st.perDay or nil
                    if price and not bop and (sold >= ns.SELL_MIN_SOLD or mine) then
                        local aProfit = ahNet(r[2], price, yield) - cost
                        local perDay = math.max(1, math.floor((mine or sold * SHARE) + 0.5))
                        local risky = (sold < 10 and not mine) or matsOld or bind == nil
                        if aProfit > 0 and (not best or aProfit > best.each) and fresh then
                            best = { mode = "ah", each = aProfit, risk = risky and "risky" or "normal", src = src, perDay = perDay, mine = mine and true or nil }
                        elseif aProfit > 0 and not fresh and not best then
                            best = { mode = "ah", each = aProfit, risk = "risky", stale = true, src = src, perDay = perDay, mine = mine and true or nil }
                        end
                    end
                    if best then
                        best.spell, best.id, best.yield, best.cost, best.matsOld = spell, r[2], yield, cost, matsOld
                        best.perHour = best.each * 3600 / (cast + 0.5)
                        best.sells = sold
                        best.learn = fee
                        best.owned = fee and fee <= 1 or nil -- the pattern is in your bags (LearnCost says 1c)
                        best.payback = fee and fee > 1 and math.ceil(fee / math.max(1, best.each)) or nil
                        best.levels = ns.Chance(r, skill) > 0
                        best.make = best.mode == "ah" and math.min(40, (best.perDay or 1) * 2) or 20
                        best.batch = best.each * best.make -- what the suggested run earns: the auction only sells so many a day (QA)
                        -- sustainable income (the author: "~90g/h" for a charge that sells ~55 a day was a lie): at the auction your share of
                        -- the daily demand per day; a vendor buys without limit, so per hour stays honest there
                        best.daily = best.mode == "ah" and best.each * (best.perDay or 1) / yield or nil
                        best.value = best.daily or best.perHour
                        out[#out + 1] = best
                    end
                end
            end
        end
    end
    -- fresh first, known before learnable, then sustainable income (auction: a day of your share of demand; vendor: an hour)
    local rank = { safe = 0, normal = 1, risky = 2 }
    table.sort(out, function(a, b)
        if (a.stale and 1 or 0) ~= (b.stale and 1 or 0) then return not a.stale end
        if (a.learn and 1 or 0) ~= (b.learn and 1 or 0) then return not a.learn end
        if a.value ~= b.value then return a.value > b.value end
        if a.spell ~= b.spell then return a.spell < b.spell end
        return rank[a.risk] < rank[b.risk]
    end)
    return out
end

-- the newest price behind the ideas (for the "Prices: ... ago" line)
function ns.ProfitPriceAge()
    local newest = 0
    for _, s in pairs(CraftPathDB.scanned or {}) do if type(s) == "table" and (s[2] or 0) > newest then newest = s[2] end end
    return newest > 0 and newest or nil
end

-- ---------- Legacy "extra result" talents (WoW Forever account Legacy tree; Professions tree 1187, notes/legacy.md) ----------
-- only confirmed ones: Master Chef (the author's screenshot: Rank x/5, "10% chance to create an extra result"). Add others here.
ns.LEGACY_EXTRA = { [185] = { name = "Master Chef", per = 0.10, max = 5, tree = 1187 } }
-- the rank from the client: the Legacy tree through C_Traits (guarded: Forever's API is not documented), else a passive
-- in the spellbook with "Rank N"; nil when the client can't tell
function ns.LegacyDetect(t)
    local CT = C_Traits
    if CT and CT.GetConfigIDByTreeID and CT.GetTreeNodes and CT.GetNodeInfo and CT.GetEntryInfo and CT.GetDefinitionInfo then
        local cfg = safe(CT.GetConfigIDByTreeID, t.tree)
        local nodes = cfg and safe(CT.GetTreeNodes, t.tree)
        for _, nid in ipairs(type(nodes) == "table" and nodes or {}) do
            local n = safe(CT.GetNodeInfo, cfg, nid)
            local eid = type(n) == "table" and (n.activeEntry and n.activeEntry.entryID or n.entryIDs and n.entryIDs[1])
            local e = eid and safe(CT.GetEntryInfo, cfg, eid)
            local d = type(e) == "table" and e.definitionID and safe(CT.GetDefinitionInfo, e.definitionID)
            local nm = type(d) == "table" and (d.overrideName or (d.spellID and ns.SpellName(d.spellID)))
            if nm == t.name then return math.min(t.max, tonumber(n.currentRank or n.ranksPurchased) or 0) end
        end
    end
    if GetSpellInfo then
        local id = select(7, safe(GetSpellInfo, t.name))
        local sub = id and GetSpellSubtext and safe(GetSpellSubtext, id)
        local rank = type(sub) == "string" and tonumber(sub:match("(%d+)"))
        if rank then return math.min(t.max, rank) end
    end
end
local detected = {} -- line -> { rank or false, time }: asked at most once a minute
-- rank, how we know it ("setting" / "auto" / nil = assumed 0)
function ns.LegacyRank(line)
    local t = ns.LEGACY_EXTRA[line]
    if not t then return 0 end
    local set = CraftPathDB and CraftPathDB.legacy and CraftPathDB.legacy[line]
    if type(set) == "number" then return math.max(0, math.min(t.max, set)), "setting" end
    local d = detected[line]
    if not d or time() - d[2] > 60 then d = { ns.LegacyDetect(t) or false, time() }; detected[line] = d end
    if d[1] then return d[1], "auto" end
    return 0
end
function ns.LegacyForget() for k in pairs(detected) do detected[k] = nil end end -- tests, a respec
function ns.ExtraChance(line)
    local t = ns.LEGACY_EXTRA[line]
    return t and ns.LegacyRank(line) * t.per or 0
end

-- ---------- vendor arbitrage: buy the materials on the AH, craft, sell to a vendor (a sure price, no demand limit) ----------
local MARGIN, OVERHEAD, MAX_BATCH = 0.9, 0.5, 200 -- 10% safety on the materials; seconds between casts; a sensible session
local function money(c)
    local neg = (c or 0) < 0
    c = math.floor(math.abs(c or 0) + 0.5)
    local ok, s = pcall(GetCoinTextureString, c, 12)
    return (neg and "-" or "") .. (ok and s or ns.Money(c))
end
-- a material on the auction: unit price, units on sale, fresh, its lots ({ unit, qty }) when your check kept them
local function ahOffer(id)
    local s = CraftPathDB.scanned[id]
    if type(s) == "table" and time() - (s[2] or 0) <= ns.FRESH then
        if not s[1] then return nil end -- nobody sells it now
        -- shortcut: all units on sale count at the fill price; upgrade when the check keeps every item's lots
        return s[1], s[5] or s[6] or 0, true, type(s[4]) == "table" and s[4] or nil
    end
    local a = ns.AuctionatorLive(id)
    local it = ns.ITEMS[id]
    if a then return a, ns.AuctionatorSupply and ns.AuctionatorSupply(id) or (it and it[4]) or 0, true end -- stock unknown: a day's sales
    if it and it[3] > 0 then return it[3], it[4] or 0, false end -- the snapshot: a day's sales stand in for the stock
end
-- one recipe bought on the AH and sold to a vendor at today's prices, profitable or not (ok = it pays and the AH has
-- material for at least one craft); nil when it can't be priced, made at this skill or learned
-- sellEach (optional): what one craft brings elsewhere (the auction, net) instead of the vendor price x expected output;
-- any: price it even when no fee is known (a drop-only recipe in your tasks)
function ns.ArbEntry(spell, skill, chance, ctx, sellEach, any)
    local r = ns.RECIPES[spell]
    local it = r and r[2] and ns.ITEMS[r[2]]
    if not (it and (sellEach or (it[2] or 0) > 0) and r[4] <= math.max(1, skill) and r[10] and r[10][1]) then return nil end
    ctx = ctx or ns.Ctx()
    local isKnown = (CraftPathCharDB.known or {})[spell] or r[8] == "s"
    local fee = not isKnown and ns.LearnCost(spell, r, ctx) or nil
    if not (isKnown or fee or any) then return nil end
    local base, fac = math.max(1, r[3] or 1), ns.Faction()
    local sell, cost, mats, fresh = sellEach or it[2] * base * (1 + chance), 0, {}, true
    for k = 1, #r[10], 2 do
        local id, q = r[10][k], r[10][k + 1]
        local vp = not (ns.LimitedVendor and ns.LimitedVendor(id)) and ns.Vendor(id, fac) or nil
        local ap, units, fr, lots = ahOffer(id)
        local m = { id = id, q = q }
        if vp and not (ap and ap < vp) then m.price, m.vendor = vp, true
        elseif ap then m.price, m.units, m.lots = ap, units, lots; fresh = fresh and fr
        else return nil end
        mats[#mats + 1] = m
        cost = cost + m.price * q
    end
    local batch = math.huge
    for _, m in ipairs(mats) do
        if not m.vendor then -- the most a unit may cost and still pay with the talent's output (the others at today's price)
            m.max = math.floor((sell * MARGIN - (cost - m.price * m.q)) / m.q)
            local units = 0
            if m.lots then for _, l in ipairs(m.lots) do if l[1] <= m.max then units = units + (l[2] or 1) end end
            elseif m.price <= m.max then units = m.units or 0 end
            batch = math.min(batch, math.floor(units / m.q))
        end
    end
    local cast = (ns.CastTime and ns.CastTime(spell) or 3) + OVERHEAD
    local each = sell - cost
    local supply = math.min(batch, 5000) -- crafts the AH holds material for at <= max (all-vendor recipes: no limit)
    batch = math.min(batch, MAX_BATCH)
    return { supply = supply, spell = spell, id = r[2], yield = base * (1 + chance), cost = cost, sell = sell, each = each,
        perHour = each * 3600 / cast, perHour0 = (it[2] * base - cost) * 3600 / cast, per100 = each * 100,
        batch = batch, total = each * batch, mats = mats, fresh = fresh, learn = fee, learnable = not isKnown,
        ok = sell * MARGIN > cost and batch >= 1 }
end
local arbCache
-- { spell, id, yield, cost, sell, each, perHour, perHour0 (no talent), per100, batch, total, mats, fresh, learn }, best per hour first
function ns.VendorArbitrage(line, skill, chance)
    chance = chance or ns.ExtraChance(line)
    local nKnown = 0
    for _ in pairs(CraftPathCharDB.known or {}) do nKnown = nKnown + 1 end
    local key = table.concat({ line, skill, chance, ns.pricesVersion or 0, ns.ProfitPriceAge() or 0, nKnown }, ":")
    if arbCache and arbCache.key == key and time() - arbCache.t < 60 then return arbCache.out end
    local ctx, out = ns.Memo(ns.Ctx()), {}
    for _, spell in ipairs(ns.LineSpells(line)) do
        local a = ns.ArbEntry(spell, skill, chance, ctx)
        if a and a.ok then out[#out + 1] = a end
    end
    table.sort(out, function(a, b)
        if a.fresh ~= b.fresh then return a.fresh end
        if a.perHour ~= b.perHour then return a.perHour > b.perHour end
        return a.spell < b.spell
    end)
    arbCache = { key = key, out = out, t = time() }
    return out
end
local function dishName(a) return ns.ClientItemName and ns.ClientItemName(a.id) or tostring(a.id) end
local function talentText(line)
    local t = ns.LEGACY_EXTRA[line]
    if not t then return nil end
    local rank = ns.LegacyRank(line)
    return string.format("%s %d/%d", t.name, rank, t.max), rank, t
end
-- the Profit header when buying on the AH and selling to a vendor beats the best sale (UI.lua profitItems); nil otherwise
function ns.ProfitArbHeader(line, skill, best)
    local a
    for _, x in ipairs(ns.VendorArbitrage(line, skill)) do if x.fresh and not x.learnable then a = x; break end end
    if not a then return nil end
    if best and ((best.daily and best.daily >= a.total) or (not best.daily and best.perHour >= a.perHour)) then return nil end
    return string.format(ns.Tr("Best now: %s — buy on the AH, craft %d, sell to a vendor: +%s a batch, ~%s an hour."), dishName(a), a.batch, money(a.total), money(a.perHour))
end
-- the "Buy on the AH, craft, sell to a vendor" section of the Profit tab (UI.lua profitItems)
function ns.ArbitrageRows(out, line, skill)
    local list = ns.VendorArbitrage(line, skill)
    if not list[1] then return end
    local tt, rank, t = talentText(line)
    out[#out + 1] = { kind = "head", text = "Buy on the AH, craft, sell to a vendor", tipTitle = "Buy on the AH, craft, sell to a vendor",
        tipText = "Materials at today's auction prices (only as many as are on sale at a price that still pays), every craft sold to a vendor: a fixed price and no limit on demand. Gold an hour counts the cast time." }
    if tt then out[#out + 1] = { kind = "hint", h = 30, text = string.format(ns.Tr("%s: +%d%% expected output (set it in the settings if this is wrong)"), tt, math.floor(rank * t.per * 100 + 0.5)) } end
    for i = 1, math.min(5, #list) do
        local a = list[i]
        local txt = string.format(ns.Tr("%s: batch %d (AH supply) · +%s a craft · ~%s an hour · +%s per 100"), dishName(a), a.batch, money(a.each), money(a.perHour), money(a.per100))
        if tt and rank > 0 then txt = txt .. "\n|cff7fd17f" .. string.format(ns.Tr("with %s: +%s an hour (vs 0/%d)"), tt, money(a.perHour - a.perHour0), t.max) .. "|r" end
        if a.learnable then txt = txt .. "\n|cff9fd0ff" .. string.format(ns.Tr("learn it first: %s"), a.learn and a.learn > 1 and money(a.learn) or "?") .. "|r" end
        if not a.fresh then txt = txt .. "\n|cffff8c4d" .. ns.Tr("old price: check it") .. "|r" end
        txt = txt .. "\n|cff9fd0ff" .. ns.Tr("Click: add it to my tasks") .. "|r"
        local _, n = txt:gsub("\n", "")
        out[#out + 1] = { kind = "hint", h = 46 + 13 * n, text = txt, onClick = function(self) ns.TaskMenu(self, a) end }
    end
end

-- ---------- the mastered mini-quest: the best arbitrage as steps (Cooldowns.lua MasteredRows / MasteredTrackerLines) ----------
local EARN_MIN_HOUR = 20000 -- 2g an hour: below it, not worth a quest
ns.EARN_AH_TEST, ns.EARN_VENDOR_GOAL = 100, 160000 -- the author's test plan: 100 of each auction food; ~16g from the vendor batch
local function place(npc)
    local p = npc and ns.NPC_PLACES and ns.NPC_PLACES[npc]
    if p and p[3] then return { name = p[1], zone = p[2], x = p[3], y = p[4] } end
end
-- an item's vendors on your side, nearest from `from` first (the trip planner's cost: same zone, a capital, far)
local function sellers(id, from)
    local v, fac, out = ns.VENDOR_MATS and ns.VENDOR_MATS[id], ns.Faction(), {}
    for _, npc in ipairs(v and v[2] or {}) do
        local side = ns.VendorSide(ns.NPC_PLACES and ns.NPC_PLACES[npc])
        if side == "N" or side == fac then out[#out + 1] = place(npc) end
    end
    local me = { level = safe(UnitLevel, "player") }
    for _, s in ipairs(out) do s.cost = ns.TripCost(s.zone, fac, from, me) end
    table.sort(out, function(a, b) if a.cost ~= b.cost then return a.cost < b.cost end return a.name < b.name end)
    return out
end
local function at(n) return string.format("%s, %s (%.1f, %.1f)", n.name, ns.ZoneName and ns.ZoneName(n.zone) or n.zone, n.x, n.y) end
local function recipeName(spell)
    local r = ns.RECIPES[spell]
    return r and r[2] and r[2] > 0 and ns.ClientItemName(r[2]) or ns.SpellName(spell) or tostring(spell)
end
local function skillOf(line) return (ns.state and ns.state.line == line and ns.state.skill) or ns.Skill(line) or 1 end
local function demand(id) -- your share of a day's sales: measured once you sold enough (Ledger.lua), else the data's 10%
    local st, it = ns.SellThrough and ns.SellThrough(id), ns.ITEMS[id]
    if st and st.enough then return math.max(1, math.floor(st.perDay + 0.5)), true end
    return it and it[4] and math.max(1, math.floor(it[4] * SHARE + 0.5)) or nil
end
-- the player's own tasks (the author: right-click a recipe -> a quest chain: learn it, buy, craft, sell). CraftPathCharDB.tasks =
-- { { spell, line, mode "ah"/"vendor"/"make", crafts, t, plan, since, done, removed, src } }; removed and finished ones
-- stay as the audit's history (src "earn" = an earn-route pick that was replaced)
local function tasks(line)
    local out = {}
    for _, t in ipairs(CraftPathCharDB.tasks or {}) do if not t.removed and (not line or t.line == line) then out[#out + 1] = t end end
    return out
end
local function keep(rec)
    local list = CraftPathCharDB.tasks or {}
    list[#list + 1] = rec
    while #list > 60 do table.remove(list, 1) end -- shortcut: the oldest record goes first, active or not; 60 is weeks of tests
    CraftPathCharDB.tasks = list
end
-- what one craft brings: the auction's net (nil price: 0), nil = the vendor price (ArbEntry), 0 = a test craft, no sale
local function sellOf(spell, mode)
    if mode == "vendor" then return nil end
    local r = ns.RECIPES[spell]
    local price = mode == "ah" and salePrice(r[2])
    return price and ahNet(r[2], price, math.max(1, r[3] or 1) * (1 + ns.ExtraChance(r[1]))) or 0
end
local function entry(p, skill, ctx) -- priced even above your skill or with no fee known: a task's rows say what's missing
    local r = ns.RECIPES[p.spell]
    return ns.ArbEntry(p.spell, math.max(skill, r[4]), ns.ExtraChance(r[1]), ctx, p.sellEach, true)
end
-- the audit's plan side, frozen when a task or an earn pick starts: what it should cost, make and bring
local function planOf(spell, e, crafts, perDay)
    local r = ns.RECIPES[spell]
    local pl = { t = time(), crafts = crafts, held0 = ns.Owned and ns.Owned(r[2]) or 0, perDay = perDay,
        out = crafts * math.max(1, r[3] or 1) * (1 + ns.ExtraChance(r[1])) }
    if e then
        pl.unit, pl.revenue, pl.cost, pl.net, pl.mats = e.sell / e.yield, e.sell * crafts, e.cost * crafts, e.each * crafts, {}
        for _, m in ipairs(e.mats) do pl.mats[#pl.mats + 1] = { id = m.id, q = m.q * crafts, price = m.price, max = e.sell > 0 and m.max or nil, vendor = m.vendor } end
    end
    return pl
end
ns.TaskPlanOf = planOf -- the offline test
-- the recipes to earn with: group A = the best auction foods (a test of 100 each), group B = the best vendor arbitrage
-- sized for ~16 g; each only at >= 2 g an hour at your talent rank. Kept (CraftPathCharDB.earn) while you hold any of
-- its materials or dishes, so a price move mid-batch doesn't swap the plan: the row says it's too dear instead.
-- Your own tasks are never picked again here (the author: Raptor Rouladen showed twice).
local function pickGroups(line, skill, have)
    CraftPathCharDB.earn = CraftPathCharDB.earn or {}
    local sv = CraftPathCharDB.earn[line]
    if sv and sv.picks then
        for _, p in ipairs(sv.picks) do
            local r = ns.RECIPES[p.spell]
            if r and (have(r[2]) or 0) > 0 then return sv end
            for k = 1, #(r and r[10] or {}), 2 do if not ns.Vendor(r[10][k], ns.Faction()) and (have(r[10][k]) or 0) > 0 then return sv end end
        end
    end
    -- the auction first (a dish the auction pays more for goes there), then the vendor batch from the rest
    local picks, seen, goal, nAH, nV = {}, {}, ns.EARN_VENDOR_GOAL, 0, 0
    local old, ctx, chance = {}, ns.Ctx(), ns.ExtraChance(line)
    for _, p in ipairs(sv and sv.picks or {}) do old[p.spell] = p end
    for _, t in ipairs(tasks(line)) do seen[t.spell] = true end
    for _, p in ipairs(ns.ProfitIdeas(line, skill)) do
        local crafts = math.ceil(ns.EARN_AH_TEST / math.max(1, ns.RECIPES[p.spell][3] or 1)) -- 100 food: the recipe's own output count
        if p.mode == "ah" and nAH < 2 and not seen[p.spell] and p.perHour >= EARN_MIN_HOUR and (p.learn or 0) < p.each * crafts then -- a fee above the batch's profit: skip
            nAH = nAH + 1; seen[p.spell] = true
            local pk = { spell = p.spell, mode = "ah", crafts = crafts, perDay = p.perDay, sellEach = p.each + p.cost }
            pk.plan = old[p.spell] and old[p.spell].plan or planOf(p.spell, ns.ArbEntry(p.spell, skill, chance, ctx, pk.sellEach, true), crafts, p.perDay)
            picks[#picks + 1] = pk
        end
    end
    for _, a in ipairs(ns.VendorArbitrage(line, skill)) do
        local crafts = math.min(math.ceil(goal / math.max(1, a.each)), a.supply)
        if goal > 0 and nV < 2 and not seen[a.spell] and a.perHour >= EARN_MIN_HOUR and a.each > 0 and (a.learn or 0) < a.each * crafts then
            nV, goal = nV + 1, goal - crafts * a.each
            seen[a.spell] = true
            picks[#picks + 1] = { spell = a.spell, mode = "vendor", crafts = crafts, plan = old[a.spell] and old[a.spell].plan or planOf(a.spell, a, crafts) }
        end
    end
    -- a pick that dropped out after you crafted it: its audit goes to the history (an idle re-pick keeps no record)
    for spell, p in pairs(old) do
        if not seen[spell] and p.plan and ns.TaskFact(p).crafts > 0 then keep({ spell = spell, line = line, mode = p.mode, crafts = p.crafts, t = p.plan.t, plan = p.plan, since = p.since, src = "earn", removed = time() }) end
    end
    if not picks[1] then CraftPathCharDB.earn[line] = nil; return nil end
    sv = { picks = picks, t = time() }
    CraftPathCharDB.earn[line] = sv
    return sv
end
-- where the audit's fact window starts: /craftify since, else the plan's start set back to the first buy of its materials
-- today (the author bought for his Master Chef test before tasks existed)
local function startOf(rec)
    if rec.since then return rec.since end
    local r, t0 = ns.RECIPES[rec.spell], rec.plan and rec.plan.t or rec.t or time()
    local d = date("*t", t0)
    local midnight, mats = t0 - (d.hour * 3600 + d.min * 60 + d.sec), {}
    for k = 1, #(r and r[10] or {}), 2 do mats[r[10][k]] = true end
    for _, e in ipairs(CraftPathDB and CraftPathDB.log or {}) do
        local t = e.t or 0
        if t >= t0 then break end
        if t >= midnight and e.k == "buy" and mats[e.id] then return t end
    end
    return t0
end
-- the audit's fact side from the log since the start: bought (auction quote / vendor price), crafts, posts and deposits,
-- sales; output = what you hold + sold + still listed - what you held at the start (Master Chef's procs show there)
local scans = setmetatable({}, { __mode = "k" }) -- record -> its log scan, kept until the log gets a new entry (every redraw asks)
function ns.TaskFact(rec, have)
    have = have or ns.Owned or ns.Have
    local r, pl = ns.RECIPES[rec.spell], rec.plan or {}
    local id, vend, L = r[2], ((ns.ITEMS[r[2]] or {})[2] or 0), CraftPathDB and CraftPathDB.log or {}
    local mats = {}
    for k = 1, #(r[10] or {}), 2 do mats[r[10][k]] = r[10][k + 1] end
    local key = tostring(L[#L]) .. ":" .. tostring(rec.since) .. ":" .. tostring(pl.t)
    local f = scans[rec]
    if not (f and f.key == key) then f = ns.TaskScan(rec, L, mats, id, vend, pl); f.key = key; scans[rec] = f end
    f.held, f.onAH = have(id) or 0, ns.LedgerPostedOf and ns.LedgerPostedOf(id) or 0
    f.out = math.max(0, f.held + f.onAH + f.soldN - (pl.held0 or 0))
    f.unsold = math.max(0, f.held + f.onAH - (pl.held0 or 0))
    f.depLost = f.postN > 0 and f.dep / f.postN * math.max(0, f.postN - f.ahN - f.onAH) or 0 -- a sold listing's deposit comes back
    f.cost = 0 -- the materials of the crafts done, at what you paid each (the plan's price when nothing was bought)
    for mid, q in pairs(mats) do
        local b, unit = f.bought[mid], nil
        if b and b.n > 0 then unit = b.c / b.n end
        for _, m in ipairs(pl.mats or {}) do if m.id == mid and not unit then unit = m.price end end
        f.cost = f.cost + q * f.crafts * (unit or ns.Vendor(mid, ns.Faction()) or 0)
    end
    f.net = f.soldC - f.cost - f.depLost
    return f
end
function ns.TaskScan(rec, L, mats, id, vend, pl)
    local from = startOf(rec)
    local f = { from = from, bought = {}, crafts = 0, active = 0, soldN = 0, soldC = 0, ahN = 0, postN = 0, dep = 0 }
    local lastCraft
    for _, e in ipairs(L) do
        local t = e.t or 0
        if t >= from then
            if (e.k == "buy" or (e.k == "spend" and e.kind == "vendor")) and mats[e.id] then -- (auction spend entries repeat a buy entry)
                local b = f.bought[e.id] or { n = 0, c = 0 }
                f.bought[e.id] = b
                b.n, b.c = b.n + (e.n or 0), b.c + (e.q or e.c or 0)
            elseif e.k == "craft" and e.spell == rec.spell then
                f.crafts = f.crafts + 1
                if lastCraft then f.active = f.active + math.min(t - lastCraft, 300) end -- pauses over 5 min don't count
                lastCraft = t
            elseif e.k == "post" and e.id == id then
                f.postN, f.dep, f.firstPost = f.postN + (e.n or 1), f.dep + (e.dep or 0), f.firstPost or t
            elseif e.k == "income" and e.id == id then
                -- units: the invoice's count, a vendor sale at the vendor price, else the money at the plan's net price
                local n = e.n or (e.kind == "soldVendor" and vend > 0 and math.floor((e.c or 0) / vend + 0.5))
                    or ((pl.unit or 0) > 0 and math.floor((e.c or 0) / pl.unit + 0.5)) or 0
                f.soldN, f.soldC, f.lastSale = f.soldN + n, f.soldC + (e.c or 0), t
                if e.kind == "soldAH" then f.ahN = f.ahN + n end
            end
        end
    end
    return f
end
-- one recipe trip for the picks' unknown recipes: this zone first, then the nearest (rows of one zone together)
local function recipeStage(picks, line, have, here, fac, ctx)
    local known, stops = CraftPathCharDB.known or {}, {}
    for _, p in ipairs(picks) do
        local r = ns.RECIPES[p.spell]
        if not (known[p.spell] or r[8] == "s") then
            local name = r[8] == "i" and ns.ClientItemName(r[9]) or ns.SpellName(p.spell) or tostring(p.spell)
            if r[8] == "i" and (have(r[9]) or 0) > 0 then
                stops[#stops + 1] = { text = string.format(ns.Tr("Learn %s: right-click it in your bags"), name), zone = "" }
            elseif r[8] == "i" then
                local s = sellers(r[9], here)
                local price = ns.Vendor(r[9], fac)
                if s[1] then
                    stops[#stops + 1] = { text = name .. " — " .. at(s[1]) .. " " .. money(price or 0) .. (s[2] and ("  |cffa8977a" .. string.format(ns.Tr("(or %s, %s)"), s[2].name, ns.ZoneName and ns.ZoneName(s[2].zone) or s[2].zone) .. "|r") or ""),
                        npc = s[1], zone = s[1].zone }
                else -- nobody sells it: where it drops (the strongest dropper in our data), and the auction
                    local ap, d = ctx.auctionPrice and ctx.auctionPrice(r[9]), ns.DROPS and ns.DROPS[r[9]] and ns.DROPS[r[9]][1]
                    local who = d and (d[2] .. ((d[3] or "") ~= "" and (", " .. (ns.ZoneName and ns.ZoneName(d[3]) or d[3])) or ""))
                    stops[#stops + 1] = { text = name .. " — " .. (who and string.format(ns.Tr("drops from %s; or the auction"), who) or ns.Tr("the auction")) .. (ap and (" ~" .. money(ap)) or ""), zone = "" }
                end
            else
                local t = ns.NearestTrainers and ns.NearestTrainers(line, r[4], 1, p.spell)[1]
                local npc = t and { name = t[1], zone = t[3], x = t[4], y = t[5] }
                stops[#stops + 1] = { text = string.format(ns.Tr("Learn %s at %s (%s)"), name, npc and npc.x and at(npc) or ns.Tr("your profession trainer"), money(ns.LearnCost(p.spell, r, ctx) or 0)),
                    npc = npc and npc.x and npc or nil, zone = npc and npc.zone or "" }
            end
        end
    end
    -- one trip: greedy nearest from where you stand (same zone 0, a capital, far); rows of one zone together
    local stage1, cur, me = {}, here, { level = safe(UnitLevel, "player") }
    while stops[1] do
        local bi, bc
        for i, s in ipairs(stops) do
            local c = (s.zone == "" and -1) or ns.TripCost(s.zone, fac, cur, me)
            if not bc or c < bc then bi, bc = i, c end
        end
        local s = table.remove(stops, bi)
        if s.zone ~= "" and s.zone ~= cur then stage1[#stage1 + 1] = { text = ns.ZoneName and ns.ZoneName(s.zone) or s.zone, info = true } end
        if s.zone ~= "" then cur = s.zone end
        stage1[#stage1 + 1] = { text = s.text, npc = s.npc }
    end
    return stage1
end
-- the plan / fact row of a task or an earn pick: one line, the details in its tooltip
local function auditRow(rec, e)
    local pl, f = rec.plan or {}, ns.TaskFact(rec)
    -- saved with the record: tools/session_report.lua prints plan vs fact from the SavedVariables
    rec.fact = { t = time(), from = f.from, crafts = f.crafts, out = f.out, soldN = f.soldN, soldC = f.soldC, cost = f.cost, net = f.net,
        depLost = f.depLost, unsold = f.unsold, active = f.active, firstPost = f.firstPost, lastSale = f.lastSale }
    local r = ns.RECIPES[rec.spell]
    local st = ns.SellThrough and ns.SellThrough(r[2]) -- how fast your listings really sell (Ledger.lua)
    local text = string.format(ns.Tr("Plan: %d crafts → %d, net %s"), pl.crafts or rec.crafts or 0, math.floor((pl.out or 0) + 0.5), money(pl.net or 0))
        .. "  ·  " .. string.format(ns.Tr("Fact: %d crafts → %d, sold %d for %s, net %s"), f.crafts, f.out, f.soldN, money(f.soldC), money(f.net))
        .. (st and st.posted > 0 and ("\n" .. ns.SellThroughText(st)) or "")
    local function tip()
        GameTooltip:AddLine(string.format(ns.Tr("Plan / fact: %s"), recipeName(rec.spell)), 1, 0.82, 0)
        for _, m in ipairs(pl.mats or {}) do
            local b = f.bought[m.id]
            GameTooltip:AddDoubleLine(string.format("%s ×%d · %s", ns.ClientItemName(m.id), m.q, m.max and string.format(ns.Tr("up to %s"), money(m.max)) or money(m.price)),
                b and b.n > 0 and string.format(ns.Tr("bought %d, %s each"), b.n, money(b.c / b.n)) or ns.Tr("not bought yet"), 1, 1, 1, 0.8, 0.8, 0.8)
        end
        local base = math.max(1, r[3] or 1)
        GameTooltip:AddDoubleLine(string.format(ns.Tr("Output: plan %d (×%.2f a craft)"), math.floor((pl.out or 0) + 0.5), (pl.out or 0) / math.max(1, pl.crafts or 1)),
            f.crafts > 0 and string.format(ns.Tr("fact %d (×%.2f)"), f.out, f.out / f.crafts) or "-", 1, 1, 1, 1, 1, 1)
        if base > 0 and f.crafts > 0 then GameTooltip:AddLine(string.format(ns.Tr("Extra results (Master Chef): plan %d%%, fact %d%%"),
            math.floor(((pl.out or 0) / math.max(1, pl.crafts or 1) / base - 1) * 100 + 0.5), math.floor((f.out / f.crafts / base - 1) * 100 + 0.5)), 0.8, 0.8, 0.8) end
        GameTooltip:AddDoubleLine(string.format(ns.Tr("Sale: plan %s each%s"), money(pl.unit or 0), pl.perDay and string.format(ns.Tr(", ~%d a day"), pl.perDay) or ""),
            f.soldN > 0 and string.format(ns.Tr("sold %d, %s each"), f.soldN, money(f.soldC / f.soldN)) or ns.Tr("nothing sold yet"), 1, 1, 1, 1, 1, 1)
        GameTooltip:AddLine(string.format(ns.Tr("Unsold %d (bags %d, on the AH %d) · deposits lost %s"), f.unsold, math.max(0, f.held - (pl.held0 or 0)), f.onAH, money(f.depLost)), 0.8, 0.8, 0.8, true)
        if f.firstPost then GameTooltip:AddLine(string.format(ns.Tr("First post %s → last sale %s"), date("%H:%M", f.firstPost), f.lastSale and date("%H:%M", f.lastSale) or "-"), 0.8, 0.8, 0.8) end
        if f.crafts > 1 then GameTooltip:AddLine(string.format(ns.Tr("Crafting: %s active (plan %s)"), ns.Duration(f.active), ns.Duration(f.crafts * ((ns.CastTime and ns.CastTime(rec.spell) or 3) + OVERHEAD))), 0.8, 0.8, 0.8) end
        GameTooltip:AddDoubleLine(string.format(ns.Tr("Plan: revenue %s − materials %s = %s"), money(pl.revenue or 0), money(pl.cost or 0), money(pl.net or 0)),
            string.format(ns.Tr("fact: %s − %s − %s = %s"), money(f.soldC), money(f.cost), money(f.depLost), money(f.net)), 1, 1, 1, 1, 1, 1)
        GameTooltip:AddLine(string.format(ns.Tr("Counted since %s (/craftify since HH:MM to change)"), date("%H:%M", f.from)), 0.6, 0.6, 0.6, true)
    end
    return { text = text, info = true, tip = tip }, f
end
-- one pick's rows: what to buy (an auction cap while the craft still pays; a test craft has none), Create All, where to sell,
-- plan vs fact. A task counts its crafts from the log, so selling the dishes never reopens its buy rows; done = crafted and
-- nothing left to sell. buys: the auction materials still short, for the Purchases tab and Auctionator
local function pickRows(rows, p, e, skill, have, here, ctx, buys)
    local r = ns.RECIPES[p.spell]
    local made = have(e.id) or 0
    local audit, f = auditRow(p.task or p, e)
    local left = math.max(0, p.crafts - (p.task and f.crafts or math.floor(made / math.max(1, r[3] or 1))))
    if p.task and left == 0 and (p.mode == "make" or f.held + f.onAH <= (p.plan and p.plan.held0 or 0)) then
        p.task.done = p.task.done or time()
        rows[#rows + 1] = { text = string.format(ns.Tr("Done: %d crafted, sold for %s. Remove it with the button above."), f.crafts, money(f.soldC)), done = true }
        rows[#rows + 1] = audit
        return
    end
    local cap = e.sell > 0
    rows[#rows + 1] = { text = (p.mode == "make" and string.format(ns.Tr("%s: %d crafts to test (materials ~%s)"), dishName(e), p.crafts, money(e.cost * p.crafts))
            or string.format(ns.Tr(p.mode == "ah" and "%s: %d crafts, post on the AH (~+%s)" or "%s: %d crafts, sell to a vendor (~+%s)"), dishName(e), p.crafts, money(e.each * p.crafts)))
        .. (e.fresh and "" or ("  |cffff8c4d" .. ns.Tr("old price: check it") .. "|r")), info = true }
    if r[4] > skill then rows[#rows + 1] = { text = string.format(ns.Tr("Needs skill %d first (you have %d)"), r[4], skill) } end
    local can = left
    for _, m in ipairs(e.mats) do
        local need, got = m.q * left, have(m.id) or 0
        can = math.min(can, math.floor(got / m.q))
        local nm, short = ns.ClientItemName(m.id), math.max(0, need - got)
        if m.vendor then
            local s = sellers(m.id, here)[1]
            rows[#rows + 1] = { text = s and string.format(ns.Tr("Buy %s ×%d at a vendor: %s (%d/%d)"), nm, short, at(s), math.min(got, need), need)
                or string.format(ns.Tr("Buy %s ×%d from a vendor (%d/%d)"), nm, short, math.min(got, need), need), done = short == 0, npc = s, id = m.id, short = short }
        else
            local txt = cap and string.format(ns.Tr("Buy %s ×%d on the AH at %s at most, stop above it (%d/%d)"), nm, short, money(m.max), math.min(got, need), need)
                or string.format(ns.Tr("Buy %s ×%d on the AH at ~%s (%d/%d)"), nm, short, money(m.price), math.min(got, need), need)
            if cap and short > 0 and m.price > m.max then txt = txt .. " — " .. string.format(ns.Tr("too expensive now (%s)"), money(m.price)) end
            rows[#rows + 1] = { text = txt, done = short == 0 }
            if short > 0 then buys[#buys + 1] = { id = m.id, need = need, short = short, price = m.price, max = cap and m.max or nil, dish = dishName(e) } end
        end
    end
    rows[#rows + 1] = { text = string.format(ns.Tr("Create All: %d crafts with what you carry"), math.max(0, can)), done = left == 0 }
    if p.mode == "ah" then
        local adv = made > 0 and ns.SellAdvice and ns.SellAdvice(e.id, made, ctx)
        local share, measured = demand(e.id)
        rows[#rows + 1] = { text = (adv and ns.SellAdviceText(dishName(e), adv) -- your share of the day's sales, and the whole market's
            or measured and string.format(ns.Tr("Post %s on the AH: your sales ~%d a day (~%s each)"), dishName(e), share, money(e.sell / e.yield))
            or string.format(ns.Tr("Post %s on the AH: ~%d a day of ~%d sold (~%s each)"), dishName(e), p.perDay or share or 1, math.floor(((ns.ITEMS[e.id] or {})[4] or 0) + 0.5), money(e.sell / e.yield)))
            .. (made > 0 and (" " .. string.format(ns.Tr("(%d in your bags)"), made)) or "") }
    elseif p.mode == "vendor" then
        rows[#rows + 1] = { text = string.format(ns.Tr("Sell %s to a vendor: ~+%s a batch, ~%s an hour"), dishName(e), money(e.each * p.crafts), money(e.perHour))
            .. (made > 0 and (" " .. string.format(ns.Tr("(%d in your bags)"), made)) or "") }
    end
    rows[#rows + 1] = audit
end
-- a route: stage 1 = the recipes the picks lack, as one trip; then each group's rows (buy, Create All, sell, plan / fact);
-- counts follow your bags and mail. Returns stages { { name, rows = { text, done, info, npc, tip }, remove } }, the first
-- open row with an NPC, and the auction materials still short
local function buildRoute(line, skill, have, picks, groups)
    local here, fac, ctx = ns.HereZone and ns.HereZone() or nil, ns.Faction(), ns.Ctx()
    local stages, buys = {}, {}
    local s1 = recipeStage(picks, line, have, here, fac, ctx)
    if s1[1] then stages[1] = { name = ns.Tr("Get the recipes"), rows = s1 } end
    for _, g in ipairs(groups) do
        local rows = {}
        for _, p in ipairs(g.picks) do
            local e = entry(p, skill, ctx)
            if e and not p.plan then p.plan = planOf(p.spell, e, p.crafts, p.perDay) end -- an earn pick saved by an older version
            if e then pickRows(rows, p, e, skill, have, here, ctx, buys)
            elseif p.task then rows[#rows + 1] = { text = string.format(ns.Tr("%s: a material has no price yet: check prices at the auction"), recipeName(p.spell)) } end
        end
        if rows[1] then stages[#stages + 1] = { name = g.name, rows = rows, remove = g.remove } end
    end
    local nxt
    for _, st in ipairs(stages) do for _, row in ipairs(st.rows) do if not nxt and not row.done and not row.info and row.npc then nxt = row end end end
    return stages, nxt, buys
end
-- the mastered earn route: { title, stages, next, buys } or nil (a recipe that's also your task shows there, not here)
function ns.EarnRoute(line, skill, have)
    if not ns.LEGACY_EXTRA[line] then return nil end
    have = have or ns.Owned or ns.Have
    local sv = pickGroups(line, skill, have)
    if not sv then return nil end
    local mine, picks, groups = {}, {}, {}
    for _, t in ipairs(tasks(line)) do mine[t.spell] = true end
    for _, g in ipairs({ { "ah", "A: auction test (100 of each)" }, { "vendor", "B: vendor batch (~16g, AFK)" } }) do
        local ps = {}
        for _, p in ipairs(sv.picks) do if p.mode == g[1] and not mine[p.spell] then ps[#ps + 1] = p; picks[#picks + 1] = p end end
        groups[#groups + 1] = { name = ns.Tr(g[2]), picks = ps }
    end
    local stages, nxt, buys = buildRoute(line, skill, have, picks, groups)
    return { title = string.format(ns.Tr("Earn with %s"), (talentText(line))), stages = stages, next = nxt, buys = buys }
end
-- your tasks of a profession as the same kind of route, one group per task with a Remove button
function ns.TaskRoute(line, skill, have)
    local list = tasks(line)
    if not list[1] then return nil end
    local picks, groups = {}, {}
    for _, t in ipairs(list) do
        local p = { spell = t.spell, mode = t.mode, crafts = t.crafts, sellEach = sellOf(t.spell, t.mode), task = t, plan = t.plan }
        picks[#picks + 1] = p
        groups[#groups + 1] = { name = string.format(ns.Tr("Task: %s"), recipeName(t.spell)), picks = { p }, remove = function() ns.RemoveTask(t.spell); ns.Changed() end }
    end
    local stages, nxt, buys = buildRoute(line, skill or skillOf(line), have or ns.Owned or ns.Have, picks, groups)
    return { title = ns.Tr("My tasks"), stages = stages, next = nxt, buys = buys }
end
local function routeRows(out, e)
    out[#out + 1] = { kind = "head", text = e.title }
    for _, st in ipairs(e.stages) do
        out[#out + 1] = { kind = "head", text = st.name, button = st.remove and "Remove" or nil, buttonW = 80, onButton = st.remove }
        for _, row in ipairs(st.rows) do
            local txt = row.info and ("|cffffd100" .. row.text .. "|r") or ((row.done and "|cff7fd17f" or "") .. row.text .. (row.done and "|r" or ""))
            local npc = row.npc
            local buy = row.id and not row.done and (row.short or 0) > 0 -- a vendor material: at a merchant that sells it, the click buys the rest (ProfOpen.lua)
            if buy and ns.MerchantIndexOf(row.id) then txt = txt .. "  |cff7fff7f" .. string.format(ns.Tr("(click: put %d in the Buy box)"), row.short) .. "|r" end
            local pinIt = npc and npc.x and ns.Pin and function() ns.Pin(npc.zone, npc.x, npc.y, npc.name) end
            out[#out + 1] = { kind = "hint", h = (row.info and 28 or 40) + 13 * select(2, txt:gsub("\n", "")), text = txt, tip = row.tip,
                onClick = (buy or pinIt) and function() if not (buy and ns.MerchantFill(row.id, row.short)) and pinIt then pinIt() end end or nil }
        end
    end
end
local function trackerLines(lines, e, max)
    lines[#lines + 1] = "|cffffd100" .. e.title .. "|r"
    for _, st in ipairs(e.stages) do
        for _, row in ipairs(st.rows) do if not row.done and not row.info and #lines < max then lines[#lines + 1] = "- " .. row.text:gsub("\n.*", "") end end
    end
end
function ns.EarnRows(out, m)
    local e = ns.EarnRoute(m.line, m.skill)
    if not e then return false end
    routeRows(out, e)
    return true
end
function ns.EarnTrackerLines(lines, m)
    local e = ns.EarnRoute(m.line, m.skill)
    if e then trackerLines(lines, e, 6) end
end
local function myRoute() local line = ns.plan and ns.plan.line; return line and ns.TaskRoute(line) end
function ns.TaskRows(out) local e = myRoute(); if e then routeRows(out, e) end end -- the top of the Quest tab (UI.lua)
function ns.TaskTrackerLines(lines) -- the tracker's first lines: the title and the next two steps
    local e = myRoute()
    if not e then return end
    local mine = {}
    trackerLines(mine, e, 3)
    for i = #mine, 1, -1 do table.insert(lines, 1, mine[i]) end
end
-- the arrow follows your task's next NPC first (before the leveling quest and the earn route); true when it did
function ns.TaskTarget()
    local e = ns.AutoTarget and myRoute()
    if not (e and e.next) then return false end
    pcall(ns.AutoTarget, e.next.npc, e.next.text)
    return true
end
-- the auction materials still short for your tasks and, once mastered, the earn route: one row per dish and price cap
function ns.TaskBuys()
    local line, out = ns.plan and ns.plan.line, {}
    local t = line and ns.TaskRoute(line)
    for _, b in ipairs(t and t.buys or {}) do out[#out + 1] = b end
    local m = line and ns.Mastered and ns.Mastered()
    local e = m and m.line == line and ns.EarnRoute(m.line, m.skill)
    for _, b in ipairs(e and e.buys or {}) do out[#out + 1] = b end
    return out
end
function ns.TaskShopRows(out, send) -- the Purchases tab (UI.lua shopItems); send = its "To Auctionator"
    local buys = ns.TaskBuys()
    if not buys[1] then return end
    out[#out + 1] = { kind = "head", text = "For your tasks", button = ns.ExternalSource and ns.ExternalSource() == "Auctionator" and "To Auctionator" or nil, buttonW = 104, onButton = send,
        tipTitle = "For your tasks", tipText = "What your tasks and the earn plan still need at the auction, each with the most you may pay so the craft still earns. A material two dishes share gets a row per price limit. To Auctionator: into its list with that limit." }
    for _, b in ipairs(buys) do
        local limit = b.max and string.format(ns.Tr("up to %s each, stop above it"), money(b.max)) or string.format(ns.Tr("~%s each, no limit (a test craft)"), money(b.price))
        out[#out + 1] = { kind = "shop", id = b.id, count = b.need, price = b.price, ah = true, source = b.dish .. ": " .. limit,
            sub = function() return limit .. " · " .. b.dish end }
    end
end
function ns.TaskAuctionatorTerms(terms, api) -- UI.lua ToAuctionator: the same materials with their caps as maxPrice
    for _, b in ipairs(ns.TaskBuys()) do
        local ok, s = pcall(api.ConvertToSearchString, "Craftify", { searchString = safe(C_Item.GetItemNameByID, b.id) or ns.ClientItemName(b.id), isExact = true, quantity = b.short, maxPrice = b.max })
        if ok and type(s) == "string" then terms[#terms + 1] = s end
    end
end
-- add a task (mode / crafts nil: the Profit tab's verdict, else a vendor batch that pays, else a test craft); one per recipe
function ns.AddTask(spell, mode, crafts)
    local r = ns.RECIPES[spell]
    if not (r and CraftPathCharDB) then return nil end
    local skill = skillOf(r[1])
    if not mode then
        for _, p in ipairs(ns.ProfitIdeas(r[1], skill)) do
            if p.spell == spell then mode, crafts = p.mode, math.ceil(p.make / math.max(1, p.yield)); break end
        end
        local a = not mode and ns.ArbEntry(spell, math.max(skill, r[4]), ns.ExtraChance(r[1]), nil, nil, true)
        if a and a.ok then mode, crafts = "vendor", a.batch end
    end
    mode, crafts = mode or "make", math.max(1, math.floor(crafts or 1))
    ns.RemoveTask(spell)
    local t = { spell = spell, line = r[1], mode = mode, crafts = crafts, t = time() }
    t.plan = planOf(spell, entry({ spell = spell, sellEach = sellOf(spell, mode) }, skill), crafts, mode == "ah" and demand(r[2]) or nil)
    keep(t)
    print(ns.CHAT .. string.format(ns.Tr("Task added: %s, %d crafts. It leads the Quest tab."), recipeName(spell), crafts))
    ns.Changed()
    return t
end
function ns.RemoveTask(spell) -- the record stays (removed) for the audit history
    for _, t in ipairs(CraftPathCharDB.tasks or {}) do if t.spell == spell and not t.removed then t.removed = time() end end
end
-- /craftify since 18:40: the audits of your tasks and earn picks count from that time today
function ns.TaskSince(s)
    local h, mi = tostring(s or ""):match("(%d+):(%d+)")
    if not h then print(ns.CHAT .. ns.Tr("Usage: /craftify since 18:40 (today's time the test began)")); return end
    local now = time()
    local d = date("*t", now)
    local t, n = now - (d.hour * 3600 + d.min * 60 + d.sec) + tonumber(h) * 3600 + tonumber(mi) * 60, 0
    for _, x in ipairs(tasks()) do x.since = t; n = n + 1 end
    for _, sv in pairs(CraftPathCharDB.earn or {}) do for _, p in ipairs(sv.picks or {}) do p.since = t; n = n + 1 end end
    print(ns.CHAT .. string.format(ns.Tr("Audits count from %s (%d tasks and picks)."), date("%H:%M", t), n))
    ns.Changed()
end
-- a small right-click menu: the game's own (MenuUtil, Blizzard_Menu: in Forever's UI source); without it the first choice runs
function ns.Menu(owner, title, items)
    local ok = MenuUtil and MenuUtil.CreateContextMenu and pcall(MenuUtil.CreateContextMenu, owner, function(_, root)
        root:CreateTitle(title)
        for _, it in ipairs(items) do root:CreateButton(it[1], function() ns.Try("task menu", it[2]) end) end
    end)
    if not ok and items[1] then ns.Try("task menu", items[1][2]) end
end
-- a Profit idea or an arbitrage row (UI.lua right-click, ArbitrageRows click): its count, a test batch, the old Auctionator list
function ns.TaskMenu(owner, p)
    local r = ns.RECIPES[p.spell]
    local crafts = p.make and math.ceil(p.make / math.max(1, p.yield or 1)) or p.batch or 1
    local test, mode = math.ceil(ns.EARN_AH_TEST / math.max(1, r[3] or 1)), p.mode or "vendor" -- an arbitrage row sells to a vendor
    local items = { { string.format(ns.Tr("Add to my tasks: %d crafts"), crafts), function() ns.AddTask(p.spell, mode, crafts) end } }
    if test ~= crafts then items[#items + 1] = { string.format(ns.Tr("Add to my tasks: test batch, %d crafts"), test), function() ns.AddTask(p.spell, mode, test) end } end
    if p.make and ns.ProfitToAuctionator then items[#items + 1] = { ns.Tr("Materials to Auctionator (no price limit)"), function() ns.ProfitToAuctionator(p) end } end
    ns.Menu(owner, recipeName(p.spell), items)
end
-- the profession window: "add to my tasks" on a recipe's right-click. Learned recipes: Blizzard's favourite menu, extended
-- through Menu.ModifyMenu (its addon hook). Unlearned ones get no menu there, so a right-click on one opens ours. Nothing is
-- registered or replaced on Blizzard's rows (taint, roadmap 4.2); out of combat only.
local PROF_MENU = "MENU_PROFESSIONS_RECIPE_LIST_FAVORITE" -- Blizzard_ProfessionsRecipeList.lua, Forever source 1.60.1
local function rowRecipe(fr)
    for _ = 1, 3 do
        local d = fr and fr.GetElementData and select(2, pcall(fr.GetElementData, fr))
        d = type(d) == "table" and d.GetData and select(2, pcall(d.GetData, d))
        if type(d) == "table" and type(d.recipeInfo) == "table" then return d.recipeInfo end
        fr = fr and fr.GetParent and fr:GetParent()
    end
end
local function taskItem(spell) return { ns.Tr("Craftify: add to my tasks"), function() ns.AddTask(spell) end } end
function ns.TaskHookEvent(e, button)
    if e == "PLAYER_LOGIN" then
        if Menu and Menu.ModifyMenu then
            Menu.ModifyMenu(PROF_MENU, function(owner, root)
                ns.Try("task menu", function()
                    local info = rowRecipe(owner)
                    if info and ns.RECIPES[info.recipeID] and not InCombatLockdown() then
                        local it = taskItem(info.recipeID)
                        root:CreateDivider(); root:CreateButton(it[1], function() ns.Try("task menu", it[2]) end)
                    end
                end)
            end)
        end
        return
    end
    if button ~= "RightButton" or InCombatLockdown() then return end
    local pf = rawget(_G, "ProfessionsFrame")
    if not (pf and pf:IsShown()) then return end
    local fr = (GetMouseFoci and (GetMouseFoci() or {})[1]) or (GetMouseFocus and GetMouseFocus())
    local info = rowRecipe(fr)
    if info and not info.learned and ns.RECIPES[info.recipeID] then ns.Menu(fr, recipeName(info.recipeID), { taskItem(info.recipeID) }) end
end
do
    local hook = CreateFrame("Frame")
    hook:RegisterEvent("PLAYER_LOGIN")
    pcall(hook.RegisterEvent, hook, "GLOBAL_MOUSE_UP")
    hook:SetScript("OnEvent", function(_, e, button) ns.Try("task menu", ns.TaskHookEvent, e, button) end)
end
-- the arrow and the minimap "?" follow your task's next stop, else the earn route's in the mastered state (the leveling
-- quest does it otherwise, after your tasks: UI.lua QuestFeedback)
ns.On(function()
    if ns.TaskTarget() then return end
    local line = ns.plan and ns.plan.line
    if not (line and ns.LEGACY_EXTRA[line] and ns.Mastered and ns.AutoTarget) then return end
    local m = ns.Mastered()
    local e = m and ns.EarnRoute(m.line, m.skill)
    if e then pcall(ns.AutoTarget, e.next and e.next.npc, e.next and e.next.text) end
end)
