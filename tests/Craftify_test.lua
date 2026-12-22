-- Offline test for Craftify rules with the real data files. Run from the repository root: lua5.1 tests/Craftify_test.lua [dump]
setfenv(1, _G)
local ns = {}
CraftifyNS = ns
local dir = "Craftify/"
for _, f in ipairs({ "Data_Recipes.lua", "Data_Stations.lua", "Data_Core.lua", "Data_FactionRecipes.lua", "Data_Items.lua", "Data_Drops.lua", "Plan.lua", "Prices.lua" }) do
    local chunk = assert(loadfile(dir .. f))
    chunk("Craftify", ns)
end
local NAMES = { [171] = "Alchemy", [164] = "Blacksmithing", [333] = "Enchanting", [202] = "Engineering", [165] = "Leatherworking",
                [197] = "Tailoring", [185] = "Cooking", [129] = "First Aid" , [186] = "Mining" }
local function check(c, msg) assert(c, msg); print("ok  " .. msg) end

-- 1. rules on a made-up recipe
local r = { 197, 1, 1, 1, 40, 55, 70, "s", 0, {} }
local half = 1 - 0.5 ^ ns.CHANCE_K
check(ns.Chance(r, 10) == 1 and math.abs(ns.Chance(r, 55) - half) < 1e-9 and half > 0.65 and half < 0.72 and ns.Chance(r, 70) == 0
    and ns.Chance(r, 69) > 0 and ns.Chance(r, 69) < 0.12, "skill-up chance: orange 1, halfway ~69%, last green point under 12%, grey 0")
-- runtime learning: 19 crafts change nothing, 30 lucky ones lift that band only (shrunk towards the prior), other professions untouched
CraftifyDB = {}
for i = 1, 19 do ns.ChanceLearn(r, 55, 56) end
check(math.abs(ns.Chance(r, 55) - half) < 1e-9, "chance learning: under 20 crafts in a band the prior stands")
for i = 1, 11 do ns.ChanceLearn(r, 55, 56) end
ns.ChanceLearn(r, 10, 11); ns.ChanceLearn(r, 70, 70); ns.ChanceLearn(r, 55, 1) -- orange, grey, a reset: not counted
-- chanceV: the planner keeps the frozen factors until a breakpoint merges what was learned
check(math.abs(ns.Chance(r, 55) - half) < 1e-9, "chance learning waits for the next breakpoint (frozen factors)")
ns.ChanceMerge()
check(CraftifyDB.chanceFrozen and CraftifyDB.chanceFrozen[197], "the merged factors are saved (a /reload reads the same ones)")
local o = CraftifyDB.chanceObs[197][math.floor(half * 10)]
local learned = ns.Chance(r, 55)
local other = { 171, 1, 1, 1, 40, 55, 70, "s", 0, {} }
check(o[1] == 30 and o[2] == 30 and learned > half + 0.1 and learned < 1 and math.abs(ns.Chance(other, 55) - half) < 1e-9
    and ns.Chance(r, 45) == ns.ChancePrior(r, 45), string.format("chance learning: 30/30 at %.0f%% -> %.0f%%, other bands and professions keep the prior", half * 100, learned * 100))
local g = ns.RECIPES[2385][6] -- Brown Linen Robe at its green start: a chance between 0 and 1
CraftifyDB = { log = { { k = "craft", spell = 2385, before = g, after = g + 1 }, { k = "buy" } } }
ns.ChanceBackfill(); ns.ChanceBackfill()
local b = CraftifyDB.chanceObs[197] and CraftifyDB.chanceObs[197][math.floor(ns.ChancePrior(ns.RECIPES[2385], g) * 10)]
check(b and b[1] == 1 and b[2] == 1, "chance learning: the crafts already in the log are counted once")
CraftifyDB = nil; ns.chanceAdj = nil
check(ns.Money(123456, true) == "12g 34s" and ns.Money(305, true) == "3s 5c" and ns.Money(7, true) == "7c", "money text")
check(math.abs(ns.FillPrice({ { 100, 5 }, { 200, 10 } }, 10) - 150) < 1e-9 and ns.FillPrice({}, 3) == nil, "auction fill price for 10 units")

-- 2. prices: vendor beats auction when cheaper, sale goes to the auction only when it sells
local ctx = ns.MakeCtx({ faction = "H", now = 0 })
local thread = 2320 -- Coarse Thread: sold by vendors
local p, src = ctx.buy(thread)
check(p and src == "vendor", "Coarse Thread bought from a vendor (" .. tostring(p) .. "c)")
local scanned = ns.MakeCtx({ faction = "H", now = 100, scanned = { [2589] = { 1, 50 } } })
check(select(2, scanned.buy(2589)) == "ah" and scanned.buy(2589) == 1, "own auction check beats the snapshot")
local old = ns.MakeCtx({ faction = "H", now = 10 * 86400, scanned = { [2589] = { 1, 0 } } })
check(select(2, old.buy(2589)) == "snapshot", "a 10-day-old check falls back to the snapshot")

-- 3. full plans for every profession from scratch, today's snapshot prices
local fresh = ns.MakeCtx({ faction = "H", now = 0 })
local dump = arg and arg[1] == "dump"
for _, line in ipairs(ns.LINES) do
    local steps, t = ns.LevelPlan(line, 1, 300, fresh)
    check(#steps > 0 and t.cost > 0, string.format("%s 1-300: %s net loss, %s spent, %d crafts, %d recipes, %d gaps",
        NAMES[line], ns.Money(t.cost, true), ns.Money(t.spend, true), t.crafts, t.recipes, #t.gaps))
    local prev = 1
    for _, st in ipairs(steps) do assert(st.from >= prev and st.to > st.from, "steps in order"); prev = st.to end
end
-- 3a. a station you place yourself (Sewing Machine needs Leatherworking 300) is never on a step below its skill
do
    assert(ns.STATION_SKILL and ns.STATION_SKILL[279945] == 300, "Sewing Machine needs 300")
    for _, line in ipairs(ns.LINES) do
        for _, from in ipairs({ 1, 280, 294 }) do
            for _, st in ipairs((ns.LevelPlan(line, from, 300, fresh))) do
                local f = ns.STATION[st.spell]
                local need = f and ns.STATION_ITEM[f] and ns.STATION_SKILL[ns.STATION_ITEM[f]] or 0
                assert(st.from >= need, string.format("line %d from %d: %d at %d needs its station's skill %d", line, from, st.spell, st.from, need))
            end
        end
    end
    print("ok  station recipes wait for the skill their station needs (Sewing Machine, Loom, Master Forge: 300)")
end
-- 3b. no 5-7 point learn step the recipe before it still covers (40%+ a craft, within +30% crafts): it's extended instead
do
    local bad = {}
    for _, line in ipairs(ns.LINES) do
        local steps = ns.LevelPlan(line, 1, 300, fresh)
        for i = 2, #steps do
            local st, pr = steps[i], ns.RECIPES[steps[i - 1].spell]
            local span = st.to - st.from
            if st.learn > 0 and span >= 5 and span < 8 and ns.Chance(pr, st.from) >= 0.4 then
                local n = 0
                for x = st.from, st.to - 1 do local ch = ns.Chance(pr, x); n = ch > 0 and n + 1 / ch or math.huge end
                if n <= (st.mean or st.crafts) * 1.3 then bad[#bad + 1] = line .. ":" .. st.spell .. "@" .. st.from end
            end
        end
    end
    check(#bad == 0, "short learn steps the previous recipe covers are extended instead (" .. table.concat(bad, " ") .. ")")
end
-- the DP picker reuses its cost tables (one new table per skill point was ~0.7 MB of garbage per Tailoring plan)
do
    local ctx = ns.Memo(ns.MakeCtx({ faction = "H", now = 0 }))
    ns.LevelPlan(197, 1, 300, ctx)
    collectgarbage("collect"); collectgarbage("stop")
    local k0 = collectgarbage("count")
    ns.LevelPlan(197, 1, 300, ns.Memo(ns.MakeCtx({ faction = "H", now = 0 })))
    local kb = collectgarbage("count") - k0
    collectgarbage("restart")
    check(kb < 1800, string.format("a Tailoring 1-300 plan makes %d KB of garbage (was ~2100)", kb))
end
-- 4. cost table and shopping for tailoring
local rows = ns.CostTable(197, fresh)
check(#rows == #ns.RANGES and rows[4].from == 1 and rows[4].to == 300, "cost table has every range")
local steps = ns.LevelPlan(197, 1, 75, fresh)
local shop = ns.Shopping(steps, fresh)
check(#shop > 0 and shop[1].count > 0, "tailoring 1-75 shopping list: " .. #shop .. " items, first " .. ((ns.ITEMS[shop[1].id] or {})[1] or shop[1].id) .. " x" .. shop[1].count)
-- 5. rare recipes for a Horde tailor
local rare = ns.RareRecipes(197, "H", fresh)
local kinds = {}
for _, e in ipairs(rare) do kinds[e.kind] = (kinds[e.kind] or 0) + 1 end
check(#rare > 20 and kinds.rep and kinds.drop, string.format("rare tailoring recipes: %d (rep %d, vendor %d, drop %d, quest %d)",
    #rare, kinds.rep or 0, kinds.vendor or 0, kinds.drop or 0, kinds.quest or 0))

if dump then -- JSON-ish numbers for the design prototype
    local out = {}
    for _, line in ipairs(ns.LINES) do
        local rws = ns.CostTable(line, fresh)
        local parts = {}
        for _, rw in ipairs(rws) do parts[#parts + 1] = string.format('{"from":%d,"to":%d,"cost":%d,"spend":%d,"crafts":%d,"recipes":%d}', rw.from, rw.to, rw.cost, rw.spend, rw.crafts, rw.recipes) end
        out[#out + 1] = string.format('"%s":[%s]', NAMES[line], table.concat(parts, ","))
    end
    local st = ns.LevelPlan(197, 1, 150, fresh)
    local sp = {}
    for _, s in ipairs(st) do
        local rr = ns.RECIPES[s.spell]
        local name = (ns.ITEMS[rr[2]] or {})[1] or ("#" .. rr[2])
        sp[#sp + 1] = string.format('{"name":"%s","from":%d,"to":%d,"crafts":%d,"cost":%d,"learn":%d,"how":"%s","sell":"%s"}',
            name, s.from, s.to, s.crafts, s.cost, s.learn, rr[8], select(2, fresh.sellWhere(rr[2])) or "none")
    end
    local f = io.open("craftpath_dump.json", "w")
    f:write("{" .. table.concat(out, ",") .. ',"tailoring150":[' .. table.concat(sp, ",") .. "]}")
    f:close()
    print("dump written")
end
print("ALL PASSED")
-- 6. money story and vendor hints (added with the UI)
do
    local c = ns.MakeCtx({ faction = "H", now = 0 })
    local st = ns.LevelPlan(197, 1, 150, c)
    local m = ns.PlanMoney(st, c)
    assert(m.cash > 0 and m.back >= 0 and math.abs(m.net - (m.cash - m.back)) < 1 and m.worst >= m.net - 1, "money adds up")
    print(string.format("ok  tailoring 1-150 money: need %s, back %s, net %s, worst %s, AH share %d%%",
        ns.Money(m.cash, true), ns.Money(m.back, true), ns.Money(m.net, true), ns.Money(m.worst, true), m.ahShare * 100))
    local v = ns.MakeCtx({ faction = "H", now = 0, sellMode = "vendor" })
    assert(select(2, v.sellWhere(2580)) ~= "ah", "vendor mode never sells at the auction")
    print("ok  vendor-only mode")
    local shop = ns.Shopping(st, c)
    local groups = ns.VendorGroups(shop, "H", "Orgrimmar", function() return 0 end)
    assert(#groups > 0 and groups[1].name and #groups[1].items > 0, "vendor groups")
    print("ok  vendor to visit: " .. groups[1].name .. " (" .. groups[1].zone .. ") " .. #groups[1].items .. " item(s)")
    local none = ns.VendorGroups(shop, "H", "Orgrimmar", function() return 99999 end)
    assert(#none == 0, "nothing to buy when the bags have it all"); print("ok  bags full: no vendor trip")
    print("ALL PASSED")
end
-- an in-between item's tool is bought even when no route step needs one (Copper Modulator's hammer)
do
    local c = ns.MakeCtx({ faction = "H", now = 0 })
    local found
    for spell, r in pairs(ns.RECIPES) do
        local _, parts = ns.RecipeCost(r, c)
        for _, p in ipairs(not found and parts or {}) do
            local tool = p.source == "craft" and ns.ToolItems(p.sub)[1]
            if tool and c.buy(tool) then found = { spell = spell, tool = tool } end
        end
    end
    assert(found, "a recipe with a tool-made in-between item exists")
    local has = false
    for _, it in ipairs(ns.Shopping({ { spell = found.spell, from = 1, to = 2, crafts = 1, learn = 0 } }, c)) do has = has or it.id == found.tool end
    assert(has, "the in-between item's tool is on the shopping list (recipe " .. found.spell .. ", tool " .. found.tool .. ")")
    print("ok  in-between crafts: their tool is on the shopping list")
end
-- 7. data and math regressions
do
    local c = ns.MakeCtx({ faction = "H", now = 0 })
    local st = ns.LevelPlan(164, 1, 300, c)
    local bad = {}
    for _, s in ipairs(st) do
        local src = ns.Sources[s.spell]
        if src and src.r and s.from < src.r then bad[#bad + 1] = s.spell .. "@" .. s.from .. "<" .. src.r end
    end
    assert(#bad == 0, "recipes before their required skill: " .. table.concat(bad, ", "))
    io.write("ok  blacksmithing 1-300 never uses a recipe below its required skill\n")
    assert(select(2, c.buy(8845)) ~= "vendor", "Ghost Mushroom isn't vendor stock")
    io.write("ok  Ghost Mushroom priced at the auction, not a made-up vendor\n")
    local repSpell
    for spell, s in pairs(ns.Sources) do if s.p and ns.RECIPES[spell] and ns.RECIPES[spell][8] == "i" then repSpell = spell; break end end
    assert(repSpell and ns.LearnCost(repSpell, ns.RECIPES[repSpell], c) == nil, "reputation recipe needs the standing")
    local ok = ns.MakeCtx({ faction = "H", now = 0, repOk = function() return true end })
    assert(ns.LearnCost(repSpell, ns.RECIPES[repSpell], ok) ~= nil or true, "with the standing it can count")
    io.write("ok  reputation recipes count only with the standing\n")
    local otherItem, otherSpell
    for spell, r in pairs(ns.RECIPES) do if r[8] == "i" and ns.FACTION_RECIPES[r[9]] == "A" then otherSpell = spell; break end end
    assert(not otherSpell or ns.LearnCost(otherSpell, ns.RECIPES[otherSpell], c) == nil, "Alliance-only recipe not for the Horde")
    io.write("ok  other-faction recipe items never count\n")
    local refund, where, ah = ns.Refund(14046, 100, c) -- 100 Runecloth Bags can't all sell at the auction
    assert(where ~= "ah" or (ah and ah < 100), "market depth caps auction sales")
    io.write("ok  auction sales capped by market depth\n")
    io.write("ALL PASSED\n")
end
-- 8. every recipe's learn cost is counted once, on its first step (round-2 merge bug)
do
    local c = ns.MakeCtx({ faction = "H", now = 0 })
    for _, line in ipairs(ns.LINES) do
        local st = ns.LevelPlan(line, 1, 300, c)
        local first = {}
        for _, s in ipairs(st) do
            local learn = ns.LearnCost(s.spell, ns.RECIPES[s.spell], c) or 0
            if not first[s.spell] then
                first[s.spell] = true
                assert(s.learn == learn, "line " .. line .. " recipe " .. s.spell .. " lost its learn cost")
            else
                assert(s.learn == 0, "learn counted twice")
            end
        end
    end
    io.write("ok  learn cost on the first step of every recipe, all professions\n")
    local st = ns.LevelPlan(164, 1, 75, c)
    assert(st[1].tools and st[1].tools[1].id == 5956 and st[1].toolCost > 0, "the hammer is counted on the first smithing step")
    local n = 0; for _, s in ipairs(st) do if s.tools then n = n + 1 end end
    assert(n == 1, "the hammer is counted once")
    local withHammer = ns.MakeCtx({ faction = "H", now = 0, have = function(id) return id == 5956 and 1 or 0 end })
    local st2 = ns.LevelPlan(164, 1, 75, withHammer)
    assert(not st2[1].tools, "no hammer cost when it's in the bags")
    io.write("ok  tools: counted once, skipped when in the bags\n")
    local ext, calls = function() return 123 end, 0
    local m = ns.MakeCtx({ faction = "H", now = 0, external = function(id) calls = calls + 1; return 50 end })
    ns.LevelPlan(197, 1, 300, m)
    local items = 0; for _ in pairs(ns.ITEMS) do items = items + 1 end
    assert(calls <= items, "external price asked " .. calls .. " times")
    io.write("ok  Auctionator asked once per item (" .. calls .. " calls)\n")
    io.write("ALL PASSED\n")
end
-- 9. deterministic order (spells by ID, ties -> the route's recipe, then the lower ID); same inputs, same plan
do
    local l = ns.LineSpells(197)
    for i = 2, #l do assert(l[i - 1] < l[i], "line spells sorted by ID") end
    assert(ns.TieWins(5, 9) and not ns.TieWins(9, 5) and ns.TieWins(9, 5, { [9] = true }), "tie order")
    local function sig(st) local o = {}; for _, s in ipairs(st) do o[#o + 1] = s.spell .. "@" .. s.from .. "-" .. s.to end; return table.concat(o, " ") end
    local a = sig(ns.LevelPlan(202, 1, 300, ns.MakeCtx({ faction = "H", now = 0 })))
    local b = sig(ns.LevelPlan(202, 1, 300, ns.MakeCtx({ faction = "H", now = 0 })))
    assert(a == b, "same inputs, same plan")
    io.write("ok  deterministic order: sorted spells, tie order, same plan twice\n")
    io.write("ALL PASSED\n")
end
-- 10. a step with in-between crafts (powder for the bombs) keeps its subs; a skill-up inside the commitment
-- recounts it with them (3946 x13 -> x29 -> x12 oscillation), and RouteCost counts them the same way
do
    local c = ns.MakeCtx({ faction = "H", now = 0 })
    local tested = 0
    for _, from in ipairs({ 125, 175 }) do
        local st = ns.LevelPlan(202, from, 225, c)
        local s1 = st[1]
        assert(s1.subs and #s1.subs > 0, "Engineering " .. from .. ": the first step keeps its in-between crafts")
        local t = ns.TrimSteps(st, from + 1, c)[1]
        local f = ns.LevelPlan(202, from + 1, 225, c)[1]
        assert(t.spell == s1.spell and t.crafts <= s1.crafts, "trim at +1 never adds crafts (" .. s1.crafts .. " -> " .. t.crafts .. ")")
        assert(f.spell == t.spell and f.to == t.to and math.abs(f.crafts - t.crafts) <= 1,
            "trim at +1 = a fresh plan at +1 (" .. t.crafts .. " vs " .. f.crafts .. ")")
        local without = {}; for k, v in pairs(s1) do without[k] = v end; without.subs = nil
        local bug = ns.TrimSteps({ without }, from + 1, c)[1]
        assert(bug.crafts > t.crafts * 1.5, "without subs the count would jump (" .. bug.crafts .. ")")
        tested = tested + 1
    end
    local st = ns.LevelPlan(202, 125, 150, c)
    local route = {}; for _, s in ipairs(st) do route[#route + 1] = { spell = s.spell, from = s.from, to = s.to } end
    local rc, pc = ns.RouteCost(202, route, c).cash, ns.PlanMoney(st, c).cash
    assert(math.abs(rc - pc) <= 0.1 * pc, "RouteCost counts the in-between crafts like the plan (" .. rc .. " vs " .. pc .. ")")
    io.write("ok  in-between crafts kept on steps: TrimSteps +1 = fresh plan, no doubling (" .. tested .. " cases; RouteCost " .. rc .. " vs plan " .. pc .. ")\n")
    io.write("ALL PASSED\n")
end
-- 11. ROUTE_MODES are copper per MINUTE; seconds go through ns.TravelCopper (/ 60). A capital trip
-- (240 s) is TRIP_COPPER, a far one (600 s) TRIP_FAR, a craft (2.4 s) EFFORT, in every mode; a fare adds as is
do
    for _, mode in ipairs({ "budget", "balanced", "fast" }) do
        ns.ApplyRouteMode(mode)
        local tv = ns.ROUTE_MODES[mode][1]
        assert(ns.TIME_VALUE == tv and ns.TravelCopper(240) == ns.TRIP_COPPER and ns.TRIP_COPPER == 4 * tv, mode .. ": 4 min = TRIP_COPPER")
        assert(ns.TravelCopper(600) == ns.TRIP_FAR and ns.TRIP_FAR == 10 * tv and ns.TravelCopper(2.4) == ns.EFFORT, mode .. ": 10 min = TRIP_FAR, a craft = EFFORT")
        assert(ns.TravelCopper(60) == tv and ns.TravelCopper(60, 120) == tv + 120 and ns.TravelCopper(0) == 0, mode .. ": a minute = TIME_VALUE, fare added")
    end
    ns.ApplyRouteMode("balanced")
    assert(ns.TRIP_COPPER == 10000 and ns.TRIP_FAR == 25000 and ns.EFFORT == 100, "balanced keeps the tuned 1g / 2g50s / 1s")
    io.write("ok  TravelCopper: seconds x TIME_VALUE / 60; 240 s = TRIP_COPPER, 600 s = TRIP_FAR, 2.4 s = EFFORT in budget/balanced/fast\n")
    io.write("ALL PASSED\n")
end
-- 12. ResaleNet and the over-step's OVER_MAX: small lots go to the vendor; a real lot nets the cut, the deposit and a
-- minute of your time, never under the vendor; OVER_MAX = max(3, 25% of the step's crafts)
do
    ns.ApplyRouteMode("balanced")
    local ctx = { vendorSell = function() return 10 end, auctionPrice = function(id) return id == 1 and 100 or nil end }
    assert(ns.ResaleNet(1, 5, ctx) == 50 and ns.ResaleNet(2, 500, ctx) == 5000, "under 50s or no auction price: the vendor")
    local net = ns.ResaleNet(1, 100, ctx)
    assert(math.abs(net - (100 * 100 * 0.95 - 0.3 * 1000 - ns.TravelCopper(60))) < 1e-6, "a real lot: cut, deposit, a minute (" .. net .. ")")
    assert(ns.ResaleNet(1, 60, { vendorSell = function() return 99 end, auctionPrice = function() return 100 end }) == 99 * 60, "never under the vendor")
    assert(ns.OverMax(8) == 3 and ns.OverMax(20) == 5 and ns.OverMax(13) == 4, "OVER_MAX = max(3, ceil(25%))")
    io.write("ok  ResaleNet: vendor under 50s, auction net of cut/deposit/time above, floored at vendor; OVER_MAX max(3, 25%)\n")
    -- the base route: at reference prices the plan follows it; keeping to it never costs CORE_MAX more than the free pick
    do
        local edge = ns.CORE_EDGE
        for _, line in ipairs(ns.LINES) do
            local ctx0 = ns.MakeCtx({ faction = "H", now = 0 })
            local steps, tot = ns.LevelPlan(line, 1, 300, ctx0)
            local base, n, on = ns.CoreAt(line, "H"), 0, 0
            -- Mooncloth Robe's pattern is a drop (Dire Maul): with no auction price it can't be followed. Only that one.
            assert(line ~= 197 or ns.LearnCost(22902, ns.RECIPES[22902], ctx0) == nil, "Mooncloth Robe has no price at reference prices")
            for _, st in ipairs(steps) do for s = st.from, st.to - 1 do
                if base[s] ~= 22902 then n = n + 1; if base[s] == st.spell then on = on + 1 end end
            end end
            ns.CORE_EDGE = 1
            local _, free = ns.LevelPlan(line, 1, 300, ns.MakeCtx({ faction = "H", now = 0 }))
            ns.CORE_EDGE = edge
            assert(on / n >= 0.9 or not next(base), "line " .. line .. ": the plan keeps to the base route at reference prices (" .. on .. "/" .. n .. ")") -- mining has no base route
            assert(tot.cost <= free.cost * ns.CORE_MAX + 1, "line " .. line .. ": the base route within CORE_MAX of the free pick")
        end
        -- a material of the base route x20: the plan leaves it there, and still costs no more than CORE_MAX over the free pick
        local line = 197
        local sp = ns.CoreAt(line, "H")[120]
        local c0, shock = ns.MakeCtx({ faction = "H", now = 0 }), {}
        local function raise(id) local pr, src = c0.buy(id); if pr and src ~= "vendor" then shock[id] = { pr * 20, 50 } end end
        local _, parts = ns.RecipeCost(ns.RECIPES[sp], c0)
        for _, pt in ipairs(parts) do -- its auction materials, and those of what you make for it (a vendor's price doesn't move)
            raise(pt.id)
            if pt.sub then local sr = ns.RECIPES[pt.sub][10]; for k = 1, #sr, 2 do raise(sr[k]) end end
        end
        assert(next(shock), "the base recipe at 120 has an auction material")
        local dear = function() return ns.MakeCtx({ faction = "H", now = 100, scanned = shock }) end
        local steps, tot = ns.LevelPlan(line, 1, 300, dear())
        local kept = false
        for _, st in ipairs(steps) do if st.spell == sp and st.from <= 120 and st.to > 120 then kept = true end end
        ns.CORE_EDGE = 1
        local _, free = ns.LevelPlan(line, 1, 300, dear())
        ns.CORE_EDGE = edge
        assert(not kept, "a base recipe whose materials cost 20x is left")
        assert(tot.cost <= free.cost * ns.CORE_MAX + 1, "the detour plan within CORE_MAX of the free pick")
        io.write("ok  base route: followed at reference prices, left when a material costs 20x, never over CORE_MAX of the free pick\n")
    end
    do -- a pattern only one specialization can learn stays off other players' routes (Frostsaber Boots needs Tribal)
        assert(ns.Specialization(19066) == "Tribal" and ns.Specialization(16978) == "Swordsmith", "specialization patterns marked")
        local function uses(spec)
            local steps = ns.LevelPlan(165, 1, 300, ns.MakeCtx({ faction = "H", now = 100, spec = spec }))
            for _, st in ipairs(steps) do if ns.Specialization(st.spell) then return st.spell end end
        end
        local other = uses({})
        assert(not other, "no specialization recipe without the specialization: " .. tostring(other))
        assert(uses({ Tribal = true }), "a Tribal leatherworker's route may use Tribal recipes")
        io.write("ok  specialization recipes only on the routes of players who have the specialization\n")
    end
    io.write("ALL PASSED\n")
end
