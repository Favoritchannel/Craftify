-- Craftify. Copyright (c) 2026 Favoritchannel. License: GPL-2.0-or-later (see LICENSE and NOTICE).
-- Craftify, prices. Buy where it's cheapest for you right now: a vendor of your side (or a neutral one), your own
-- auction check (fresh for 3 days) or Auctionator, else a cold-start estimate (4x what a vendor pays for it). Sell what you make where it brings
-- most: the vendor, or the auction when it really sells there (after the 5% cut and a 20% safety margin).
local _, ns = ...
ns = ns or CraftifyNS

ns.FRESH = 3 * 86400      -- your own auction check counts this long
ns.VENDOR_EDGE = 0.9       -- a vendor item goes to the auction only when your check is 10%+ cheaper for the whole amount
ns.SNAP_MIN_SOLD = 0.5    -- snapshot price counts for buying only if it sells at least this much a day
ns.RARE_PATTERN_DAY = 5  -- a pattern selling less a day counts only after your own auction check (snapshot alone: maybe gone)
ns.SELL_MIN_SOLD = 2      -- ...and for selling what you make, at least this much a day
ns.COLD_START = 4         -- no auction price yet: estimate it as 4x the vendor sell price until your first scan
-- shortcut: the clean build ships no sales counts; an item with a live price (your check or Auctionator) counts as selling
-- this many a day. Upgrade with measured sell-through (Ledger.lua) or sales seen in game.
ns.UNKNOWN_SOLD = 10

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
-- neighbouring zones one trip covers
ns.TRIP_REGION = { ["Undercity"] = 1, ["Tirisfal Glades"] = 1, ["Silverpine Forest"] = 1, ["Hillsbrad Foothills"] = 1,
                   ["Alterac Mountains"] = 1, ["Arathi Highlands"] = 1 }
function ns.TripMates(z) -- z and the zones the same trip reaches
    local g, out = ns.TRIP_REGION[z], { z }
    for z2, g2 in pairs(g and ns.TRIP_REGION or {}) do if g2 == g and z2 ~= z then out[#out + 1] = z2 end end
    return out
end
function ns.VendorSide(place)
    if not place then return nil end
    if place[5] ~= "N" then return place[5] end
    if ns.FACTION_ZONES.A[place[2]] then return "A" end
    if ns.FACTION_ZONES.H[place[2]] then return "H" end
    return "N"
end
function ns.TrainerSide(t) -- a TRAINERS row (no table per call: the planner asks for every trainer recipe)
    if t[6] ~= "N" then return t[6] end
    return ns.FACTION_ZONES.A[t[3]] and "A" or ns.FACTION_ZONES.H[t[3]] and "H" or "N"
end
function ns.Vendor(id, faction)
    if ns.VENDOR_LIMITED and ns.VENDOR_LIMITED[id] and ns.LimitedVendor and ns.LimitedVendor(id) then return end -- herbs: a few per 2 h, never a source
    local v = ns.VENDOR_MATS and ns.VENDOR_MATS[id]
    if v then
        for _, npc in ipairs(v[2]) do
            local place = ns.NPC_PLACES and ns.NPC_PLACES[npc]
            local side = ns.VendorSide(place)
            if side == "N" or side == faction then return math.floor(v[1] * (ns.VendorFactor and ns.VendorFactor(npc) or 1) + 0.5), npc end -- your price (Collect.lua)
        end
        if ns.IsRecipeItem(id) then return nil end -- a recipe only the other side sells
        -- plain goods: the known sellers are the other side's, yours has its own (the item's vendor price below)
    end
    -- the item's own buy price says some vendor sells it; a recipe item is never stocked by "any" vendor
    local it = ns.ITEMS and ns.ITEMS[id]
    if it and (it[6] or 0) > 0 and not ns.IsRecipeItem(id) then return it[6], nil end
end

-- Route mode: what a minute of your time is worth, in copper. Crafting (~2.4 s a craft) and travel (another capital
-- ~4 min, anywhere else ~10 min) are priced with it, and so is how much cheaper the auction must be than a vendor (one
-- stop less). Balanced = the values the planner was tuned with: a craft 1s, a capital trip 1g, a far trip 2g 50s.
-- [3] true: a far trainer is a far trip too, not a capital one (Fast stays in one city when it can)
ns.ROUTE_MODES = { budget = { 250, 0.95 }, balanced = { 2500, 0.9 }, fast = { 10000, 0.8, true } }
-- one currency: seconds spent (travel, a craft) in copper. TIME_VALUE is copper per MINUTE, so / 60; fare = a
-- flight's price. Every time cost goes through here: a craft 2.4 s, another capital 4 min, a far zone 10 min.
function ns.TravelCopper(sec, fare) return math.floor(sec * ns.TIME_VALUE / 60 + 0.5) + (fare or 0) end
function ns.ApplyRouteMode(mode)
    local m = ns.ROUTE_MODES[mode] or ns.ROUTE_MODES.balanced
    ns.TIME_VALUE, ns.VENDOR_EDGE, ns.TRIP_HONEST = m[1], m[2], m[3]
    ns.EFFORT, ns.TRIP_COPPER, ns.TRIP_FAR = ns.TravelCopper(2.4), ns.TravelCopper(240), ns.TravelCopper(600)
end
ns.ApplyRouteMode("balanced")
-- the mode in force: one picked in Settings is account-wide; otherwise each character keeps the one its own purse chose
function ns.RouteMode()
    local pu = not CraftifyDB.modeChosen and CraftifyCharDB and CraftifyCharDB.purse
    return type(pu) == "table" and ns.ROUTE_MODES[pu.mode or ""] and pu.mode or CraftifyDB.routeMode or "balanced"
end
-- at this character's first plan only, if the mode was never picked by hand, Fast when the
-- purse covers PURSE_EDGE x the Fast first stage (to the next rank cap), else Balanced with the reason kept for one line
-- in the quest view. A mode picked in Settings (CraftifyDB.modeChosen) always wins and is never overwritten.
ns.PURSE_EDGE = 1.2
function ns.PurseDefault(line, from, target)
    if CraftifyDB.modeChosen or CraftifyCharDB.purse ~= nil then return end
    local okM, money = pcall(GetMoney)
    if not okM or type(money) ~= "number" or (ns.Secret and ns.Secret(money)) then return end
    local before = ns.RouteMode()
    ns.ApplyRouteMode("fast")
    local ok, est = pcall(function()
        local ctx = ns.Memo(ns.Ctx())
        local steps = ns.LevelPlan(line, from, target, ctx)
        local cap = target
        for _, c in ipairs(ns.RANK_CAPS) do if c > from then cap = math.min(c, target); break end end
        local stage = {}
        for _, s in ipairs(steps or {}) do if s.from < cap and not s.afterGap then stage[#stage + 1] = s end end
        return ns.PlanMoney(stage, ctx).cash
    end)
    if not ok or type(est) ~= "number" then ns.ApplyRouteMode(before); return end
    local mode = money >= ns.PURSE_EDGE * est and "fast" or "balanced"
    ns.ApplyRouteMode(mode) -- kept in this character's purse record, never account-wide (ns.RouteMode)
    CraftifyCharDB.purse = { line = line, mode = mode, est = math.floor(est), pct = est > 0 and math.min(100, math.floor(100 * money / est)) or 100 }
    if ns.Log then ns.Log({ k = "route", why = "purse default", line = line, rule = mode, gold = money, est = math.floor(est) }) end
    if mode ~= before and ns.PricesChanged then ns.PricesChanged() end -- the cost tables were made under the other mode
end

-- what going to `zone` and back costs from where you shop (`base`): your city 0, another capital of yours one trip
-- (TRIP_COPPER), anywhere else a far trip (TRIP_FAR). A zone above your level is a dangerous trip (DANGER far trips);
-- with your hearthstone set to the base and ready, the way back is the stone (HEARTH_BACK of the trip).
-- me = { level = your level, hearth = the capital your ready hearthstone is set to } (both optional)
ns.DANGER, ns.HEARTH_BACK = 4, 0.6
-- flat: one TRIP_COPPER for any zone (a recipe's trainer: the planner was tuned so; a far-trip price there cost Tailoring
-- +40g in the simulation to dodge a few trainer trips). A pattern vendor pays the real trip (Hammerfall for one pattern)
function ns.TripCost(zone, faction, base, me, flat)
    if not base or zone == base then return 0 end
    local caps = ns.CAPITALS and ns.CAPITALS[faction] or {}
    local t = (flat or caps[zone]) and ns.TRIP_COPPER or ns.TRIP_FAR
    if ns.TRAVEL_TABLE and not flat then -- the table's seconds when it covers both ends, else the flat value above
        local sec = ns.TravelTime(base, zone, faction, ns.TaxiKnown())
        if sec then t = ns.TravelCopper(sec) end
    end
    local lv = me and me.level and ns.ZONE_LEVELS and ns.ZONE_LEVELS[zone]
    if lv and me.level < lv[1] then t = ns.TRIP_FAR * ns.DANGER end
    if me and me.hearth and me.hearth == base then t = math.floor(t * ns.HEARTH_BACK) end
    return t
end
-- a recipe vendor's trip:
-- the real way there and back by the flight table, never less than the flat price; nil table = flat
function ns.RoundTrip(zone, faction, base, me)
    local t = ns.TripCost(zone, faction, base, me)
    local sec = t > 0 and ns.TravelTime and ns.TravelTime(base, zone, faction, ns.TaxiKnown())
    if sec then
        local r = ns.TravelCopper(2 * sec)
        if me and me.hearth and me.hearth == base then r = math.floor(r * ns.HEARTH_BACK) end
        t = math.max(t, r)
    end
    return t
end
-- what getting to an item's nearest vendor costs, and the zones of the
-- vendors at that cost (several items there share ONE trip: Plan.lua charges it once per zone)
function ns.VendorTrip(id, faction, base, me, round) -- round: a recipe item, its vendor's whole way there and back
    local v = ns.VENDOR_MATS and ns.VENDOR_MATS[id]
    if not (v and base) then return 0 end
    local best, zones = nil, nil
    for _, npc in ipairs(v[2]) do
        local p = ns.NPC_PLACES and ns.NPC_PLACES[npc]
        local side = ns.VendorSide(p)
        if p and (side == "N" or side == faction) then
            local t = (round and ns.RoundTrip or ns.TripCost)(p[2], faction, base, me)
            if not best or t < best then best, zones = t, { p[2] } elseif t == best then zones[#zones + 1] = p[2] end
        end
    end
    return best or 0, zones
end

-- ---------- travel by time (Data_Travel.lua) ----------
-- a zone without its own flight master: its neighbour's, plus a ride (seconds)
ns.ZONE_VIA = { ["Darnassus"] = "Teldrassil", ["Durotar"] = "Orgrimmar", ["Mulgore"] = "Thunder Bluff", ["Tirisfal Glades"] = "Undercity",
                ["Dun Morogh"] = "Ironforge", ["Elwynn Forest"] = "Stormwind City", ["Alterac Mountains"] = "Hillsbrad Foothills" }
ns.GROUND_END, ns.GROUND_VIA, ns.RIDE_FACTOR = 30, 120, 30 / 11.2 -- the walk to the flight master; an unknown hop is ridden
-- ns.TRAVEL_TABLE: TripCost uses the table
ns.TRAVEL_TABLE = false
local graphs = {}
-- the flight paths the planner may use: frozen at a breakpoint (CraftifyCharDB.taxiFrozen); nil = never collected,
-- every node of your side counts (cold start: times marked estimated by the caller)
function ns.TaxiKnown()
    local k = type(CraftifyCharDB) == "table" and CraftifyCharDB.taxiFrozen
    return type(k) == "table" and next(k) and k or nil
end
function ns.TravelGraph(side, known)
    local key = side .. ":" .. (known and (ns.Ver and ns.Ver().graph or 0) or "all")
    local g = graphs[key]
    if g and g.nodes == ns.TAXI_NODES then return g end
    local nodes, adj = ns.TAXI_NODES or {}, {}
    local function ok(i) local n = nodes[i]; return n and n[5] and (n[4] == side or n[4] == "N") end
    local function link(a, b, s, est)
        adj[a] = adj[a] or {}; adj[b] = adj[b] or {}
        if not adj[a][b] or s < adj[a][b][1] then adj[a][b] = { s, est }; adj[b][a] = { s, est } end
    end
    for _, e in ipairs(ns.TAXI_EDGES or {}) do
        if ok(e[1]) and ok(e[2]) then
            local slow = known and not (known[e[1]] and known[e[2]])
            link(e[1], e[2], slow and math.floor(e[3] * ns.RIDE_FACTOR) or e[3], slow)
        end
    end
    for _, t in ipairs(ns.TRANSPORTS or {}) do if ok(t[1]) and ok(t[2]) then link(t[1], t[2], t[3] + t[4]) end end
    local byZone = {}
    for i, n in pairs(nodes) do if ok(i) then byZone[n[5]] = byZone[n[5]] or {}; table.insert(byZone[n[5]], i) end end
    for _, l in pairs(byZone) do table.sort(l) end
    g = { adj = adj, byZone = byZone, dist = {}, tt = {}, nodes = ns.TAXI_NODES }
    graphs[key] = g
    return g
end
local function dijkstra(g, src) -- plain O(V^2) scan: ~60 nodes
    local d = g.dist[src]
    if d then return d end
    local est, done = { [src] = false }, {}
    d = { [src] = 0 }
    while true do
        local u, best = nil, nil
        for n, x in pairs(d) do if not done[n] and (not best or x < best or (x == best and n < u)) then u, best = n, x end end
        if not u then break end
        done[u] = true
        for w, e in pairs(g.adj[u] or {}) do
            if not d[w] or best + e[1] < d[w] then d[w] = best + e[1]; est[w] = est[u] or e[2] or false end
        end
    end
    g.dist[src] = { d = d, est = est }
    return g.dist[src]
end
local function zoneNodes(g, z)
    if g.byZone[z] then return g.byZone[z], 0 end
    local via = ns.ZONE_VIA[z]
    if via and g.byZone[via] then return g.byZone[via], ns.GROUND_VIA end
end
-- seconds from zone a to zone b (flights, transports, the walks at both ends); nil when the table can't say (the
-- caller falls back to the flat model). Second value true = an unknown flight path was ridden (time estimated)
function ns.TravelTime(a, b, side, known)
    if not (a and b) then return nil end
    if a == b then return 0, false end
    local g = ns.TravelGraph(side or (ns.Faction and ns.Faction()) or "H", known)
    local k = a .. "|" .. b
    local m = g.tt[k]
    if m == nil then
        m = false
        local na, ea = zoneNodes(g, a)
        local nb, eb = zoneNodes(g, b)
        if na and nb then
            for _, x in ipairs(na) do
                local r = dijkstra(g, x)
                for _, y in ipairs(nb) do
                    if r.d[y] and (not m or r.d[y] < m[1]) then m = { r.d[y], r.est[y] } end
                end
            end
            if m then m = { math.floor(m[1] + ea + eb + 2 * ns.GROUND_END + 0.5), m[2] } end
        end
        g.tt[k] = m
    end
    if not m then return nil end
    return m[1], m[2]
end
-- seconds of a leg with the flat fallback: same zone 0, two capitals of yours 4 min, anything else 10 min
function ns.LegSec(a, b, side, known)
    local s, est = ns.TravelTime(a, b, side, known)
    if s then return s, est end
    if a == b then return 0, false end
    local caps = ns.CAPITALS and ns.CAPITALS[side or "H"] or {}
    return (caps[a] and caps[b]) and 240 or 600, true
end
-- ns.OrderStops(zones, start, opts) -> order, totalSec, est, back. Stops are zones (a zone's errands are one visit).
-- opts.first = a zone pinned first, opts.backs = candidate ends (the cheapest kept), opts.after[z] = zones that
-- must come before z. n <= 7: brute force over permutations (exact); above: nearest neighbour + 2-opt.
-- Ties keep the lexicographic zone order.
function ns.OrderStops(zones, start, opts)
    opts = opts or {}
    local side, known = opts.side or (ns.Faction and ns.Faction()) or "H", opts.known
    local list, seen = {}, {}
    for _, z in ipairs(zones) do if z ~= start and z ~= opts.first and not seen[z] then seen[z] = true; list[#list + 1] = z end end
    table.sort(list)
    local function sec(a, b) return (ns.LegSec(a, b, side, known)) end
    local function tail(last)
        local bs, bz = 0, nil
        for _, z in ipairs(opts.backs or {}) do local s = sec(last, z); if not bz or s < bs then bs, bz = s, z end end
        return bs, bz
    end
    local function okOrder(o)
        local pos = {}
        for i, z in ipairs(o) do pos[z] = i end
        for z, req in pairs(opts.after or {}) do
            for _, r in ipairs(req) do if pos[z] and pos[r] and pos[r] > pos[z] then return false end end
        end
        return true
    end
    local function cost(o)
        local s, at = 0, start
        if opts.first then s = sec(at, opts.first); at = opts.first end
        for _, z in ipairs(o) do s = s + sec(at, z); at = z end
        local t, bz = tail(at)
        return s + t, bz
    end
    local best, bestC, bestB
    if #list <= 7 then
        local used, cur = {}, {}
        local function rec(depth)
            if depth > #list then
                if okOrder(cur) then
                    local c, bz = cost(cur)
                    if not bestC or c < bestC then bestC, best, bestB = c, { unpack(cur) }, bz end
                end
                return
            end
            for i, z in ipairs(list) do
                if not used[i] then used[i] = true; cur[depth] = z; rec(depth + 1); used[i] = false; cur[depth] = nil end
            end
        end
        rec(1)
    else
        best = ns.OrderStopsNN(list, opts.first or start, sec, okOrder)
        bestC, bestB = cost(best)
    end
    best = best or {}
    if opts.first then table.insert(best, 1, opts.first) end
    local est, at = false, start
    for _, z in ipairs(best) do local _, e = ns.LegSec(at, z, side, known); est = est or e or false; at = z end
    return best, bestC or 0, est, bestB
end
-- a kept stop order changes only by these two: zones no longer wanted leave in place, a new zone goes in at its
-- cheapest place after the current stop (index 1 never moves). `want` = the zones now; returns the new order.
function ns.TourKeep(order, want, side, known)
    local set, keep, inRun = {}, {}, {}
    for _, z in ipairs(want) do set[z] = true end
    for _, z in ipairs(order) do if set[z] and not inRun[z] then keep[#keep + 1] = z; inRun[z] = true end end
    local add = {}
    for _, z in ipairs(want) do if not inRun[z] then add[#add + 1] = z; inRun[z] = true end end
    table.sort(add)
    for _, z in ipairs(add) do
        local bi, bs = #keep + 1, nil
        for i = 2, #keep + 1 do
            local a, b = keep[i - 1], keep[i]
            local s = ns.LegSec(a, z, side, known) + (b and (ns.LegSec(z, b, side, known) - ns.LegSec(a, b, side, known)) or 0)
            if not bs or s < bs then bi, bs = i, s end
        end
        table.insert(keep, keep[1] and bi or 1, z)
    end
    return keep
end
-- nearest neighbour from `from`, then 2-opt (reverse a segment) while it saves > 5 s; fixed scan order, max 200 passes
function ns.OrderStopsNN(list, from, sec, okOrder)
    local left, o, at = {}, {}, from
    for _, z in ipairs(list) do left[#left + 1] = z end
    while left[1] do
        local bi, bs
        for i, z in ipairs(left) do local s = sec(at, z); if not bs or s < bs - 5 then bi, bs = i, s end end
        at = table.remove(left, bi); o[#o + 1] = at
    end
    local function len(t) local s, p = 0, from; for _, z in ipairs(t) do s = s + sec(p, z); p = z end; return s end
    for _ = 1, 200 do
        local improved = false
        for i = 1, #o - 1 do
            for j = i + 1, #o do
                local t = {}
                for k = 1, i - 1 do t[#t + 1] = o[k] end
                for k = j, i, -1 do t[#t + 1] = o[k] end
                for k = j + 1, #o do t[#t + 1] = o[k] end
                if len(t) < len(o) - 5 and (not okOrder or okOrder(t)) then o, improved = t, true; break end
            end
            if improved then break end
        end
        if not improved then break end
    end
    return o
end
-- opts: { faction = "H"/"A", scanned = { [id] = { price, time } }, now = time(), known = { [spell] = true } or nil }
function ns.MakeCtx(opts)
    local items, scanned, now = ns.ITEMS or {}, opts.scanned or {}, opts.now or 0
    local extMemo, farmMemo = {}, {}
    local writItem = {} -- items the Craftsman's Writs ask for: buyers pay more for them at the auction
    for _, w in pairs(ns.WRITS or {}) do if type(w) == "table" and (w[2] or 0) > 0 then writItem[w[2]] = true end end
    local function extPrice(id) -- Auctionator, asked once per item per plan
        local v = extMemo[id]
        if v == nil then v = opts.external and opts.external(id) or false; extMemo[id] = v end
        return v or nil
    end
    local function soldOf(id) -- sales a day: the bundled count, else your own measured sell-through (Ledger.lua, enough
        local it = items[id]  -- sales), else ns.UNKNOWN_SOLD once a live price shows it trades
        local n = it and it[4] or 0
        if n > 0 then return n end
        local st = ns.SellThrough and ns.SellThrough(id)
        if st and st.enough then return st.perDay end
        local s = scanned[id]
        return ((s and now - s[2] <= ns.FRESH and s[1]) or extPrice(id)) and ns.UNKNOWN_SOLD or 0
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
        -- cold start: an estimate, not today's price ("snapshot" = not live, never trusted over a vendor, check it first)
        if it and it[2] > 0 and not it[7] then return it[2] * ns.COLD_START, "snapshot" end -- [7]: bound on pickup, never listed
    end
    local caps = opts.faction and ns.CAPITALS and ns.CAPITALS[opts.faction] or {}
    local base = (opts.here and caps[opts.here] and opts.here) or opts.home -- where you shop (Plan.lua uses the same)
    local ctx = { known = opts.known, faction = opts.faction, repOk = opts.repOk, noRecipeItems = opts.noRecipeItems, spec = opts.spec, have = opts.have, noDE = opts.noDE, home = opts.home, here = opts.here,
                  me = { level = opts.level, hearth = opts.hearth }, makeMemo = opts.makeMemo }
    local function live(id) local p, src = auction(id); if src ~= "snapshot" then return p end end -- today's price, not the bundled snapshot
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
    -- AH depth: your check (or Auctionator) saw `supply` units [5] for a need of [6]; short of it, the rest comes from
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
        if not m then local t, zs = ns.VendorTrip(id, opts.faction, base, ctx.me, ns.IsRecipeItem(id)); m = { t, zs }; tripMemo[id] = m end
        return m[1], m[2]
    end
    buy = function(id)
        if id < 0 then return ns.DEPrice and ns.DEPrice(id, live, opts.sellMode == "vendor"), "ah" end -- "a green to disenchant" (Disenchant.lua)
        local vp = not (ns.LimitedVendor and ns.LimitedVendor(id)) and ns.Vendor(id, opts.faction) or nil -- limited supply: not a source (Collect.lua)
        -- a vendor away from your city carries its trip, shared by a typical purchase (shortcut: ~20 units; upgrade with the
        -- real amount); with no auction price and no recipe it still wins: then the trip is the way
        -- a recipe item is bought once: it carries its vendor's whole trip, and its cheapest auction lot is the real price
        local rec = ns.IsRecipeItem(id)
        local share = (vp and base) and math.floor(ctx.vendorTrip(id) / (rec and 1 or 20)) or 0
        -- a vendor sells it without limit, so the auction wins only when your own check (priced over enough lots for the whole
        -- amount) is clearly cheaper. Auctionator/snapshot give the cheapest lot only: the next lots can cost 3x
        -- so with those the vendor wins.
        local ap, asrc = auction(id)
        local lots, q = scanned[id] and scanned[id][4], ctx.qty and ctx.qty[id] -- the route's whole need
        if asrc == "ah" and q and type(lots) == "table" and lots[1] then
            local it = items[id]
            ap = ns.QtyPrice(lots, q, (vp and vp + share) or (it and it[3] > ap and it[3]) or nil) or ap
        elseif asrc ~= "snapshot" then ap = deep(id, ap, vp and vp + share) end
        -- a material the auction sells by the thousand a day (Lesser Magic Essence: ~19k, 1s89 vs the vendor's 8s) is deep enough
        -- that Auctionator's cheapest lot holds, and even the snapshot when it is under half the vendor's price
        -- sold 0 = no sales count (the clean build ships none): Auctionator's lot under half the vendor's price holds even if
        -- the next lots cost twice as much (Lesser Magic Essence 1s89 vs 8s)
        local sold = items[id] and items[id][4] or 0
        local trusted = asrc == "ah" or (rec and asrc == "external") or (asrc == "external" and (sold >= 1000 or (sold == 0 and ap and vp and ap <= vp * 0.5))) or (asrc == "snapshot" and sold >= 5000 and ap and vp and ap <= vp * 0.5)
        if vp and not (ap and trusted and ap <= (vp + share) * ns.VENDOR_EDGE) then return vp, "vendor", share end
        -- own farm: what you can farm costs time, not gold; what you can't is bought (the auction tops up)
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
        if id < 0 then return ns.DEYield and ns.DEYield(id, live, true) end -- the dust at the vendor: next to nothing (the worst case)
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
        local sold = soldOf(id)
        -- sell modes: nil (default) = the vendor, and the auction only for what writs ask for at a price your own scan
        -- or Auctionator saw; "ah" = the auction for everything that sells; "vendor" = never the auction
        local mode = opts.sellMode or "writs"
        local sells = it and sold >= ns.SELL_MIN_SOLD and mode ~= "vendor" and (mode == "ah" or writItem[id])
        local seen = (s and now - s[2] <= ns.FRESH and s[1]) or extPrice(id) or nil
        local ap = seen or (mode == "ah" and it and it[3] > 0 and it[3]) or nil
        if sells and ap then
            -- the auction counts only for what the market really takes: full at 30+ sold a day, less below
            local net = ap * (1 - ns.CUT) * 0.8
            local liquid = math.min(1, sold / 30)
            local value = best + (net - best) * liquid
            if value > best then best, where = value, "ah" end
        end
        if best <= 0 then return nil end
        return best, where
    end
    function ctx.sell(id) return (ctx.sellWhere(id)) end
    function ctx.soldPerDay(id) if id < 0 then return 100000 end return soldOf(id) end -- dust: thousands a day
    -- best value at the auction without the safety margin (for "worth crafting to sell")
    function ctx.sellBest(id)
        local it, s = items[id], scanned[id]
        local ap = (s and now - s[2] <= ns.FRESH and s[1]) or extPrice(id) or (it and it[3] > 0 and it[4] >= 1 and it[3]) or nil
        local v = ctx.vendorSell(id) or 0
        local a = ap and ap * (1 - ns.CUT) or 0
        local best = math.max(v, a)
        return best > 0 and best or nil
    end
    return ctx
end

-- average unit price to buy `need` units from auction rows { {unitPrice, quantity}, ... } sorted cheapest first;
-- the whole list's average when there are fewer; nil for no rows
local function take(rows, need) -- units and copper of the cheapest `need` units over { {unit, n}, ... }
    local got, spent = 0, 0
    for _, row in ipairs(rows) do
        local t = math.min(row[2], need - got)
        if t <= 0 then break end
        got, spent = got + t, spent + t * row[1]
    end
    return got, spent
end
function ns.FillPrice(rows, need)
    local got, spent = take(rows, need)
    if got == 0 then return nil end
    return spent / got
end

-- the average unit price of `need` units over the stored price levels { {unit, n}, ... } (scanned[id][4],
-- cheapest first); past the visible lots the rest costs nextP (the vendor, the snapshot), else half as much again
function ns.QtyPrice(lots, need, nextP)
    local got, spent = take(lots, need)
    if got == 0 or need <= 0 then return nil end
    if got < need then spent = spent + (need - got) * (nextP or 1.5 * lots[#lots][1]) end
    return spent / need
end

-- Vendor items of a shopping list grouped by where to go: a known vendor of your side in `zone`, else one in your
-- capital, else "any trade supplies vendor" (npc = 0) when ordinary vendors carry it, else the first known one.
-- have(id) -> count in your bags. Returns { { npc, name, zone, x, y, items = { { id, count, price } } } } with
-- only what you still need; your zone first, the generic group last.
local recipeItems
function ns.IsRecipeItem(id) -- an item that teaches a recipe (r[8] "i", r[9] the item), built once
    if not recipeItems then
        recipeItems = {}
        for _, r in pairs(ns.RECIPES or {}) do if r[8] == "i" and r[9] then recipeItems[r[9]] = true end end
    end
    return recipeItems[id] == true
end
function ns.RecipeItemsReset() recipeItems = nil end -- a recipe's source changed (ns.ApplyTrainerGone)
function ns.VendorGroups(list, faction, zone, have)
    local groups, byNpc = {}, {}
    local caps = ns.CAPITALS[faction] or {}
    -- the profession's trainer here: of the vendors in this zone, buy from the one next to it
    local line, tr = ns.plan and ns.plan.line, nil
    for _, t in ipairs(line and ns.TRAINERS and ns.TRAINERS[line] or {}) do
        local s = ns.TrainerSide(t)
        if t[3] == zone and (s == "N" or s == faction) and t[2] > 0 then tr = t; break end
    end
    for _, it in ipairs(list) do
        if it.source == "vendor" then
            local need = ns.LeftToBuy(it, have and have(it.id) or 0)
            if need > 0 then
                local v, item = ns.VENDOR_MATS[it.id], ns.ITEMS[it.id]
                local inZone, inCap, first, best
                for _, npc in ipairs(v and v[2] or {}) do
                    local p = ns.NPC_PLACES[npc]
                    local s = ns.VendorSide(p)
                    if p and (s == "N" or s == faction) then
                        if p[2] == zone then
                            local d = tr and p[3] and ((p[3] - tr[4]) ^ 2 + (p[4] - tr[5]) ^ 2) or 0
                            if not best or d < best then inZone, best = npc, d end
                        end
                        if caps[p[2]] then inCap = inCap or npc end
                        first = first or npc
                    end
                end
                -- a recipe item (pattern, plans) names its own vendor, never "any trade supplies vendor"
                -- goods keep the generic one (thread, vials, cheese)
                local common = item and (item[6] or 0) > 0 and not ns.IsRecipeItem(it.id)
                local pick = inZone or inCap or (common and 0) or first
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
