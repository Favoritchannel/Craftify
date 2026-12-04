-- CraftPath, prices. Buy where it's cheapest for you right now: a vendor of your side (or a neutral one), your own
-- auction check (fresh for 3 days), else the bundled Forever auction snapshot. Sell what you make where it brings
-- most: the vendor, or the auction when it really sells there (after the 5% cut and a 20% safety margin).
local _, ns = ...
ns = ns or CraftPathNS

ns.FRESH = 3 * 86400      -- your own auction check counts this long
ns.VENDOR_EDGE = 0.9       -- a vendor item goes to the auction only when your check is 10%+ cheaper for the whole amount
ns.SNAP_MIN_SOLD = 0.5    -- snapshot price counts for buying only if it sells at least this much a day
ns.RARE_PATTERN_DAY = 5  -- a pattern selling less a day counts only after your own auction check (snapshot alone: maybe gone)
ns.SELL_MIN_SOLD = 2      -- ...and for selling what you make, at least this much a day

ns.CAPITALS = { H = { Orgrimmar = true, Undercity = true, ["Thunder Bluff"] = true },
                A = { ["Stormwind City"] = true, Ironforge = true, Darnassus = true } }

-- unit price and npc of a vendor of your side (or neutral) that sells the item; npc nil = "any trade supplies
-- vendor" (items ordinary vendors carry, per the client data); nil when no vendor sells it
-- home zones of each side (zone sides; The Barrens left out: Ratchet's goblins serve everyone)
ns.FACTION_ZONES = {
    A = { ["Darkshore"] = true, ["Darnassus"] = true, ["Dun Morogh"] = true, ["Elwynn Forest"] = true, ["Ironforge"] = true,
          ["Loch Modan"] = true, ["Stormwind City"] = true, ["Teldrassil"] = true, ["Westfall"] = true },
    H = { ["Durotar"] = true, ["Mulgore"] = true, ["Orgrimmar"] = true, ["Silverpine Forest"] = true, ["Thunder Bluff"] = true,
          ["Tirisfal Glades"] = true, ["Undercity"] = true },
}
function ns.VendorSide(place)
    if not place then return nil end
    if place[5] ~= "N" then return place[5] end
    if ns.FACTION_ZONES.A[place[2]] then return "A" end
    if ns.FACTION_ZONES.H[place[2]] then return "H" end
    return "N"
end
function ns.Vendor(id, faction)
    local v = ns.VENDOR_MATS and ns.VENDOR_MATS[id]
    if v then
        for _, npc in ipairs(v[2]) do
            local place = ns.NPC_PLACES and ns.NPC_PLACES[npc]
            local side = ns.VendorSide(place)
            if side == "N" or side == faction then return math.floor(v[1] * (ns.VendorFactor and ns.VendorFactor() or 1) + 0.5), npc end -- your price (Collect.lua)
        end
    end
    local it = ns.ITEMS and ns.ITEMS[id]
    if it and (it[6] or 0) > 0 then return it[6], nil end
end

-- Route mode (the author): what a minute of your time is worth, in copper. Crafting (~2.4 s a craft) and travel (another capital
-- ~4 min, anywhere else ~10 min) are priced with it, and so is how much cheaper the auction must be than a vendor (one
-- stop less). Balanced = the values the planner was tuned with: a craft 1s, a capital trip 1g, a far trip 2g 50s.
ns.ROUTE_MODES = { budget = { 250, 0.95 }, balanced = { 2500, 0.9 }, fast = { 10000, 0.8 } }
function ns.ApplyRouteMode(mode)
    local m = ns.ROUTE_MODES[mode] or ns.ROUTE_MODES.balanced
    ns.TIME_VALUE, ns.VENDOR_EDGE = m[1], m[2]
    ns.EFFORT, ns.TRIP_COPPER, ns.TRIP_FAR = math.floor(m[1] * 0.04 + 0.5), m[1] * 4, m[1] * 10
end
ns.ApplyRouteMode("balanced")

-- what going to `zone` and back costs from where you shop (`base`): your city 0, another capital of yours one trip
-- (TRIP_COPPER), anywhere else a far trip (TRIP_FAR). A zone above your level is a dangerous trip (DANGER far trips);
-- with your hearthstone set to the base and ready, the way back is the stone (HEARTH_BACK of the trip).
-- me = { level = your level, hearth = the capital your ready hearthstone is set to } (both optional)
ns.DANGER, ns.HEARTH_BACK = 4, 0.6
-- flat: one TRIP_COPPER for any zone (a recipe's teacher: the planner was tuned so; a far-trip price there cost Tailoring
-- +40g in the simulation to dodge a few trainer trips)
function ns.TripCost(zone, faction, base, me, flat)
    if not base or zone == base then return 0 end
    local caps = ns.CAPITALS and ns.CAPITALS[faction] or {}
    local t = (flat or caps[zone]) and ns.TRIP_COPPER or ns.TRIP_FAR
    local lv = me and me.level and ns.ZONE_LEVELS and ns.ZONE_LEVELS[zone]
    if lv and me.level < lv[1] then t = ns.TRIP_FAR * ns.DANGER end
    if me and me.hearth and me.hearth == base then t = math.floor(t * ns.HEARTH_BACK) end
    return t
end
-- what getting to an item's nearest vendor costs (the author: "Copper Modulator from the Hinterlands?"), and the zones of the
-- vendors at that cost (several items there share ONE trip: Plan.lua charges it once per zone)
function ns.VendorTrip(id, faction, base, me)
    local v = ns.VENDOR_MATS and ns.VENDOR_MATS[id]
    if not (v and base) then return 0 end
    local best, zones = nil, nil
    for _, npc in ipairs(v[2]) do
        local p = ns.NPC_PLACES and ns.NPC_PLACES[npc]
        local side = ns.VendorSide(p)
        if p and (side == "N" or side == faction) then
            local t = ns.TripCost(p[2], faction, base, me)
            if not best or t < best then best, zones = t, { p[2] } elseif t == best then zones[#zones + 1] = p[2] end
        end
    end
    return best or 0, zones
end
-- opts: { faction = "H"/"A", scanned = { [id] = { price, time } }, now = time(), known = { [spell] = true } or nil }
function ns.MakeCtx(opts)
    local items, scanned, now = ns.ITEMS or {}, opts.scanned or {}, opts.now or 0
    local extMemo, farmMemo = {}, {}
    local function extPrice(id) -- Auctionator, asked once per item per plan
        local v = extMemo[id]
        if v == nil then v = opts.external and opts.external(id) or false; extMemo[id] = v end
        return v or nil
    end
    local function auction(id) -- price, "ah" (own check) or "snapshot"; nil when unknown
        local s = scanned[id]
        if s and now - s[2] <= ns.FRESH then -- your own check wins; false = nobody sells it right now
            if s[1] then return s[1], s[3] == "a" and "external" or "ah" end -- "a" = Auctionator's cheapest lot, not a depth check
            return nil
        end
        local ext = extPrice(id)
        if ext and ext > 0 then return ext, "external" end
        local it = items[id]
        if it and it[3] > 0 and it[4] >= ns.SNAP_MIN_SOLD then return it[3], "snapshot" end
    end
    local caps = opts.faction and ns.CAPITALS and ns.CAPITALS[opts.faction] or {}
    local base = (opts.here and caps[opts.here] and opts.here) or opts.home -- where you shop (Plan.lua uses the same)
    local ctx = { known = opts.known, faction = opts.faction, repOk = opts.repOk, noRecipeItems = opts.noRecipeItems, spec = opts.spec, have = opts.have, noDE = opts.noDE, home = opts.home, here = opts.here,
                  me = { level = opts.level, hearth = opts.hearth }, makeMemo = opts.makeMemo }
    local function live(id) local p, src = auction(id); if src ~= "snapshot" then return p end end -- today's price, not the bundled snapshot (QA)
    local buy
    -- price, source, trip share: the price is real gold; the share (a far vendor's trip over ~20 units) only steers choices
    -- (vendor / auction / craft); a route pays each trip once per zone (Plan.lua)
    function ctx.buy(id) -- memoized while ctx.memo is on (ns.Memo: one re-plan)
        local m = ctx.memo
        if not m then return buy(id) end
        local p = m.bp[id]
        if p == nil then local s, t; p, s, t = buy(id); m.bp[id], m.bs[id], m.bt[id] = p or false, s or false, t or 0 end
        if p == false then p = nil end
        local s = m.bs[id]
        return p, s or nil, m.bt[id]
    end
    -- AH depth (the author): your check (or Auctionator) saw `supply` units [5] for a need of [6]; short of it, the rest comes from
    -- the next cheapest source: the vendor, else the snapshot price, else half as much again (scarce)
    local function deep(id, ap, nextP)
        local s = scanned[id]
        local sup, need = s and s[5], s and s[6]
        if not (ap and sup and need and sup < need and now - s[2] <= ns.FRESH) then return ap end
        local it = items[id]
        local nxt = nextP or (it and it[3] > ap and it[3]) or ap * 1.5
        return (sup * ap + (need - sup) * nxt) / need
    end
    ctx.deep = deep
    -- a far vendor's trip and zones, once per item for this ctx (an item like thread has hundreds of vendors: speed)
    local tripMemo = {}
    function ctx.vendorTrip(id)
        local m = tripMemo[id]
        if not m then local t, zs = ns.VendorTrip(id, opts.faction, base, ctx.me); m = { t, zs }; tripMemo[id] = m end
        return m[1], m[2]
    end
    buy = function(id)
        if id < 0 then return ns.DEPrice and ns.DEPrice(id, live, opts.sellMode == "vendor"), "ah" end -- "a green to disenchant" (Disenchant.lua)
        local vp = not (ns.LimitedVendor and ns.LimitedVendor(id)) and ns.Vendor(id, opts.faction) or nil -- limited supply: not a source (Collect.lua)
        -- a vendor away from your city carries its trip, shared by a typical purchase (shortcut: ~20 units; upgrade with the
        -- real amount); with no auction price and no recipe it still wins: then the trip is the way
        local share = (vp and base) and math.floor(ctx.vendorTrip(id) / 20) or 0
        -- a vendor sells it without limit, so the auction wins only when your own check (priced over enough lots for the whole
        -- amount) is clearly cheaper. Auctionator/snapshot give the cheapest lot only: the next lots can cost 3x (the author:
        -- Fine Thread 99c x2383, then 2s99-3s99), so with those the vendor wins.
        local ap, asrc = auction(id)
        if asrc ~= "snapshot" then ap = deep(id, ap, vp and vp + share) end
        -- a material the auction sells by the thousand a day (Lesser Magic Essence: ~19k, 1s89 vs the vendor's 8s) is deep enough
        -- that Auctionator's cheapest lot holds, and even the snapshot when it is under half the vendor's price (QA)
        local sold = items[id] and items[id][4] or 0
        local trusted = asrc == "ah" or (asrc == "external" and sold >= 1000) or (asrc == "snapshot" and sold >= 5000 and ap and vp and ap <= vp * 0.5)
        if vp and not (ap and trusted and ap <= (vp + share) * ns.VENDOR_EDGE) then return vp, "vendor", share end
        -- own farm (the author): what you can farm costs time, not gold; what you can't is bought (the auction tops up)
        if opts.farm then
            local fp = farmMemo[id]
            if fp == nil then fp = opts.farm(id, ap) or false; farmMemo[id] = fp end
            if fp then return fp, "farm" end
        end
        if ap then return ap, asrc end
        return nil
    end
    function ctx.auctionPrice(id) if id < 0 then return ns.DEPrice and ns.DEPrice(id, live, opts.sellMode == "vendor") end return (auction(id)) end -- for "or buy the rest at the auction"
    function ctx.vendorSell(id)
        if id < 0 then return ns.DEYield and ns.DEYield(id, live, true) end -- the dust at the vendor: next to nothing (the worst case, QA)
        local it = items[id]; return it and it[2] > 0 and it[2] or nil
    end
    ctx.live = live

    ctx.vendorOnly = opts.sellMode == "vendor"
    -- what one made item brings back, and where: "vendor" or "ah" (only if it sells well)
    function ctx.sellWhere(id)
        if id < 0 then -- a disenchant's dust and essences: sold at the auction (or the vendor with "vendor only")
            local v = ns.DEYield and ns.DEYield(id, live, opts.sellMode == "vendor")
            return v, opts.sellMode == "vendor" and "vendor" or "ah"
        end
        local best, where = ctx.vendorSell(id) or 0, "vendor"
        local it, s = items[id], scanned[id]
        local sells = it and it[4] >= ns.SELL_MIN_SOLD and opts.sellMode ~= "vendor" -- "vendor": never count on the auction
        local ext = opts.external and extPrice(id)
        local ap = (s and now - s[2] <= ns.FRESH and s[1]) or ext or (it and it[3] > 0 and it[3]) or nil
        if sells and ap then
            -- the auction counts only for what the market really takes: full at 30+ sold a day, less below
            local net = ap * (1 - ns.CUT) * 0.8
            local liquid = math.min(1, it[4] / 30)
            local value = best + (net - best) * liquid
            if value > best then best, where = value, "ah" end
        end
        if best <= 0 then return nil end
        return best, where
    end
    function ctx.sell(id) return (ctx.sellWhere(id)) end
    function ctx.soldPerDay(id) if id < 0 then return 100000 end local it = items[id]; return it and it[4] or 0 end -- dust: thousands a day
    -- best value at the auction without the safety margin (for "worth crafting to sell")
    function ctx.sellBest(id)
        local it, s = items[id], scanned[id]
        local ap = (s and now - s[2] <= ns.FRESH and s[1]) or (opts.external and extPrice(id)) or (it and it[3] > 0 and it[4] >= 1 and it[3]) or nil
        local v = ctx.vendorSell(id) or 0
        local a = ap and ap * (1 - ns.CUT) or 0
        local best = math.max(v, a)
        return best > 0 and best or nil
    end
    return ctx
end

-- average unit price to buy `need` units from auction rows { {unitPrice, quantity}, ... } sorted cheapest first;
-- the whole list's average when there are fewer; nil for no rows
function ns.FillPrice(rows, need)
    local got, spent = 0, 0
    for _, row in ipairs(rows) do
        local take = math.min(row[2], need - got)
        if take <= 0 then break end
        got, spent = got + take, spent + take * row[1]
    end
    if got == 0 then return nil end
    return spent / got
end

-- Vendor items of a shopping list grouped by where to go: a known vendor of your side in `zone`, else one in your
-- capital, else "any trade supplies vendor" (npc = 0) when ordinary vendors carry it, else the first known one.
-- have(id) -> count in your bags. Returns { { npc, name, zone, x, y, items = { { id, count, price } } } } with
-- only what you still need; your zone first, the generic group last.
function ns.VendorGroups(list, faction, zone, have)
    local groups, byNpc = {}, {}
    local caps = ns.CAPITALS[faction] or {}
    -- the profession's trainer here: of the vendors in this zone, buy from the one next to it (the author: Cooking spices from
    -- Xen'to by the trainer's fire, not Felika across the city)
    local line, tr = ns.plan and ns.plan.line, nil
    for _, t in ipairs(line and ns.TRAINERS and ns.TRAINERS[line] or {}) do
        if t[3] == zone and (t[6] == "N" or t[6] == faction) and t[2] > 0 then tr = t; break end
    end
    for _, it in ipairs(list) do
        if it.source == "vendor" then
            local need = ns.LeftToBuy(it, have and have(it.id) or 0)
            if need > 0 then
                local v, item = ns.VENDOR_MATS[it.id], ns.ITEMS[it.id]
                local inZone, inCap, first, best
                for _, npc in ipairs(v and v[2] or {}) do
                    local p = ns.NPC_PLACES[npc]
                    if p and (p[5] == "N" or p[5] == faction) then
                        if p[2] == zone then
                            local d = tr and p[3] and ((p[3] - tr[4]) ^ 2 + (p[4] - tr[5]) ^ 2) or 0
                            if not best or d < best then inZone, best = npc, d end
                        end
                        if caps[p[2]] then inCap = inCap or npc end
                        first = first or npc
                    end
                end
                local pick = inZone or inCap or ((item and (item[6] or 0) > 0) and 0) or first
                if pick then
                    local g = byNpc[pick]
                    if not g then
                        local p = ns.NPC_PLACES[pick]
                        g = p and { npc = pick, name = p[1], zone = p[2], x = p[3], y = p[4], items = {} }
                            or { npc = 0, name = "Trade supplies vendor", zone = "any capital", items = {} }
                        byNpc[pick] = g; groups[#groups + 1] = g
                    end
                    g.items[#g.items + 1] = { id = it.id, count = need, price = it.price }
                end
            end
        end
    end
    table.sort(groups, function(a, b)
        local ra = a.zone == zone and 0 or a.npc == 0 and 2 or 1
        local rb = b.zone == zone and 0 or b.npc == 0 and 2 or 1
        if ra ~= rb then return ra < rb end
        return a.npc < b.npc
    end)
    return groups
end
