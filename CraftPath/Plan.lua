-- CraftPath, the rules: the cheapest way to level a profession, what it costs for the usual ranges, and the recipes
-- most players never hear of. Pure Lua (no game calls): the offline test runs this file as it is.
-- Recipes and skill-up colours: Data_Recipes.lua (Forever client data). ctx carries the prices (Prices.lua).
local _, ns = ...
ns = ns or CraftPathNS -- the offline test passes the namespace this way

ns.LINES = { 171, 164, 333, 202, 165, 197, 185, 129 }      -- alchemy, smithing, enchanting, engineering, leather, tailoring, cooking, first aid
ns.LEARN_SPREAD = 25                                          -- a recipe's fee counts over at most this many points
ns.RANK_CAPS = { 75, 150, 225, 300 }                         -- learn the next rank from a trainer at these skills
ns.RANGES = { { 1, 75 }, { 1, 150 }, { 1, 225 }, { 1, 300 }, { 75, 150 }, { 150, 225 }, { 225, 300 } }
ns.CUT = 0.05                                                -- auction house cut on a sale
ns.LUCK_Z = 0.67                                             -- crafts to buy for: enough 3 times out of 4 (0 = the average)
ns.STICKY = 0.85                                            -- a recipe already on your route wins unless another is 15%+ cheaper
ns.HOLD = 0.7                                               -- the step you're on keeps its points unless another is 30%+ cheaper
-- Recipes only one specialization can learn. shortcut: classic list by spell and by name ("Gnomish "/"Goblin "
-- engineering devices), not exhaustive; upgrade when the client data exposes specializations.
ns.SPEC_SPELLS = { [10619] = "Dragonscale", [10650] = "Dragonscale", [10621] = "Tribal", [10647] = "Tribal",
                   [10630] = "Elemental", [10632] = "Elemental" }
ns.SPEC_ITEMS = { -- classic engineering devices only one school can make (by the item made)
    ["Gnomish Battle Chicken"] = "Gnomish", ["Gnomish Mind Control Cap"] = "Gnomish", ["Gnomish Harm Prevention Belt"] = "Gnomish",
    ["Gnomish Rocket Boots"] = "Gnomish", ["Gnomish Goggles"] = "Gnomish", ["Gnomish Shrink Ray"] = "Gnomish",
    ["Gnomish Death Ray"] = "Gnomish", ["Gnomish Net-o-Matic Projector"] = "Gnomish", ["World Enlarger"] = "Gnomish",
    ["Ultrasafe Transporter: Gadgetzan"] = "Gnomish",
    ["Goblin Bomb Dispenser"] = "Goblin", ["Goblin Dragon Gun"] = "Goblin", ["Goblin Mortar"] = "Goblin",
    ["Goblin Rocket Helmet"] = "Goblin", ["Goblin Rocket Boots"] = "Goblin", ["Goblin Sapper Charge"] = "Goblin",
    ["The Big One"] = "Goblin", ["Dimensional Ripper - Everlook"] = "Goblin", ["Gnomish Alarm-O-Bot"] = "Gnomish",
    ["Black Dragonscale Breastplate"] = "Dragonscale", ["Black Dragonscale Leggings"] = "Dragonscale", ["Black Dragonscale Shoulders"] = "Dragonscale",
    ["Black Dragonscale Boots"] = "Dragonscale", ["Blue Dragonscale Breastplate"] = "Dragonscale", ["Blue Dragonscale Shoulders"] = "Dragonscale",
    ["Blue Dragonscale Leggings"] = "Dragonscale", ["Green Dragonscale Breastplate"] = "Dragonscale", ["Red Dragonscale Breastplate"] = "Dragonscale",
    ["Volcanic Breastplate"] = "Elemental", ["Volcanic Leggings"] = "Elemental", ["Volcanic Shoulders"] = "Elemental",
    ["Warbear Harness"] = "Tribal", ["Warbear Woolies"] = "Tribal" }

-- tools in the bags, not used up: { item id } per recipe (rods by enchanting band, the stone for transmutes, ...)
local RODS = { { 100, 6218 }, { 155, 6339 }, { 220, 11130 }, { 290, 11145 }, { 999, 16207 } } -- Runed Copper/Silver/Golden/Truesilver/Arcanite Rod
ns.ROD_ITEMS = {}
for _, b in ipairs(RODS) do ns.ROD_ITEMS[b[2]] = true end
function ns.ToolItems(spell)
    local r = ns.RECIPES and ns.RECIPES[spell]
    if not r then return {} end
    local exact = ns.RECIPE_TOOLS and ns.RECIPE_TOOLS[spell] -- the world DB's tools (Fixes.lua); else the rules below
    if exact then return exact end
    if r[1] == 333 and r[2] == 0 then for _, b in ipairs(RODS) do if (r.r4data or r[4]) < b[1] then return { b[2] } end end end
    if r[1] == 164 then return { 5956 } end                       -- Blacksmith Hammer
    if r[1] == 202 and r[4] >= 50 then return { 5956, 6219 } end  -- Blacksmith Hammer, Arclight Spanner
    if r[1] == 171 and ns.Tool(spell) then return { 9149 } end    -- Philosopher's Stone
    return {}
end

-- the tool a recipe needs in your bags (not used up): one line for the NOW card and tooltips
function ns.Tool(spell)
    local r = ns.RECIPES and ns.RECIPES[spell]
    if not r then return nil end
    local name = (ns.ITEMS[r[2]] and ns.ITEMS[r[2]][1]) or ""
    if r[1] == 171 and r[2] > 0 and (name:find("Gold Bar") or name:find("Mithril Bar") or name:find("Arcanite") or name:find("Truesilver Bar")
        or name:find("Essence of") or name:find("Living Essence") or name:find("Elemental")) and r[4] >= 225 then
        return "Transmutes need a Philosopher's Stone (alchemy, skill 225) in your bags."
    end
    if r[1] == 333 and r[2] == 0 then
        local o = r[4]
        local rod = o < 100 and "Runed Copper Rod" or o < 155 and "Runed Silver Rod" or o < 220 and "Runed Golden Rod" or o < 290 and "Runed Truesilver Rod" or "Runed Arcanite Rod"
        return "Enchants need a " .. rod .. " (or better) in your bags."
    end
    if r[1] == 164 then return "Smithing needs a Blacksmith Hammer and an anvil." end
    if r[1] == 202 then return "Most devices need a Blacksmith Hammer, Arclight Spanner or Gyromatic Micro-Adjustor." end
end
ns.SPEC_KNOWN_SPELL = { Gnomish = 20219, Goblin = 20222, Dragonscale = 10656, Elemental = 10658, Tribal = 10660,
                        Armorsmith = 9788, Weaponsmith = 9787 }
function ns.Specialization(spell)
    local r = ns.RECIPES and ns.RECIPES[spell]
    if not r or r[4] < 200 then return nil end -- specializations start at 200
    if ns.SPEC_SPELLS[spell] then return ns.SPEC_SPELLS[spell] end
    local it = ns.ITEMS and ns.ITEMS[r[2]]
    return it and ns.SPEC_ITEMS[it[1]] or nil
end
-- How a plan weighs things, beyond the money you finally lose: every craft costs a little time, and money you must
-- put in up front is a risk (the auction may not take all of it). Tuned so plans look like a seasoned player's.
ns.EFFORT = 100     -- copper-equivalent of one extra craft: long green grinds lose (expert review; sim 2026-12-03: -146 crafts, -33g over 8 professions)
ns.CAPITAL = 0.15   -- share of the up-front cost counted as risk (also: gold you need now; the author has a purse limit)
-- what share of an item's daily auction sales the whole route may count on selling (was 0.9: the planner bought 465g of
-- Mooncloth Bags to sell back; the veteran review said 5-10% is realistic, a quarter is already generous)
ns.MARKET_SHARE = 0.10 -- the veteran's 5-10% (expert review 2026-12-03: Alchemy/Engineering counted 91% back from sales)
-- Tried 2026-12-03: counting only the part a vendor won't pay back as risk. The simulation spent 27% more gold up front
-- (vendor-cycling recipes), so the whole up-front cost stays weighted.
ns.TRIP_COPPER = 10000 -- one round trip to another zone for a recipe taught or sold only there (the author: stay in your city)
ns.OWN_MIN = 5 -- spare stock takes the lead of the route only for this many points or more (review: the main flip source)
ns.MAKE_BAND = 1.12 -- make-or-buy hysteresis (ctx.makeMemo, the player's own plans only)
ns.MIN_CHANCE = 0.12 -- below this (8+ crafts a point) a nearly grey recipe isn't a real way up: count the point as a gap

-- r = RECIPES entry: { line, item made, count, orange, yellow, green, grey, how, how value, reagents }
function ns.Colour(r, skill)
    if skill < r[4] then return "red" end
    if skill < r[5] then return "orange" end
    if skill < r[6] then return "yellow" end
    if skill < r[7] then return "green" end
    return "grey"
end

-- chance that one craft gives a point (the game's rule): orange always, grey never, yellow-green falling in a line
-- crafts to buy for a step: the average plus LUCK_Z standard deviations, capped at max(2 crafts, 15%) (the author, Engineering
-- 207: mats for 35 Large Seaforium with ~22-26 needed; the auction is usually right there, a short step tops up instead)
ns.MARGIN_SHARE, ns.MARGIN_MIN = 0.15, 2
function ns.WithMargin(mean, var)
    local m = math.min(ns.LUCK_Z * math.sqrt(var), math.max(ns.MARGIN_MIN, ns.MARGIN_SHARE * mean))
    return math.ceil(mean + m - 1e-9)
end
-- The prior (the author's log 12-05, 399 yellow/green Engineering + Enchanting crafts): the straight line (grey - skill) /
-- (grey - yellow) ran 10-20 points low in the middle (40-49%: real 64%, 70-79%: real 89%). A concave curve 1 - (1 - x)^1.7
-- fits best (log-likelihood -190 vs -214 for the line, -192 for x^0.58); orange stays 1, grey 0.
ns.CHANCE_K = 1.7
function ns.ChancePrior(r, skill)
    if skill < r[4] or skill >= r[7] then return 0 end
    if skill < r[5] then return 1 end
    local x = (r[7] - skill) / math.max(1, r[7] - r[5])
    if r.de then return x end -- disenchanting keeps its own straight rule (Disenchant.lua, no logged data against it)
    return 1 - (1 - x) ^ ns.CHANCE_K
end
-- Runtime learning: per profession and band of the prior (0 = 0-9% .. 9 = 90-99%), CraftPathDB.chanceObs[line][band] =
-- { crafts, skill-ups, sum of the prior's chances } from your own yellow/green crafts (account-wide). Once a band has
-- CHANCE_MIN crafts its chances are scaled by (ups + K) / (expected + K): shrinkage towards the prior, K = CHANCE_K_OBS.
ns.CHANCE_MIN, ns.CHANCE_K_OBS = 20, 10
local function band(p) return math.min(9, math.floor(p * 10)) end
function ns.ChanceAdjBuild()
    ns.chanceAdj = {}
    local obs = CraftPathDB and CraftPathDB.chanceObs
    for line, bands in pairs(type(obs) == "table" and obs or {}) do
        for b, o in pairs(bands) do
            if type(o) == "table" and (o[1] or 0) >= ns.CHANCE_MIN then
                ns.chanceAdj[line] = ns.chanceAdj[line] or {}
                ns.chanceAdj[line][b] = ((o[2] or 0) + ns.CHANCE_K_OBS) / ((o[3] or 0) + ns.CHANCE_K_OBS)
            end
        end
    end
end
function ns.Chance(r, skill)
    local p = ns.ChancePrior(r, skill)
    if p <= 0 or p >= 1 then return p end
    if not ns.chanceAdj then ns.ChanceAdjBuild() end
    local f = ns.chanceAdj[r[1]] and ns.chanceAdj[r[1]][band(p)]
    return f and math.min(1, p * f) or p
end
-- one of your crafts: counted in its band (orange, grey and a skill that went down - a reset - don't teach anything)
function ns.ChanceLearn(r, before, after)
    if not (CraftPathDB and r and before and after) or after < before then return end
    local p = ns.ChancePrior(r, before)
    if p <= 0 or p >= 1 then return end
    CraftPathDB.chanceObs = CraftPathDB.chanceObs or {}
    local L = CraftPathDB.chanceObs[r[1]] or {}
    CraftPathDB.chanceObs[r[1]] = L
    local o = L[band(p)] or { 0, 0, 0 }
    L[band(p)] = o
    o[1], o[2], o[3] = o[1] + 1, o[2] + (after > before and 1 or 0), o[3] + p
    ns.chanceAdj = nil -- rebuilt on the next read
end
-- the crafts already in the log teach once (the log keeps skill before / after of every craft since 12-04)
function ns.ChanceBackfill()
    if not CraftPathDB or CraftPathDB.chanceObs or type(CraftPathDB.log) ~= "table" then return end
    CraftPathDB.chanceObs = {}
    for _, e in ipairs(CraftPathDB.log) do
        if e.k == "craft" and ns.RECIPES[e.spell or 0] then ns.ChanceLearn(ns.RECIPES[e.spell], e.before, e.after) end
    end
end

-- speed: the spells of each profession, sorted by spell ID (council rule 8: the same inputs give the same answer, never
-- the hash order of pairs; the planners' tie-breaks keep this order).
-- shortcut: built once per ns.RECIPES table, like `makes` below; rebuild if recipes are ever added after the first plan
local byLine, byLineOf, NONE = nil, nil, {}
local function lineSpells(line)
    if not ns.RECIPES then return NONE end
    if byLineOf ~= ns.RECIPES then
        byLine, byLineOf = {}, ns.RECIPES
        for spell, r in pairs(ns.RECIPES) do local l = byLine[r[1]] or {}; byLine[r[1]] = l; l[#l + 1] = spell end
        for _, l in pairs(byLine) do table.sort(l) end
    end
    return byLine[line] or NONE
end
ns.LineSpells = lineSpells
-- skill-ups per craft of a step: its own chance plus the in-between crafts' (powder made for the dynamite), the way LevelPlan
-- picks and counts them (QA 12-05: TrimSteps counted the main recipe alone, 3946 x13 -> x29 -> x12). 0 when the main is grey.
function ns.StepChance(r, subs, x)
    local p = ns.Chance(r, x)
    if p <= 0 then return p end
    for _, sb in ipairs(subs or NONE) do p = p + sb.n * ns.Chance(sb.r, x) end
    return p
end
-- in-between items you make for a recipe (bolts, modulators, powder) from its RecipeCost parts: per craft, n crafts of each
function ns.SubsOf(parts)
    local subs = {}
    for _, pt in ipairs(parts or NONE) do if pt.sub then subs[#subs + 1] = { r = ns.RECIPES[pt.sub], n = pt.count / math.max(1, ns.RECIPES[pt.sub][3] or 1) } end end
    return subs
end
-- what an item you own is worth (stability rule 4): what selling it gets back (auction share or vendor), never more than
-- buying it again
function ns.ResaleValue(id, ctx)
    local v = ctx.sell and ctx.sell(id) or 0
    local b = ctx.buy(id)
    return b and math.min(v, b) or v
end
-- a tie between two recipes (rule 8): the one already on your route, then the lower spell ID
function ns.TieWins(a, b, prefer)
    local pa, pb = prefer and prefer[a] or false, prefer and prefer[b] or false
    if pa ~= pb then return pa end
    return a < b
end

local makes -- item id -> a recipe that makes it (bolts of cloth, bars, thread...)
local function makerOf(id)
    if not makes then
        makes = {}
        for spell, r in pairs(ns.RECIPES or {}) do if not makes[r[2]] or spell < makes[r[2]] then makes[r[2]] = spell end end -- the lowest ID: deterministic
    end
    return makes[id]
end

-- what a tool you don't have costs: vendor, auction, or making it (its materials plus learning its recipe); nil = no way
local function toolPrice(tid, ctx)
    local price, maker = ctx.buy(tid), makerOf(tid)
    if not price and maker then
        local learn = ns.LearnCost(maker, ns.RECIPES[maker], ctx)
        price = learn and (ns.RecipeCost(ns.RECIPES[maker], ctx) + learn) or nil
    end
    return price, maker
end

-- a teacher of this recipe (its trainer, or a vendor of its recipe item) in the zone you stand in (ctx.here). Unknown zone:
-- no. shortcut: a recipe item from the auction or mail counts as here (a capital trip isn't modelled), upgrade with AH zones
local function teachesHere(spell, r, ctx)
    local here = ctx.here
    if not here or here == "" then return false end
    if r[8] == "t" then
        local who = {}
        for _, npc in ipairs(ns.TEACHES and ns.TEACHES[spell] or {}) do who[npc] = true end
        for _, t in ipairs(ns.TRAINERS and ns.TRAINERS[r[1]] or {}) do
            if t[3] == here and (t[6] == "N" or t[6] == ctx.faction) and (who[t[7]] or (not next(who) and t[2] >= r[4])) then return true end
        end
    elseif r[8] == "i" then
        if select(2, ctx.buy(r[9])) ~= "vendor" then return true end
        local v = ns.VENDOR_MATS and ns.VENDOR_MATS[r[9]]
        for _, npc in ipairs(v and v[2] or {}) do
            local pl = ns.NPC_PLACES and ns.NPC_PLACES[npc]
            if pl and pl[2] == here then return true end
        end
    end
    return false
end

-- cost of one craft and its parts { id, count, price, source, sub }; missing = a reagent can't be bought or made.
-- A reagent of your own profession (bolts, bars) is made when that is cheaper; another profession's only when
-- it is not on sale at all.
function ns.RecipeCost(r, ctx, depth)
    depth = depth or 0
    -- ctx.memo (one re-plan, see ns.Memo): the same recipe costs the same within it; callers only read `parts`
    local memo = ctx.memo and ctx.memo.rc[depth]
    local m = memo and memo[r]
    if m then return m[1], m[2], m[3] end
    local cost, parts, missing = 0, {}, false
    local regs = r[10]
    for i = 1, #regs, 2 do
        local id, count = regs[i], regs[i + 1]
        local price, source, share = ctx.buy(id) -- share: a far vendor's trip, for the craft-or-buy choice only
        local spell = depth < 2 and makerOf(id)
        local sub = spell and ns.RECIPES[spell]
        -- only your own profession makes it, and only a recipe you know or can learn (simulation: a smith was told to
        -- smelt thorium 966 times; a bolt recipe nobody taught you was "made")
        -- never a cooldown recipe as an in-between item (review: Mooncloth "made" 68 times, Tailoring's cost hid ~150g)
        if sub and sub[1] == r[1] and not sub.cooldown and (not ctx.known or ctx.known[spell] or sub[8] == "s" or ns.LearnCost(spell, sub, ctx)) then
            local c, _, miss = ns.RecipeCost(sub, ctx, depth + 1)
            local make = not miss and (not price or c / sub[3] < price + (share or 0))
            -- make or buy keeps its last answer unless the other side is 12% better (stress F9: bolts flipped at price noise)
            local mm = ctx.makeMemo
            if mm and price and not miss then
                local buyC, makeC = price + (share or 0), c / sub[3]
                -- QA F9b: you hold the raw for a make (bought cloth): keep making. A +-20% scan crossed the 12% band and the
                -- next trip bought the stage's bolts while the cloth sat in the bags (only the make side holds: holding "buy"
                -- too kept Tailoring buying bolts for good, made bolts sit in the bags between paced makes)
                local held = false
                if ctx.have and mm[id] == "make" then
                    held = true
                    for k = 1, #sub[10], 2 do if ctx.have(sub[10][k]) < sub[10][k + 1] then held = false end end
                end
                if held then make = true
                elseif mm[id] == "make" then make = makeC < buyC * ns.MAKE_BAND elseif mm[id] == "buy" then make = makeC * ns.MAKE_BAND < buyC end
                mm[id] = make and "make" or "buy"
            end
            if make then price, source = c / sub[3], "craft" end
        end
        if not price then missing = true; price = 0 end
        cost = cost + price * count
        parts[#parts + 1] = { id = id, count = count, price = price, source = source, sub = source == "craft" and spell or nil }
    end
    if memo then memo[r] = { cost, parts, missing } end
    return cost, parts, missing
end
-- a price memo for one synchronous re-plan: prices, bags and known recipes can't change inside it. Turn it off again
-- before the ctx outlives the frame (ns.plan.ctx is read later, after bags or prices moved).
function ns.Memo(ctx) ctx.memo = { rc = { [0] = {}, {}, {} }, bp = {}, bs = {}, bt = {} }; return ctx end

-- what learning costs: 0 when known or from the start, the trainer fee, or the recipe item's price;
-- nil when it can't be learned right now (a drop not on sale, a source we don't know)
-- Reputation recipes count only when your standing is met (ctx.repOk from the game; offline: never), recipe items
-- sold only to the other faction never; ctx.noRecipeItems = "only what I can get now": recipe items only from a vendor.
function ns.LearnCost(spell, r, ctx)
    if ctx.known and ctx.known[spell] then return 0 end
    if r[8] == "s" then return 0 end
    local spec = ns.Specialization(spell)
    if spec and not (ctx.spec and ctx.spec[spec]) then return nil end
    local src = ns.Sources and ns.Sources[spell]
    if src and src.p and not (ctx.repOk and ctx.repOk(src.p[1], src.p[2])) then return nil end
    if r[8] == "t" then return math.floor(r[9] * (ns.TrainerFactor and ns.TrainerFactor() or 1) + 0.5) end -- your trainer price
    if r[8] == "i" then
        local side = ns.FACTION_RECIPES and ns.FACTION_RECIPES[r[9]]
        if side and ctx.faction and side ~= ctx.faction then return nil end
        local price, source = ctx.buy(r[9])
        -- the pattern is already in your bags (a drop, a quest, bought earlier): usable even when nobody sells it; still a
        -- cost above 0 so the step keeps saying "learn it first" (a 0 broke that - simulation)
        if ctx.have and ctx.have(r[9]) > 0 then return price or 1 end
        if ctx.noRecipeItems and source ~= "vendor" then return nil end
        if source == "snapshot" and ctx.soldPerDay and ctx.soldPerDay(r[9]) < ns.RARE_PATTERN_DAY then return nil end
        return price
    end
    return nil
end

-- what selling `units` made items gives back: the auction only takes about what sells in a day (0.9 x daily sales,
-- a few days of listing at a third of the market), the rest goes to the vendor
function ns.Refund(id, units, ctx, used)
    local vendor = ctx.vendorSell(id) or 0
    local value, where = ctx.sellWhere(id)
    if where ~= "ah" or not value then return vendor * units, "vendor" end
    local daily = ctx.soldPerDay and ctx.soldPerDay(id) or 0
    local cap = math.max(1, math.floor(daily * ns.MARKET_SHARE)) - (used and used[id] or 0) -- the market's share is for the whole route
    local ah = math.max(0, math.min(units, cap))
    if used then used[id] = (used[id] or 0) + ah end
    return value * ah + vendor * (units - ah), "ah", ah
end

-- The cheapest way from `from` to `to`: for every point the recipe with the lowest expected loss per point (cost of
-- a craft minus what the result sells for, over the chance; a recipe's price is spread over five points).
-- steps { spell, from, to, crafts, cost (net loss), spend (money out), learn }; total { cost, spend, crafts, learn,
-- recipes, gaps = points with no usable recipe, ranks = trainer ranks crossed }
-- why this recipe here: every usable recipe at one skill point with what a point costs (the author: "why green, not another?")
-- { spell, chance, perPoint (expected gold lost per point, learning spread over 5 points), learn, chosen }
function ns.Alternatives(line, skill, ctx, n, planned)
    local out = {}
    for _, spell in ipairs(lineSpells(line)) do
        local r = ns.RECIPES[spell]
        if not r.cooldown then
            local chance = ns.Chance(r, skill)
            local learn = chance >= ns.MIN_CHANCE and ns.LearnCost(spell, r, ctx)
            if learn and planned and planned[spell] then learn = 0 end -- the route learns it earlier anyway
            if learn then
                local cost, _, missing = ns.RecipeCost(r, ctx)
                if not missing then
                    local refund = ns.Refund(r[2], 20 * r[3], ctx) / 20
                    local net = math.max(0, cost - refund)
                    out[#out + 1] = { spell = spell, chance = chance, learn = learn,
                                      perPoint = net / chance + learn / 5,
                                      spend = cost / chance,
                                      score = (net + ns.CAPITAL * cost + ns.EFFORT) / chance + learn / 5 }
                end
            end
        end
    end
    table.sort(out, function(a, b) if a.score ~= b.score then return a.score < b.score end return a.spell < b.spell end)
    while #out > (n or 4) do table.remove(out) end
    return out
end

function ns.LevelPlan(line, from, to, ctx)
    local steps, learned, gaps, slowAt = {}, {}, {}, {}
    local candidates = {}
    -- every profession (the author): the capital you stand in is the base (else your home capital; Cooking without either: all
    -- capitals), plus the zones the route visits anyway (Cooking's book, the rank quest). A recipe taught or sold only in
    -- another zone costs one round trip (TRIP_COPPER) until the route goes there; one trip serves all its needs there.
    -- A recipe with no teacher on the way still wins when nothing here comes within a trip's cost.
    local caps = ctx.faction and ns.CAPITALS and ns.CAPITALS[ctx.faction] or {}
    local base = (ctx.here and caps[ctx.here] and ctx.here) or ctx.home
    local onWay = (base or line == 185) and ctx.faction and {}
    if onWay then
        for z in pairs(caps) do if not base or z == base then onWay[z] = true end end
        for _, cap in ipairs(ns.RANK_CAPS) do
            if ns.RankSpecial and from <= cap - 75 and to > cap - 75 then
                local _, p = ns.RankSpecial(line, cap, ctx.faction)
                if p then onWay[p.zone] = true end
            end
        end
    end
    local function awayZones(r, spell) -- the zones of its teachers (trainers, recipe vendors), when none is on the way
        local zones = {}
        if r[8] == "t" then -- the same trainers teachesHere counts
            local who = {}
            for _, npc in ipairs(ns.TEACHES and ns.TEACHES[spell] or {}) do who[npc] = true end
            for _, t in ipairs(ns.TRAINERS and ns.TRAINERS[r[1]] or {}) do
                if (t[6] == "N" or t[6] == ctx.faction) and (who[t[7]] or (not next(who) and t[2] >= r[4])) then
                    if onWay[t[3]] then return nil end
                    zones[#zones + 1] = t[3]
                end
            end
            return zones[1] and zones or nil
        end
        if r[8] ~= "i" or (ctx.have and ctx.have(r[9]) > 0) or select(2, ctx.buy(r[9])) ~= "vendor" then return nil end
        local v = ns.VENDOR_MATS and ns.VENDOR_MATS[r[9]]
        for _, npc in ipairs(v and v[2] or {}) do
            local p = ns.NPC_PLACES and ns.NPC_PLACES[npc]
            local side = ns.VendorSide(p)
            if side == "N" or side == ctx.faction then
                if onWay[p[2]] then return nil end
                zones[#zones + 1] = p[2]
            end
        end
        return zones[1] and zones or nil
    end
    -- the trips a recipe needs, each { z = zones (any one will do), cost }: its teacher when none is on the way, and the far
    -- vendors of its materials (the author: several items at one far vendor share ONE trip). walk() charges a trip once, like a fee,
    -- and then its zone is on the way for every later step.
    local function tripsOf(r, spell, learn, parts)
        local out, seen = {}, {}
        local function add(zs, cost) if cost > 0 and not seen[zs[1]] then seen[zs[1]] = true; out[#out + 1] = { z = zs, cost = cost } end end
        local az = learn > 0 and awayZones(r, spell)
        if az then
            local t
            for _, z in ipairs(az) do local c = ns.TripCost(z, ctx.faction, base, ctx.me, true); if not t or c < t then t = c end end
            add(az, base and t or ns.TRIP_COPPER)
        end
        local function mats(ps, d)
            for _, pt in ipairs(ps) do
                if pt.source == "vendor" and not (ctx.have and ctx.have(pt.id) > 0) then
                    local t, zs
                    if ctx.vendorTrip then t, zs = ctx.vendorTrip(pt.id) else t, zs = ns.VendorTrip(pt.id, ctx.faction, base, ctx.me) end
                    if zs then add(zs, t) end
                elseif pt.sub and d < 1 then
                    local _, sp = ns.RecipeCost(ns.RECIPES[pt.sub], ctx, 1)
                    mats(sp, d + 1)
                end
            end
        end
        mats(parts, 0)
        return out[1] and out or nil
    end
    for _, spell in ipairs(lineSpells(line)) do
        local r = ns.RECIPES[spell]
        if r[4] < to and r[7] > from and not (r.de and ctx.noDE) and not r.cooldown then
            local learn = ns.LearnCost(spell, r, ctx)
            if learn then
                local cost, parts, missing = ns.RecipeCost(r, ctx)
                if not missing then
                    local refund = ns.Refund(r[2], 20 * r[3], ctx) / 20 -- what a typical step of ~20 crafts really gets back
                    local net = math.max(0, cost - refund)
                    -- a tool you can neither buy nor have yet waits for the skill its own recipe needs (the author: a Silver Rod step
                    -- before 100, where the rod is learned)
                    local gate = 0
                    for _, tid in ipairs(ns.ToolItems(spell)) do
                        local m = not (ctx.have and ctx.have(tid) > 0) and not ctx.buy(tid) and makerOf(tid)
                        if m then gate = math.max(gate, ns.RECIPES[m][4]) end
                    end
                    -- the skill the recipe can be learned at (Sources r) may be above its orange (review: recipes planned
                    -- before their learn requirement); known and starting recipes need none
                    local src = ns.Sources and ns.Sources[spell]
                    if src and src.r and r[8] ~= "s" and not (ctx.known and ctx.known[spell]) then gate = math.max(gate, src.r) end
                    -- in-between items you make for it (bolts, modulators, powder) give points too while not grey (the author): per
                    -- craft of this recipe, n crafts of each
                    local subs = ns.SubsOf(parts)
                    candidates[#candidates + 1] = { spell = spell, r = r, net = net, cost = cost, learn = learn, parts = parts, gate = gate, subs = subs,
                                                    weight = net + ns.CAPITAL * cost + ns.EFFORT,
                                                    trips = onWay and tripsOf(r, spell, learn, parts) or nil }
                end
            end
        end
    end
    -- Your own stock is NOT credited in route choice: every way of crediting it (4 tried, 2026-12-03) made the route
    -- blink between recipes in the 1-300 simulation of all professions (Tailoring stuck at 215). Stock is used through the
    -- shopping list (owned = not bought) and the quest's "use what you have" hint instead. One exception, the finish
    -- rule below: the last points of a chapter done with a recipe you know and materials you hold.
    -- speed: a candidate can give a point only at max(gate, orange) <= s < grey, so each point scans just the candidates
    -- whose window holds it, kept in `candidates` order (the last-resort pick below breaks ties by that order)
    local pending = {}
    for i, c in ipairs(candidates) do c.idx, c.lo, pending[i] = i, math.max(c.gate, c.r[4], from), c end -- open at `from`: added in order
    table.sort(pending, function(a, b) if a.lo ~= b.lo then return a.lo < b.lo end return a.idx < b.idx end)
    local MIN_CHANCE, SPREAD, STICKY, prefer, mmax, mmin = ns.MIN_CHANCE, ns.LEARN_SPREAD, ns.STICKY, ctx.prefer, math.max, math.min
    local onWay0, byspell, commitAt, hold, HOLD = onWay, {}, ctx.commitAt, ctx.hold, ns.HOLD
    for _, cand in ipairs(candidates) do byspell[cand.spell] = cand end
    -- one pass over the points; force = that candidate for every point below E. Returns crafts per spell below E.
    local function walk(force, E)
        steps, learned, gaps, slowAt = {}, {}, {}, {}
        if onWay0 then onWay = {}; for z in pairs(onWay0) do onWay[z] = true end end
        local inRange, active, nextP = {}, {}, 1
        for s = from, to - 1 do
            local n = #active
            local k = 0
            for j = 1, n do local c = active[j]; if s < c.r[7] then k = k + 1; active[k] = c end end
            for j = n, k + 1, -1 do active[j] = nil end
            while pending[nextP] and pending[nextP].lo <= s do
                local c = pending[nextP]
                nextP = nextP + 1
                if s < c.r[7] then
                    local j = #active + 1
                    while j > 1 and active[j - 1].idx > c.idx do active[j] = active[j - 1]; j = j - 1 end
                    active[j] = c
                end
            end
            local best, bestScore
            for _, c in ipairs((force and s < E) and { force } or active) do
                local r = c.r
                local chance = s < r[5] and 1 or (r[7] - s) / mmax(1, r[7] - r[5]) -- ns.Chance inside the window
                if chance >= MIN_CHANCE then
                    local spell = c.spell
                    -- Known limit: learning a route recipe ahead can switch a later step (its fee no longer counts). Tried
                    -- 2026-12-03 and worse: route recipes free to learn (+12% gold), keeping the planned fee after learning
                    -- (4 flips a run).
                    -- the fee spread over the points it serves until green (a flat /5 kept cheap green recipes over a
                    -- better new one: Enchanting 253-265 took 55 green crafts - expert/guide comparison)
                    local learnNow = 0
                    if not learned[spell] then
                        local trip = 0
                        for _, t in ipairs(c.trips or NONE) do
                            local on = false
                            for _, z in ipairs(t.z) do if onWay[z] then on = true; break end end
                            if not on then trip = trip + t.cost end
                        end
                        -- feeOver: the true-up below (a sim A/B: capping at the points left made Leatherworking +12%)
                        learnNow = (c.learn + trip) / (c.feeOver or mmax(5, mmin(SPREAD, r[6] - s)))
                    end
                    for _, sb in ipairs(c.subs or NONE) do chance = chance + sb.n * ns.Chance(sb.r, s) end -- the in-between crafts' points
                    local score = c.weight / chance + learnNow
                    if prefer and prefer[spell] then score = score * STICKY end -- the route you're on
                    if hold and spell == hold.spell and s < hold.to then score = score * HOLD end -- the step you're on (Core.lua)
                    if commitAt and commitAt[s] == spell then score = -math.huge end -- committed route (Core.lua): kept while it gives points
                    -- scores within a hair are a tie (float noise must not flip the pick): the route's recipe, then the lower ID
                    local tol = bestScore and bestScore > -math.huge and mmax(0.01, 1e-6 * math.abs(bestScore)) or 0
                    if not bestScore or score < bestScore - tol
                        or (score <= bestScore + tol and score > -math.huge and ns.TieWins(spell, best.spell, prefer)) then best, bestScore = c, score end
                end
            end
            if not best then -- last resort: the best nearly-grey recipe, marked slow
                for _, c in ipairs(active) do
                    local chance = ns.Chance(c.r, s)
                    if chance >= 0.05 then
                        local score = c.weight / chance + (learned[c.spell] and 0 or c.learn / 5)
                        if not bestScore or score < bestScore then best, bestScore = c, score end
                    end
                end
                if best then slowAt[s] = true end
            end
            if not best then
                gaps[#gaps + 1] = s
            else
                local eff = ns.Chance(best.r, s)
                for _, sb in ipairs(best.subs or NONE) do eff = eff + sb.n * ns.Chance(sb.r, s) end
                local crafts = 1 / eff
                if s < E then inRange[best.spell] = (inRange[best.spell] or 0) + crafts end
                local last = steps[#steps]
                if last and last.spell == best.spell and last.to == s then
                    last.to, last.crafts = s + 1, last.crafts + crafts
                else
                    steps[#steps + 1] = { spell = best.spell, from = s, to = s + 1, crafts = crafts, net = best.net, unit = best.cost,
                                          learn = learned[best.spell] and 0 or best.learn, subs = best.subs }
                    learned[best.spell] = true
                    for _, t in ipairs(best.trips or NONE) do onWay[t.z[1]] = true end -- those trips happen: what else is there comes free
                end
            end
        end
        return inRange
    end
    -- Finish with what you have (the author: Enchanting 219/225, 14 Vision Dust and Enchant Bracer - Strength known, yet the
    -- plan sent him to Hgarth for Greater Defense and a Truesilver Rod for 6 points). Up to the chapter end E (the next
    -- rank cap, or the target), a known recipe whose materials you hold for the average crafts wins when it costs no more
    -- than the route's own recipes there plus what they'd make you buy: fees and tools the rest of the route doesn't use,
    -- and a trip when no teacher is in your zone. Materials the rest of the route doesn't need count at their resale value (rule 4).
    local function ownFinish(inRange, E)
        local later, laterMats, laterTools = {}, {}, {}
        for _, st in ipairs(steps) do
            if st.to > E then
                local r = ns.RECIPES[st.spell]
                later[st.spell] = true
                for k = 1, #r[10], 2 do laterMats[r[10][k]] = true end
                for _, tid in ipairs(ns.ToolItems(st.spell)) do laterTools[tid] = true end
            end
        end
        local plan, extra, trip, seen = 0, 0, false, {}
        for spell, n in pairs(inRange) do
            local c = byspell[spell]
            plan = plan + n * c.weight
            if c.learn > 0 and not later[spell] then extra = extra + c.learn; trip = trip or not teachesHere(spell, c.r, ctx) end
            for _, tid in ipairs(ns.ToolItems(spell)) do
                if not seen[tid] and not laterTools[tid] and ctx.have(tid) == 0 then extra = extra + (toolPrice(tid, ctx) or 0) end
                seen[tid] = true
            end
        end
        if extra == 0 then return nil end -- the route buys nothing new below E: nothing to save
        plan = plan + extra + (trip and ns.TRIP_COPPER or 0)
        local pick, pickCost
        for _, c in ipairs(candidates) do
            local r, n = c.r, 0
            if ctx.known[c.spell] and c.lo <= from then
                for x = from, E - 1 do
                    local ch = ns.Chance(r, x)
                    if ch < MIN_CHANCE then n = nil; break end
                    n = n + 1 / ch
                end
            else n = nil end
            if n then
                local need, mat = math.ceil(n - 1e-9), 0
                for k = 1, #r[10], 2 do
                    local id, cnt = r[10][k], r[10][k + 1]
                    if ctx.have(id) < need * cnt then n = nil end
                    -- owned stock is worth what selling it gets back (rule 4), not 0: using it up as planned changes nothing
                    if laterMats[id] then mat = mat + (ctx.buy(id) or 0) * cnt else mat = mat + ns.ResaleValue(id, ctx) * cnt end
                end
                if n then
                    local cost = n * (math.max(0, mat - ns.Refund(r[2], 20 * r[3], ctx) / 20) + ns.CAPITAL * mat + ns.EFFORT)
                    for _, tid in ipairs(ns.ToolItems(c.spell)) do
                        if ctx.have(tid) == 0 then cost = cost + (toolPrice(tid, ctx) or math.huge) end
                    end
                    if not pickCost or cost < pickCost then pick, pickCost = c, cost end
                end
            end
        end
        if pick and pickCost <= math.max(plan * 1.05, plan + 2500) then return pick end
    end
    -- a committed route still crafts from spare stock first (the author, Engineering 62: 68 Rough Blasting Powder listed to sell
    -- while the list bought Copper Tubes): a known recipe your spare materials can make takes the points they cover from
    -- `from` on, the committed step buys only the rest. Spare = beyond what the planned steps use (later stages included).
    local function ownFirst(E)
        -- reserved: what the other planned steps use, this chapter's too (sim: First Aid at 40 crafted the Linen Cloth bought
        -- for Heavy Linen Bandage into the old bandage while the new recipe waited at the trainer, then flipped back);
        -- only the candidate's own steps don't reserve (its own crafts replace them)
        local need, by = {}, {}
        for _, st in ipairs(steps) do
            local r, n = ns.RECIPES[st.spell], math.ceil(st.crafts)
            local b = by[st.spell] or {}
            by[st.spell] = b
            for k = 1, #r[10], 2 do
                local id, q = r[10][k], n * r[10][k + 1]
                need[id], b[id] = (need[id] or 0) + q, (b[id] or 0) + q
            end
        end
        local pick, pickTo = nil, from
        for _, c in ipairs(candidates) do
            local r = c.r
            local ok = ctx.known[c.spell] and c.lo <= from and #r[10] > 0 and (not commitAt or c.spell == ctx.ownSpell) -- committed: only the snapshot's own recipe
            for _, tid in ipairs(ok and ns.ToolItems(c.spell) or {}) do if ctx.have(tid) == 0 then ok = false end end
            if ok then
                local crafts, x = math.huge, from
                local mine = by[c.spell] or NONE
                for k = 1, #r[10], 2 do
                    local id = r[10][k]
                    crafts = math.min(crafts, math.floor(math.max(0, ctx.have(id) - (need[id] or 0) + (mine[id] or 0)) / r[10][k + 1]))
                end
                -- committed: never past the commitment's own end for this recipe (stress F5: +1 point on every login)
                local stop = E
                if commitAt then
                    local last
                    for s2, sp in pairs(commitAt) do if sp == c.spell and (not last or s2 > last) then last = s2 end end
                    if last then stop = mmin(E, last + 1) end
                end
                while x < stop do
                    local ch = ns.Chance(r, x)
                    if ch < MIN_CHANCE or crafts < 1 / ch then break end
                    crafts, x = crafts - 1 / ch, x + 1
                end
                -- hysteresis (the author hates the list jumping): spare stock for a point or two (left over from making in-between
                -- items) doesn't push a one-point step in front; only OWN_MIN points or the whole chapter does (sim: 7 flips)
                if x > pickTo and x - from >= ns.OWN_MIN then pick, pickTo = c, x end
            end
        end
        return pick, pickTo
    end
    local E = to
    for _, cap in ipairs(ns.RANK_CAPS) do if cap > from and cap < E then E = cap end end
    local inRange, own, ownTo = walk(nil, E), nil, nil
    -- fee true-up (the author, council): a recipe's fee (and trip) counts in full against the points it really gets on the route,
    -- not spread over up to 25 it never gets. A recipe learned for 3 points, then left for the next one, is re-costed at
    -- fee/3 and walked again (at most twice): extending the known recipe or skipping a short in-between one can win.
    for _ = 1, 2 do
        local pts, first, changed = {}, {}, false
        for _, st in ipairs(steps) do pts[st.spell] = (pts[st.spell] or 0) + (st.to - st.from); first[st.spell] = first[st.spell] or st.from end
        for spell, p in pairs(pts) do
            local c = byspell[spell]
            local f = first[spell]
            local assumed = c and (c.feeOver or mmax(5, mmin(SPREAD, c.r[6] - f)))
            -- only short uses (under 5 points): the micro-step case (the author, Engineering 118). Not 8: the sim A/B gave LW
            -- leftovers 8g -> 19g; the 5-7 point case is the extend rule below
            if c and c.learn > 0 and p < 5 and p < assumed and not (commitAt and commitAt[first[spell]] == spell) then c.feeOver, changed = mmax(1, p), true end
        end
        if not changed then break end
        inRange = walk(nil, E)
    end
    local finish = ctx.have and ctx.known and not commitAt and ownFinish(inRange, E)
    if finish then walk(finish, E)
    elseif ctx.have and ctx.known and (not commitAt or ctx.ownSpell) then -- committed: only the recipe the commitment took;
        own, ownTo = ownFirst(E)                      -- a free pick then made bought materials "stock" and the route blinked (sim)
        if own then
            walk(own, ownTo)
            for _, st in ipairs(steps) do if st.spell == own.spell and st.from < ownTo then st.own = true end end -- the commitment doesn't freeze it
        end
    end
    local total = { cost = 0, spend = 0, crafts = 0, learn = 0, recipes = 0, gaps = gaps, ranks = {}, finish = finish and E or nil, own = own and own.spell }
    -- a recipe bought for fewer than 5 points: try doing those points with a neighbour's recipe instead
    local function rangeCrafts(c, a, b)
        if a < c.lo then return nil end -- below its gate (a tool, its learn skill): it can't take those points
        local n = 0
        for x = a, b - 1 do local ch = ns.StepChance(c.r, c.subs, x); if ch <= 0 then return nil end; n = n + 1 / ch end
        return n
    end
    local i = 1
    while i <= #steps do
        local st = steps[i]
        -- only a recipe you'd still have to buy: the step you're crafting shrinks below 5 points as you level, and merging
        -- it away made the route jump mid-step (simulation: 3 jumps per run, +17% gold and leftovers)
        -- and never the step you're on (no left neighbour to absorb it: it flipped to the next recipe - simulation)
        -- A step that needs LEARNING is never one you're crafting yet, so this holds for the first step and inside a
        -- commitment too (the author, Engineering 118: "learn Flying Tiger Goggles + Tigerseye for 2 points")
        -- stress F10 / rule 7: a known recipe's micro-step in the middle (8339@115-116 between two 3938 steps) merges too
        -- a learn step of 5-7 points that the recipe before it still covers (40%+ a craft, within +30% crafts): extend
        -- that one instead (the author, Alchemy 85-90: the potion's mats were bought, Minor Fortitude reached 90 anyway)
        local short = st.learn > 0 and st.to - st.from >= 5 and st.to - st.from < 8
        -- the fewest crafts among the recipe before it and the ones you know: the same pick whether or not the step before
        -- is still on the route at this skill (sim: LW 75 flipped 3756 -> 2164 once the earlier step was trimmed away)
        local pc = short and i > 1 and byspell[steps[i - 1].spell]
        local pn = pc and ns.StepChance(pc.r, pc.subs, st.from) >= 0.4 and rangeCrafts(pc, st.from, st.to)
        if pn and pn > st.crafts * 1.3 then pn = nil end
        local kc, kn, km
        for _, c in ipairs(short and candidates or {}) do
            local n = c.learn == 0 and c.spell ~= st.spell and ns.StepChance(c.r, c.subs, st.from) >= 0.4 and rangeCrafts(c, st.from, st.to)
            local mine = ((hold and c.spell == hold.spell) or (prefer and prefer[c.spell])) and true or false -- the step you're on / your route wins
            if n and n <= st.crafts * 1.3 and not (pn and pn <= n) and (not kc or (mine and not km) or (mine == km and n < kn)) then kc, kn, km = c, n, mine end
        end
        if kc and pc and kc.spell == pc.spell then kc = nil end -- that's the extend below
        if kc then
            total.rules = (total.rules and total.rules .. " " or "") .. "extend:" .. st.spell .. ">" .. kc.spell
            st.spell, st.crafts, st.net, st.unit, st.learn, st.r = kc.spell, kn, kc.net, kc.cost, 0, nil
            i = i + 1
        elseif pn and pn <= st.crafts * 1.3 then
            total.rules = (total.rules and total.rules .. " " or "") .. "extend:" .. st.spell .. ">" .. pc.spell
            steps[i - 1].crafts, steps[i - 1].to = steps[i - 1].crafts + pn, st.to
            table.remove(steps, i)
        elseif st.to - st.from < 5 and (st.learn > 0 or (i > 1 and i < #steps)) then
            local mine = st.net * st.crafts + st.learn + (ns.CAPITAL * st.unit + ns.EFFORT) * st.crafts
            local bestJ, bestCost, bestN, bestC
            local anyJ, anyCost, anyN -- rule 7 (stress F2/F3): no learn row under 5 points; the cheapest neighbour takes it whatever the price
            for _, j in ipairs({ i - 1, i + 1 }) do
                local nb = steps[j]
                local c = nb and byspell[nb.spell]
                local n = c and rangeCrafts(c, st.from, st.to)
                if n then
                    local cost = n * c.weight
                    if not anyCost or cost < anyCost then anyJ, anyCost, anyN = j, cost, n end
                    if cost <= math.max(mine * 1.05, mine + 2500) and (not bestCost or cost < bestCost) then bestJ, bestCost, bestN = j, cost, n end
                end
            end
            -- or a recipe you already know (the one you were crafting: top it up), when no neighbour can
            if not bestJ then
                for _, c in ipairs(candidates) do
                    local n = c.learn == 0 and c.spell ~= st.spell and rangeCrafts(c, st.from, st.to)
                    if n then
                        local cost = n * c.weight
                        if cost <= math.max(mine * 1.3, mine + 500) and (not bestCost or cost < bestCost) then bestCost, bestN, bestC = cost, n, c end
                    end
                end
            end
            if not bestJ and not bestC and anyJ and i < #steps then bestJ, bestN = anyJ, anyN end -- (the last step may stay short)
            if bestC then
                total.rules = (total.rules and total.rules .. " " or "") .. "noShortLearn:" .. st.spell .. ">" .. bestC.spell
                st.spell, st.crafts, st.net, st.unit, st.learn, st.r = bestC.spell, bestN, bestC.net, bestC.cost, 0, nil
                i = i + 1
            elseif bestJ then
                local nb = steps[bestJ]
                total.rules = (total.rules and total.rules .. " " or "") .. "merge:" .. st.spell .. ">" .. nb.spell
                nb.crafts = nb.crafts + bestN
                if bestJ < i then nb.to = st.to else nb.from = st.from end
                table.remove(steps, i)
                i = math.max(1, i - 1)
            else
                i = i + 1
            end
        else
            i = i + 1
        end
    end
    local k = 2
    while k <= #steps do
        local a, b = steps[k - 1], steps[k]
        if a.spell == b.spell and a.to == b.from then
            a.to, a.crafts = b.to, a.crafts + b.crafts
            table.remove(steps, k)
        else k = k + 1 end
    end
    -- split a step at a rank cap (75/150/225): crafts past the cap give no skill until you train the next rank
    -- (the author: "69-79, craft 17" with the cap at 75 -> he'd craft past 75 for nothing)
    local capAt = {}
    for _, cap in ipairs(ns.RANK_CAPS) do capAt[cap] = true end
    k = 1
    while k <= #steps do
        local st = steps[k]
        local cut
        for x = st.from + 1, st.to - 1 do if capAt[x] then cut = x; break end end
        local c = cut and byspell[st.spell]
        if c then
            local a = 0
            for x = st.from, cut - 1 do a = a + 1 / math.max(ns.StepChance(c.r, st.subs, x), 0.05) end
            local rest = math.max(0, st.crafts - a)
            local second = {}
            for key, v in pairs(st) do second[key] = v end
            st.to, st.crafts = cut, a
            second.from, second.crafts, second.learn = cut, rest, 0
            table.insert(steps, k + 1, second)
        end
        k = k + 1
    end
    local seen = {}
    for _, st in ipairs(steps) do
        st.learn = seen[st.spell] and 0 or (byspell[st.spell] and byspell[st.spell].learn or st.learn)
        seen[st.spell] = true
    end
    for _, st in ipairs(steps) do
        for x = st.from, st.to - 1 do if slowAt[x] then st.slow = true end end
    end
    local used, toolSeen = {}, {}
    local wall = gaps[1] -- first point with no usable recipe
    total.reach = wall or to
    for _, st in ipairs(steps) do
        st.afterGap = wall and st.from > wall or nil
        -- buy for bad luck too: yellow/green skill-ups are a coin toss, so the average leaves you short about half the time
        -- (the author kept topping up). Each point is a geometric try: variance (1-p)/p^2; add LUCK_Z standard deviations.
        local var = 0
        for x = st.from, st.to - 1 do local p = math.min(1, math.max(ns.StepChance(st.r or ns.RECIPES[st.spell], st.subs, x), 0.05)); var = var + (1 - p) / (p * p) end
        st.mean = st.crafts
        st.crafts = ns.WithMargin(st.crafts, var)
        local r = st.r or ns.RECIPES[st.spell]
        local back = ns.Refund(r[2], st.crafts * r[3], ctx, used)
        -- a tool you don't have yet: its price (vendor, auction, or what making it costs) on the first step that needs it
        local toolCost = 0
        for _, tid in ipairs(ns.ToolItems(st.spell)) do
            if not toolSeen[tid] and not (ctx.have and ctx.have(tid) > 0) then
                local price, maker = toolPrice(tid, ctx)
                if price then toolCost = toolCost + price; st.tools = st.tools or {}; st.tools[#st.tools + 1] = { id = tid, price = price, make = maker } end
            end
            toolSeen[tid] = true
        end
        toolSeen[r[2]] = true -- this step makes its item: if it's a tool, later steps have it
        st.toolCost = toolCost
        st.cost = math.max(0, st.unit * st.crafts - back) + st.learn + toolCost
        st.spend = st.unit * st.crafts + st.learn + toolCost
        if not st.afterGap then
            total.cost, total.spend, total.crafts = total.cost + st.cost, total.spend + st.spend, total.crafts + st.crafts
            if st.learn > 0 then total.learn, total.recipes = total.learn + st.learn, total.recipes + 1 end
        end
    end
    for _, cap in ipairs(ns.RANK_CAPS) do if cap > from and cap < to then total.ranks[#total.ranks + 1] = cap end end
    return steps, total
end

-- Inside a commitment a skill-up or a bag change only refreshes the route (council step 2, the author: "keep crafting from what's
-- in the bags along the committed plan"): the same steps from `from` on, the current one shortened with its crafts
-- counted again. nil = can't (the current recipe gives no points here any more): then a real re-plan.
function ns.TrimSteps(steps, from, ctx)
    local out = {}
    for _, st in ipairs(steps or {}) do
        if st.to > from and not st.afterGap then
            local c = {}
            for k, v in pairs(st) do c[k] = v end
            if ctx.known and ctx.known[c.spell] then c.learn = 0 end
            local u, _, miss = ns.RecipeCost(ns.RECIPES[c.spell], ctx) -- the same steps at today's prices (the money is live)
            if not miss then c.unit = u end
            if c.from < from then
                local r = ns.RECIPES[c.spell]
                local mean, var = 0, 0
                for x = from, c.to - 1 do
                    local p = ns.StepChance(r, c.subs, x) -- the in-between crafts' points too, as LevelPlan counted them
                    if p <= 0 then return nil end
                    p = math.max(p, 0.05)
                    local pv = math.min(p, 1)
                    mean, var = mean + 1 / p, var + (1 - pv) / (pv * pv)
                end
                c.from, c.mean, c.crafts = from, mean, ns.WithMargin(mean, var)
            end
            c.spend = c.unit * c.crafts + c.learn + (c.toolCost or 0)
            c.cost = math.max(0, c.unit * c.crafts - (ns.Refund(ns.RECIPES[c.spell][2], c.crafts * ns.RECIPES[c.spell][3], ctx))) + c.learn + (c.toolCost or 0)
            out[#out + 1] = c
        end
    end
    return out[1] and out or nil
end

-- the usual ranges from scratch (as a new character would: only starting recipes known), plus your own from-now
-- ctxFresh: the same prices with known = nil
function ns.CostTable(line, ctxFresh)
    local rows = {}
    for _, rg in ipairs(ns.RANGES) do
        local _, t = ns.LevelPlan(line, rg[1], rg[2], ctxFresh)
        local fee = ns.RankFees and ns.RankFees(line, rg[1] == 1 and 0 or rg[1], rg[2]) or 0 -- a range from a cap trains the rank above it
        t.cost, t.spend = t.cost + fee, t.spend + fee
        rows[#rows + 1] = { from = rg[1], to = rg[2], cost = t.cost, spend = t.spend, crafts = t.crafts, recipes = t.recipes, gaps = #t.gaps }
    end
    return rows
end

-- What to buy for a plan, down to raw materials, plus what you make on the way.
-- { id, count, price, source, total, spell (crafted) }; vendor items first, then the auction, then by total.
-- count = enough for bad luck (crafts with the LUCK_Z margin); min = enough on average. Buy up to count, but top up
-- only when you're below min: a failed craft eats into the margin instead of asking for "one more" every time
-- (simulation: after every craft without a skill-up the list asked for one craft's worth, gone again after the next).
local shopping
-- the bad-luck margin is for the whole list, not added up step by step: the sum of the steps' margins was far more than
-- one margin for their total (expert review: ~168g of leftovers over 8 professions). Each step keeps its average crafts
-- and gets a share of one pooled margin (by its variance); a single step is unchanged.
local function pooled(steps)
    if #steps < 2 or ns.LUCK_Z <= 0 then return steps end
    local sumVar, vars = 0, {}
    for i, st in ipairs(steps) do
        local m = st.mean and (st.crafts - st.mean) / ns.LUCK_Z or 0
        vars[i] = m > 0 and m * m or 0
        sumVar = sumVar + vars[i]
    end
    if sumVar <= 0 then return steps end
    local margin, out = ns.LUCK_Z * math.sqrt(sumVar), {}
    for i, st in ipairs(steps) do
        if st.mean then
            local c = {}
            for k, v in pairs(st) do c[k] = v end
            c.crafts = math.max(math.ceil(st.mean - 1e-9), math.ceil(st.mean + margin * vars[i] / sumVar - 1e-9))
            out[i] = c
        else out[i] = st end
    end
    return out
end
ns.SPARE_MAX_PRICE = 5000 -- 50s: cheaper than that, carry 3+ spare (cheaper than a flight back)
function ns.Shopping(steps, ctx)
    local list = shopping(pooled(steps), ctx, false)
    local avg = {}
    for _, it in ipairs(shopping(steps, ctx, true)) do avg[it.id] = it.count end
    for _, it in ipairs(list) do
        it.min = math.min(it.count, avg[it.id] or it.count)
        -- cheap reagents (vendor or auction, up to ns.SPARE_MAX_PRICE each): a few spare, so bad luck or a re-plan doesn't
        -- send you on a flight for 2-3 of them (the author: 25/27 Hot Spices; 3 Soul Dust short, a trip to Thunder Bluff and back)
        if not it.recipe and it.source ~= "craft" and it.source ~= "farm" and it.count >= 2 and (it.price or 0) > 0 and it.price <= ns.SPARE_MAX_PRICE then
            it.count = it.count + (it.count >= 20 and 4 or 3) -- 3-4 spare, as the author asked (not a percentage: 400 cloth would carry 60)
        end
    end
    return list
end
-- what's left to buy of a shopping item when you own `owned`
function ns.LeftToBuy(it, owned)
    if owned >= (it.min or it.count) then return 0 end
    return math.max(0, it.count - owned)
end
shopping = function(steps, ctx, average)
    local need, info, make, uses = {}, {}, {}, {}
    local function add(part, qty, spell)
        if spell then -- which recipes this material is for (the author: "Buzzard Wing" and "Barbecued Buzzard Wing" looked like one thing)
            local u = uses[part.id] or {}
            uses[part.id] = u
            if not u[spell] then u[spell] = true; u[#u + 1] = spell end
        end
        if part.source == "craft" then
            local m = make[part.id] or { count = 0, spell = part.sub, price = part.price, depth = 0 }
            m.count, make[part.id] = m.count + qty, m
        else
            need[part.id], info[part.id] = (need[part.id] or 0) + qty, part
        end
    end
    for _, st in ipairs(steps) do
        if st.afterGap then break end -- nothing to buy for points the route can't reach
        local r = ns.RECIPES[st.spell]
        local _, parts = ns.RecipeCost(r, ctx)
        local crafts = (average and st.mean) and math.ceil(st.mean - 1e-9) or st.crafts
        for _, part in ipairs(parts) do add(part, part.count * crafts, st.spell) end
        if st.learn > 0 and r[8] == "i" then
            local price, source = ctx.buy(r[9])
            add({ id = r[9], price = price or 0, source = source, recipe = true }, 1)
        end
        for _, t in ipairs(st.tools or {}) do
            local price, source = ctx.buy(t.id)
            if price then add({ id = t.id, price = price, source = source }, 1)
            elseif t.make then add({ id = t.id, price = t.price, source = "craft", sub = t.make }, 1) end
        end
    end
    -- what this list's own skill steps make (the author, Engineering 79: a Coarse Blasting Powder step to 94 makes far more than
    -- the 15 Coarse Dynamite needs): that covers the in-between need first, nothing is crafted or bought twice
    local made = {}
    for _, st in ipairs(steps) do
        if st.afterGap then break end
        local r = ns.RECIPES[st.spell]
        if r[2] > 0 then made[r[2]] = (made[r[2]] or 0) + ((average and st.mean) and math.ceil(st.mean - 1e-9) or st.crafts) * r[3] end
    end
    -- expand what you make, whole crafts only (a recipe making 2 still needs a whole craft for 1)
    local expanded = {}
    for _ = 1, 4 do
        local any = false
        local ids = {}
        for id in pairs(make) do ids[#ids + 1] = id end
        table.sort(ids)
        for _, id in ipairs(ids) do
            local m = make[id]
            -- in-between items you already have (bolts in your bags) need no raw material (the author: 108 bolts in the bags,
            -- the list still asked for 432 Silk Cloth to make them)
            local own = ctx.have and ctx.have(id) or 0
            local crafts = math.ceil(math.max(0, m.count - own - (made[id] or 0)) / ns.RECIPES[m.spell][3] - 1e-9)
            local done = expanded[id] or 0
            if crafts > done then
                any = true
                expanded[id] = crafts
                local _, subParts = ns.RecipeCost(ns.RECIPES[m.spell], ctx, 1)
                for _, sp in ipairs(subParts) do add(sp, sp.count * (crafts - done), m.spell) end
            end
        end
        if not any then break end
    end
    local list = {}
    for id, count in pairs(need) do
        local p = info[id]
        count = math.ceil(count - 1e-9)
        list[#list + 1] = { id = id, count = count, price = p.price, source = p.source or "none", total = p.price * count, recipe = p.recipe, uses = uses[id] }
    end
    for id, m in pairs(make) do
        local count = math.ceil(m.count - 1e-9)
        list[#list + 1] = { id = id, count = count, price = m.price, source = "craft", total = m.price * count, spell = m.spell, uses = uses[id], fromSteps = made[id] }
    end
    local order = { vendor = 1, ah = 2, snapshot = 2, external = 2, farm = 2, craft = 3, none = 4 }
    table.sort(list, function(a, b)
        local oa, ob = order[a.source] or 4, order[b.source] or 4
        if oa ~= ob then return oa < ob end
        if a.total ~= b.total then return a.total > b.total end
        return a.id < b.id
    end)
    return list
end

-- Recipes you don't get from a trainer: reputation, limited vendors, drops, quests, world objects.
-- sources = Data_Sources (s = letters T V D Q O C, r = skill, i = recipe item, p = {faction, standing},
-- v = {{npc, zone, side}}, q = {{quest, zone, side, level}}). side "A"/"H"; mine = the player's side.
-- Each row: { spell, kind ("rep"/"vendor"/"drop"/"quest"/"world"), skill, item, rep, vendors, quests, otherSide,
-- known, profit (per craft at today's prices, nil when unknown) }
local KIND_ORDER = { rep = 1, vendor = 2, quest = 3, drop = 4, world = 5 }
function ns.RareRecipes(line, mine, ctx)
    local out = {}
    local src = ns.Sources or {}
    for _, spell in ipairs(lineSpells(line)) do
        local r, s = ns.RECIPES[spell], src[spell]
        if s and s.s and not s.s:find("^T") and s.s:find("[VDQO]") then
            local kind = s.p and "rep" or s.s:find("V") and "vendor" or s.s:find("Q") and "quest" or s.s:find("D") and "drop" or "world"
            local vendors, quests, other = {}, {}, true
            for _, v in ipairs(s.v or {}) do
                if v[3] == "" or v[3] == mine then vendors[#vendors + 1] = v; other = false end
            end
            for _, q in ipairs(s.q or {}) do
                if q[3] == "" or q[3] == mine then quests[#quests + 1] = q; other = false end
            end
            local side = s.i and ns.FACTION_RECIPES and ns.FACTION_RECIPES[s.i]
            if side and side ~= mine then other = true end
            if not s.v and not s.q and not (side and side ~= mine) then other = false end -- drops and world objects: everyone
            local profit
            if ctx then
                local cost, _, missing = ns.RecipeCost(r, ctx)
                local value = ctx.sellBest and ctx.sellBest(r[2])
                if not missing and value then profit = value * r[3] - cost end
            end
            local item = s.i or (r[8] == "i" and r[9]) or nil
            local drops = item and ns.DROPS and ns.DROPS[item]
            local world = item and ns.WORLD and ns.WORLD[item]
            local it = item and ns.ITEMS and ns.ITEMS[item]
            local onAH = it and (it[3] > 0 or it[4] > 0)
            -- no vendor, quest, reputation, known drop, world drop or auction trace: probably not obtainable in Forever yet
            local unavailable = not s.p and #vendors == 0 and #quests == 0 and not drops and not world and not onAH and not other
            out[#out + 1] = { spell = spell, kind = kind, skill = s.r or r[4], item = item, rep = s.p, vendors = vendors, quests = quests,
                              drops = drops, world = world, unavailable = unavailable, favor = s.m,
                              otherSide = other, known = ctx and ctx.known and ctx.known[spell] or false, profit = profit }
        end
    end
    table.sort(out, function(a, b)
        if a.otherSide ~= b.otherSide then return not a.otherSide end
        if KIND_ORDER[a.kind] ~= KIND_ORDER[b.kind] then return KIND_ORDER[a.kind] < KIND_ORDER[b.kind] end
        if a.skill ~= b.skill then return a.skill < b.skill end
        return a.spell < b.spell
    end)
    return out
end

-- "12g 40s 5c" (copper in, short text out); g/s/c colours like the game's money
function ns.Money(c, plain)
    c = math.floor((c or 0) + 0.5)
    local g, s, k = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
    local G, S, K = plain and "g" or "|cffffd100g|r", plain and "s" or "|cffc7c7cfs|r", plain and "c" or "|cffeda55fc|r"
    if g > 0 then return g .. G .. (s > 0 and (" " .. s .. S) or "") end
    if s > 0 then return s .. S .. (k > 0 and (" " .. k .. K) or "") end
    return k .. K
end

-- The money story of a plan: cash = gold you need up front (materials + recipes), back = what selling the crafts
-- returns, net = cash - back, worst = net if nothing sells at the auction (vendor only), ahShare = part of the
-- spend that only comes back through the auction (warn above one half).
-- a given route (a reference route: { { spell, from, to } }) at today's prices, the same way ours is costed: crafts from the
-- recipe's colours, learning fees, refunds. Steps the data can't cost are counted in `unknown` (for the guide comparison)
function ns.RouteCost(line, route, ctx)
    local steps, unknown, learned = {}, 0, {}
    for _, g in ipairs(route) do
        local r = ns.RECIPES[g.spell]
        local cost, parts, missing
        if r then cost, parts, missing = ns.RecipeCost(r, ctx) end
        local subs = g.subs or ns.SubsOf(parts) -- the in-between crafts' points, as LevelPlan counts them (QA 12-05)
        local crafts, var = 0, 0
        for x = g.from, g.to - 1 do
            local ch = r and ns.StepChance(r, subs, x) or 0
            if ch <= 0 then crafts = nil; break end
            local cv = math.min(ch, 1)
            crafts, var = crafts + 1 / ch, var + (1 - cv) / (cv * cv)
        end
        if crafts then crafts = crafts + math.min(ns.LUCK_Z * math.sqrt(var), math.max(ns.MARGIN_MIN, ns.MARGIN_SHARE * crafts)) end -- the same margin for bad luck as our own route
        local learn = r and (learned[g.spell] and 0 or ns.LearnCost(g.spell, r, ctx))
        local pp = r and not learn and r[8] == "i" and ns.PATTERN_PRICE and ns.PATTERN_PRICE[r[9]]
        if pp then learn = pp[1] end -- the guide's special-vendor pattern (we can't place the vendor, the guide's reader finds them)
        if not r or missing or not crafts or not learn then unknown = unknown + (g.to - g.from)
        else
            learned[g.spell] = true
            local toolCost = 0
            for _, tid in ipairs(ns.ToolItems(g.spell)) do
                if not learned[-tid] then learned[-tid] = true; toolCost = toolCost + (ctx.buy(tid) or 0) end
            end
            learned[-(r[2] or 0)] = true -- made on the way: later steps have it
            steps[#steps + 1] = { spell = g.spell, from = g.from, to = g.to, crafts = math.ceil(crafts), unit = cost, learn = learn, toolCost = toolCost }
        end
    end
    local m = ns.PlanMoney(steps, ctx)
    m.unknown = unknown
    return m
end

function ns.PlanMoney(steps, ctx)
    local m = { cash = 0, back = 0, net = 0, worst = 0, ahBack = 0 }
    local used = {}
    for _, st in ipairs(steps) do
        if st.afterGap then break end
        local r = ns.RECIPES[st.spell]
        local refund, where = ns.Refund(r[2], st.crafts * r[3], ctx, used)
        local vendor = (ctx.vendorSell(r[2]) or 0) * r[3]
        local back = math.min(st.unit * st.crafts, refund) -- what sells back beyond the cost isn't "back"
        m.cash = m.cash + st.unit * st.crafts + st.learn + (st.toolCost or 0)
        m.back = m.back + back
        m.worst = m.worst + math.max(0, st.unit - vendor) * st.crafts + st.learn + (st.toolCost or 0)
        if where == "ah" then m.ahBack = m.ahBack + math.max(0, back - vendor * st.crafts) end
    end
    m.net = m.cash - m.back
    m.ahShare = m.cash > 0 and m.ahBack / m.cash or 0
    return m
end
