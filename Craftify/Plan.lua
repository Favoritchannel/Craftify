-- Craftify. Copyright (c) 2026 Favoritchannel. License: GPL-2.0-or-later (see LICENSE and NOTICE).
-- Craftify, the rules: the cheapest way to level a profession, what it costs for the usual ranges, and the recipes
-- most players never hear of. Pure Lua (no game calls): the offline test runs this file as it is.
-- Recipes and skill-up colours: Data_Recipes.lua (Forever client data). ctx carries the prices (Prices.lua).
local _, ns = ...
ns = ns or CraftifyNS -- the offline test passes the namespace this way

ns.LINES = { 171, 164, 333, 202, 165, 197, 185, 129, 186 } -- alchemy, smithing, enchanting, engineering, leather, tailoring, cooking, first aid, mining
ns.MINING = 186 -- smelting levels it; points no smelt gives are mined by hand (a gap here is a gathering step, not a dead end)
ns.LEARN_SPREAD = 25                                          -- a recipe's fee counts over at most this many points
ns.RANK_CAPS = { 75, 150, 225, 300 }                         -- learn the next rank from a trainer at these skills
ns.RANGES = { { 1, 75 }, { 1, 150 }, { 1, 225 }, { 1, 300 }, { 75, 150 }, { 150, 225 }, { 225, 300 } }
ns.CUT = 0.05                                                -- auction house cut on a sale
ns.LUCK_Z = 0.67                                             -- crafts to buy for: enough 3 times out of 4 (0 = the average)
ns.CORE_EDGE = 0.8                                          -- the base route's recipe (Data_Core.lua) wins unless another is 20%+ cheaper today, fees and trips in
ns.STICKY = 0.85                                            -- a recipe already on your route wins unless another is 15%+ cheaper
ns.HOLD = 0.7                                               -- the step you're on keeps its points unless another is 30%+ cheaper
-- Recipes only one specialization can learn: the trainer's six leatherworking recipes, and every pattern or plan whose
-- item asks for a specialization spell (VMaNGOS item_template.required_spell). Engineering schools: by name below.
ns.SPEC_SPELLS = {}
for spec, list in pairs({
    Dragonscale = { 10619, 10650, 19050, 19054, 19060, 19077, 19085, 19089, 19094, 19106, 19107, 20855, 24654,
        22926, 23708, 24703 },
    Elemental = { 10630, 10632, 19059, 19061, 19067, 19076, 19078, 19079, 19090, 19095, 19101, 20854,
        22928, 23710, 26279 },
    Tribal = { 10621, 10647, 19053, 19062, 19063, 19066, 19068, 19073, 19074, 19080, 19081, 19084,
        19086, 19087, 19097, 19104, 20853, 22927, 23709 },
    Armorsmith = { 15296, 16650, 16655, 16660, 16661, 16667, 16724, 16728, 16729, 16741, 16742, 16744,
        16745, 16746, 20872, 20873, 20874, 20876, 23636, 23637, 24399, 27829 },
    Weaponsmith = { 15292, 15294, 16965, 16986, 16987, 16995, 23638, 23639 },
    Swordsmith = { 16978, 16985, 16990, 16992, 20890, 23652, 27832 },
    Hammersmith = { 16973, 16983, 16988, 16993, 23650, 27830 },
    Axesmith = { 16970, 16991, 16994, 20897, 23653 },
}) do for _, s in ipairs(list) do ns.SPEC_SPELLS[s] = spec end end
ns.SPEC_ITEMS = { -- classic engineering devices only one school can make (by the item made)
    ["Gnomish Battle Chicken"] = "Gnomish", ["Gnomish Mind Control Cap"] = "Gnomish", ["Gnomish Harm Prevention Belt"] = "Gnomish",
    ["Gnomish Rocket Boots"] = "Gnomish", ["Gnomish Goggles"] = "Gnomish", ["Gnomish Shrink Ray"] = "Gnomish",
    ["Gnomish Death Ray"] = "Gnomish", ["Gnomish Net-o-Matic Projector"] = "Gnomish", ["World Enlarger"] = "Gnomish",
    ["Ultrasafe Transporter: Gadgetzan"] = "Gnomish",
    ["Goblin Bomb Dispenser"] = "Goblin", ["Goblin Dragon Gun"] = "Goblin", ["Goblin Mortar"] = "Goblin",
    ["Goblin Rocket Helmet"] = "Goblin", ["Goblin Rocket Boots"] = "Goblin", ["Goblin Sapper Charge"] = "Goblin",
    ["The Big One"] = "Goblin", ["Dimensional Ripper - Everlook"] = "Goblin", ["Gnomish Alarm-O-Bot"] = "Gnomish" }

-- tools in the bags, not used up: { item id } per recipe (rods by enchanting band, the stone for transmutes, ...)
local RODS = { { 100, 6218 }, { 155, 6339 }, { 220, 11130 }, { 290, 11145 }, { 999, 16207 } } -- Runed Copper/Silver/Golden/Truesilver/Arcanite Rod
ns.ROD_ITEMS = {}
for _, b in ipairs(RODS) do ns.ROD_ITEMS[b[2]] = true; b[3] = { b[2] } end
-- shared read-only lists: callers only iterate them (no table per call)
local NO_TOOLS, HAMMER, HAMMER_SPANNER, STONE = {}, { 5956 }, { 5956, 6219 }, { 9149 }
local function baseTools(spell)
    local r = ns.RECIPES and ns.RECIPES[spell]
    if not r then return NO_TOOLS end
    local exact = ns.RECIPE_TOOLS and ns.RECIPE_TOOLS[spell] -- the world DB's tools (Fixes.lua); else the rules below
    if exact then return exact end
    if r[1] == 333 and r[2] == 0 then for _, b in ipairs(RODS) do if (r.r4data or r[4]) < b[1] then return b[3] end end end
    if r[1] == 164 then return HAMMER end                        -- Blacksmith Hammer
    if r[1] == 202 and r[4] >= 50 then return HAMMER_SPANNER end -- Blacksmith Hammer, Arclight Spanner
    if r[1] == 171 and ns.Tool(spell) then return STONE end      -- Philosopher's Stone
    return NO_TOOLS
end
-- a special station (Data_Stations.lua) is a tool too: the ready station item, bought at the auction
local withStation = {}
function ns.ToolItems(spell)
    local base = baseTools(spell)
    local f = ns.STATION and ns.STATION[spell]
    local item = f and ns.STATION_ITEM and ns.STATION_ITEM[f]
    if not item then return base end
    if not withStation[spell] then
        local t = { item }
        for _, x in ipairs(base) do t[#t + 1] = x end
        withStation[spell] = t
    end
    return withStation[spell]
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
                        Armorsmith = 9788, Weaponsmith = 9787, Swordsmith = 17039, Hammersmith = 17040, Axesmith = 17041 }
function ns.Specialization(spell)
    local r = ns.RECIPES and ns.RECIPES[spell]
    if not r or r[4] < 200 then return nil end -- specializations start at 200
    if ns.SPEC_SPELLS[spell] then return ns.SPEC_SPELLS[spell] end
    local it = ns.ITEMS and ns.ITEMS[r[2]]
    return it and ns.SPEC_ITEMS[it[1]] or nil
end
-- How a plan weighs things, beyond the money you finally lose: every craft costs a little time, and money you must
-- put in up front is a risk (the auction may not take all of it). Tuned so plans look like a seasoned player's.
ns.EFFORT = 100     -- copper-equivalent of one extra craft: long green grinds lose
ns.CAPITAL = 0.15   -- share of the up-front cost counted as risk
-- what share of an item's daily auction sales the whole route may count on selling (was 0.9: the planner bought 465g of
-- Mooncloth Bags to sell back; 5-10% is realistic, a quarter is already generous)
ns.MARKET_SHARE = 0.10 -- 5-10% is realistic
-- Tried: counting only the part a vendor won't pay back as risk. The simulation spent 27% more gold up front
-- (vendor-cycling recipes), so the whole up-front cost stays weighted.
ns.TRIP_COPPER = 10000 -- one round trip to another zone for a recipe taught or sold only there
ns.OWN_MIN = 5 -- spare stock takes the lead of the route only for this many points or more (short ones were the main source of route flips)
ns.MAKE_BAND = 1.12 -- make-or-buy hysteresis (ctx.makeMemo, your own plans only)
ns.MIN_CHANCE = 0.12 -- below this (8+ crafts a point) a nearly grey recipe isn't a real way up: count the point as a gap
ns.DP_PICK, ns.LEGACY_REPAIR, ns.SWITCH_CRAFT = 2, true, 10 -- the DP pick (2 = both pickers, the cheaper by the plan's own weight; 1 = DP only), the old repair passes, the cost of a recipe switch in crafts
ns.DP_CHANCE = true -- the DP prices points with ns.Chance (for the DP only; in sim300: Enchanting -6%, Alchemy -1%, 0 flips)

-- r = RECIPES entry: { line, item made, count, orange, yellow, green, grey, how, how value, reagents }
function ns.Colour(r, skill)
    if skill < r[4] then return "red" end
    if skill < r[5] then return "orange" end
    if skill < r[6] then return "yellow" end
    if skill < r[7] then return "green" end
    return "grey"
end

-- chance that one craft gives a point (the game's rule): orange always, grey never, yellow-green falling in a line
-- crafts to buy for a step: the average plus LUCK_Z standard deviations, capped at max(2 crafts, 15%)
ns.MARGIN_SHARE, ns.MARGIN_MIN = 0.15, 2
-- z from the cost of running short (newsvendor). cr = C_short / (C_short + C_over), z = the normal quantile
-- of cr from this table (no math library), clamped to [0, 1.3]. Unknown costs: LUCK_Z.
ns.Z_TABLE = { { 0.5, 0 }, { 0.55, 0.126 }, { 0.6, 0.253 }, { 0.65, 0.385 }, { 0.7, 0.524 }, { 0.75, 0.674 }, { 0.8, 0.842 },
               { 0.84, 0.994 }, { 0.87, 1.126 }, { 0.89, 1.227 }, { 0.9, 1.282 }, { 0.9032, 1.3 } }
ns.SHORT_NEAR = 25 -- x EFFORT = TravelCopper(60): running short where the source is next door costs a walk to the AH (sim300 A/B: 5, 25, 100)
function ns.MarginZ(cShort, cOver)
    if not (cShort and cOver) or cShort <= 0 then return ns.LUCK_Z end
    if cOver <= 0 then return 1.3 end -- a spare unit loses nothing: buy for bad luck
    local cr, T = cShort / (cShort + cOver), ns.Z_TABLE
    if cr <= T[1][1] then return 0 end
    for i = 2, #T do
        if cr <= T[i][1] then local a, b = T[i - 1], T[i]; return a[2] + (b[2] - a[2]) * (cr - a[1]) / (b[1] - a[1]) end
    end
    return 1.3
end
-- a step's z, once per plan (stored in st.z, kept by TrimSteps): C_short = the return trip to the dearest-to-reach source
-- from the planned craft zone (ctx.home, never where you stand), SHORT_NEAR x EFFORT when it is there; C_over = what a
-- spare craft's materials lose (price - ResaleNet). nil (LUCK_Z) without a home.
function ns.StepZ(parts, ctx)
    if not (ctx and ctx.home and parts and parts[1]) then return nil end
    local short, over = ns.SHORT_NEAR * ns.EFFORT, 0
    for _, pt in ipairs(parts) do
        if pt.source == "vendor" then short = math.max(short, (ns.VendorTrip(pt.id, ctx.faction, ctx.home))) end
        over = over + (pt.price or 0) * pt.count - (pt.id > 0 and ns.ResaleNet(pt.id, pt.count, ctx) or 0)
    end
    return ns.MarginZ(short, over)
end
-- the floor: an uncertain step of 3+ crafts carries at least one spare craft (once per step: a recount re-derives it, it
-- never stacks); the cap max(2 crafts, 15%) stays
ns.MARGIN_FLOOR = 1
function ns.WithMargin(mean, var, z)
    local m = math.min((z or ns.LUCK_Z) * math.sqrt(var), math.max(ns.MARGIN_MIN, ns.MARGIN_SHARE * mean))
    if var > 0 and mean >= 3 then m = math.max(m, ns.MARGIN_FLOOR) end
    return math.ceil(mean + m - 1e-9)
end
-- The prior: the straight line (grey - skill) /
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
-- Runtime learning: per profession and band of the prior (0 = 0-9% .. 9 = 90-99%), CraftifyDB.chanceObs[line][band] =
-- { crafts, skill-ups, sum of the prior's chances } from your own yellow/green crafts (account-wide). Once a band has
-- CHANCE_MIN crafts its chances are scaled by (ups + K) / (expected + K): shrinkage towards the prior, K = CHANCE_K_OBS.
ns.CHANCE_MIN, ns.CHANCE_K_OBS = 20, 10
local function band(p) return math.min(9, math.floor(p * 10)) end
function ns.ChanceAdjBuild()
    ns.chanceAdj = {}
    local obs = CraftifyDB and CraftifyDB.chanceObs
    for line, bands in pairs(type(obs) == "table" and obs or {}) do
        for b, o in pairs(bands) do
            if type(o) == "table" and (o[1] or 0) >= ns.CHANCE_MIN then
                ns.chanceAdj[line] = ns.chanceAdj[line] or {}
                ns.chanceAdj[line][b] = ((o[2] or 0) + ns.CHANCE_K_OBS) / ((o[3] or 0) + ns.CHANCE_K_OBS)
            end
        end
    end
end
-- chanceV: the factors the planner reads are frozen; new crafts wait in chanceObs and are merged only at a
-- breakpoint (Core.lua ns.Breakpoint). The frozen set is saved, so a /reload reads the same factors.
function ns.ChanceMerge()
    ns.ChanceAdjBuild()
    if CraftifyDB then CraftifyDB.chanceFrozen = ns.chanceAdj end
end
function ns.Chance(r, skill)
    local p = ns.ChancePrior(r, skill)
    if p <= 0 or p >= 1 then return p end
    if not ns.chanceAdj then
        local fz = CraftifyDB and CraftifyDB.chanceFrozen
        if type(fz) == "table" then ns.chanceAdj = fz else ns.ChanceMerge() end
    end
    local f = ns.chanceAdj[r[1]] and ns.chanceAdj[r[1]][band(p)]
    return f and math.min(1, p * f) or p
end
-- one of your crafts: counted in its band (orange, grey and a skill that went down - a reset - don't teach anything)
function ns.ChanceLearn(r, before, after)
    if not (CraftifyDB and r and before and after) or after < before then return end
    local p = ns.ChancePrior(r, before)
    if p <= 0 or p >= 1 then return end
    CraftifyDB.chanceObs = CraftifyDB.chanceObs or {}
    local L = CraftifyDB.chanceObs[r[1]] or {}
    CraftifyDB.chanceObs[r[1]] = L
    local o = L[band(p)] or { 0, 0, 0 }
    L[band(p)] = o
    o[1], o[2], o[3] = o[1] + 1, o[2] + (after > before and 1 or 0), o[3] + p -- pending until the next breakpoint
end
-- the crafts already in the log teach once
function ns.ChanceBackfill()
    if not CraftifyDB or CraftifyDB.chanceObs or type(CraftifyDB.log) ~= "table" then return end
    CraftifyDB.chanceObs = {}
    for _, e in ipairs(CraftifyDB.log) do
        if e.k == "craft" and ns.RECIPES[e.spell or 0] then ns.ChanceLearn(ns.RECIPES[e.spell], e.before, e.after) end
    end
end

-- a recipe's colour skills {orange, yellow, green, grey}: the game's grey (maxTrivialLevel, kept in greyLog
-- when it differs from ours, Core.lua readOpen) over the data. shortcut: no colorLog fit yet, upgrade once logs hold enough
function ns.Thresholds(spell, r)
    r = r or ns.RECIPES[spell]
    local gl = CraftifyDB and type(CraftifyDB.greyLog) == "table" and CraftifyDB.greyLog[spell]
    local grey = type(gl) == "table" and type(gl[1]) == "number" and gl[1] > r[5] and gl[1] or r[7]
    return { r[4], r[5], math.min(r[6], grey), grey }
end
-- what the game shows at skill s. ns.gameColour[spell] = {skill, relativeDifficulty} (0 orange .. 3 grey) read
-- while the profession window is open; CraftifyCharDB.greyHere[spell] = {skill, at, ups}: grey here (game or miss streak)
ns.P_KEEP, ns.GREY_P = 0.15, 0.001
ns.gameColour = ns.gameColour or {}
function ns.ObservedChance(spell, s)
    local r = ns.RECIPES[spell]
    if not r then return nil end
    local th = ns.Thresholds(spell, r)
    local all = CraftifyCharDB and type(CraftifyCharDB.greyHere) == "table" and CraftifyCharDB.greyHere
    local gh = all and all[spell]
    if type(gh) == "table" then
        if s > th[4] + 5 then all[spell] = nil -- expires at the data's grey + 5
        elseif s >= (gh.skill or math.huge) then return 0 end
    end
    local gc = ns.gameColour[spell]
    if not (gc and gc[1] == s) then return nil end
    if gc[2] == 3 then return 0 end
    if gc[2] == 2 then return 0.25 - 0.15 * math.min(1, math.max(0, (s - th[3]) / math.max(1, th[4] - th[3]))) end
    return gc[2] == 1 and 0.75 or gc[2] == 0 and 1 or nil
end
-- live chance = min(frozen, observed): live quantities and text only (top-up D, overshoot k, "about 1 in N"), never structure
function ns.LiveChance(spell, s, r)
    local p = ns.Chance(r or ns.RECIPES[spell], s)
    local o = ns.ObservedChance(spell, s)
    return o and math.min(p, o) or p
end
-- the fallback when the game shows no colour at this skill: a miss streak the frozen chance makes nearly impossible
-- (chance capped at 0.9: 3 misses there, 5 at 0.75; none below 0.75). Points from the recipe count towards the clear (Breakpoint)
function ns.GreyStreak(spell, r, before, after)
    if not (CraftifyCharDB and r and before and after) then return end
    CraftifyCharDB.greyHere = type(CraftifyCharDB.greyHere) == "table" and CraftifyCharDB.greyHere or {}
    local gh = CraftifyCharDB.greyHere
    ns.missRun = ns.missRun or {}
    if after > before then
        ns.missRun[spell] = nil
        if type(gh[spell]) == "table" then gh[spell].ups = (gh[spell].ups or 0) + 1 end
        return
    end
    local gc = ns.gameColour[spell]
    local p = math.min(ns.Chance(r, before), 0.9)
    if (gc and gc[1] == before) or p < 0.75 or gh[spell] then ns.missRun[spell] = nil; return end
    local m = ns.missRun[spell]
    if not (m and m.skill == before) then m = { skill = before, n = 0 }; ns.missRun[spell] = m end
    m.n = m.n + 1
    if (1 - p) ^ m.n <= ns.GREY_P + 1e-12 then gh[spell] = { skill = before, at = time and time() or 0, ups = 0 } end
end
-- grey-here clears only at a breakpoint, after 2 points from that recipe
function ns.GreyClear()
    local gh = CraftifyCharDB and type(CraftifyCharDB.greyHere) == "table" and CraftifyCharDB.greyHere
    for spell, e in pairs(gh or {}) do if type(e) ~= "table" or (e.ups or 0) >= 2 then gh[spell] = nil end end
end

-- speed: the spells of each profession, sorted by spell ID
-- shortcut: built once per ns.RECIPES table, like `makes` below; rebuild if recipes are ever added after the first plan
local byLine, byLineOf, NONE = nil, nil, {}
-- avoid recipes that need a special station (Fermenter, Spinning Wheel, Loom, Tanning Rack; Data_Stations.lua).
-- Not banned: Forever left some ranges (Tailoring 280+) with nothing else, so they stay a last resort at 1000g a craft.
ns.STATION_PENALTY = 10000000
-- per craft: the station item's price over a typical step of ~20 crafts (as Refund counts), none on sale = the last resort
local function stationWeight(spell, ctx)
    local f = ns.STATION and ns.STATION[spell]
    if not f then return 0 end
    local item = ns.STATION_ITEM and ns.STATION_ITEM[f]
    if item and ctx.have and ctx.have(item) > 0 then return 0 end
    local price = item and ctx.buy(item)
    return price and price / 20 or ns.STATION_PENALTY
end
ns.StationWeight = stationWeight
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
-- picks and counts them. 0 when the main is grey.
function ns.StepChance(r, subs, x, live) -- live = the step's spell: its own chance is ns.LiveChance (quantities only)
    local p = live and ns.LiveChance(live, x, r) or ns.Chance(r, x)
    if p <= 0 then return p end
    for _, sb in ipairs(subs or NONE) do p = p + sb.n * ns.Chance(sb.r, x) end
    return p
end
-- in-between items you make for a recipe (bolts, modulators, powder) from its RecipeCost parts: per craft, n crafts of each
function ns.SubsOf(parts)
    local subs = {}
    for _, pt in ipairs(parts or NONE) do if pt.sub then subs[#subs + 1] = { r = ns.RECIPES[pt.sub], n = pt.count / math.max(1, ns.RECIPES[pt.sub][3] or 1), spell = pt.sub } end end
    return subs
end
-- what an item you own is worth: what selling it gets back (auction share or vendor), never more than
-- buying it again
function ns.ResaleValue(id, ctx)
    local v = ctx.sell and ctx.sell(id) or 0
    local b = ctx.buy(id)
    return b and math.min(v, b) or v
end
-- a tie between two recipes: the one already on your route, then the lower spell ID
-- scores compare by bucket (copper per point, 1/100 c wide); -inf (a committed point) stays -inf
ns.SCORE_Q = 0.01
local HUGE, floor = math.huge, math.floor
function ns.Bucket(x) if x == -HUGE or x == HUGE then return x end return floor(x / ns.SCORE_Q) end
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
            local s = ns.TrainerSide(t)
            if t[3] == here and (s == "N" or s == ctx.faction) and (who[t[7]] or (not next(who) and t[2] >= r[4])) then return true end
        end
    elseif r[8] == "i" then
        if select(2, ctx.buy(r[9])) ~= "vendor" then return true end
        local v = ns.VENDOR_MATS and ns.VENDOR_MATS[r[9]]
        for _, npc in ipairs(v and v[2] or {}) do
            local pl = ns.NPC_PLACES and ns.NPC_PLACES[npc]
            local s = ns.VendorSide(pl)
            if pl and pl[2] == here and (s == "N" or s == ctx.faction) then return true end
        end
    end
    return false
end
ns.TeachesHere = teachesHere -- Core.lua: a commitment in a far zone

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
        -- only your own profession makes it, and only a recipe you know or can learn (a smith was told to
        -- smelt thorium 966 times; a bolt recipe nobody taught you was "made")
        -- never a cooldown recipe as an in-between item (Mooncloth "made" 68 times would hide ~150g of Tailoring's cost)
        if sub and sub[1] == r[1] and not sub.cooldown and (not ctx.known or ctx.known[spell] or sub[8] == "s" or ns.LearnCost(spell, sub, ctx)) then
            local c, _, miss = ns.RecipeCost(sub, ctx, depth + 1)
            -- an unknown recipe costs its pattern, spread over 5 made like a step's recipe (a trainer fee is small and
            -- paid once: per unit it would price a hundred oils out of being made)
            -- Shopping lists the pattern, Quest says buy it and learn it
            if sub[8] == "i" and ctx.known and not ctx.known[spell] then c = c + (ns.LearnCost(spell, sub, ctx) or 0) / 5 * sub[3] end
            -- Fast only: each in-between craft costs its time too, so Fast buys the ready stone; Budget/Balanced
            -- keep the cheapest gold (their routes are tuned on it) and show the ready one as a hint
            local makeU = (c + (ns.TRIP_HONEST and ns.EFFORT or 0)) / sub[3]
            local make = not miss and (not price or makeU < price + (share or 0))
            -- make or buy keeps its last answer unless the other side is 12% better (bolts flipped at price noise)
            local mm = ctx.makeMemo
            if mm and price and not miss then
                local buyC, makeC = price + (share or 0), makeU
                -- you hold the raw for a make (bought cloth): keep making. A +-20% scan crossed the 12% band and the
                -- next trip bought the stage's bolts while the cloth sat in the bags (only the make side holds: holding "buy"
                -- too kept Tailoring buying bolts for good, made bolts sit in the bags between paced makes)
                local held = false
                if ctx.have and mm[id] == "make" then
                    held = true
                    for k = 1, #sub[10], 2 do if ctx.have(sub[10][k]) < sub[10][k + 1] then held = false; break end end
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
-- an in-between item's two ways, for a hint whichever the route took.
-- Returns buy price and make cost per item (materials only) and the maker; nil when one way is missing or the recipe isn't yours
function ns.MakeOrBuy(id, ctx)
    local spell = makerOf(id)
    local sub = spell and ns.RECIPES[spell]
    local buy = ctx and ctx.buy(id)
    if not (sub and buy and buy > 0) or sub.cooldown then return end
    if ctx.known and not ctx.known[spell] and sub[8] ~= "s" then return end -- a hint, not a learning trip
    local c, _, miss = ns.RecipeCost(sub, ctx, 1)
    if miss then return end
    return buy, c / math.max(1, sub[3]), spell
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
    if r[8] == "t" and ns.TrainerGone and ns.TrainerGone(spell, r, ctx.faction) then return nil end -- you saw every trainer: none teaches it (ns.ApplyTrainerGone moved the ones with a recipe item)
    if r[8] == "t" then return math.floor(r[9] * (ns.TrainerFactor and ns.TrainerFactor() or 1) + 0.5) end -- your trainer price
    if r[8] == "i" then
        local side = ns.FACTION_RECIPES and ns.FACTION_RECIPES[r[9]]
        if side and ctx.faction and side ~= ctx.faction then return nil end
        local price, source = ctx.buy(r[9])
        -- the pattern is already in your bags (a drop, a quest, bought earlier): usable even when nobody sells it; still a
        -- cost above 0 so the step keeps saying "learn it first" (a 0 broke that)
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
-- why this recipe here: every usable recipe at one skill point with what a point costs
-- { spell, chance, perPoint (expected gold lost per point, learning spread over 5 points), learn, chosen }
function ns.Alternatives(line, skill, ctx, n, planned)
    local out = {}
    for _, spell in ipairs(lineSpells(line)) do
        local r = ns.RECIPES[spell]
        if not r.cooldown and not (ns.STATION and ns.STATION[spell] and not (planned and planned[spell])) then -- special stations: only when the route has to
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
    -- bucketed score, then the route's recipe, then the lower ID (a strict order: no "within a tolerance" compare)
    for _, o in ipairs(out) do o.b = ns.Bucket(o.score) end
    table.sort(out, function(a, b)
        if a.b ~= b.b then return a.b < b.b end
        return ns.TieWins(a.spell, b.spell, planned)
    end)
    while #out > (n or 4) do table.remove(out) end
    return out
end

-- the deciding term of "why this recipe here", from the plan's own decision (its rule, the commitment, the
-- stay multipliers, the top-3 costs), never one fixed sentence. alts = ns.Alternatives at that skill (cheapest first).
function ns.WhyTerm(st, plan, alts)
    local t = plan and plan.total or NONE
    local rec = CraftifyCharDB and type(CraftifyCharDB.route) == "table" and CraftifyCharDB.route[plan and plan.line or 0]
    local c = type(rec) == "table" and rec.committed
    if st.over then return "leftovers of the step before" end
    if st.own or t.own == st.spell then return "materials you already have" end
    if t.finish and st.from < t.finish then return "finishes the rank with what you have" end
    if type(c) == "table" and st.from < (c["until"] or 0) then return "you bought for it: the stage stays" end
    if t.rules and (tostring(t.rules) .. " "):find(">" .. st.spell .. " ", 1, true) then return "a short step was folded into it" end
    local base = plan and ns.CoreAt(plan.line, plan.ctx and plan.ctx.faction)[math.floor((st.from + st.to - 1) / 2)]
    if base and base ~= st.spell then return "off the base route: clearly cheaper at today's prices" end
    local top, mine = alts and alts[1], nil
    for _, a in ipairs(alts or NONE) do if a.spell == st.spell then mine = a end end
    if not top or top.spell == st.spell then return "least gold lost per skill point" end
    if base == st.spell then return "the base route: nothing here is clearly cheaper" end
    if mine and top.learn > 0 and mine.learn == 0 then return "already known: no fee or trip" end
    if type(rec) == "table" and type(rec.spells) == "table" then
        for _, sp in ipairs(rec.spells) do if sp == st.spell then return "your route: a switch costs more than it saves" end end
    end
    return "cheaper over its whole step (fees and trips counted once)"
end

ns.DP_EDGE = 0.02 -- DP_PICK = 2: the DP's plan replaces the walk's only when its own weight is 2%+ lower (ties keep the walk)
local coreOf = {} -- line .. faction -> { [skill] = the base route's recipe }
local function coreAt(line, faction)
    local key = tostring(line) .. (faction or "")
    if not coreOf[key] then
        local t, at = (faction == "A" and ns.CORE_A and ns.CORE_A[line]) or (ns.CORE and ns.CORE[line]) or {}, {}
        for i = 1, #t - 2, 3 do for s = t[i], t[i + 1] - 1 do at[s] = t[i + 2] end end
        coreOf[key] = at
    end
    return coreOf[key]
end
ns.CoreAt = coreAt
local function planOne(line, from, to, ctx, how) -- how = "walk" / "dp" (ns.LevelPlan, DP_PICK = 2), nil = the flags
    local steps, learned, gaps, slowAt = {}, {}, {}, {}
    local candidates = {}
    -- every profession: the capital you stand in is the base (else your home capital; Cooking without either: all
    -- capitals), plus the zones the route visits anyway (Cooking's book, the rank quest). A recipe taught or sold only in
    -- another zone costs one round trip (TRIP_COPPER) until the route goes there; one trip serves all its needs there.
    -- A recipe with no teacher on the way still wins when nothing here comes within a trip's cost.
    local caps = ctx.faction and ns.CAPITALS and ns.CAPITALS[ctx.faction] or {}
    -- standing in a far zone: that zone is the base, a capital's recipe is a far trip back
    -- shortcut: auction materials still count as reachable from there (no AH trip modelled); bought before the trip (Quest.lua trip bundle)
    local far = ctx.here and ctx.here ~= "" and not caps[ctx.here] and ns.ZONE_MAP and ns.ZONE_MAP[ctx.here] and true or false
    local base = (ctx.here and (caps[ctx.here] or far) and ctx.here) or ctx.home
    local onWay = (base or line == 185) and ctx.faction and {}
    local rankAt, rankVisit, mmax = {}, {}, math.max -- skill -> the far rank trainer's zone, on the way from that skill
    if onWay then
        for z in pairs(caps) do if not base or z == base then onWay[z] = true end end
        if far then onWay[base] = true end
        for _, cap in ipairs(ns.RANK_CAPS) do
            if from <= cap - 75 and to > cap - 75 then
                local sp, p
                if ns.RankSpecial then sp, p = ns.RankSpecial(line, cap, ctx.faction) end
                if p then onWay[p.zone] = true
                elseif not sp and ns.NearestTrainers then -- the rank taught only outside your capitals (Artisan Alchemy: Rogvar): his zone is on the way
                    local ts, inCap = ns.NearestTrainers(line, cap, 8, nil, cap), false
                    for _, t in ipairs(ts) do inCap = inCap or caps[t[3]] or false end
                    if ts[1] and not inCap then -- from the rank on, not before (Tailoring 170)
                        rankAt[mmax(from, cap - 75)] = ts[1][3]
                        -- his recipes come free only if that visit can teach them (Engineering went to Tanaris at 200
                        -- for the rank and again at 250 for Dense Blasting Powder)
                        rankVisit[ts[1][3]] = ns.RankMin and ns.RankMin(line, cap) or cap - 75 -- not from `from`: a re-plan must not move it (it flipped at 225 in the simulation)
                    end
                end
            end
        end
    end
    local function awayZones(r, spell) -- the zones of its teachers (trainers, recipe vendors), when none is on the way
        local zones = {}
        if r[8] == "t" then -- the same trainers teachesHere counts
            local who = {}
            for _, npc in ipairs(ns.TEACHES and ns.TEACHES[spell] or {}) do who[npc] = true end
            for _, t in ipairs(ns.TRAINERS and ns.TRAINERS[r[1]] or {}) do
                local s = ns.TrainerSide(t)
                if (s == "N" or s == ctx.faction) and (who[t[7]] or (not next(who) and t[2] >= r[4])) then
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
    -- vendors of its materials. walk charges a trip once, like a fee,
    -- and then its zone is on the way for every later step.
    local function tripsOf(r, spell, learn, parts)
        local out, seen = {}, {}
        local function add(zs, cost) if cost > 0 and not seen[zs[1]] then seen[zs[1]] = true; out[#out + 1] = { z = zs, cost = cost }; return out[#out] end end
        local function teacher(rr, sp, fee) -- the trip to its teacher, with the skill it can be learned at
            local az = fee > 0 and awayZones(rr, sp)
            if not az then return end
            local t
            for _, z in ipairs(az) do
                -- a pattern vendor pays the real trip; a trainer too in Fast (time is what Fast saves)
                local c = rr[8] == "i" and ns.RoundTrip(z, ctx.faction, base, ctx.me) or ns.TripCost(z, ctx.faction, base, ctx.me, rr[8] == "t" and not ns.TRIP_HONEST)
                if far and c > 0 then c = math.max(c, ns.TRIP_FAR) end -- from a far zone every other zone is a far trip
                if not t or c < t then t = c end
            end
            local e = add(az, base and t or ns.TRIP_COPPER)
            if e then e.learnAt = ns.LearnReq and ns.LearnReq(sp, rr) or rr[4] end
        end
        teacher(r, spell, learn)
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
                    -- a tool you can neither buy nor have yet waits for the skill its own recipe needs
                    local gate = 0
                    for _, tid in ipairs(ns.ToolItems(spell)) do
                        local m = not (ctx.have and ctx.have(tid) > 0) and not ctx.buy(tid) and makerOf(tid)
                        if m then gate = math.max(gate, ns.RECIPES[m][4]) end
                    end
                    -- a station you place yourself needs its own skill (Sewing Machine, Loom, Master Forge: 300): no points before it
                    local fo = ns.STATION and ns.STATION[spell]
                    local sItem = fo and ns.STATION_ITEM and ns.STATION_ITEM[fo]
                    if sItem and ns.STATION_SKILL and ns.STATION_SKILL[sItem] then gate = math.max(gate, ns.STATION_SKILL[sItem]) end
                    -- the skill the recipe can be learned at (Sources r) may be above its orange (no recipe planned
                    -- before its learn requirement); known and starting recipes need none
                    local src = ns.Sources and ns.Sources[spell]
                    if src and src.r and r[8] ~= "s" and not (ctx.known and ctx.known[spell]) then gate = math.max(gate, src.r) end
                    -- in-between items you make for it (bolts, modulators, powder) give points too while not grey: per
                    -- craft of this recipe, n crafts of each
                    local subs = ns.SubsOf(parts)
                    candidates[#candidates + 1] = { spell = spell, r = r, net = net, cost = cost, learn = learn, parts = parts, gate = gate, subs = subs,
                                                    weight = net + ns.CAPITAL * cost + ns.EFFORT + stationWeight(spell, ctx),
                                                    trips = onWay and tripsOf(r, spell, learn, parts) or nil }
                end
            end
        end
    end
    -- Your own stock is NOT credited in route choice: every way of crediting it made the route
    -- blink between recipes in the 1-300 simulation of all professions (Tailoring stuck at 215). Stock is used through the
    -- shopping list (owned = not bought) and the quest's "use what you have" hint instead. One exception, the finish
    -- rule below: the last points of a chapter done with a recipe you know and materials you hold.
    -- speed: a candidate can give a point only at max(gate, orange) <= s < grey, so each point scans just the candidates
    -- whose window holds it, kept in `candidates` order (the last-resort pick below breaks ties by that order)
    local pending = {}
    for i, c in ipairs(candidates) do c.idx, c.lo, pending[i] = i, math.max(c.gate, c.r[4], from), c end -- open at `from`: added in order
    table.sort(pending, function(a, b) if a.lo ~= b.lo then return a.lo < b.lo end return a.idx < b.idx end)
    local MIN_CHANCE, SPREAD, STICKY, prefer, mmin = ns.MIN_CHANCE, ns.LEARN_SPREAD, ns.STICKY, ctx.prefer, math.min
    local core, EDGE, edgeAt = coreAt(line, ctx.faction), ns.CORE_EDGE, ns.coreEdgeAt or NONE -- edgeAt: a relaxed chapter's own lean (ns.LevelPlan)
    local onWay0, byspell, commitAt, hold, HOLD = onWay, {}, ctx.commitAt, ctx.hold, ns.HOLD
    for _, cand in ipairs(candidates) do byspell[cand.spell] = cand end
    local chapterAt = {} -- a far trip's zones count as on the way until the chapter ends (rank caps), its neighbours too
    for _, cap in ipairs(ns.RANK_CAPS) do chapterAt[cap] = true end
    -- at = the skill of that visit (walk, Fast): a trainer there teaches only what that skill allows, so a recipe learned
    -- higher up needs another visit (Engineering went to Tanaris at 200, 245 and 260)
    local function goes(on, z, at)
        for _, z2 in ipairs(caps[z] and { z } or ns.TripMates(z)) do
            local w = on[z2]
            on[z2] = (w == true or not at) and true or (type(w) == "number" and math.max(w, at) or at)
        end
    end
    -- the DP pick (behind ns.DP_PICK): the recipe of every point from one DP over (skill, recipe) instead of the greedy
    -- per-point pick: best[s][c] = cost(s, c) + min(stay on c, best[s-1] of any c' + SW(c)), SW = its fee + its trips not on
    -- the way + SWITCH_CRAFT crafts (the first recipe pays no SWITCH_CRAFT). Same chance line, grey-here, MIN_CHANCE, stay
    -- multipliers and commitments as walk(). Candidates in spell order, bucketed compares, the incumbent wins a tie.
    -- Returns path[s] = candidate or nil (no usable recipe: walk's last resort / gap).
    local function dpPath()
        local ghere = CraftifyCharDB and type(CraftifyCharDB.greyHere) == "table" and CraftifyCharDB.greyHere or NONE
        local order = candidates -- built in lineSpells order: already ascending by spell
        local SWC, Bk, HONEST, Chance = ns.SWITCH_CRAFT * ns.EFFORT, ns.Bucket, ns.TRIP_HONEST, ns.Chance
        local DPC = ns.DP_CHANCE and ns.DP_CHANCE ~= 0
        local function sw(c, s) -- fee + the trips whose zones aren't on the way from s
            local t = c.learn
            for _, tr in ipairs(c.trips or NONE) do
                local on = false
                for _, z in ipairs(tr.z) do
                    if onWay0 and onWay0[z] then on = true end
                    -- the rank visit teaches only what its skill allows (Fast), as walk charges it (Engineering:
                    -- Dense Blasting Powder, learned at 250, cost a 4th Tanaris trip the DP thought was free)
                    for s2, rz in pairs(rankAt) do
                        if rz == z and s2 <= s and not (HONEST and tr.learnAt and tr.learnAt > (rankVisit[z] or 0)) then on = true end
                    end
                end
                if not on then t = t + tr.cost end
            end
            return t
        end
        -- back[c][s]: the recipe before c at point s; two cost tables swap (one new table per point was ~1.5 MB per pass)
        local best, back, gap, spare = {}, {}, {}, {}
        for s = from, to - 1 do
            local pv, pc -- the cheapest recipe so far (bucket, then the lower spell)
            local pb -- pv's bucket
            for _, c in ipairs(order) do local v = best[c]; if v then local b = Bk(v); if not pv or b < pb then pv, pc, pb = v, c, b end end end
            local nb, any = spare, false
            for k in pairs(nb) do nb[k] = nil end
            local forced = commitAt and commitAt[s]
            for _, c in ipairs(order) do
                local r = c.r
                local gh = ghere[c.spell]
                if c.lo <= s and s < r[7] and not c.banned and not (gh and s >= (gh.skill or math.huge)) then
                    local chance = DPC and Chance(r, s) or (s < r[5] and 1 or (r[7] - s) / mmax(1, r[7] - r[5]))
                    if chance >= MIN_CHANCE then
                        for _, sb in ipairs(c.subs or NONE) do chance = chance + sb.n * Chance(sb.r, s) end
                        local cost = c.weight / chance
                        if prefer and prefer[c.spell] then cost = cost * STICKY end
                        if core[s] == c.spell then cost = cost * (edgeAt[s] or EDGE) end -- the base route
                        if hold and c.spell == hold.spell and s < hold.to then cost = cost * HOLD end
                        if forced and forced ~= c.spell then cost = cost + 1e12 end -- a committed point keeps its recipe
                        local stay, enter = best[c], (pv or 0) + sw(c, s) + (pv and SWC or 0)
                        local bc = back[c]; if not bc then bc = {}; back[c] = bc end
                        if stay and Bk(stay) <= Bk(enter) then nb[c], bc[s] = stay + cost, c
                        else nb[c], bc[s] = enter + cost, pc end
                        any = true
                    end
                end
            end
            if any then best, spare = nb, best else gap[s] = true end -- a gap: the costs carry over
        end
        local c
        for _, o in ipairs(order) do local v = best[o]; if v and (not c or Bk(v) < Bk(best[c])) then c = o end end
        local path = {}
        for s = to - 1, from, -1 do
            if not gap[s] and c then path[s] = c; c = back[c][s] end
        end
        return path
    end
    -- one pass over the points; force = that candidate for every point below E; path = dpPath()'s pick per point.
    -- Returns crafts per spell below E.
    local function walk(force, E, path)
        steps, learned, gaps, slowAt = {}, {}, {}, {}
        if onWay0 then onWay = {}; for z in pairs(onWay0) do onWay[z] = true end end
        local inRange, active, nextP, one = {}, {}, 1, {}
        local Chance, Bucket, TieWins, HONEST = ns.Chance, ns.Bucket, ns.TieWins, ns.TRIP_HONEST
        local ghere = CraftifyCharDB and type(CraftifyCharDB.greyHere) == "table" and next(CraftifyCharDB.greyHere) and CraftifyCharDB.greyHere or nil
        for s = from, to - 1 do
            if onWay and s > from and chapterAt[s] then onWay = {}; for z in pairs(onWay0) do onWay[z] = true end end -- a trip serves its chapter
            if rankAt[s] and onWay then onWay[rankAt[s]] = onWay[rankAt[s]] or "rank" end -- "rank": the visit's own skill limits it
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
            local best, bestScore, bestB
            local list = active
            if force and s < E then one[1] = force; list = one elseif path then one[1] = path[s]; list = one end -- one scratch slot
            for _, c in ipairs(list) do
                local r = c.r
                -- one chance model was tried here and held back: ns.Chance in the pick cost Engineering
                -- +13% gold (leftovers 4% -> 12%) and added re-plans in sim300. The count uses ns.Chance.
                local chance = s < r[5] and 1 or (r[7] - s) / mmax(1, r[7] - r[5])
                local gh = ghere and ghere[c.spell] -- grey here (the game's colour or a miss streak) is a real 0
                if gh and s >= (gh.skill or math.huge) then chance = 0 end
                if chance >= MIN_CHANCE and not c.banned then
                    local spell = c.spell
                    -- Known limit: learning a route recipe ahead can switch a later step (its fee no longer counts). Tried
                    -- and worse: route recipes free to learn (+12% gold), keeping the planned fee after learning
                    -- (4 flips a run).
                    -- the fee spread over the points it serves until green (a flat /5 kept cheap green recipes over a
                    -- better new one: Enchanting 253-265 took 55 green crafts)
                    local learnNow = 0
                    if not learned[spell] then
                        local trip = 0
                        for _, t in ipairs(c.trips or NONE) do
                            local on = false
                            for _, z in ipairs(t.z) do
                                local w = onWay[z]
                                -- Fast only: in Balanced it moved a step across 225 (a flip in the simulation), for no trip saved
                                if w and not (w == "rank" and HONEST and t.learnAt and t.learnAt > (rankVisit[z] or 0))
                                    and not (type(w) == "number" and HONEST and t.learnAt and t.learnAt > w) then on = true; break end
                            end
                            if not on then trip = trip + t.cost end
                        end
                        -- feeOver: the true-up below (a sim A/B: capping at the points left made Leatherworking +12%)
                        learnNow = (c.learn + trip) / (c.feeOver or mmax(5, mmin(SPREAD, r[6] - s)))
                    end
                    for _, sb in ipairs(c.subs or NONE) do chance = chance + sb.n * Chance(sb.r, s) end -- the in-between crafts' points
                    local score = c.weight / chance + learnNow
                    if prefer and prefer[spell] then score = score * STICKY end -- the route you're on
                    if core[s] == spell then score = score * (edgeAt[s] or EDGE) end -- the base route: left only when another is clearly cheaper
                    if hold and spell == hold.spell and s < hold.to then score = score * HOLD end -- the step you're on (Core.lua)
                    if commitAt and commitAt[s] == spell then score = -math.huge end -- committed route (Core.lua): kept while it gives points
                    -- scores in one bucket are a tie (float noise must not flip the pick): the route's recipe, then the lower ID
                    local b = Bucket(score)
                    if not bestB or b < bestB
                        or (b == bestB and b > -math.huge and TieWins(spell, best.spell, prefer)) then best, bestScore, bestB = c, score, b end
                end
            end
            if not best then -- last resort: the best nearly-grey recipe, marked slow
                for _, c in ipairs(active) do
                    local chance = Chance(c.r, s)
                    local gh = ghere and ghere[c.spell]
                    if chance >= 0.05 and not c.banned and not (gh and s >= (gh.skill or math.huge)) then
                        local score = c.weight / chance + (learned[c.spell] and 0 or c.learn / 5)
                        if not bestScore or score < bestScore then best, bestScore = c, score end
                    end
                end
                if best then slowAt[s] = true end
            end
            if not best then
                gaps[#gaps + 1] = s
            else
                local eff = Chance(best.r, s)
                for _, sb in ipairs(best.subs or NONE) do eff = eff + sb.n * Chance(sb.r, s) end
                local crafts = 1 / eff
                if s < E then inRange[best.spell] = (inRange[best.spell] or 0) + crafts end
                local last = steps[#steps]
                if last and last.spell == best.spell and last.to == s then
                    last.to, last.crafts = s + 1, last.crafts + crafts
                else
                    steps[#steps + 1] = { spell = best.spell, from = s, to = s + 1, crafts = crafts, net = best.net, unit = best.cost,
                                          learn = learned[best.spell] and 0 or best.learn, subs = best.subs }
                    learned[best.spell] = true
                    for _, t in ipairs(best.trips or NONE) do goes(onWay, t.z[1], s) end -- those trips happen: what else is there comes free
                end
            end
        end
        return inRange
    end
    -- Finish with what you have
    -- Up to the chapter end E (the next
    -- rank cap, or the target), a known recipe whose materials you hold for the average crafts wins when it costs no more
    -- than the route's own recipes there plus what they'd make you buy: fees and tools the rest of the route doesn't use,
    -- and a trip when no teacher is in your zone. Materials the rest of the route doesn't need count at their resale value.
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
        local order = {} -- never the hash order of pairs (float sums and tool order must not depend on it)
        for spell in pairs(inRange) do order[#order + 1] = spell end
        table.sort(order)
        for _, spell in ipairs(order) do
            local c, n = byspell[spell], inRange[spell]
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
                    -- owned stock is worth what selling it gets back, not 0: using it up as planned changes nothing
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
    -- a committed route still crafts from spare stock first:
    -- a known recipe your spare materials can make takes the points they cover from
    -- `from` on, the committed step buys only the rest. Spare = beyond what the planned steps use (later stages included).
    local function ownFirst(E)
        -- reserved: what the other planned steps use, this chapter's too (First Aid at 40 crafted the Linen Cloth bought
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
                -- committed: never past the commitment's own end for this recipe (it gained a point on every login)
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
                -- hysteresis: spare stock for a point or two (left over from making in-between
                -- items) doesn't push a one-point step in front; only OWN_MIN points or the whole chapter does (7 flips)
                if x > pickTo and x - from >= ns.OWN_MIN then pick, pickTo = c, x end
            end
        end
        return pick, pickTo
    end
    local E = to
    for _, cap in ipairs(ns.RANK_CAPS) do if cap > from and cap < E then E = cap end end
    -- ns.DP_PICK picks by dpPath(); ns.LEGACY_REPAIR keeps the repair passes (fee true-up, short-step extend/merge)
    -- for one release (A/B in sim300: DP_PICK=1, LEGACY_REPAIR=0)
    local DP, LEG = ns.DP_PICK and ns.DP_PICK ~= 0, ns.LEGACY_REPAIR and ns.LEGACY_REPAIR ~= 0
    if how then DP = how == "dp" end -- (both keep the repair passes: no micro-steps - a DP 1-point step flipped in the simulation)
    local function pick(e) if DP then return walk(nil, e, dpPath()) end return walk(nil, e) end
    local inRange, own, ownTo = pick(E), nil, nil
    -- fee true-up: a recipe's fee (and trip) counts in full against the points it really gets on the route,
    -- not spread over up to 25 it never gets. A recipe learned for 3 points, then left for the next one, is re-costed at
    -- fee/3 and walked again (at most twice): extending the known recipe or skipping a short in-between one can win.
    for _ = 1, (DP or not LEG) and 0 or 2 do -- (the DP already pays a fee in full where it is learned)
        local pts, first, changed = {}, {}, false
        for _, st in ipairs(steps) do pts[st.spell] = (pts[st.spell] or 0) + (st.to - st.from); first[st.spell] = first[st.spell] or st.from end
        for spell, p in pairs(pts) do
            local c = byspell[spell]
            local f = first[spell]
            local assumed = c and (c.feeOver or mmax(5, mmin(SPREAD, c.r[6] - f)))
            -- only short uses (under 5 points): the micro-step case. Not 8: the sim A/B gave LW
            -- leftovers 8g -> 19g; the 5-7 point case is the extend rule below
            if c and c.learn > 0 and p < 5 and p < assumed and not (commitAt and commitAt[first[spell]] == spell) then c.feeOver, changed = mmax(1, p), true end
        end
        if not changed then break end
        inRange = pick(E)
    end
    -- trip check in a far zone: the per-point pick
    -- spreads a trip over up to 25 points; each recipe that costs a trip is checked on the whole route (crafts, fees, trips)
    -- walked without it, and dropped when that comes out clearly cheaper. Never a committed recipe.
    local tripRule
    local function routeWeight()
        local w, on, paid, tripped = 0, {}, {}, {}
        for z in pairs(onWay0 or NONE) do on[z] = true end
        local ch -- the chapter of the step: a new one starts with the base zones again (like walk)
        for _, st in ipairs(steps) do
            local c = byspell[st.spell]
            local stCh = 0
            for _, cap in ipairs(ns.RANK_CAPS) do if cap <= st.from and cap > from then stCh = cap end end
            if ch and stCh ~= ch then on = {}; for z in pairs(onWay0 or NONE) do on[z] = true end end
            ch = stCh
            for s, z in pairs(rankAt) do if s <= st.from then on[z] = true end end
            w = w + st.crafts * c.weight
            if not paid[st.spell] then
                paid[st.spell] = true
                w = w + c.learn
                for _, t in ipairs(c.trips or NONE) do
                    local hit = false
                    for _, z in ipairs(t.z) do hit = hit or on[z] or false end
                    if not hit then w = w + t.cost; tripped[#tripped + 1] = st.spell end
                    goes(on, t.z[1])
                end
            end
        end
        return gaps[1] and line ~= ns.MINING and math.huge or w, tripped
    end
    if onWay0 and far then -- only away from your capitals: there the trip bundle (Quest.lua) buys ahead instead
        local w0, tripped = routeWeight()
        for _, spell in ipairs(tripped) do
            local c, held = byspell[spell], false
            for _, sp in pairs(commitAt or NONE) do held = held or sp == spell end
            if not held and not c.banned then
                local keep = { steps, learned, gaps, slowAt, onWay, inRange }
                c.banned = true
                inRange = pick(E)
                local w1 = routeWeight()
                if w1 < w0 - mmax(2500, 0.02 * w0) then -- clearly: a hair's gain must not reshape the route
                    w0 = w1
                    tripRule = (tripRule and tripRule .. " " or "") .. "notrip:" .. spell
                else
                    c.banned = nil
                    steps, learned, gaps, slowAt, onWay, inRange = keep[1], keep[2], keep[3], keep[4], keep[5], keep[6]
                end
            end
        end
    end
    local finish = ctx.have and ctx.known and not commitAt and ownFinish(inRange, E)
    if finish then walk(finish, E, DP and dpPath() or nil)
    elseif ctx.have and ctx.known and (not commitAt or ctx.ownSpell) then -- committed: only the recipe the commitment took;
        own, ownTo = ownFirst(E)                      -- a free pick then made bought materials "stock" and the route blinked
        if own then
            walk(own, ownTo, DP and dpPath() or nil)
            for _, st in ipairs(steps) do if st.spell == own.spell and st.from < ownTo then st.own = true end end -- the commitment doesn't freeze it
        end
    end
    local total = { cost = 0, spend = 0, crafts = 0, learn = 0, recipes = 0, gaps = gaps, ranks = {}, finish = finish and E or nil, own = own and own.spell, rules = tripRule }
    -- a recipe bought for fewer than 5 points: try doing those points with a neighbour's recipe instead
    local function rangeCrafts(c, a, b)
        if a < c.lo then return nil end -- below its gate (a tool, its learn skill): it can't take those points
        local n = 0
        for x = a, b - 1 do local ch = ns.StepChance(c.r, c.subs, x); if ch <= 0 then return nil end; n = n + 1 / ch end
        return n
    end
    local i = 1
    while LEG and i <= #steps do
        local st = steps[i]
        -- only a recipe you'd still have to buy: the step you're crafting shrinks below 5 points as you level, and merging
        -- it away made the route jump mid-step (3 jumps per run, +17% gold and leftovers)
        -- and never the step you're on (no left neighbour to absorb it: it flipped to the next recipe)
        -- A step that needs LEARNING is never one you're crafting yet, so this holds for the first step and inside a
        -- commitment too
        -- a known recipe's micro-step in the middle (8339@115-116 between two 3938 steps) merges too
        -- a learn step of 5-7 points that the recipe before it still covers (40%+ a craft, within +30% crafts): extend
        -- that one instead
        local short = st.learn > 0 and st.to - st.from >= 5 and st.to - st.from < 8
        -- the fewest crafts among the recipe before it and the ones you know: the same pick whether or not the step before
        -- is still on the route at this skill (LW 75 flipped 3756 -> 2164 once the earlier step was trimmed away)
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
            st.spell, st.crafts, st.net, st.unit, st.learn = kc.spell, kn, kc.net, kc.cost, 0
            i = i + 1
        elseif pn and pn <= st.crafts * 1.3 then
            total.rules = (total.rules and total.rules .. " " or "") .. "extend:" .. st.spell .. ">" .. pc.spell
            steps[i - 1].crafts, steps[i - 1].to = steps[i - 1].crafts + pn, st.to
            table.remove(steps, i)
        elseif st.to - st.from < 5 and (st.learn > 0 or (i > 1 and i < #steps)) then
            local mine = st.net * st.crafts + st.learn + (ns.CAPITAL * st.unit + ns.EFFORT) * st.crafts
            local bestJ, bestCost, bestN, bestC
            local anyJ, anyCost, anyN -- no learn row under 5 points; the cheapest neighbour takes it whatever the price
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
                st.spell, st.crafts, st.net, st.unit, st.learn = bestC.spell, bestN, bestC.net, bestC.cost, 0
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
    k = 1
    while k <= #steps do
        local st = steps[k]
        local cut
        for x = st.from + 1, st.to - 1 do if chapterAt[x] then cut = x; break end end
        if cut then
            local c = byspell[st.spell] -- every step's spell is a candidate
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
        st.learn = seen[st.spell] and 0 or byspell[st.spell].learn
        seen[st.spell] = true
    end
    for _, st in ipairs(steps) do
        for x = st.from, st.to - 1 do if slowAt[x] then st.slow = true end end
    end
    total.weight = routeWeight() -- the plan's own objective (crafts x weight + fees + trips), DP_PICK = 2 compares it
    local used, toolSeen = {}, {}
    local wall = line ~= ns.MINING and gaps[1] or nil -- first point with no usable recipe (mining: you mine through it)
    total.reach = wall or to
    for _, st in ipairs(steps) do
        st.afterGap = wall and st.from > wall or nil
        -- buy for bad luck too: yellow/green skill-ups are a coin toss, so the average leaves you short about half the time
        --. Each point is a geometric try: variance (1-p)/p^2; add LUCK_Z standard deviations.
        local var = 0
        local r = ns.RECIPES[st.spell]
        for x = st.from, st.to - 1 do local p = math.min(1, math.max(ns.StepChance(r, st.subs, x), 0.05)); var = var + (1 - p) / (p * p) end
        st.mean, st.sd = st.crafts, math.sqrt(var)
        st.z = ns.StepZ(byspell[st.spell].parts, ctx)
        st.crafts = ns.WithMargin(st.crafts, var, st.z)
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
-- DP_PICK = 2: both pickers on the same inputs, the cheaper by the plan's own weight (sim300: the DP wins Alchemy,
-- Enchanting, Cooking; the walk the other five). Deterministic; ties and near-ties keep the walk (DP_EDGE).
local function pickPlan(line, from, to, ctx)
    if ns.DP_PICK ~= 2 then return planOne(line, from, to, ctx) end
    local s1, t1 = planOne(line, from, to, ctx, "walk")
    -- your stock first (the weight prices owned mats as bought); a committed span re-plans with the walk
    if t1.own or t1.finish or ctx.commitAt then return s1, t1 end
    local s2, t2 = planOne(line, from, to, ctx, "dp")
    if not (t2.own or t2.finish) and t2.weight < t1.weight * (1 - ns.DP_EDGE) then t2.picker = "dp"; return s2, t2 end
    return s1, t1
end
-- The base route is a lean, never a price to pay. Chapter by chapter (the rank caps): where keeping to it costs CORE_MAX
-- more gold than the free pick, that chapter's lean is halved, and only then dropped (a small step off the route first).
-- A chapter decides alone, so finishing one never moves another. A committed span or your own stock decides first.
ns.CORE_MAX = 1.10
local function chapterCost(steps) -- the gold of each chapter (by the cap above a step's start)
    local out = {}
    for _, st in ipairs(steps) do
        if not st.afterGap then
            for _, cap in ipairs(ns.RANK_CAPS) do
                if st.from < cap then out[cap] = (out[cap] or 0) + (st.cost or 0); break end
            end
        end
    end
    return out
end
function ns.LevelPlan(line, from, to, ctx)
    local s, t = pickPlan(line, from, to, ctx)
    local edge = ns.CORE_EDGE
    if edge >= 1 or t.own or t.finish or ctx.commitAt then return s, t end
    local function with(e, at) -- the same plan under another lean
        ns.CORE_EDGE, ns.coreEdgeAt = e, at
        local ok, s2, t2 = pcall(pickPlan, line, from, to, ctx)
        ns.CORE_EDGE, ns.coreEdgeAt = edge, nil
        if not ok then error(s2, 0) end
        return s2, t2
    end
    local sf, tf = with(1)
    if tf.own or tf.finish then return s, t end
    local free, at, lean = chapterCost(sf), {}, {}
    for _, try in ipairs({ (1 + edge) / 2, 1 }) do
        local over = false
        for cap, c in pairs(chapterCost(s)) do
            if c > (free[cap] or 0) * ns.CORE_MAX + 1 and (lean[cap] or edge) < try then
                lean[cap], over = try, true
                for x = cap - 75, cap - 1 do at[x] = try end
            end
        end
        if not over then break end
        local s2, t2 = with(edge, at)
        if t2.own or t2.finish then break end
        s, t = s2, t2
    end
    return s, t
end

-- Inside a commitment a skill-up or a bag change only refreshes the route:
-- the same steps from `from` on, the current one shortened with its crafts
-- counted again. nil = can't (the current recipe gives no points here any more): then a real re-plan.
-- the crafts of step c from skill f to its end (its own chance live, the in-between crafts' points as LevelPlan counted
-- them); false when it gives no points there any more
local function recount(c, f)
    local r = ns.RECIPES[c.spell]
    local mean, var = 0, 0
    for x = f, c.to - 1 do
        local p = ns.StepChance(r, c.subs, x, c.spell)
        if p <= 0 then return false end
        p = math.max(p, 0.05)
        local pv = math.min(p, 1)
        mean, var = mean + 1 / p, var + (1 - pv) / (pv * pv)
    end
    c.from, c.mean, c.sd, c.crafts = f, mean, math.sqrt(var), ns.WithMargin(mean, var, c.z) -- c.z: frozen at the plan
    return true
end
local function priced(c, ctx)
    c.spend = c.unit * c.crafts + c.learn + (c.toolCost or 0)
    c.cost = math.max(0, c.unit * c.crafts - (ns.Refund(ns.RECIPES[c.spell][2], c.crafts * ns.RECIPES[c.spell][3], ctx))) + c.learn + (c.toolCost or 0)
end
function ns.TrimSteps(steps, from, ctx)
    local out = {}
    for _, st in ipairs(steps or {}) do
        if st.to > from and not st.afterGap then
            local c = {}
            for k, v in pairs(st) do c[k] = v end
            if ctx.known and ctx.known[c.spell] then c.learn = 0 end
            local u, _, miss = ns.RecipeCost(ns.RECIPES[c.spell], ctx) -- the same steps at today's prices (the money is live)
            if not miss then c.unit = u end
            if c.over then c.from = math.max(c.from, from) -- the leftovers' crafts are set live by ns.OverCheck
            elseif (c.from < from or (c.from == from and ns.LiveChance(c.spell, from) < ns.Chance(ns.RECIPES[c.spell], from)))
                and not recount(c, from) then return nil end -- the game's colour lowers the live count even before a craft
            priced(c, ctx)
            out[#out + 1] = c
        end
    end
    -- an open over-step moves the next step's border up (live); a next step it covers whole waits behind it
    while out[1] and out[1].over and out[2] and out[2].from < out[1].to do
        if out[2].to <= out[1].to then table.remove(out, 2)
        elseif recount(out[2], out[1].to) then priced(out[2], ctx); break
        else return nil end
    end
    return out[1] and out or nil
end

-- ResaleNet: what n units bring back when sold: under SELL_MIN (or no auction price) the vendor; else the
-- auction after the cut, the 24 h deposit (15% of the vendor price per 12 h) and a minute of your time; never under the vendor
ns.SELL_MIN, ns.SELL_TIME = 5000, 60
function ns.ResaleNet(id, n, ctx)
    n = n or 1
    local vendor = (ctx.vendorSell and ctx.vendorSell(id) or 0) * n
    local ah = ctx.auctionPrice and ctx.auctionPrice(id)
    if not ah or n * ah < ns.SELL_MIN then return vendor end
    return math.max(vendor, n * ah * (1 - ns.CUT) - 0.3 * vendor - ns.TravelCopper(ns.SELL_TIME))
end
-- extra crafts from the leftovers when a step ends early: up to OVER_MAX = max(3, 25% of the step's crafts)
-- while the live chance >= P_KEEP; more only while the leftovers (at resale) cost less per point than the next recipe at
-- the commitment's frozen prices (x OVER_EDGE). Frozen inputs only for the decision (the same answer whatever a scan did).
-- Returns crafts n and the expected points, or nil.
ns.OVER_EDGE, ns.OVER_SHARE = 1.10, 0.25
function ns.OverMax(crafts) return math.max(3, math.ceil(ns.OVER_SHARE * (crafts or 0) - 1e-9)) end
function ns.OverDecide(st, nxt, k, skill, prices, ctx)
    local r = st and ns.RECIPES[st.spell]
    if not r or not k or k < 1 or ns.LiveChance(st.spell, skill, r) < ns.P_KEEP then return nil end
    local n, p = math.min(k, ns.OverMax(st.crafts)), ns.Chance(r, skill)
    local nr = nxt and ns.RECIPES[nxt.spell]
    local np = nr and ns.Chance(nr, skill) or 0
    if k > n and p > 0 and np > 0 then
        local own, buy = 0, 0
        prices = prices or {}
        local fz = { vendorSell = ctx.vendorSell, auctionPrice = function(id) return prices[id] or (ctx.auctionPrice and ctx.auctionPrice(id)) end }
        for i = 1, #r[10], 2 do own = own + ns.ResaleNet(r[10][i], k * r[10][i + 1], fz) / k end
        for i = 1, #nr[10], 2 do -- next-step mats already in the bags cost their resale, not a new buy (else a bought step is swallowed)
            local id, held = nr[10][i], ns.InBags(nr[10][i])
            local unit = held >= nr[10][i + 1] and ns.ResaleNet(id, held, fz) / held or prices[id] or ctx.buy(id) or math.huge
            buy = buy + unit * nr[10][i + 1]
        end
        if (own + ns.EFFORT) / p <= (buy + ns.EFFORT) / np * ns.OVER_EDGE then n = k end
    end
    local pts, acc, x = 0, 0, skill
    while true do
        local q = ns.Chance(r, x)
        if q < ns.P_KEEP or acc + 1 / q > n + 1e-9 then break end
        acc, pts, x = acc + 1 / q, pts + 1, x + 1
    end
    return n, math.max(1, pts)
end
-- the crafts the bags allow of step st after the later committed steps (and older commitments of other lines) take theirs
function ns.LeftoverCrafts(line, list, idx, skill)
    local r = ns.RECIPES[list[idx].spell]
    if not r or not r[10] or not r[10][1] then return 0 end
    local later, resv = {}, ns.ReservedMap and ns.ReservedMap(line) or {}
    for j = idx + 1, #list do
        local s, sr = list[j], ns.RECIPES[list[j].spell]
        if sr and s.to > skill and not s.over then
            local share = s.from < skill and (s.to - skill) / math.max(1, s.to - s.from) or 1
            for i = 1, #sr[10], 2 do later[sr[10][i]] = (later[sr[10][i]] or 0) + math.ceil((s.crafts or 0) * share - 1e-9) * sr[10][i + 1] end
        end
    end
    local k = math.huge
    for i = 1, #r[10], 2 do
        local id = r[10][i]
        k = math.min(k, math.floor(math.max(0, ns.InBags(id) - (later[id] or 0) - (resv[id] or 0)) / r[10][i + 1]))
    end
    return k
end
-- the over-step inside a commitment (Core.lua Recalc): once per finished step (its rung is latched in c.steps), an over-step
-- {spell, from = skill, to = skill + pts, own, over} goes in after it through CommitPatch; an open over-step ends when its
-- leftovers are gone. Returns the commitment's steps (loaded fresh) when it wrote, else the list with live over crafts.
function ns.OverCheck(line, c, list, skill, ctx)
    local open, idx
    for i, s in ipairs(list) do
        if s.over and s.to > skill then open = i
        elseif s.to <= skill and not s.rung and not s.over then idx = i end
    end
    if open then
        local k = ns.LeftoverCrafts(line, list, open, skill)
        if k >= 1 then list[open].crafts = math.min(list[open].crafts or k, k); return list end
        ns.CommitPatch(line, function(cc) table.remove(cc.steps, open) end)
        ns.Log({ k = "route", why = "over end", line = line, skill = skill, rule = "over: leftovers used" })
        return ns.StepsLoad(c.steps)
    end
    if not idx then return list end
    local st = list[idx]
    local n, pts
    if not (list[idx + 1] and list[idx + 1].spell == st.spell) then -- the same recipe goes on anyway (a new chapter's step)
        n, pts = ns.OverDecide(st, list[idx + 1], ns.LeftoverCrafts(line, list, idx, skill), skill, c.prices, ctx)
    end
    local to = n and math.min(skill + pts, (c["until"] or skill) + ns.OverMax(st.crafts)) -- the scope runs at most OVER_MAX past `until`
    if to and to <= skill then n = nil end
    ns.CommitPatch(line, function(cc)
        for i = 1, idx do if cc.steps[i].to <= skill and not cc.steps[i].rung then cc.steps[i].rung = "done" end end
        if n then
            cc.steps[idx].rung = "over"
            table.insert(cc.steps, idx + 1, { spell = st.spell, from = skill, to = to, crafts = n, own = true, over = true, rung = "over",
                                              unit = st.unit, learn = 0, subs = cc.steps[idx].subs })
        end
    end)
    if n then ns.Log({ k = "route", why = "over", line = line, skill = skill, rule = "over: keep crafting", spell = st.spell, n = n, to = to }) end
    return ns.StepsLoad(c.steps)
end
-- border slide (Core.lua Recalc): the current committed step can't go on here (grey here, or its reagent sold out with
-- less than one craft in the bags) and the next committed recipe is known or taught where you stand, gives points here
-- (frozen chance >= MIN_CHANCE) and the slide is short (<= SLIDE_MAX): the step goes and the next starts at your skill.
-- Its extra materials land on its own buy row (TrimSteps recounts it). Returns the new list, or nil (no slide).
ns.SLIDE_MAX = 8
function ns.SlideCheck(line, c, list, skill, ctx)
    local ci
    for i, s in ipairs(list) do if s.to > skill and s.from <= skill then ci = i; break end end
    local cur, nxt = ci and list[ci], ci and list[ci + 1]
    if not (cur and nxt) or cur.over or nxt.spell == cur.spell then return nil end
    local r, nr = ns.RECIPES[cur.spell], ns.RECIPES[nxt.spell]
    local stuck = ns.LiveChance(cur.spell, skill, r) <= 0
    if not stuck and ns.SoldOut then
        for i = 1, #r[10], 2 do if ns.InBags(r[10][i]) < r[10][i + 1] and ns.SoldOut(r[10][i], ctx) then stuck = true end end
    end
    if not stuck or not nr or cur.to - skill > ns.SLIDE_MAX or ns.Chance(nr, skill) < ns.MIN_CHANCE or nr[4] > skill then return nil end
    if not ((ctx.known and ctx.known[nxt.spell]) or (ns.TeachesHere and ns.TeachesHere(nxt.spell, nr, ctx))) then return nil end
    ns.CommitPatch(line, function(cc)
        table.remove(cc.steps, ci)
        cc.steps[ci].from = skill
    end)
    ns.Log({ k = "route", why = "slide", line = line, skill = skill, rule = "slide", old = cur.spell, new = nxt.spell })
    return ns.StepsLoad(c.steps)
end

-- a step list as plain saved data (commitment c.steps, the frozen proposal) and back. Recipe tables are
-- not saved (subs keep their spell id); a loaded list is a fresh copy, so planning never writes into the saved record.
local function plainCopy(t)
    local o = {}
    for k, v in pairs(t) do
        if k ~= "r" then
            if type(v) == "table" then o[k] = plainCopy(v) elseif type(v) ~= "function" then o[k] = v end
        end
    end
    return o
end
function ns.StepsSave(steps)
    local out = {}
    for i, st in ipairs(steps or NONE) do out[i] = plainCopy(st) end
    return out
end
function ns.StepsLoad(saved)
    if type(saved) ~= "table" then return nil end
    local out = {}
    for i, st in ipairs(saved) do
        if type(st) ~= "table" or not ns.RECIPES[st.spell or 0] or type(st.from) ~= "number" or type(st.to) ~= "number" then return nil end
        local c = plainCopy(st)
        for _, sb in ipairs(c.subs or NONE) do sb.r = ns.RECIPES[sb.spell or 0] end
        if c.subs then for j = #c.subs, 1, -1 do if not c.subs[j].r then table.remove(c.subs, j) end end end
        out[i] = c
    end
    return out
end
ns.TotalSave = function(total) return type(total) == "table" and plainCopy(total) or nil end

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
-- (after every craft without a skill-up the list asked for one craft's worth, gone again after the next).
local shopping
-- the bad-luck margin is for the whole list, not added up step by step: the sum of the steps' margins was far more than
-- one margin for their total (~168g of leftovers over 8 professions). Each step keeps its average crafts
-- and gets a share of one pooled margin (by its variance); a single step is unchanged.
local function pooled(steps)
    if #steps < 2 or ns.LUCK_Z <= 0 then return steps end
    -- each step's own sd and z (old saved steps: derived from their margin); one pooled margin at the variance-weighted
    -- z, never more than the steps' own margins added up, at least the one spare craft of the floor
    local sumVar, zVar, own, vars = 0, 0, 0, {}
    for i, st in ipairs(steps) do
        local sd = st.mean and (st.sd or (st.crafts - st.mean) / ns.LUCK_Z) or 0
        vars[i] = sd > 0 and sd * sd or 0
        sumVar, zVar = sumVar + vars[i], zVar + vars[i] * (st.z or ns.LUCK_Z)
        own = own + (st.mean and math.max(0, st.crafts - st.mean) or 0)
    end
    if sumVar <= 0 then return steps end
    local margin, out = math.min(zVar / math.sqrt(sumVar), own), {}
    if own >= ns.MARGIN_FLOOR then margin = math.max(margin, ns.MARGIN_FLOOR) end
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
    steps = steps or {} -- a stage past a gap has no steps
    local list = shopping(pooled(steps), ctx, false)
    local avg = {}
    for _, it in ipairs(shopping(steps, ctx, true)) do avg[it.id] = it.count end
    for _, it in ipairs(list) do
        it.min = math.min(it.count, avg[it.id] or it.count)
        -- cheap reagents (vendor or auction, up to ns.SPARE_MAX_PRICE each): a few spare, so bad luck or a re-plan doesn't
        -- send you on a flight for 2-3 of them
        if not it.recipe and it.source ~= "craft" and it.source ~= "farm" and it.count >= 2 and (it.price or 0) > 0 and it.price <= ns.SPARE_MAX_PRICE then
            it.count = it.count + (it.count >= 20 and 4 or 3) -- 3-4 spare (not a percentage: 400 cloth would carry 60)
        end
    end
    return list
end
-- pass 2's input: the route's whole need per auction item ({ [id] = n }), only when some item has its own
-- price levels (scanned[id][4]) whose fill price for that need is 1%+ off the stored price; nil = pass 2 changes nothing
function ns.QtyNeed(steps, ctx)
    local q, differs = {}, false
    local sc = CraftifyDB and CraftifyDB.scanned or NONE
    for _, it in ipairs(steps and steps[1] and ns.Shopping(steps, ctx) or NONE) do
        local s = sc[it.id]
        if it.source ~= "craft" and type(s) == "table" and type(s[4]) == "table" and s[4][1] and s[1] then
            q[it.id] = it.count
            local p = ns.QtyPrice(s[4], it.count)
            if p and math.abs(p - s[1]) > 0.01 * s[1] then differs = true end
        end
    end
    return differs and q or nil
end
-- what's left to buy of a shopping item when you own `owned`
function ns.LeftToBuy(it, owned)
    if owned >= (it.min or it.count) then return 0 end
    return math.max(0, it.count - owned)
end
shopping = function(steps, ctx, average)
    local need, info, make, uses = {}, {}, {}, {}
    local function add(part, qty, spell)
        if spell then -- which recipes this material is for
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
    -- made: what this list's own skill steps make;
    -- that covers the in-between need first, nothing is crafted or bought twice
    local made = {}
    for _, st in ipairs(steps) do
        if st.afterGap then break end -- nothing to buy for points the route can't reach
        local r = ns.RECIPES[st.spell]
        local _, parts = ns.RecipeCost(r, ctx)
        local crafts = (average and st.mean) and math.ceil(st.mean - 1e-9) or st.crafts
        if r[2] > 0 then made[r[2]] = (made[r[2]] or 0) + crafts * r[3] end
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
    -- expand what you make, whole crafts only (a recipe making 2 still needs a whole craft for 1)
    local expanded = {}
    for _ = 1, 4 do
        local any = false
        local ids = {}
        for id in pairs(make) do ids[#ids + 1] = id end
        table.sort(ids)
        for _, id in ipairs(ids) do
            local m = make[id]
            -- in-between items you already have (bolts in your bags) need no raw material
            local own = ctx.have and ctx.have(id) or 0
            local crafts = math.ceil(math.max(0, m.count - own - (made[id] or 0)) / ns.RECIPES[m.spell][3] - 1e-9)
            local done = expanded[id] or 0
            if crafts > done then
                any = true
                expanded[id] = crafts
                local sr = ns.RECIPES[m.spell]
                if done == 0 and sr[8] == "i" and ctx.known and not ctx.known[m.spell] and not need[sr[9]] then -- its unknown pattern, as a step's
                    local price, source = ctx.buy(sr[9])
                    add({ id = sr[9], price = price or 0, source = source, recipe = true }, 1)
                end
                local _, subParts = ns.RecipeCost(ns.RECIPES[m.spell], ctx, 1)
                for _, sp in ipairs(subParts) do add(sp, sp.count * (crafts - done), m.spell) end
                for _, tid in ipairs(done == 0 and ns.ToolItems(m.spell) or {}) do -- its tool, when no route step brought one
                    if not need[tid] and not make[tid] and not made[tid] and (ctx.have and ctx.have(tid) or 0) == 0 then
                        local price, source = ctx.buy(tid)
                        if price then add({ id = tid, price = price, source = source }, 1) end
                    end
                end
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
-- sources = ns.Sources in Data_Recipes.lua (s = letters V D Q O, r = skill, i = recipe item, p = {faction, standing},
-- v = {{npc, zone, side}}, q = {{quest, zone, side, level}}). side "A"/"H"; mine = your side.
-- Each row: { spell, kind ("rep"/"vendor"/"drop"/"quest"/"world"), skill, item, rep, vendors, quests, otherSide,
-- known, profit (per craft at today's prices, nil when unknown) }
local KIND_ORDER = { rep = 1, vendor = 2, quest = 3, drop = 4, world = 5, unknown = 6 }
function ns.RareRecipes(line, mine, ctx)
    local out = {}
    local src = ns.Sources or {}
    for _, spell in ipairs(lineSpells(line)) do
        local r, s = ns.RECIPES[spell], src[spell]
        if not (s and s.s) and (r[8] == "?" or r[8] == "i") then -- source not known yet: listed as "being clarified", not hidden
            out[#out + 1] = { spell = spell, kind = "unknown", skill = (s and s.r) or r[4], item = r[8] == "i" and r[9] or nil, rep = s and s.p, vendors = {}, quests = {},
                              unclear = true, otherSide = false, known = ctx and ctx.known and ctx.known[spell] or false }
        elseif s and s.s and not s.s:find("^T") and s.s:find("[VDQO]") then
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
-- a given route (the plain plan: { { spell, from, to } }) at today's prices, the same way ours is costed: crafts from the
-- recipe's colours, learning fees, refunds. Steps the data can't cost are counted in `unknown` (for the plain-plan comparison)
function ns.RouteCost(line, route, ctx)
    local steps, unknown, learned = {}, 0, {}
    for _, g in ipairs(route) do
        local r = ns.RECIPES[g.spell]
        local cost, parts, missing
        if r then cost, parts, missing = ns.RecipeCost(r, ctx) end
        local subs = g.subs or ns.SubsOf(parts) -- the in-between crafts' points, as LevelPlan counts them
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
        if pp then learn = pp[1] end -- a special-vendor pattern's price (Data_PatternPrices.lua, empty in the clean build)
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
