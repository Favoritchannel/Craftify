-- CraftPath: the route as a quest (the author). One quest = everything you can do before you must go back to a trainer:
-- learn at the trainer all ROUTE recipes your skill already allows (several steps ahead, and the next rank when it's
-- open), buy for the whole stretch in one trip (auction, vendor, mail), make the in-between items, craft the steps.
-- Objectives are worked out from what you have right now (bags, bank, mail, known recipes, skill), so they tick by
-- themselves and reopen with what's left. Information only: CraftPath never buys, crafts, trains or takes mail.
local _, ns = ...
local safe = ns.safe

ns.RANK_MIN = { [150] = 50, [225] = 125, [300] = 200 }      -- skill to learn the rank (seen in game)
function ns.RankMin(line, cap) -- a rank quest may want more (Clamlette Surprise, Triage: skill 225)
    local s = ns.RANK_SPECIAL and ns.RANK_SPECIAL[line] and ns.RANK_SPECIAL[line][cap]
    return math.max(ns.RANK_MIN[cap] or 0, s and s.min or 0)
end
ns.RANK_LEVEL = { [150] = 10, [225] = 20, [300] = 35 }      -- character level
ns.RANK_COST = { [75] = 10, [150] = 500, [225] = 5000, [300] = 50000 } -- base prices 10c / 5s / 50s / 5g (research 2026-12-03)
ns.RANK_NAME = { [75] = "Apprentice", [150] = "Journeyman", [225] = "Expert", [300] = "Artisan" }

-- the skill a trainer wants before teaching a recipe: the data's orange or the source list's requirement, the higher
-- (the author, Alchemy 75: Lesser Discolored Healing Potion is orange 55 but needs 85 - the trainer didn't offer it)
function ns.LearnReq(spell, r)
    local src = ns.Sources and ns.Sources[spell]
    return math.max(r and r[4] or 0, src and src.r or 0)
end
local function place(t) return t and { name = t[1], zone = t[3], x = t[4], y = t[5] } or nil end
-- a step the route works without: selling leftovers, collecting for later stages (buying or crafting can't be skipped)
function ns.Skippable(o) return ((o.kind == "sell" or o.kind == "collect") or (o.optional and not o.done)) and (o.id or 0) > 0 end -- A1: an unsure recipe for later too
function ns.SetSkipped(o, on) -- nil o: restore every skipped step
    CraftPathCharDB.skip = CraftPathCharDB.skip or {}
    if o then CraftPathCharDB.skip[o.kind .. ":" .. o.id] = on or nil else CraftPathCharDB.skip = {} end
    ns.questCache = nil
end
-- the zone you stand in by its English name, like the data (GetRealZoneText is localized: a RU client never matched - novice QA)
function ns.HereZone()
    local map = C_Map and C_Map.GetBestMapForUnit and safe(C_Map.GetBestMapForUnit, "player")
    for name, id in pairs(ns.ZONE_MAP or {}) do if id == map then return name end end
    return safe(GetRealZoneText) or ""
end
-- route v2 step 18 (T3-T6, T10, T14): the stage's trip as a tour. Errands here come first (rows group 1: buy before you
-- leave, T3). The other zones are ordered by travel time (ns.OrderStops) once per stage and kept in
-- CraftPathCharDB.tripPlan[line] = { to (the stage end), v (graphV), order }: an emptied zone leaves in place, a new one goes
-- in at its cheapest place after the current stop (ns.TourKeep); a full re-order only at a new graphV (a breakpoint). The
-- end (T5) is the cheapest of the trip's capital, where you are, your side's capitals and your ready hearthstone's town
-- (T6: then "hearth back", ~15 s). q.trip gets sec, est (T13), back, hearth and pos (zone -> tour index).
ns.HEARTH_SEC = 15
-- T14: the trip card's one line, "Trip ~14 min, 3 stops" (+ "(time estimated)", + "hearth back")
function ns.TripCard(t)
    return string.format(ns.Tr("Trip ~%d min, %d stops"), math.max(1, math.floor((t.sec or 0) / 60 + 0.5)), #t.zones)
        .. (t.est and (" " .. ns.Tr("(time estimated)")) or "") .. (t.hearth and (" · " .. ns.Tr("hearth back")) or "")
end
function ns.StageTour(q, line, zone, me)
    local t, side, known = q.trip, me.faction or ns.Faction(), ns.TaxiKnown()
    local backs, seen = {}, {}
    local function addB(z) if z and z ~= "" and not seen[z] then seen[z] = true; backs[#backs + 1] = z end end
    addB(t.back); addB(zone)
    local caps = {}
    for z in pairs(ns.CAPITALS[side] or {}) do caps[#caps + 1] = z end
    table.sort(caps)
    for _, z in ipairs(caps) do addB(z) end
    local hearth = ns.HearthZone and ns.HearthZone()
    addB(hearth)
    local order = ns.OrderStops(t.zones, zone, { side = side, known = known, backs = backs })
    if not me.skill and type(CraftPathCharDB) == "table" then -- the real quest (not a preview of another skill) keeps its order
        CraftPathCharDB.tripPlan = CraftPathCharDB.tripPlan or {}
        local v, tp = ns.Ver().graph, CraftPathCharDB.tripPlan[line]
        if type(tp) == "table" and tp.to == q.to and tp.v == v and type(tp.order) == "table" then order = ns.TourKeep(tp.order, t.zones, side, known) end
        CraftPathCharDB.tripPlan[line] = { to = q.to, v = v, order = order }
    end
    local sec, est, at = 0, false, zone
    for _, z in ipairs(order) do local s, e = ns.LegSec(at, z, side, known); sec, est, at = sec + s, est or e, z end
    local bs, bz
    for _, z in ipairs(backs) do
        local s = z == hearth and ns.HEARTH_SEC or ns.LegSec(at, z, side, known)
        if not bs or s < bs then bs, bz = s, z end
    end
    local pos = {}
    for i, z in ipairs(order) do pos[z] = i end
    t.zones, t.sec, t.est, t.back, t.hearth, t.pos = order, sec + (bs or 0), est, bz or t.back, (bz ~= nil and bz == hearth) or nil, pos
end

-- the trainer for a set of recipes: the one who teaches most of them, nearest first; each recipe gets its own when
-- nobody teaches them all
local function assignTrainers(line, wants)
    local lists, count = {}, {}
    for i, w in ipairs(wants) do
        lists[i] = ns.NearestTrainers and ns.NearestTrainers(line, w.skill, 8, w.spell, w.kind == "rank" and w.cap or nil) or {}
        for rank, t in ipairs(lists[i]) do
            local c = count[t[1]] or { n = 0, best = 99, t = t }
            c.n, c.best = c.n + 1, math.min(c.best, rank)
            count[t[1]] = c
        end
    end
    local top
    for _, c in pairs(count) do
        if not top or c.n > top.n or (c.n == top.n and c.best < top.best) then top = c end
    end
    -- a trainer in the zone you stand in who teaches it wins over "one trip" (sim QA S14: Tailoring 3813 sent to Winterspring
    -- while Magar in Orgrimmar teaches it); NearestTrainers lists your zone first
    local here = ns.HereZone()
    for i, w in ipairs(wants) do
        local pick = lists[i][1]
        if top and not (pick and pick[3] == here) then for _, t in ipairs(lists[i]) do if t[1] == top.t[1] then pick = t end end end
        w.npc = place(pick)
    end
    -- the trainer window you have open lists it: learn it HERE, whoever the plan had (positive evidence; the same step, only
    -- the NPC changes - the author at Doctor Herbert Halsey with Fire Oil in his list, the row and the arrow said Doctor Marsh)
    local open = ns.openTrainer
    local saw = open and CraftPathDB and CraftPathDB.trainerSaw and CraftPathDB.trainerSaw[open]
    if saw and saw.spells then
        local t
        for _, x in ipairs(ns.TRAINERS and ns.TRAINERS[line] or {}) do if x[7] == open then t = x end end
        local c = CraftPathDB.collect and CraftPathDB.collect.trainers and CraftPathDB.collect.trainers[open]
        local p = place(t) or (c and { name = c.name, zone = here, x = c.at and c.at[2], y = c.at and c.at[3] })
        for _, w in ipairs(wants) do
            if p and ((w.spell and saw.spells[w.spell]) or (w.kind == "rank" and saw.ranks and saw.ranks[w.cap])) then w.npc, w.here = p, true end
        end
    end
end
ns.AssignTrainers = assignTrainers -- the offline test

-- the panel, the tracker and the monster marks all ask after one re-plan: build once, reuse until the plan or your
-- bags change (Core clears ns.questCache on bag updates)
local buildQuest
local function fingerprint() -- what the objectives count: route materials owned, crafts in bags, free slots, known recipes
    local plan, n = ns.plan, 0
    if not plan then return 0 end
    for _, it in ipairs(plan.shopping) do n = n + ns.Owned(it.id) * 7 + ns.InBags(it.id) end
    for _, s in ipairs(plan.steps) do local r = ns.RECIPES[s.spell]; if r[2] > 0 then n = n + ns.InBags(r[2]) * 3 end end
    local k = 0
    for _ in pairs(CraftPathCharDB.known or {}) do k = k + 1 end
    return n + (ns.FreeSlots and ns.FreeSlots() or 0) * 101 + k * 1009
end
-- one farming trip: kills (or nodes) the materials still missing for these steps take, with the best source each
ns.FARM_SESSION = 150 -- about half an hour of pulling
local function tripKills(steps, ctx, owned, me)
    local k = 0
    for _, it in ipairs(ns.Shopping(steps, ctx)) do
        if it.source == "farm" then
            local left = ns.LeftToBuy(it, owned(it.id))
            local b = left > 0 and ns.FarmSources and ns.FarmSources(it.id, me)[1]
            if b and b.chance > 0 then k = k + left * 100 / b.chance end
        end
    end
    return k
end
local function partOf(s, n) -- the first n points of a step; crafts in proportion (early points are easier: never short)
    local p = {}
    for key, v in pairs(s) do p[key] = v end
    local pts = s.to - s.from
    p.to, p.crafts = s.from + n, math.max(1, math.ceil(s.crafts * n / pts))
    if s.mean then p.mean = s.mean * n / pts end
    return p
end
function ns.FarmSession(seg, ctx, owned)
    local out = {}
    local me = ns.FarmMe and ns.FarmMe() -- once, not per material per try (it reads your level and gathering skills)
    for i, s in ipairs(seg) do
        out[i] = s
        if tripKills(out, ctx, owned, me) > ns.FARM_SESSION then
            if i > 1 then out[i] = nil; return out end
            local best = 1
            for n = 2, s.to - s.from - 1 do
                if tripKills({ partOf(s, n) }, ctx, owned, me) > ns.FARM_SESSION then break end
                best = n
            end
            return { s.to - s.from > 1 and partOf(s, best) or s }
        end
    end
    return out
end

function ns.BuildQuest(me)
    if me then return buildQuest(me) end
    local c, fp = ns.questCache, fingerprint()
    if c and c.plan == ns.plan and c.skill == ns.state.skill and c.fp == fp and GetTime() - c.t < 5 then return c.q end
    local q = buildQuest()
    ns.questCache = { plan = ns.plan, skill = ns.state.skill, fp = fp, t = GetTime(), q = q }
    ns.LogQuest(q)
    return q
end
-- the log keeps every change of the quest (the author: see what changes and what glitches): objectives added, removed, ticked
local lastQuest = {}
function ns.LogQuest(q)
    if not (q and ns.Log) then return end
    local now = {}
    for _, o in ipairs(q.objectives) do now[o.kind .. ":" .. tostring(o.id or o.spell or o.cap or "")] = (o.done and "done " or "") .. (o.need or "") end
    local old, add, gone, chg = lastQuest[q.line], {}, {}, {}
    lastQuest[q.line] = now
    if not old then return end
    for k, v in pairs(now) do if old[k] == nil then add[#add + 1] = k .. "=" .. v elseif old[k] ~= v then chg[#chg + 1] = k .. ":" .. old[k] .. ">" .. v end end
    for k in pairs(old) do if now[k] == nil then gone[#gone + 1] = k end end
    if add[1] or gone[1] or chg[1] then
        ns.Log({ k = "quest", line = q.line, skill = ns.state.skill, max = ns.state.max, from = q.from, to = q.to,
                 add = add[1] and table.concat(add, " ") or nil, gone = gone[1] and table.concat(gone, " ") or nil, chg = chg[1] and table.concat(chg, " ") or nil })
    end
end
-- route v2 O4: a top-up row's exact amount and what it reaches: "buy 6 more Silk Cloth to reach Azure Silk Hood (145)" =
-- the last step of this stage using the item ends at S, the recipe after it is the target (none: "to finish the stage").
-- D may grow at once and shrinks only by >= 3 (R13 jitter), per line and item for this session.
ns.topD = ns.topD or {}
function ns.TopUpInfo(plan, seg, id, d, skill)
    local last
    for _, s in ipairs(seg) do
        local r = ns.RECIPES[s.spell]
        for k = 1, #(r and r[10] or {}), 2 do if r[10][k] == id and s.to > skill then last = s end end
    end
    local key, target = plan.line .. ":" .. id, nil
    for i, s in ipairs(plan.steps) do -- (the same recipe going on into the next chapter is no new target)
        if s == last and plan.steps[i + 1] and plan.steps[i + 1].spell ~= s.spell then target = plan.steps[i + 1].spell end
    end
    local old = ns.topD[key]
    if old and d < old and old - d < 3 then d = old end
    ns.topD[key] = d
    return { n = d, to = last and last.to or plan.to, target = target }
end
-- me (optional, for the offline test): { skill, max, level, zone, known, have, owned, inMail, faction }
buildQuest = function(me)
    local plan, st = ns.plan, ns.state
    if not plan or not plan.steps[1] or st.line == ns.FISHING then return nil end
    me = me or {}
    local skill, cap = me.skill or st.skill, me.max or st.max
    local level = me.level or safe(UnitLevel, "player") or 60
    local zone = me.zone or ns.HereZone()
    local known = me.known or CraftPathCharDB.known or {}
    -- owned: the plan's own "have" (route v2 S9: Owned minus what an older commitment of another profession holds)
    local have, owned, inMail = me.have or ns.Have, me.owned or (plan.ctx and plan.ctx.have) or ns.Owned, me.inMail or ns.InMail
    local q = { line = plan.line, from = skill, objectives = {} }
    local O = q.objectives

    -- the next rank, if you can learn it already (learn it now, don't come back at the cap)
    local nextCap
    for _, c in ipairs(ns.RANK_CAPS) do if c > cap then nextCap = c; break end end
    local rankNow = nextCap and nextCap <= 300 and cap < plan.to and skill >= ns.RankMin(plan.line, nextCap) and level >= (ns.RANK_LEVEL[nextCap] or 0)
    if cap == 0 then rankNow, nextCap = true, 75 end -- not learned yet: the profession itself first
    local effCap = rankNow and nextCap or cap
    -- trip bundle (the author, Alchemy 225 -> Rogvar in Swamp of Sorrows): a far trainer (outside your capitals) the route sends you
    -- to now - the rank at the cap - or the trainer of the far zone you stand in. Route recipes he teaches don't end the
    -- stage: each is learned there when the skill allows (one visit), and the town you leave from buys for all of them
    local side0 = me.faction or ns.Faction()
    local caps0 = ns.CAPITALS and ns.CAPITALS[side0] or {}
    local farT
    if ns.NearestTrainers and not caps0[zone] then
        for _, t in ipairs(ns.TRAINERS and ns.TRAINERS[plan.line] or {}) do
            local sd = ns.VendorSide({ t[1], t[3], t[4], t[5], t[6] })
            if not farT and t[3] == zone and (sd == "N" or sd == side0) then farT = t end
        end
    end
    if not farT and ns.NearestTrainers and rankNow and cap > 0 and skill >= cap and not (ns.RankSpecial and ns.RankSpecial(plan.line, nextCap, side0)) then
        local ts, inCap = ns.NearestTrainers(plan.line, nextCap, 8, nil, nextCap), false
        for _, t in ipairs(ts) do inCap = inCap or caps0[t[3]] or false end
        if ts[1] and not inCap then farT = ts[1] end
    end
    local function farTeaches(spell, r)
        if not farT or known[spell] or r[8] ~= "t" then return false end
        for _, t in ipairs(ns.NearestTrainers(plan.line, r[4], 20, spell)) do if t[7] == farT[7] then return true end end
        return false
    end
    local bundle = farT and farT[3] ~= zone -- leaving for him: buy everything the trip's steps need here, now

    -- the stretch: steps you can do without another trainer visit
    local seg = {}
    for _, s in ipairs(plan.steps) do
        if s.afterGap then break end
        local r = ns.RECIPES[s.spell]
        if s.from >= effCap then q.stop, q.stopWhy, q.stopCap = s.from, "rank", effCap; break end
        if not known[s.spell] and r[8] == "t" and r[4] > math.max(skill, 1) and not (bundle and farTeaches(s.spell, r)) then q.stop, q.stopWhy, q.stopSpell = s.from, "learn", s.spell; break end
        if r.de and seg[1] and r[4] > math.max(skill, 1) then q.stop, q.stopWhy, q.stopSpell = s.from, "de", s.spell; break end -- next band: next quest
        seg[#seg + 1] = s
    end
    -- one chapter at a time (the author: "1-75: buy, craft, learn, see what's left, sell; not everything for 1-300 at once"): even
    -- with the next rank learned ahead, the stage ends at the chapter's cap, so the shopping never spans two chapters
    local chapterEnd
    for _, c in ipairs(ns.RANK_CAPS) do if c > math.max(skill, 1) then chapterEnd = c; break end end
    if chapterEnd and seg[1] and seg[#seg].to > chapterEnd then
        local cut = {}
        for _, s in ipairs(seg) do
            if s.to <= chapterEnd then cut[#cut + 1] = s elseif s.from < chapterEnd then cut[#cut + 1] = partOf(s, chapterEnd - s.from) end
        end
        seg = cut
        q.stop, q.stopWhy = chapterEnd, "chapter"
    end
    -- own farm, one trip at a time (the author: "show exactly what to do now, dynamically", not "farm 705 cloth"): the stage
    -- ends where farming would take more than one trip; a long first step is cut to the points one trip covers
    if CraftPathCharDB.farm and seg[1] then
        local full = seg[#seg].to
        -- the trip you're on keeps the end it got when it started (QuestTrack): what you farm doesn't stretch it
        -- (QA: "36/36" turned into "36/72"); a new trip counts your stock again
        local tr = type(CraftPathCharDB.quest) == "table" and CraftPathCharDB.quest[plan.line]
        if not me.skill and tr and tr.farmTo and tr.farmTo > math.max(skill, 1) and (tr.from or 0) <= skill and tr.farmTo < full then
            local cut = {}
            for _, s in ipairs(seg) do
                if s.to <= tr.farmTo then cut[#cut + 1] = s elseif s.from < tr.farmTo then cut[#cut + 1] = partOf(s, tr.farmTo - s.from) end
            end
            seg = cut
        else
            seg = ns.FarmSession(seg, plan.ctx, owned)
        end
        if seg[#seg].to < full and not q.stopWhy then q.stop, q.stopWhy = seg[#seg].to, "farm" end
    end
    -- a step whose tool or in-between item needs a recipe you can't learn yet ends the stage before it (the author: at 76 the
    -- quest asked for a Runed Silver Rod, learnable at 100, for the Lesser Protection step at 115)
    for i = 2, #seg do
        local block
        for _, it in ipairs(ns.Shopping({ seg[i] }, plan.ctx)) do
            local r = it.source == "craft" and it.spell and ns.RECIPES[it.spell]
            if r and not known[it.spell] and r[8] ~= "s" and r[4] > math.max(skill, 1) and have(it.id) == 0 and not (bundle and farTeaches(it.spell, r)) then block = it.spell end
        end
        if block then
            for k = #seg, i, -1 do seg[k] = nil end
            q.stop, q.stopWhy, q.stopSpell = seg[#seg].to, "learn", block
            break
        end
    end
    q.to = seg[#seg] and seg[#seg].to or skill
    q.steps = seg
    -- Fast mode: the honest price of speed (the author) - this stage's cost against the Budget route over the same skills, once
    -- per plan and stage (a Budget plan run under the Budget mode's values, then the mode back)
    if CraftPathDB.routeMode == "fast" and seg[1] and q.to > skill then
        local key = skill .. ":" .. q.to
        local c = rawget(plan, "fastX")
        if not (c and c.key == key) then
            local ok, extra = pcall(function()
                ns.ApplyRouteMode("budget")
                local bctx = ns.Memo(ns.Ctx())
                local b = ns.PlanMoney((ns.LevelPlan(plan.line, math.max(1, skill), q.to, bctx)), bctx).cash
                ns.ApplyRouteMode("fast")
                return ns.PlanMoney(seg, plan.ctx).cash - b
            end)
            ns.ApplyRouteMode(CraftPathDB.routeMode)
            c = { key = key, extra = ok and extra or nil }
            rawset(plan, "fastX", c)
        end
        q.fastExtra = c.extra
    end

    -- learn: route recipes the trainer can teach you now (also further steps), plus the rank
    local wants, seen = {}, {}
    if rankNow and cap < effCap then wants[#wants + 1] = { kind = "rank", cap = nextCap, skill = nextCap, cost = ns.RankCost(plan.line, nextCap) } end
    for _, s in ipairs(plan.steps) do
        local r = ns.RECIPES[s.spell]
        -- the far trainer's recipe, learnable by this stage's end (leaving: any the trip's stage reaches): in his group
        local trip = (ns.LearnReq(s.spell, r) <= q.to or (bundle and s.from < q.to)) and farTeaches(s.spell, r)
        if not s.afterGap and not seen[s.spell] and r[8] == "t" and not known[s.spell] and (r[4] <= math.max(skill, 1) or trip) then -- a new profession counts as skill 1
            seen[s.spell] = true
            local req = ns.LearnReq(s.spell, r) -- above your skill: shown by its craft row, "from skill N", never the current row
            wants[#wants + 1] = { kind = "learn", spell = s.spell, skill = r[4], cost = r[9] or 0, at = req > skill and req or nil, trip = trip or nil,
                                  later = s.from >= q.to or nil } -- A2: a later stage's recipe learned on this visit ("for later: fee")
        end
    end
    -- the recipes of in-between items and tools this stage makes (cured hides, bolts, rods) - learn those too
    -- (simulation: "make Cured Medium Hide" with nobody telling you to learn it)
    -- bought up front: every step whose recipe you know or can learn now; one you can't learn yet is bought when you
    -- reach it (the author: the potion 85-90 was skipped, its mats were dead weight)
    local buyNow, buyAt, leaveSteps = {}, {}, {}
    for i, s in ipairs(seg) do
        local r = ns.RECIPES[s.spell]
        local feedsOn = false -- it uses what an up-front step crafts anyway: stays up front (powder -> dynamite, test 70)
        for _, b in ipairs(buyNow) do for k = 1, #(r[10] or {}), 2 do feedsOn = feedsOn or ns.RECIPES[b.spell][2] == r[10][k] end end
        -- (unknown but learnable now stays up front: the author, Engineering 178 - one trip for the stage)
        -- only a recipe you can't learn yet waits (coordinator 12-04: short learnable steps deferred raised shopping stops +32%)
        local defer = i > 1 and not r.de and not feedsOn and not known[s.spell] and r[8] ~= "s" and ns.LearnReq(s.spell, r) > skill
        if defer and not bundle then buyAt[s.spell] = buyAt[s.spell] or s.from else buyNow[#buyNow + 1] = s end
        if defer and bundle then leaveSteps[#leaveSteps + 1] = s end -- trip bundle: bought before you leave
    end
    q.buySteps, q.buyAt = buyNow, buyAt
    local stageList = ns.Shopping(buyNow, plan.ctx)
    local getPatterns, listed = {}, {}
    for _, it in ipairs(stageList) do if it.recipe then listed[it.id] = true end end
    for _, it in ipairs(stageList) do
        local sp = it.source == "craft" and it.spell
        local r = sp and ns.RECIPES[sp]
        -- a pattern on the list you can learn now: its buy row and "learn from your bags" row below say it (the author's friend)
        local onList = r and r[8] == "i" and listed[r[9]] and r[4] <= skill
        if r and not known[sp] and not seen[sp] and r[8] ~= "s" and not onList then
            seen[sp] = true
            local trip = r[8] == "t" and r[4] > math.max(skill, 1) and math.max(r[4], ns.LearnReq(sp, r)) <= q.to and farTeaches(sp, r) -- Stonescale Oil: Rogvar too
            if r[8] == "t" and (r[4] <= math.max(skill, 1) or trip) then wants[#wants + 1] = { kind = "learn", spell = sp, skill = r[4], cost = r[9] or 0, at = ns.LearnReq(sp, r) > skill and ns.LearnReq(sp, r) or nil, trip = trip or nil }
            else getPatterns[#getPatterns + 1] = { kind = "getpattern", spell = sp, id = r[9], done = false, at = r[4] > skill and r[4] or nil } end
        end
    end
    for _, it in ipairs(farT and plan.shopping or {}) do -- a route step's in-between recipe he teaches, learnable by the stage's end
        local r = it.source == "craft" and it.spell and ns.RECIPES[it.spell]
        if r and not seen[it.spell] and not known[it.spell] and r[4] > math.max(skill, 1) and math.max(r[4], ns.LearnReq(it.spell, r)) <= q.to and farTeaches(it.spell, r) then
            seen[it.spell] = true
            wants[#wants + 1] = { kind = "learn", spell = it.spell, skill = r[4], cost = r[9] or 0, at = math.max(r[4], ns.LearnReq(it.spell, r)), trip = true }
        end
    end
    assignTrainers(plan.line, wants)
    for _, w in ipairs(wants) do if w.trip and not w.here then w.npc = place(farT) end end
    for _, w in ipairs(wants) do -- Cooking/First Aid: Expert is a book, Artisan a quest (Fixes.lua)
        local sp, p
        if w.kind == "rank" and ns.RankSpecial then sp, p = ns.RankSpecial(plan.line, w.cap, me.faction or ns.Faction()) end
        if sp then w.special, w.npc, w.cost, w.id, w.here = sp, p, sp.cost, sp.item, nil end
    end
    for _, w in ipairs(wants) do w.done = false; O[#O + 1] = w end

    -- buy for the whole stretch: mail first (it's yours), then the auction, then vendors; in-between items to make
    local list = stageList
    if CraftPathDB.routeMode == "budget" then -- (the author: Budget only; Balanced/Fast keep one trip for the stage)
        -- per-step budget (Create All sim 2026-12-05): the auction's materials stop at the first later step that "Create All"
        -- on an earlier one would eat (every reagent the earlier step buys is shared with it); its share comes when it's
        -- the current step. A later step using the earlier one's product (powder -> dynamite) is by design; vendor goods
        -- stay whole-stage (cheap, one trip)
        local made, buySeg, left = {}, {}, 0
        for _, it in ipairs(stageList) do if it.source == "craft" then made[it.id] = true end end
        for _, s in ipairs(buyNow) do if s.to > skill then left = left + 1 end end
        for _, s in ipairs(buyNow) do
            if s.to > skill then
                local mine, clash = {}, false
                for _, it in ipairs(ns.Shopping({ s }, plan.ctx)) do mine[it.id] = true end
                for _, e in ipairs(buySeg) do
                    local r, free = ns.RECIPES[e.spell], false
                    for k = 1, #(r[10] or {}), 2 do if not made[r[10][k]] and not mine[r[10][k]] then free = true end end
                    if mine[r[2]] then free = true end
                    if not free then clash = true end
                end
                if clash then break end
                buySeg[#buySeg + 1] = s
            end
        end
        if buySeg[1] and #buySeg < left then
            local now = {}
            for _, it in ipairs(ns.Shopping(buySeg, plan.ctx)) do now[it.id] = it end
            list = {}
            for _, it in ipairs(stageList) do
                if it.source == "vendor" then list[#list + 1] = it elseif now[it.id] then list[#list + 1] = now[it.id] end
            end
        end
    end
    for _, g in ipairs(getPatterns) do O[#O + 1] = g end
    local groups = ns.VendorGroups(list, me.faction or ns.Faction(), zone, owned)
    local vendorOf = {}
    for _, g in ipairs(groups) do
        for _, it in ipairs(g.items) do vendorOf[it.id] = g.npc ~= 0 and { name = g.name, zone = g.zone, x = g.x, y = g.y } or { any = true } end
    end
    local makes = {}
    local farmMe = CraftPathCharDB.farm and ns.FarmMe and ns.FarmMe() or nil -- one read for every farm source below
    q.estimate, q.ownedValue = 0, 0
    for _, w in ipairs(wants) do q.estimate = q.estimate + (w.cost or 0) end
    local inBags = me.inBags or ns.InBags
    local segSpell, feeds = {}, {} -- one row per recipe per stage: an in-between item this stage's own skill step makes
    for _, s in ipairs(seg) do segSpell[s.spell] = true end
    -- in-between items are made only for the current and the next step (stress F4: making a later step's bolts early took
    -- the points of the step before it, which then got 0 points after its recipe was bought)
    local soon, ns2 = {}, 0
    for _, s in ipairs(seg) do if s.to > skill and ns2 < 2 then soon[s.spell], ns2 = true, ns2 + 1 end end
    local curSpell, curStep; for _, s in ipairs(seg) do if s.to > skill then curSpell, curStep = s.spell, s; break end end
    local curSet = { [curSpell or 0] = true } -- the current step and its own chain of in-between recipes
    for _ = 1, 3 do
        for _, it in ipairs(list) do
            if it.source == "craft" and it.spell and type(it.uses) == "table" then for _, sp in ipairs(it.uses) do if curSet[sp] then curSet[it.spell] = true end end end
        end
    end
    local function makeNow(it)
        if type(it.uses) ~= "table" or not it.uses[1] then return true end
        -- QA F4c: a later step's in-between item that still gives points waits for its step (BS 9920 took 9918's 9 points)
        local sub = it.spell and ns.RECIPES[it.spell]
        local forCur = false
        for _, sp in ipairs(it.uses) do if curSet[sp] then forCur = true end end
        if curSpell and not forCur and sub and sub[1] == plan.line and ns.Chance(sub, skill) > 0 then return false end
        for _, sp in ipairs(it.uses) do if soon[sp] then return true end end
        return false
    end
    for _ = 1, 3 do -- an in-between item of an in-between item (bolts for a modulator) comes with it
        for _, it in ipairs(list) do if it.source == "craft" and it.spell and makeNow(it) then soon[it.spell] = true end end
    end
    local curNeed = {}
    for _, it in ipairs(curStep and ns.Shopping({ curStep }, plan.ctx) or {}) do if it.source == "craft" then curNeed[it.id] = it.count end end
    local function useN(it) -- every consumer in this stage and how many it takes (the author: the powder said only "Solid Dynamite")
        local n = {}
        for _, s in ipairs(seg) do
            local r = ns.RECIPES[s.spell]
            for k = 1, #(r[10] or {}), 2 do if r[10][k] == it.id then n[s.spell] = (n[s.spell] or 0) + r[10][k + 1] * s.crafts end end
        end
        return n
    end
    for _, it in ipairs(list) do
        if it.source == "craft" and segSpell[it.spell] and (it.fromSteps or 0) + have(it.id) >= it.count then
            feeds[it.spell] = { n = it.count, uses = it.uses, useN = useN(it) } -- merged into that craft row (the author, Engineering 79)
        elseif it.source == "craft" and not makeNow(it) then -- later: its row comes when its step does
        elseif it.source == "craft" then
            -- the current step's whole amount with its luck margin: all the powder once, then all the dynamite (the author, Engineering
            -- 178; replaces F4b's 5 at a time). The powder's own points are in the step's count already (ns.StepChance with subs)
            local need = curNeed[it.id] or it.min or it.count
            makes[#makes + 1] = { kind = "make", id = it.id, spell = it.spell, need = need, got = have(it.id), cur = curNeed[it.id] and true or nil,
                                    uses = it.uses, useN = useN(it) }
        elseif it.source == "farm" then -- farm it yourself; the auction can top up what's missing
            local own = owned(it.id)
            local left = ns.LeftToBuy(it, own)
            local best = ns.FarmSources and ns.FarmSources(it.id, farmMe)[1]
            O[#O + 1] = { kind = "farm", id = it.id, need = it.count, got = math.min(own, it.count), done = left == 0, best = best,
                          ahPrice = plan.ctx.auctionPrice and plan.ctx.auctionPrice(it.id) or nil, left = left }
            local bags, bank = inBags(it.id), have(it.id) - inBags(it.id)
            if bank > 0 and bags < (it.min or it.count) then -- counted in your bags: it ticks as you take it (review)
                O[#O + 1] = { kind = "bank", id = it.id, need = math.min(bank + bags, it.min or it.count), got = bags }
            end
        else
            local own, bags, mail = owned(it.id), have(it.id), inMail(it.id)
            local left = ns.LeftToBuy(it, own)
            q.estimate = q.estimate + (it.price or 0) * left
            q.ownedValue = q.ownedValue + (it.price or 0) * (it.count - left)
            if mail > 0 and bags < (it.min or it.count) then -- what's taken counts: it ticks as you open the letters
                O[#O + 1] = { kind = "mail", id = it.id, need = math.min(mail + bags, it.min or it.count), got = bags }
            end
            local kind = it.source == "vendor" and "vendor" or "ah"
            O[#O + 1] = { kind = kind, id = it.id, need = it.count, got = math.min(own, it.count), done = left == 0,
                          npc = kind == "vendor" and vendorOf[it.id] or nil, recipe = it.recipe, uses = it.uses, useN = useN(it),
                          topUp = left > 0 and not it.recipe and own > 0 and own >= 0.8 * (it.min or it.count) or nil } -- most of it in the bags: craft first, top up after (the author: milk)
            do -- route v2 O4/O6/O7 on the row itself: the exact top-up and its target, the purse's portion, none on sale
                local o = O[#O]
                if o.topUp then o.topUp = ns.TopUpInfo(plan, seg, it.id, left, skill) end
                local price = left > 0 and plan.ctx.buy and plan.ctx.buy(it.id)
                local money = left > 0 and (me.money or safe(GetMoney))
                if price and type(money) == "number" and money < left * price then
                    o.portion = { n = math.floor(money / price), money = money, gap = left * price - money }
                end
                if left > 0 and kind == "ah" and not price and not it.recipe then -- O7: "none on the auction now" + one farm line (D5)
                    o.none = ns.SoldOut and ns.SoldOut(it.id, plan.ctx) and "sold" or "none"
                    o.farmAlt = ns.FarmSources and ns.FarmSources(it.id, farmMe)[1] or nil
                end
            end
            local inB = inBags(it.id)
            local bank = have(it.id) - inB -- bought earlier and put in the bank: take it before crafting
            if bank > 0 and inB < (it.min or it.count) and left == 0 then
                O[#O + 1] = { kind = "bank", id = it.id, need = math.min(bank + inB, it.min or it.count), got = inB }
            end
            if it.recipe then -- a pattern: learn it from your bags once you have it (once; only when your skill allows it)
                local spells = {}
                for _, s in ipairs(seg) do spells[#spells + 1] = s.spell end
                for _, x in ipairs(list) do if x.source == "craft" and x.spell then spells[#spells + 1] = x.spell end end -- an in-between item's pattern too
                for _, sp in ipairs(spells) do
                    local sr = ns.RECIPES[sp]
                    if sr[8] == "i" and sr[9] == it.id and not known[sp] and not seen[sp] and sr[4] <= skill then
                        seen[sp] = true
                        O[#O + 1] = { kind = "pattern", id = it.id, spell = sp, done = false, from = kind == "vendor" and vendorOf[it.id] or nil, fromAH = kind == "ah" } -- where to buy it (the author: "where do I get it?")
                    end
                end
            end
        end
    end
    -- trip bundle: a row only the trip's later steps need says so - "buy before you leave: needed at 256-280"
    if leaveSteps[1] then
        local early, isLeave, nowSteps = {}, {}, {}
        for _, s in ipairs(leaveSteps) do isLeave[s] = true end
        for _, s in ipairs(buyNow) do if not isLeave[s] then nowSteps[#nowSteps + 1] = s end end
        for _, it in ipairs(ns.Shopping(nowSteps, plan.ctx)) do early[it.id] = true end
        for _, s in ipairs(leaveSteps) do -- its recipe, materials and in-between items' materials (Stonescale Eel)
            local ids = {}
            for _, it in ipairs(ns.Shopping({ s }, plan.ctx)) do ids[it.id] = true end
            for _, o in ipairs(O) do
                if (o.kind == "vendor" or o.kind == "ah") and not early[o.id] and ids[o.id] then
                    o.leaveFrom, o.leaveTo = math.min(o.leaveFrom or s.from, s.from), math.max(o.leaveTo or s.to, s.to)
                end
            end
        end
    end
    -- a rank quest's hand-in items (Clamlette Surprise: eggs, clam meat, cheese): buy them with the rest, before you fly
    -- there (the author); an item the route also buys gets the quest's amount added to its line
    local function questMats(sp)
        for _, m in ipairs(sp and sp.mats or {}) do
            local id, n = m[1], m[2]
            local own, o = owned(id), nil
            for _, x in ipairs(O) do if (x.kind == "ah" or x.kind == "vendor") and x.id == id then o = x; break end end
            if o then o.need = o.need + n
            else
                local g = ns.VENDOR_MATS[id] and ns.VendorGroups({ { id = id, count = n, min = n, price = 0, source = "vendor" } }, me.faction or ns.Faction(), zone, function() return 0 end)[1]
                o = { kind = g and "vendor" or "ah", id = id, need = n }
                if g then o.npc = g.npc ~= 0 and { name = g.name, zone = g.zone, x = g.x, y = g.y } or { any = true } end
                O[#O + 1] = o
            end
            o.forQuest, o.questN = sp.what, n
            o.got, o.done = math.min(own, o.need), own >= o.need
            local price = plan.ctx.buy and plan.ctx.buy(id)
            q.estimate = q.estimate + (price or 0) * math.min(n, math.max(0, o.need - own))
        end
    end
    for _, w in ipairs(wants) do if w.special and w.special.kind == "quest" then questMats(w.special) end end
    -- make in-between items for later stages too, while you're at it (the author: craft all the Bolts of Mageweave now, the
    -- headbands later only need crafting) - only from materials you already have beyond this stage's need
    local routeMake, stageCnt = {}, {}
    for _, it in ipairs(plan.shopping) do if it.source == "craft" then routeMake[it.id] = it.count end end
    for _, it in ipairs(list) do stageCnt[it.id] = it.count end
    for _, m in ipairs(makes) do
        local extra = (routeMake[m.id] or 0) - (stageCnt[m.id] or 0)
        local sr = ns.RECIPES[m.spell]
        if extra > 0 and sr and sr[10] and not m.cur then
            local crafts = math.huge
            -- the stage's own in-between items in your bags lowered its raw count: reserve that raw too, or the bolts made ahead
            -- get crafted into this stage, the raw is bought again and made ahead again (sim: Tailoring 205, 20 trips for cloth)
            local covered = math.ceil(math.min(have(m.id), stageCnt[m.id] or 0) / math.max(1, sr[3] or 1))
            for k = 1, #sr[10], 2 do
                local spare = owned(sr[10][k]) - (stageCnt[sr[10][k]] or 0) - covered * sr[10][k + 1]
                crafts = math.min(crafts, math.floor(math.max(0, spare) / sr[10][k + 1]))
            end
            local add = math.min(extra, crafts * math.max(1, sr[3] or 1))
            if add > 0 then m.need, m.ahead = m.need + add, add end
        end
        m.done = m.got >= m.need; O[#O + 1] = m
    end
    -- Create All (sim 2026-12-05): the crafts this row still needs, and whether "Create All" with what's in the bags stays
    -- inside it (at most one craft over); if not, the row says "Create N", naming the later step the rest is for
    -- route v2 U3/O2: "Create All" crafts everything in the bags (the bank doesn't count; another profession's reserved stock
    -- in the bags would be eaten too, so it is not subtracted); slack = one craft, 0 for an over-step (O1: its leftovers)
    local function createCount(o, n, after, slack)
        local r = ns.RECIPES[o.spell]
        if o.done or not r or not r[10] or not r[10][1] then return end
        local can = math.huge
        for k = 1, #r[10], 2 do can = math.min(can, math.floor(inBags(r[10][k]) / r[10][k + 1])) end
        o.createN = math.max(1, n)
        o.createAll = can <= o.createN + (slack or 1) or nil
        if o.createAll then return end
        for i = after + 1, #seg do
            local s = seg[i]
            if s.spell ~= o.spell and s.to > skill then
                local uses = {}
                for _, it in ipairs(ns.Shopping({ s }, plan.ctx)) do uses[it.id] = true end
                for k = 1, #r[10], 2 do if uses[r[10][k]] then o.restFor = s.spell; return end end
            end
        end
    end
    local curIdx = 0
    for i, s in ipairs(seg) do if s.to > skill then curIdx = i; break end end
    for _, m in ipairs(makes) do createCount(m, math.ceil((m.need - m.got) / math.max(1, ns.RECIPES[m.spell][3] or 1)), curIdx) end
    local spaceChecked = false
    for si, s in ipairs(seg) do
        if not spaceChecked and skill < s.to and ns.SpaceFor then -- room in the bags for what the next crafting makes
            spaceChecked = true
            local need, free = ns.SpaceFor(s)
            if need then
                local _, greys, worth = ns.Greys() -- step 28: what the Sell greys button at a vendor would free
                O[#O + 1] = { kind = "space", spell = s.spell, crafts = s.crafts, need = need, got = free, done = false, greys = greys, greyWorth = worth }
            end
        end
        local f = feeds[s.spell]; feeds[s.spell] = nil
        O[#O + 1] = { kind = "craft", spell = s.spell, need = s.to, got = math.min(skill, s.to), done = skill >= s.to, crafts = s.crafts,
                      feeds = f and f.n, feedFor = f and f.uses, useN = f and f.useN, makes = f and s.crafts * (ns.RECIPES[s.spell][3] or 1),
                      buyAt = buyAt[s.spell] and buyAt[s.spell] > skill and buyAt[s.spell] or nil,
                      over = s.over or nil, overN = s.over and s.crafts or nil } -- O1: "Keep crafting X: 3 left, ~1 point"
        if s.over then createCount(O[#O], s.crafts, si, 0) -- the leftovers are the whole over-step: Create All only if it eats no more
        else -- the average crafts from here to the step's end (no luck margin: you look again after them)
            local r, mean = ns.RECIPES[s.spell], 0
            for x = math.max(skill, s.from), s.to - 1 do mean = mean + 1 / math.max(ns.StepChance(r, s.subs, x, s.spell), 0.05) end
            createCount(O[#O], math.floor(mean + 0.5), si)
        end
        local slot = skill < s.to and ns.EnchantSlot and ns.EnchantSlot(s.spell)
        if slot and not (q.targets or {})[slot] then -- something to put the enchant on: one cheap item, enchanted again and again
            q.targets = q.targets or {}; q.targets[slot] = true
            local has = ns.HasSlotItem(slot)
            O[#O + 1] = { kind = "target", slot = slot, spell = s.spell, need = 1, got = has and 1 or 0, done = has }
        end
    end
    -- route v2 A3: a recipe item you hold (bags, bank or mail) for a route step this stage's list doesn't buy: "in your bags -
    -- learn it" before its craft, "learn it at 145" when the skill is not there yet (only up to this stage's end: later ones
    -- come with their stage), "take it out" from the bank or the mail. One that is not on the route: an optional "learn it or
    -- sell ~Y" in the sales section.
    do
        local onRoute = {}
        for _, s in ipairs(plan.steps) do onRoute[s.spell] = true end
        for _, it in ipairs(plan.shopping) do if it.source == "craft" and it.spell then onRoute[it.spell] = true end end
        for _, ri in ipairs(ns.RecipeItems(plan.line)) do
            local sp, id = ri[1], ri[2]
            local r = ns.RECIPES[sp]
            if not known[sp] and not seen[sp] and owned(id) > 0 then
                if onRoute[sp] and r[4] <= math.max(q.to, skill) then
                    seen[sp] = true
                    O[#O + 1] = { kind = "pattern", id = id, spell = sp, done = false, held = true, at = r[4] > skill and r[4] or nil,
                                  inBank = (inBags(id) == 0 and have(id) > 0) or nil, inMail = (have(id) == 0 and inMail(id) > 0) or nil }
                elseif not onRoute[sp] and inBags(id) > 0 then
                    local each = plan.ctx.sellWhere(id)
                    each = each or plan.ctx.vendorSell(id) or 0
                    O[#O + 1] = { kind = "sell", recipeOpt = true, id = id, spell = sp, need = inBags(id), got = 0, each = each, where = "vendor", done = false }
                end
            end
        end
    end
    -- crafted items in your bags: sell them where they bring more (vendor or auction)
    -- (every recipe of this profession you know or the route uses: finished steps' crafts sit in the bags too - the author)
    local sold = {}
    -- in-between items and anything the route or this stage still buys: keep them (sim D6: Light Leather, a starting
    -- recipe's product, bought for Fine Leather Belts was listed to sell right after the purchase: 45 buy/sell rounds in LW)
    for _, it in ipairs(plan.shopping) do sold[it.id] = true end
    for _, it in ipairs(list) do sold[it.id] = true end
    -- tools the route still needs (enchanting rods, the Philosopher's Stone): never "sell" them (simulation: enchanting
    -- sold its rod, bought it again, forever - stuck at 260)
    for _, s in ipairs(plan.steps) do for _, t in ipairs(ns.ToolItems and ns.ToolItems(s.spell) or {}) do sold[t] = true end end
    for _, s in ipairs(plan.steps) do -- and anything the rest of the route uses as a material
        local rr = ns.RECIPES[s.spell]
        for k = 1, #(rr[10] or {}), 2 do sold[rr[10][k]] = true end
    end
    local mine = {}
    for spell in pairs(known) do local r = ns.RECIPES[spell]; if r and r[1] == plan.line then mine[#mine + 1] = spell end end
    for _, s in ipairs(plan.steps) do mine[#mine + 1] = s.spell end
    for _, spell in ipairs(mine) do
        local r = ns.RECIPES[spell]
        local n = r[2] > 0 and not sold[r[2]] and inBags(r[2]) or 0
        if n > 0 then
            sold[r[2]] = true
            local each, where = plan.ctx.sellWhere(r[2])
            -- leftovers the route no longer needs: "the auction" when it pays clearly more, even with "vendor only" (that
            -- setting is about planning; the author: Bolt of Silk Cloth to a vendor for 6s?) - SellAdvice.lua, below
            local vendor = plan.ctx.vendorSell(r[2]) or 0
            if not each and ns.SellAdvice and ns.SellAdvice(r[2], n, plan.ctx) then each, where = vendor, "vendor" end -- no vendor price, a real auction one
            -- an enchanter's own greens (wands) that give more disenchanted: disenchant them, don't sell (QA: both were advised)
            local dv, dneed
            if ns.DEValueOf and plan.line == 333 then dv, dneed = ns.DEValueOf(r[2]) end -- (an "a and f()" keeps only f's first value)
            if dv and dneed and dneed <= math.max(skill, 1) and dv >= (each or 0) then each = nil end
            if each then O[#O + 1] = { kind = "sell", id = r[2], need = n, got = 0, each = each, where = where, vendor = vendor, done = false } end
        end
    end
    -- the dust and essences from disenchanting that the route doesn't use: sell them (QA: counted as money back, no step said so)
    -- never what any shopping list still wants (tool parts too: Runed Golden Rod's essences were sold and rebought in a loop)
    local keepMat = {}
    for _, it in ipairs(plan.shopping) do keepMat[it.id] = true end
    for _, it in ipairs(list) do keepMat[it.id] = true end
    for _, m in ipairs(plan.line == 333 and ns.DE_MATS or {}) do if keepMat[m] then sold[m] = true end end
    for _, m in ipairs(plan.line == 333 and ns.DE_MATS or {}) do
        local n = not sold[m] and inBags(m) or 0
        if n > 0 then
            sold[m] = true
            local ah = plan.ctx.auctionPrice and plan.ctx.auctionPrice(m)
            local vendor = plan.ctx.vendorSell(m) or 0
            local each, where = ah and ah * (1 - ns.CUT), "ah"
            if not each or each < vendor then each, where = vendor, "vendor" end
            if each and each > 0 then O[#O + 1] = { kind = "sell", id = m, need = n, got = 0, each = each, where = where, vendor = vendor, done = false } end
        end
    end
    -- more of a route material than the whole rest of the route needs (later stages too): one note in the sales section,
    -- sell or keep (the author: Solid Stone). Never a buy, never above the work (rule 14)
    -- a fresh list from where you are now: plan.shopping subtracted the in-between items in your bags when it was made, and
    -- those get used up (sim: Runecloth "surplus" at 275 sold, then bought again for the bolts)
    -- materials of a step the skill passed with other recipes (never learned): sorted at once, kept or sold, whatever
    -- the amount (the author: Murloc Eye and Briarthorn bought for the skipped potion 85-90)
    local skippedMats = {}
    local rq = not me.skill and type(CraftPathCharDB.quest) == "table" and CraftPathCharDB.quest[plan.line]
    for _, w in ipairs(type(rq) == "table" and rq.rows or {}) do
        local r = w[1] == "craft" and w[3] and not known[w[3]] and (w[4] or 0) <= skill and ns.RECIPES[w[3]]
        for k = 1, #(r and r[10] or {}), 2 do skippedMats[r[10][k]] = w[3] end
    end
    local routeAll = {}
    for _, it in ipairs(ns.Shopping(ns.TrimSteps(plan.steps, skill, plan.ctx), plan.ctx)) do
        if it.source ~= "craft" and not it.recipe then routeAll[it.id] = it.count end
    end
    for id, cnt in pairs(routeAll) do
        -- the stage's own list may ask for more than the route total (its own luck margin and spares, not pooled): the larger wins
        -- and the route total drifts with luck and later re-plans (sim: selling down to it brought small rebuys): keep half again
        local need = math.max(cnt, stageCnt[id] or 0)
        local extra = owned(id) - need - math.max(5, math.ceil(0.5 * need))
        local beyond = inBags(id) - (stageCnt[id] or 0)
        if extra >= math.max(20, need) then -- and clearly more than the route still uses (the author: 190 for 34)
            O[#O + 1] = { kind = "sell", surplus = true, id = id, need = extra, got = 0, each = plan.ctx.vendorSell(id) or 0, where = "vendor", done = false }
        elseif cnt > (stageCnt[id] or 0) and (beyond >= 10 or (skippedMats[id] and beyond > 0)) then -- a later stage uses what this one doesn't: keep it (the author: "kept for 225+")
            O[#O + 1] = { kind = "sell", keep = q.to, id = id, need = beyond, got = 0, done = false }
        end
    end
    -- leftovers of this profession's materials that nothing on the route (nor another profession planned this session) uses:
    -- an optional sale at the auction or vendor price (the author: Malachite from the dropped Crude Scope steps)
    ns.reagentsOf = ns.reagentsOf or {}
    local reag = ns.reagentsOf[plan.line]
    if not reag then
        reag = {}
        for _, r in pairs(ns.RECIPES) do if r[1] == plan.line then for k = 1, #(r[10] or {}), 2 do reag[r[10][k]] = true end end end
        ns.reagentsOf[plan.line] = reag
    end
    local other = {}
    for l, p in pairs(ns.planOf or {}) do if l ~= plan.line then for _, it in ipairs(p.shopping or {}) do other[it.id] = true end end end
    local used = {} -- anything the rest of the route touches, past a gap too (Shopping stops at one), and its in-between recipes' materials
    for _, it in ipairs(plan.shopping) do
        used[it.id] = true
        local sr = it.spell and ns.RECIPES[it.spell]
        for k = 1, #(sr and sr[10] or {}), 2 do used[sr[10][k]] = true end
    end
    for _, s in ipairs(plan.steps) do
        local r = s.to > skill and ns.RECIPES[s.spell]
        for k = 1, #(r and r[10] or {}), 2 do used[r[10][k]] = true end
    end
    for _, o in ipairs(O) do if o.kind ~= "sell" and o.id then used[o.id] = true end end -- a rank quest's materials too (Cooking: Giant Eggs)
    for id in pairs(reag) do
        local n = not used[id] and not routeAll[id] and not stageCnt[id] and not sold[id] and not other[id] and inBags(id) or 0
        if n > 0 then
            local ah = plan.ctx.auctionPrice and plan.ctx.auctionPrice(id)
            local vendor = plan.ctx.vendorSell(id) or 0
            if (ah or 0) > 0 or vendor > 0 then
                O[#O + 1] = { kind = "sell", unused = true, id = id, need = n, got = 0, ah = ah and ah * (1 - ns.CUT), vendor = vendor, done = false,
                              each = math.max(vendor, ah and ah * (1 - ns.CUT) or 0), where = (ah and ah * (1 - ns.CUT) > vendor) and "ah" or "vendor" }
            end
        end
    end
    do -- a skipped step's material another profession on the account still plans for: kept, not left unsorted
        local listed = {}
        for _, o in ipairs(O) do if o.kind == "sell" and o.id then listed[o.id] = true end end
        for id in pairs(skippedMats) do
            local n = not listed[id] and other[id] and inBags(id) or 0
            if n > 0 then O[#O + 1] = { kind = "sell", keep = q.to, id = id, need = n, got = 0, done = false } end
        end
    end
    -- the auction clearly beats the vendor (net after undercut, cut and deposit; demand caps the count): any mode (SellAdvice.lua)
    for _, o in ipairs(O) do
        local a = o.kind == "sell" and not o.keep and ns.SellAdvice and ns.SellAdvice(o.id, o.need, plan.ctx)
        if a then o.adv, o.each, o.where = a, a.each, "ah" end
    end
    -- collect on the way (the author: level the character and the profession together): what later stages will want farmed,
    -- with what you already put away (bags, bank, mail); sources for your level and zone now
    if CraftPathCharDB.farm then
        local inStage = {}
        for _, it in ipairs(list) do inStage[it.id] = true end
        for _, it in ipairs(plan.shopping) do
            if it.source == "farm" and not inStage[it.id] then
                local own = owned(it.id)
                O[#O + 1] = { kind = "collect", id = it.id, need = it.count, got = math.min(own, it.count), done = own >= it.count,
                              best = ns.FarmSources and ns.FarmSources(it.id, farmMe)[1], left = math.max(0, it.count - own),
                              ahPrice = plan.ctx.auctionPrice and plan.ctx.auctionPrice(it.id) or nil }
            end
        end
    end
    for _, o in ipairs(O) do if o.done == nil then o.done = (o.got or 0) >= (o.need or 1) end end
    -- steps the player skipped (the author: "I don't want to sell this"): optional ones only, per character, until restored
    local skip = CraftPathCharDB.skip or {}
    q.skipped = 0
    for i = #O, 1, -1 do
        local o = O[i]
        if ns.Skippable(o) and skip[o.kind .. ":" .. o.id] then table.remove(O, i); q.skipped = q.skipped + 1 end
    end

    -- the chapter: up to the next rank; it's handed in at the trainer who teaches the next rank (the author)
    local chapterTo = cap > 0 and cap or 75
    if rankNow and nextCap then chapterTo = nextCap end
    q.chapter = { to = math.min(chapterTo, plan.to), rank = ns.RANK_NAME[chapterTo] }
    for _, c in ipairs(ns.RANK_CAPS) do if c < q.chapter.to then q.chapter.from = c end end -- the author: "225 - 225" with a 225 target
    q.chapter.from = q.chapter.from or 1
    -- hand the chapter in only on its LAST stage (this stage reaches the cap); before that it's just in "next stages"
    -- (the author: "hand in at 225" showed while the stage was 195-205)
    if q.chapter.to < plan.to and q.chapter.to < 300 and not rankNow and q.to >= q.chapter.to then
        local nc
        for _, c in ipairs(ns.RANK_CAPS) do if c > q.chapter.to then nc = c; break end end
        local t = nc and ns.NearestTrainers and ns.NearestTrainers(plan.line, nc, 1, nil, nc)[1]
        -- the rank also needs a character level (Journeyman 10, Expert 20, Artisan 35): say so, or it's a dead end (review)
        local needLevel = nc and ns.RANK_LEVEL[nc] or 0
        local canNow = nc and skill >= ns.RankMin(plan.line, nc) and skill >= q.chapter.to and level >= needLevel
        local sp, sNpc
        if ns.RankSpecial then sp, sNpc = ns.RankSpecial(plan.line, nc, me.faction or ns.Faction()) end
        if sp and sp.level then needLevel = math.max(needLevel, sp.level); canNow = canNow and level >= needLevel end
        O[#O + 1] = { kind = "turnin", cap = nc, npc = sNpc or place(t), special = sp, need = q.chapter.to, got = math.min(skill, q.chapter.to), done = false, ready = canNow,
                      level = level < needLevel and needLevel or nil }
        if sp and sp.kind == "quest" then questMats(sp) end
        if level < needLevel then q.blocked = { level = needLevel, cap = nc, at = q.chapter.to } end
    end
    do -- the hand-in's quest materials came after the leftover check: never "unused" (Cooking: Giant Eggs sold and bought again)
        local rowOf = {}
        for _, o in ipairs(O) do if o.kind ~= "sell" and o.id then rowOf[o.id] = true end end
        for i = #O, 1, -1 do if O[i].unused and rowOf[O[i].id] then table.remove(O, i) end end
    end
    q.ahGain = 0 -- the sales section's "auction is worth +X" (rows shown: skipped and removed ones are gone by now)
    for _, o in ipairs(O) do if o.adv then q.ahGain = q.ahGain + o.adv.gain end end

    -- rows never vanish while you work the stage, like a quest log (the author: the own-stock bomb row disappeared mid-craft and
    -- the list jumped): a craft row this stage showed and a re-plan dropped stays ticked at the top, so do ticked buys
    local rec = not me.skill and type(CraftPathCharDB.quest) == "table" and CraftPathCharDB.quest[plan.line]
    local seen = {} -- rows already remembered
    local tick = { craft = true, make = true, ah = true, vendor = true, mail = true, bank = true, farm = true } -- these come back ticked once gone
    if rec and ns.CommitLeft and ns.CommitLeft() and (rec.from or 0) <= skill and skill < math.max(rec.to or 0, q.to) then -- while you shop and craft (a fresh plan is a fresh list)
        rec.rows = rec.rows or {}
        local now = {}
        for _, o in ipairs(O) do now[o.kind .. ":" .. tostring(o.id or o.spell)] = o end
        for i, w in ipairs(rec.rows) do -- the rows shown before keep their place (memo); new rows go below them
            local k = w[1] .. ":" .. tostring(w[2] or w[3])
            local o = now[k]
            seen[k] = true
            if o then w[4], w[5], o.memo = o.need, tick[w[1]] and o.done or nil, o.done and i or nil -- ticked rows hold their place; open ones follow the work order
            elseif w[1] == "craft" or w[5] then -- a craft: ended where you are now; a buy: it was ticked
                local need = w[1] == "craft" and math.min(w[4] or skill, skill) or w[4]
                -- never learned: the skill came from other recipes (the author: a green tick on a potion he never made)
                local skipped = w[1] == "craft" and w[3] and not known[w[3]] or nil
                O[#O + 1] = { kind = w[1], id = w[2], spell = w[3], need = need, got = need, done = true, ended = true, memo = i, skipped = skipped }
            elseif w[1] == "learn" and w[3] and not known[w[3]] then -- the route moved on without it: not needed
                O[#O + 1] = { kind = "learn", spell = w[3], done = true, ended = true, memo = i, skipped = true }
            end
        end
    else rec = nil end

    -- order: things in this zone first among the errands (one trip), then farming, the bank, crafting, selling
    -- two chains (the author): buying = trainer -> thread vendor -> auction -> mail (purchases land there) -> craft;
    -- own farm = vendor and trainer in town -> farm -> bank -> craft -> sell
    local RANK = CraftPathCharDB.farm
        and { vendor = 1, rank = 2, learn = 2, getpattern = 2, ah = 3, target = 3.5, mail = 4, farm = 5, bank = 6, pattern = 7, make = 8, space = 8.5, craft = 9, sell = 10, turnin = 11, collect = 12 }
        or { rank = 1, learn = 1, getpattern = 1, vendor = 2, ah = 3, target = 3.5, mail = 4, bank = 5, farm = 5, pattern = 6, make = 7, space = 7.5, craft = 8, sell = 9, turnin = 10, collect = 12 }
    -- short of bag room: sell what you crafted first, it frees the slots (the author)
    local short = false
    for _, o in ipairs(O) do if o.kind == "space" then short = true end end
    if not short and ns.FreeSlots and ns.FreeSlots() < 6 then short = true end
    -- rule 14: leftovers are an optional sales section at the very bottom, never above learn/buy/craft rows and never the
    -- current row, even short of bag room (the "space" row says to free slots; UI.lua opens the section then)
    q.bagsShort = short
    RANK.sell = 13
    local capsHere = ns.CAPITALS and ns.CAPITALS[me.faction or ns.Faction()] or {}
    local isCapital = capsHere[zone]
    local function hereIn(o, z, capital)
        if o.kind == "space" then return 0 end -- your bags: anywhere
        if o.kind == "pattern" then o = { kind = o.fromAH and "ah" or "vendor", npc = o.from } end -- learnt where it's bought
        if o.kind == "mail" or o.kind == "ah" then return capital and 0 or 1 end
        if o.npc then return (o.npc.zone == z or (o.npc.any and capital)) and 0 or 1 end
        return 1
    end
    -- route v2 U2/S19: the row order keeps the zone the stage began in (its record's zone); arriving somewhere else only
    -- relabels that place's rows "here" in place (o.hereNow), nothing moves above the current row
    local qr = not me.skill and type(CraftPathCharDB.quest) == "table" and CraftPathCharDB.quest[plan.line]
    local orderZone = type(qr) == "table" and qr.zone and (qr.from or 0) <= skill and skill < (qr.to or 0) and qr.zone or zone
    local function here(o) return hereIn(o, orderZone, capsHere[orderZone]) end
    for _, o in ipairs(O) do
        if not o.done and o.kind ~= "space" and o.kind ~= "sell" and (o.npc or o.from or o.kind == "ah" or o.kind == "mail") and hereIn(o, zone, isCapital) == 0 then o.hereNow = true end
    end
    -- route order inside each group (crafting by step, errands by step then kind): each row
    -- belongs to the first stage step that uses it (its recipe, pattern or material; in-between items: their materials too)
    local spellStep, stepOf = {}, {}
    for i, s in ipairs(seg) do
        local r = ns.RECIPES[s.spell]
        spellStep[s.spell] = spellStep[s.spell] or i
        if r[8] ~= "t" and r[9] then stepOf[r[9]] = stepOf[r[9]] or i end -- its pattern item
        for k = 1, #(r[10] or {}), 2 do stepOf[r[10][k]] = stepOf[r[10][k]] or i end
    end
    for _, o in ipairs(O) do
        local r = o.kind == "make" and ns.RECIPES[o.spell]
        for k = 1, #(r and r[10] or {}), 2 do stepOf[r[10][k]] = stepOf[r[10][k]] or stepOf[o.id] end
    end
    local function stepIdx(o)
        if o.kind == "sell" then return math.huge end
        if o.ended then return 0 end -- finished rows of this stage keep the top
        if o.kind == "turnin" or o.kind == "collect" or o.kind == "rank" then return o.kind == "rank" and 1 or math.huge end
        if o.spell then local r = ns.RECIPES[o.spell]; return spellStep[o.spell] or (r and stepOf[r[2]]) or #seg + 1 end -- learnable now for later
        return o.id and stepOf[o.id] or 1
    end
    -- the whole stage's errands first, the ones in this town before the trip (the author: shop once, then craft without leaving):
    -- errands here -> errands elsewhere -> crafting (paced makes with it) by step -> top-ups -> hand-ins -> sales
    for _, o in ipairs(O) do -- O6 (C18): a portion row names the most valuable sale you hold that covers the gap, else nothing
        if o.portion then
            for _, x in ipairs(O) do
                if x.kind == "sell" and (x.each or 0) * (x.need or 0) >= o.portion.gap and (not o.portion.sell or x.each * x.need > o.portion.sellV) then
                    o.portion.sell, o.portion.sellV = x.id, x.each * x.need
                end
            end
        end
    end
    for i, o in ipairs(O) do
        local later = o.kind == "learn" and o.at and not o.trip -- not learnable yet: right before its own craft row, not with the errands (the far trainer's: in his group)
        o.order = i; o.st = stepIdx(o); o.rk = (o.kind == "rank" and o.special and o.special.kind == "quest") and 4.5 or o.topUp and RANK.craft + 0.5 or later and RANK.craft - 0.5 or RANK[o.kind] -- a rank quest: after its shopping
        o.grp = o.ended and 0 or o.kind == "sell" and 6 or (o.kind == "turnin" or o.kind == "collect") and 5 or o.topUp and 4
            or (o.kind == "craft" or o.kind == "make" or later) and 3 or here(o) + 1
        -- at the cap the rank blocks every point (the author, Alchemy 225/225): buy here -> learn it (here: after this town's
        -- errands; elsewhere: the first row of the trip) -> craft
        if o.kind == "rank" and not o.special and cap > 0 and skill >= cap then o.st, o.rk = here(o) == 0 and #seg + 2 or 0, 9 end
        if o.leaveFrom and o.grp == 2 and not (o.npc and farT and o.npc.zone == farT[3]) then o.st = -1 end -- another town's buy before the far trip
    end
    table.sort(O, function(a, b)
        if a.grp ~= b.grp then return a.grp < b.grp end
        if a.st ~= b.st then return a.st < b.st end
        if a.rk ~= b.rk then return a.rk < b.rk end
        return a.order < b.order
    end)
    for i, o in ipairs(O) do o.norm = i end -- the working order: "the one thing to do now" follows it (a remembered craft
    -- row shown above its new pattern buy sent the simulation to craft an unlearned recipe)
    for _, o in ipairs(rec and O or {}) do o.late = o.kind ~= "rank" and not seen[o.kind .. ":" .. tostring(o.id or o.spell)] and 1 or 0 end -- the rank keeps its work place
    for _, o in ipairs(O) do -- the rank's trainer in another zone: shop here first, then the trip (UI hint)
        if o.kind == "rank" and not o.special and not o.done and o.npc and cap > 0 and skill >= cap and hereIn(o, zone, isCapital) == 1 then q.rankTrip = { npc = o.npc, cap = o.cap } end
    end
    -- errands in a far zone (T5): shop here first, then one trip through the zones in row order, learn and craft there, back
    -- to the trip's capital (or here)
    local tz, farTrip, back = {}, false, nil
    for _, o in ipairs(q.rankTrip and {} or O) do
        local p = o.npc or o.from
        local z = o.grp == 2 and not o.done and p and p.zone
        if z and z ~= zone and z ~= "any capital" and not tz[z] then
            tz[z], tz[#tz + 1] = true, z
            if caps0[z] then back = back or z else farTrip = true end
            for _, m in ipairs(ns.TripMates(z)) do if caps0[m] then back = back or m end end -- the capital next to it
        end
    end
    if farTrip then q.trip = { zones = { unpack(tz) }, back = back or zone }; ns.StageTour(q, plan.line, zone, me) end
    if q.trip and q.trip.pos then -- U2/T10: another town's purchases in tour order; they swap among their own slots only, so
        -- every learn / rank / craft row keeps its place after what it needs (T9: buy before consume)
        local pos, slots, rows = q.trip.pos, {}, {}
        for i, o in ipairs(O) do
            local p = o.grp == 2 and (o.kind == "vendor" or o.kind == "ah" or o.kind == "pattern") and (o.npc or o.from)
            if p and pos[p.zone] then slots[#slots + 1] = i; rows[#rows + 1] = o; o.tz = pos[p.zone] end
        end
        table.sort(rows, function(a, b) if a.tz ~= b.tz then return a.tz < b.tz end return a.norm < b.norm end)
        for k, i in ipairs(slots) do O[i] = rows[k] end
        for i, o in ipairs(O) do o.norm = i end
    end
    -- rule 13: a row that turns up mid-stage goes below the rows already shown (a fresh list has none: all in work order)
    if rec then table.sort(O, function(a, b) if a.memo ~= b.memo then return (a.memo or math.huge) < (b.memo or math.huge) end
        if a.late ~= b.late then return a.late < b.late end return a.norm < b.norm end) end
    for _, o in ipairs(rec and O or {}) do -- remember the new rows in the order shown
        if not o.ended and o.late == 1 and o.kind ~= "sell" and o.kind ~= "turnin" and o.kind ~= "collect" then
            rec.rows[#rec.rows + 1] = { o.kind, o.id, o.spell, o.need, tick[o.kind] and o.done or nil }
            o.memo = #rec.rows
        end
    end

    -- what comes after this quest
    if q.stopWhy == "learn" then
        local r = ns.RECIPES[q.stopSpell]
        local t = ns.NearestTrainers and ns.NearestTrainers(plan.line, r[4], 1, q.stopSpell)[1]
        q.next = { kind = "learn", at = r[4], spell = q.stopSpell, npc = place(t) }
    elseif q.stopWhy == "de" then
        q.next = { kind = "de", at = ns.RECIPES[q.stopSpell][4], spell = q.stopSpell }
    elseif q.stopWhy == "rank" then
        local nc
        for _, c in ipairs(ns.RANK_CAPS) do if c > q.stopCap then nc = c; break end end
        local t = nc and ns.NearestTrainers and ns.NearestTrainers(plan.line, nc, 1, nil, nc)[1]
        local sp, sNpc
        if ns.RankSpecial then sp, sNpc = ns.RankSpecial(plan.line, nc, me.faction or ns.Faction()) end
        q.next = { kind = "rank", at = nc and math.max(ns.RankMin(plan.line, nc), q.stopCap) or q.stopCap, cap = nc, npc = sNpc or place(t), special = sp,
                   level = nc and level < (ns.RANK_LEVEL[nc] or 0) and ns.RANK_LEVEL[nc] or nil }
    end
    -- use what you have (the author): known recipes your SPARE stock (beyond this stage's need) can craft now for free skill.
    -- A hint, not a route change: crediting stock inside the route made it blink in the 1-300 simulation.
    q.useStock = {}
    local stageNeed, stepSpell = {}, {}
    for _, it in ipairs(list) do stageNeed[it.id] = (stageNeed[it.id] or 0) + it.count end
    for _, s in ipairs(seg) do stepSpell[s.spell] = true end
    for spell in pairs(known) do
        local r = ns.RECIPES[spell]
        local ch = (r and r[1] == plan.line and r[10] and #r[10] > 0 and not stepSpell[spell]) and ns.Chance(r, skill) or 0
        if ch > 0 then
            local crafts = math.huge
            for k = 1, #r[10], 2 do
                local spare = owned(r[10][k]) - (stageNeed[r[10][k]] or 0)
                crafts = math.min(crafts, math.floor(math.max(0, spare) / r[10][k + 1]))
            end
            local pts = crafts < math.huge and crafts * ch or 0
            if pts >= 1 then q.useStock[#q.useStock + 1] = { spell = spell, crafts = crafts, points = math.floor(pts + 0.5) } end
        end
    end
    table.sort(q.useStock, function(a, b) return a.points > b.points end)
    while #q.useStock > 2 do table.remove(q.useStock) end

    -- the stages after this one (the author: show what comes next, to farm or put aside for it): split the rest of the route
    -- where a new recipe must be learned or a rank cap is reached; each with what it teaches and what it needs
    q.future = {}
    local rest, inSeg = {}, {}
    local cutAt = {} -- a step this stage cut (chapter end, one farm trip): only its part past the cut comes later
    for _, s in ipairs(seg) do inSeg[s] = true; cutAt[s.spell .. ":" .. s.from] = s.to end
    for _, s in ipairs(plan.steps) do
        local t = not inSeg[s] and not s.afterGap and cutAt[s.spell .. ":" .. s.from]
        if t and t < s.to then
            local p, r = partOf(s, t - s.from), {}
            for k, v in pairs(s) do r[k] = v end
            r.from, r.crafts = t, math.max(1, s.crafts - p.crafts)
            if s.mean then r.mean = s.mean - p.mean end
            rest[#rest + 1] = r
        elseif not inSeg[s] and not s.afterGap and not t then rest[#rest + 1] = s end
    end
    local capAt = {}
    for _, c in ipairs(ns.RANK_CAPS) do capAt[c] = true end
    local cur
    for _, s in ipairs(rest) do
        local r = ns.RECIPES[s.spell]
        local needsLearn = not known[s.spell] and (r[8] == "t" or r[8] == "i")
        if not cur or capAt[s.from] or (needsLearn and not cur.learnSet[s.spell]) then
            if #q.future >= 4 then break end
            cur = { from = s.from, to = s.to, steps = {}, learn = {}, learnSet = {}, rank = capAt[s.from] and s.from < 300 and s.from or nil }
            q.future[#q.future + 1] = cur
        end
        cur.steps[#cur.steps + 1] = s
        cur.to = s.to
        if needsLearn and not cur.learnSet[s.spell] then
            cur.learnSet[s.spell] = true
            local t = r[8] == "t" and ns.NearestTrainers and ns.NearestTrainers(plan.line, r[4], 1, s.spell)[1]
            cur.learn[#cur.learn + 1] = { spell = s.spell, npc = place(t), pattern = r[8] == "i" and r[9] or nil }
        end
    end
    local futureShop = {} -- each later stage's list, built once (the trip check below reads it again)
    for _, f in ipairs(q.future) do
        f.mats = {}
        futureShop[f] = ns.Shopping(f.steps, plan.ctx)
        for _, it in ipairs(futureShop[f]) do
            if it.source ~= "craft" then f.mats[#f.mats + 1] = { id = it.id, count = it.count, own = owned(it.id), farm = it.source == "farm" } end
        end
        if f.rank then
            local nc
            for _, c in ipairs(ns.RANK_CAPS) do if c > f.rank then nc = c; break end end
            local t = nc and ns.NearestTrainers and ns.NearestTrainers(plan.line, nc, 1, nil, nc)[1]
            f.rankCap, f.rankNpc = nc, place(t)
        end
        f.learnSet = nil
    end

    -- one trip for several stages (the author: "it sends me to Thunder Bluff now: buy there what the next stages need too"): a
    -- vendor in another zone this quest already sends you to gets the later stages' goods from that zone as well
    local trip = {}
    for i, o in ipairs(O) do if o.kind == "vendor" and o.npc and o.npc.zone and o.npc.zone ~= zone then trip[o.npc.zone] = trip[o.npc.zone] or i end end
    local mates = {} -- a far trip passes its neighbours too (T5: Tarren Mill and Hammerfall on one trip)
    for z, i in pairs(trip) do
        for _, m in ipairs(caps0[z] and {} or ns.TripMates(z)) do if m ~= zone and not trip[m] then mates[m] = i end end
    end
    for m, i in pairs(mates) do trip[m] = i end
    local side = me.faction or ns.Faction()
    local function soldIn(id, z) -- a vendor of this item (your side) in zone z
        local v = ns.VENDOR_MATS and ns.VENDOR_MATS[id]
        for _, npc in ipairs(v and v[2] or {}) do
            local pl = ns.NPC_PLACES and ns.NPC_PLACES[npc]
            local sd = pl and ns.VendorSide(pl)
            if pl and pl[2] == z and (sd == "N" or sd == side) then return npc, pl end
        end
    end
    -- recipes the later stages need that a vendor HERE sells: buy them now, learn them later on the way (the author: don't fly
    -- Orgrimmar -> Thunder Bluff -> Tanaris and back for one recipe); a recipe is bought once, so nothing is wasted
    do
        local have = {}
        for _, o in ipairs(O) do if o.kind == "vendor" then have[o.id] = true end end
        local last = 0
        for i, o in ipairs(O) do if o.kind == "vendor" and o.npc and o.npc.zone == zone then last = i end end
        for _, f in ipairs(q.future) do
            for _, l in ipairs(f.learn) do
                local id = l.pattern
                local npc, pl
                if id then npc, pl = soldIn(id, zone) end -- (an "a and f()" keeps only f's first value)
                if npc and not have[id] and owned(id) == 0 then
                    have[id] = true; last = last + 1
                    -- route v2 A1: certain = inside the committed scope, or cheap (<= 1g and <= 5% of this stage's estimate);
                    -- else an optional row (× skips it)
                    local cm = CraftPathCharDB.route and CraftPathCharDB.route[plan.line] and CraftPathCharDB.route[plan.line].committed
                    local price = plan.ctx.buy and plan.ctx.buy(id) or 0
                    local sure = (type(cm) == "table" and f.from < (cm["until"] or 0)) or (price <= 10000 and price <= 0.05 * math.max(q.estimate or 0, 1))
                    if not sure and (CraftPathCharDB.skip or {})["vendor:" .. id] then -- skipped optional: hidden like the others
                        last = last - 1; q.skipped = (q.skipped or 0) + 1
                    else
                        table.insert(O, last, { kind = "vendor", id = id, need = 1, got = 0, done = false, recipe = true, aheadFrom = f.from, aheadTo = f.to,
                                                forLater = l.spell, optional = not sure or nil, npc = { name = pl[1], zone = pl[2], x = pl[3], y = pl[4] } })
                        for z, k in pairs(trip) do if k >= last then trip[z] = k + 1 end end
                    end
                end
            end
        end
    end
    if next(trip) then
        local byId = {}
        for _, o in ipairs(O) do if o.kind == "vendor" then byId[o.id] = o end end
        for _, f in ipairs(q.future) do
            for _, it in ipairs(futureShop[f]) do
                -- only what you can't buy where you are anyway (Hot Spices are in Orgrimmar too: no need to carry them)
                local npc, pl, at
                if it.source == "vendor" and not soldIn(it.id, zone) then
                    for z, k in pairs(trip) do npc, pl = soldIn(it.id, z); if npc then at = k; break end end
                end
                if at then
                    do
                        local o = byId[it.id]
                        if o then -- already on the list: buy the later need too
                            o.need, o.ahead = o.need + it.count, (o.ahead or 0) + it.count
                            o.got = math.min(owned(it.id), o.need); o.done = o.got >= o.need
                        else
                            o = { kind = "vendor", id = it.id, need = it.count, got = math.min(owned(it.id), it.count), npc = { name = pl[1], zone = pl[2], x = pl[3], y = pl[4] },
                                  recipe = it.recipe, aheadFrom = f.from, aheadTo = f.to }
                            o.done = o.got >= o.need
                            byId[it.id] = o
                            table.insert(O, at + 1, o)
                            for z, k in pairs(trip) do if k > at then trip[z] = k + 1 end end
                        end
                    end
                end
            end
        end
    end

    -- one auction visit per stage (the author): what the next stage of this chapter buys cheaply at the auction comes along now
    -- (each up to SPARE_MAX_PRICE), on this stage's auction rows; never across a rank cap (one chapter at a time)
    do
        local f, lastAH, byId = q.future[1], nil, {}
        for i, o in ipairs(O) do if o.kind == "ah" then byId[o.id] = o; if not o.done then lastAH = i end end end
        -- only for steps certain to come: inside the committed route (the author's waste audit: Heavy Leather / Silk bought ahead for
        -- steps a later re-plan dropped)
        local cm = CraftPathCharDB.route and CraftPathCharDB.route[plan.line] and CraftPathCharDB.route[plan.line].committed
        local sure = me.skill or (type(cm) == "table" and f and f.to <= (cm["until"] or 0))
        if f and lastAH and chapterEnd and f.from < chapterEnd and sure then
            -- only what the next stage's own crafts use: raw for in-between items (cloth for bolts) would be made into this
            -- stage's bolts ahead and bought again (sim: Tailoring 205, Mageweave x10 twenty times)
            local direct = {}
            for _, s in ipairs(f.steps) do direct[s.spell] = true end
            for _, it in ipairs(futureShop[f]) do
                local s, ok = it.source, true
                for _, sp in ipairs(it.uses or {}) do if not direct[sp] then ok = false end end
                if ok and (s == "ah" or s == "external" or s == "snapshot") and not it.recipe and it.id > 0 and (it.price or 0) <= ns.SPARE_MAX_PRICE then
                    local o = byId[it.id]
                    if o then o.need, o.ahead = o.need + it.count, (o.ahead or 0) + it.count
                    else
                        o = { kind = "ah", id = it.id, need = it.count, aheadFrom = f.from, aheadTo = f.to, uses = it.uses,
                              norm = O[lastAH].norm + 0.5, st = O[lastAH].st, rk = O[lastAH].rk, order = O[lastAH].order, grp = O[lastAH].grp } -- right after this stage's last auction row
                        lastAH = lastAH + 1; table.insert(O, lastAH, o); byId[it.id] = o
                    end
                    o.got = math.min(owned(it.id), o.need); o.done = o.got >= o.need
                end
            end
        end
    end
    -- the next chapter on this trip (the author, Alchemy 150, Algernon next to the Undercity trainers: Fire Oil's vials were cut
    -- at 150, and at 150 he went back for 23 Empty + 96 Leaded Vials): with the next rank known (or learned on this visit),
    -- the steps past the chapter end whose recipe you know or can learn now come along on this trip's vendor and auction
    -- rows ("+N for skill 150-165, same trip"). The cut step's own rest always; later steps only inside the committed
    -- route (the author's waste audit), and only what's sold here (this zone's vendors, the auction in a capital)
    if q.stopWhy == "chapter" and chapterEnd and effCap > chapterEnd and not CraftPathCharDB.farm and not next(buyAt) then
        local cm = CraftPathCharDB.route and CraftPathCharDB.route[plan.line] and CraftPathCharDB.route[plan.line].committed
        local ahead, cutSpell = {}, seg[#seg] and seg[#seg].to == chapterEnd and seg[#seg].spell
        for _, s in ipairs(rest) do
            if s.from >= effCap then break end
            local r = ns.RECIPES[s.spell]
            local sure = me.skill or (s.from == chapterEnd and s.spell == cutSpell) or (type(cm) == "table" and s.to <= (cm["until"] or 0))
            if not sure or r.de or (not known[s.spell] and (r[8] ~= "t" or ns.LearnReq(s.spell, r) > math.max(skill, 1))) then break end
            ahead[#ahead + 1] = s
        end
        if ahead[1] then
            local base, all = {}, {}
            for _, it in ipairs(stageList) do base[it.id] = it.count end
            for _, s in ipairs(buyNow) do all[#all + 1] = s end
            for _, s in ipairs(ahead) do all[#all + 1] = s end
            local byId, anchor = {}, {}
            -- only onto a trip still to make: rows already bought don't reopen (sim: the Artisan rank learnable at 200 added a
            -- shopping stop mid-stage for 225+ goods the 225 trip buys anyway)
            local onList = {}
            for _, o in ipairs(O) do
                if o.kind == "vendor" or o.kind == "ah" then onList[o.id] = true end
                if (o.kind == "vendor" or o.kind == "ah") and not o.forQuest and not o.done then
                    byId[o.id] = byId[o.id] or o
                    if o.kind == "ah" then anchor.ah = o elseif o.npc and o.npc.zone == zone then anchor.vendor = o end
                end
            end
            local from, to = ahead[1].from, ahead[#ahead].to
            for _, it in ipairs(ns.Shopping(all, plan.ctx)) do
                local kind = it.source == "vendor" and "vendor" or ((it.source == "ah" or it.source == "external" or it.source == "snapshot") and "ah") or nil
                local extra = kind and not it.recipe and it.id > 0 and it.count - (base[it.id] or 0) or 0
                local o = extra > 0 and byId[it.id]
                if o then
                    o.need, o.ahead, o.aheadFrom, o.aheadTo = o.need + extra, (o.ahead or 0) + extra, o.aheadFrom or from, to
                elseif extra > 0 and not onList[it.id] then -- a new item: only when it's sold where you are
                    local npc, pl
                    if kind == "vendor" then npc, pl = soldIn(it.id, zone) end
                    local a = anchor[kind]
                    if a and (pl or (kind == "ah" and isCapital)) then
                        o = { kind = kind, id = it.id, need = extra, ahead = extra, aheadFrom = from, aheadTo = to, uses = it.uses,
                              npc = pl and { name = pl[1], zone = pl[2], x = pl[3], y = pl[4] } or nil,
                              norm = (a.norm or 0) + 0.5, st = a.st, rk = a.rk, order = a.order, grp = a.grp }
                        for i, x in ipairs(O) do if x == a then table.insert(O, i + 1, o); break end end
                        byId[it.id] = o
                    end
                end
                if o then
                    local own = owned(it.id)
                    q.estimate = q.estimate + (it.price or 0) * math.max(0, math.min(extra, o.need - own))
                    o.got = math.min(own, o.need); o.done = o.got >= o.need
                end
            end
        end
    end
    -- the one thing to do now: the first open objective in the working order (the tracker and the list lead with it)
    local work = {}
    for _, o in ipairs(O) do work[#work + 1] = o end
    table.sort(work, function(a, b) return (a.norm or 0) < (b.norm or 0) end)
    for _, o in ipairs(work) do
        if not o.done and o.kind ~= "collect" and o.kind ~= "sell" and o.kind ~= "turnin" and not o.optional and not ((o.kind == "learn" or o.kind == "pattern") and o.at) then o.isNext = true; q.nextObj = o; break end
    end
    local open = 0
    local total = 0
    for _, o in ipairs(O) do -- "on the way" and "sell" aren't this stage's must-do work (they'd keep the tracker up forever)
        if o.kind ~= "collect" and o.kind ~= "sell" and o.kind ~= "turnin" and not o.optional then total = total + 1; if not o.done then open = open + 1 end end
    end
    q.open, q.total = open, total
    -- cooldown crafts your skill now reaches (Cooldowns.lua): kept apart from the objectives, shown under them, never the route
    if ns.CooldownUnlocks then local ok, cds = pcall(ns.CooldownUnlocks, plan.line, skill, known, plan.ctx, have); q.cooldowns = ok and cds or nil end
    return q
end

-- how many of an item this stage's rows buy, or nil (ns.JourneySpend credits the stage that share of a purchase)
function ns.StageNeed(id)
    local q = ns.plan and ns.BuildQuest and ns.BuildQuest()
    local n
    for _, o in ipairs(q and q.objectives or {}) do
        if o.id == id and o.kind ~= "sell" and o.kind ~= "collect" then n = math.max(n or 0, o.need or math.huge) end
    end
    return n
end
function ns.InStage(id) return ns.StageNeed(id) ~= nil end
-- the money story of a quest: gold at its start, then at its end -> spent, the estimate, what you already owned
function ns.QuestTrack(q)
    if not q then return end
    -- one record per profession: opening your second profession doesn't wipe the first one's (review)
    if type(CraftPathCharDB.quest) ~= "table" or CraftPathCharDB.quest.line then CraftPathCharDB.quest = {} end
    local all = CraftPathCharDB.quest
    local cur = all[q.line]
    if cur and q.from < (cur.from or 0) then cur = nil end -- a record from above your skill (unlearned and back): a new quest
    local purse = safe(GetMoney) or 0
    -- spent = this profession's ledger (AH/vendor/trainer buys for q.line) since the stage began, not the purse delta,
    -- which also caught Cooking mats and anything else bought meanwhile (player report)
    local j = ns.Journey and ns.Journey(q.line, not (q.line == ns.state.line and ns.state.max == 0)) -- none for an unlearned one
    local ledger = j and ns.JourneyTotal(j) or 0
    if cur and (ns.state.skill or 0) >= (cur.to or 0) and (cur.to or 0) > (cur.from or 0) then -- (old saved data may lack them)
        -- older records: the ledger since the stage began; without spend0 the purse delta caught every gold movement (QA 12-05:
        -- 162855 "spent" on a 3489 stage, negative after a sale) -> nil = "spend unknown", never a guess
        local spent = cur.spent or (cur.spend0 and (ledger - cur.spend0)) or nil
        if spent and spent < 0 then spent = nil end
        CraftPathCharDB.questLast = { from = cur.from, to = cur.to, spent = spent, estimate = cur.estimate or 0, owned = cur.ownedValue or 0, sold = cur.sold or 0, t = time(), line = q.line }
        if ns.Log then ns.Log({ k = "quest", line = q.line, from = cur.from, to = cur.to, spent = spent, estimate = cur.estimate, owned = cur.ownedValue, sold = cur.sold }) end
        if ns.OnQuestDone then pcall(ns.OnQuestDone, CraftPathCharDB.questLast) end
        cur = nil
    end
    local prevRec = all[q.line] -- (the finished stage's record: its stage borders carry over)
    if not cur then
        all[q.line] = { from = q.from, to = q.to, money0 = purse, spend0 = ledger, spent = 0, estimate = q.estimate, ownedValue = q.ownedValue, t = time() }
    elseif q.to > (cur.to or 0) then
        cur.to = q.to -- the stretch grew (a rank learned ahead): the same quest goes on
    end
    local rec = all[q.line] -- own farm: the trip's end, fixed when it starts (buildQuest keeps it)
    if not CraftPathCharDB.farm then rec.farmTo = nil
    elseif not rec.farmTo or (ns.state.skill or 0) >= rec.farmTo then rec.farmTo = q.to end
    ns.QuestStamp(q, rec, not cur, cur == nil and type(prevRec) == "table" and prevRec or nil)
end
-- route v2 U1/U2/S17 bookkeeping on the stage record: when each row got done (0 = it was done when the stage began: "already
-- had"), the zone the stage's row order was made in (arriving elsewhere relabels rows, never moves them), and the stage
-- borders cut at the plan version that built them (stage numbers stay until the next breakpoint)
-- route v2 A3: this profession's recipe items { {spell, item}, ... }, built once per line
ns.recipeItemsOf = ns.recipeItemsOf or {}
function ns.RecipeItems(line)
    local t = ns.recipeItemsOf[line]
    if t then return t end
    t = {}
    for sp, r in pairs(ns.RECIPES) do if r[1] == line and r[8] == "i" and type(r[9]) == "number" and r[9] > 0 then t[#t + 1] = { sp, r[9] } end end
    table.sort(t, function(a, b) return a[1] < b[1] end) -- same order every time (13.4.9)
    ns.recipeItemsOf[line] = t
    return t
end
-- route v2 step 26: the next useful item in your bags for the item button (ProfOpen.lua), first match wins: (1) the recipe
-- item of a route recipe you can learn now, (2) a Craftsman's Writ whose order isn't open or done today, then a sealed writ,
-- (3) a Waylaid Crate whose bundle is complete in the bags (only if the game calls the crate usable). Returns item, kind,
-- detail (the spell / the bundle). Candidates go in a fixed order (K3), never pairs() order
function ns.NextItem()
    local plan, line = ns.plan, ns.state.line
    if plan and line and plan.line == line then
        local known, skill, route = CraftPathCharDB.known or {}, ns.state.skill or 0, {}
        for _, s in ipairs(plan.steps or {}) do route[s.spell] = true end
        for _, it in ipairs(plan.shopping or {}) do if it.source == "craft" and it.spell then route[it.spell] = true end end
        for _, ri in ipairs(ns.RecipeItems(line)) do
            local sp, id = ri[1], ri[2]
            if route[sp] and not known[sp] and ns.InBags(id) > 0 and ns.LearnReq(sp, ns.RECIPES[sp]) <= skill then return id, "learn", sp end
        end
    end
    local log = C_QuestLog or {}
    local writs = {}
    for _, w in pairs(ns.WRITS or {}) do writs[#writs + 1] = w end
    table.sort(writs, function(a, b) return a[1] < b[1] end)
    for _, w in ipairs(writs) do
        local open = w.quest and ((log.IsOnQuest and safe(log.IsOnQuest, w.quest)) or (log.IsQuestFlaggedCompleted and safe(log.IsQuestFlaggedCompleted, w.quest)))
        if not open and ns.InBags(w[1]) > 0 then return w[1], "writ" end
    end
    local sealed = {}
    for id in pairs(ns.SEALED_IDS or {}) do sealed[#sealed + 1] = id end
    table.sort(sealed)
    for _, id in ipairs(sealed) do if ns.InBags(id) > 0 then return id, "sealed" end end
    local usable = C_Item and C_Item.IsUsableItem
    for _, id in ipairs(ns.CrateIds and ns.CrateIds() or {}) do
        if ns.InBags(id) > 0 and not (usable and safe(usable, id) == false) then
            for _, b in ipairs(ns.CrateBundles(id) or {}) do
                if b.id and ns.InBags(b.id) >= (b.n or 1) then return id, "crate", b end
            end
        end
    end
end
function ns.QuestKey(o) return o.kind .. ":" .. tostring(o.id or o.spell or o.cap or "") end
-- U11 text budget: a row shows at most ROW_CHARS letters, the detail stays in its tooltip. Parts are the pieces QuestText
-- joins with two spaces; the first always stays (cut at a word with "…" when alone too long), later ones join while they fit
ns.ROW_CHARS, ns.ROW_MAX, ns.DONE_GRACE = 60, 12, 8
function ns.PlainLen(s)
    local p = tostring(s):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    return select(2, p:gsub("[^\128-\191]", "")) -- UTF-8 letters, not bytes (RU/UA)
end
function ns.Budget(text, max)
    max = max or ns.ROW_CHARS
    if ns.PlainLen(text) <= max then return text, false end
    local parts = {}
    for piece in (text .. "  "):gmatch("(.-)  ") do if piece ~= "" then parts[#parts + 1] = piece end end
    local out = parts[1] or ""
    if ns.PlainLen(out) > max then
        local w = {}
        for word in out:gmatch("%S+") do
            if ns.PlainLen(table.concat(w, " ") .. " " .. word) > max - 1 then break end
            w[#w + 1] = word
        end
        out = (w[1] and table.concat(w, " ") or out:sub(1, max)) .. "…"
    end
    for i = 2, #parts do
        if ns.PlainLen(out .. "  " .. parts[i]) <= max then out = out .. "  " .. parts[i] end
    end
    if out:find("|c", 1, true) then out = out .. "|r" end -- a colour cut open closes here
    return out, true
end
function ns.StageOf(rec, skill)
    for i, b in ipairs(type(rec) == "table" and type(rec.borders) == "table" and rec.borders or {}) do
        if skill >= b[1] and (skill < b[2] or (i == #rec.borders and skill == b[2])) then return (rec.base or 1) + i - 1 end
    end
end
function ns.QuestStamp(q, rec, new, prev)
    local now = time()
    if new then
        rec.zone = ns.HereZone and ns.HereZone() or nil
        if prev then rec.borders, rec.base, rec.bV = prev.borders, prev.base, prev.bV end -- the next stage keeps the numbering
    end
    rec.doneAt = type(rec.doneAt) == "table" and rec.doneAt or {}
    for _, o in ipairs(q.objectives or {}) do
        if o.kind ~= "sell" and o.kind ~= "collect" then
            local k = ns.QuestKey(o)
            if o.done then if rec.doneAt[k] == nil then rec.doneAt[k] = new and 0 or now end else rec.doneAt[k] = nil end
        end
    end
    local pv = ns.PlanV and table.concat(ns.PlanV(), ".") or ""
    local n = ns.StageOf(rec, q.from)
    if rec.bV ~= pv or not n then
        n = n or (prev and ns.StageOf(prev, q.from)) or (rec.base and (rec.base + #(rec.borders or {}))) or 1
        rec.borders, rec.base, rec.bV = { { rec.from or q.from, math.max(q.to, rec.to or 0) } }, n, pv
        for _, f in ipairs(q.future or {}) do
            if f.from >= rec.borders[#rec.borders][2] then rec.borders[#rec.borders + 1] = { f.from, f.to } end
        end
    end
    q.stageN = ns.StageOf(rec, q.from) or n
end

-- ---------- route v2 U8: one shared hint slot (one optional line at a time) ----------
-- Candidates by priority: O1's "keep crafting" 3 points before the step's end, "you left <zone> with N errands open", U9
-- price timing, P8 writ refund. A new hint at most once per HINT_GAP; a hint still true stays; none while paused (PS1),
-- on a flight (PS2) or crafting (PS3). Never changes the route. Not here: "you'd be back for N more" at the AH (needs the
-- P4 short probability per row) and learn-ahead at a trainer (A1/A2 rows show it already).
ns.HINT_GAP, ns.PRICE_HI, ns.PRICE_LO, ns.PRICE_OBS = 600, 1.20, 0.85, 5
-- U9: your own median of an item over the last 7 days (CraftPathDB.priceHist[id] = ring of { price, time }); nil under PRICE_OBS
function ns.PriceMedian(id, now)
    local h = CraftPathDB and CraftPathDB.priceHist and CraftPathDB.priceHist[id]
    local v = {}
    for _, e in ipairs(type(h) == "table" and h or {}) do if (now or time()) - e[2] <= 7 * 86400 then v[#v + 1] = e[1] end end
    if #v < ns.PRICE_OBS then return nil end
    table.sort(v)
    return #v % 2 == 1 and v[(#v + 1) / 2] or (v[#v / 2] + v[#v / 2 + 1]) / 2
end
local function hintCandidates(q, plan)
    local out, skill = {}, math.max(1, q.from or 1)
    local st = plan.steps and plan.steps[1]
    local r = st and ns.RECIPES[st.spell]
    if r and #r[10] > 0 and not st.over and skill < st.to and skill >= st.to - 3 then -- O1 pre-hint
        local can = math.huge
        for i = 1, #r[10], 2 do can = math.min(can, math.floor(ns.InBags(r[10][i]) / r[10][i + 1])) end
        local mean = 0
        for x = skill, st.to - 1 do mean = mean + 1 / math.max(ns.StepChance(r, st.subs, x, st.spell), 0.05) end
        local k = can - math.ceil(mean - 1e-9)
        if k >= 1 then out[#out + 1] = { key = "over:" .. st.spell .. ":" .. st.to, text = string.format(ns.Tr("End of %s: ~%d crafts left over - keep crafting"), ns.SpellName(st.spell) or (ns.ItemName and ns.ItemName(r[2])) or tostring(st.spell), k) } end
    end
    local here, rec, now = ns.HereZone(), CraftPathCharDB, time()
    if here ~= "" and here ~= rec.hintNow then -- a zone change: remember the zone you left, for HINT_GAP
        if rec.hintNow then rec.hintLeft = { zone = rec.hintNow, at = now } end
        rec.hintNow = here
    end
    local left = type(rec.hintLeft) == "table" and now - (rec.hintLeft.at or 0) < ns.HINT_GAP and rec.hintLeft.zone
    if left and left ~= here then -- left a zone with open errands there
        local n = 0
        for _, o in ipairs(q.objectives or {}) do if not o.done and not o.optional and o.npc and o.npc.zone == left then n = n + 1 end end
        if n > 0 then out[#out + 1] = { key = "left:" .. left, text = string.format(ns.Tr("You left %s with %d errands open"), ns.ZoneName and ns.ZoneName(left) or left, n) } end
    end
    local spend, usual = 0, 0 -- U9: this stage's auction buys at today's prices against your own 7-day median
    for _, o in ipairs(q.objectives or {}) do
        if o.kind == "ah" and not o.done and (o.need or 0) > (o.got or 0) then
            local s, med = CraftPathDB.scanned[o.id], ns.PriceMedian(o.id)
            if med and type(s) == "table" and s[1] then local n = o.need - (o.got or 0); spend, usual = spend + n * s[1], usual + n * med end
        end
    end
    if usual > 0 and spend >= ns.PRICE_HI * usual then
        out[#out + 1] = { key = "priceHi", text = string.format(ns.Tr("Prices %d%% above your usual: buy later if you can"), math.floor(100 * (spend / usual - 1) + 0.5)) }
    elseif usual > 0 and spend <= ns.PRICE_LO * usual then
        out[#out + 1] = { key = "priceLo", text = string.format(ns.Tr("Prices %d%% below your usual: a good time to buy"), math.floor(100 * (1 - spend / usual) + 0.5)) }
    end
    for _, w in ipairs(ns.OrderList and ns.OrderList() or {}) do -- P8: a held writ order the route's step makes anyway
        for _, s in ipairs(plan.steps or {}) do
            local rr = ns.RECIPES[s.spell]
            if s.from < (q.to or 0) and rr and rr[2] == w[2] then
                out[#out + 1] = { key = "writ:" .. w[1], text = string.format(ns.Tr("Writ order: %s is on your route, craft fills it"), ns.ItemName and ns.ItemName(w[2]) or tostring(w[2])) }
                break
            end
        end
    end
    return out
end
-- the hint to show now, or nil; rec = CraftPathCharDB.hint { key, at }
function ns.HintSlot(q)
    local plan = ns.plan
    if not (q and plan and plan.line == q.line) then return nil end
    if ns.Paused() then return nil end -- PS1
    local okT, taxi = pcall(UnitOnTaxi, "player")
    if okT and taxi == true then return nil end -- PS2
    local okC, cast = pcall(UnitCastingInfo, "player")
    if okC and cast ~= nil and not (ns.Secret and ns.Secret(cast)) then return nil end -- PS3
    local ok, list = pcall(hintCandidates, q, plan)
    if not ok then if ns.LogError then ns.LogError("hint", list) end return nil end
    local cur, now = CraftPathCharDB.hint, time()
    if type(cur) == "table" then for _, h in ipairs(list) do if h.key == cur.key then return h end end end -- still true: it stays
    local h = list[1]
    if not h or (type(cur) == "table" and now - (cur.at or 0) < ns.HINT_GAP) then return nil end
    CraftPathCharDB.hint = { key = h.key, at = now }
    return h
end
