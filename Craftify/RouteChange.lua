-- Craftify. Copyright (c) 2026 Favoritchannel. License: GPL-2.0-or-later (see LICENSE and NOTICE).
-- Route changes you can see: plan-level hysteresis outside a commitment,
-- big-shock offers inside one ([Show changes] [Keep my plan]), forced changes with [OK] [Undo 60s], and 10 s diff marks.
-- Information only: every button is your own click; nothing is bought or crafted.
local _, ns = ...
local safe = ns.safe

ns.SWITCH_MIN, ns.SWITCH_SHARE, ns.SWITCH_STEP = 2500, 0.07, 1000 -- 25s or 7% of the route, + 10s per changed step
ns.OFFER_GAP, ns.UNDO_TIME, ns.DIFF_TIME = 600, 60, 10            -- one optional offer per 10 min; Undo 60 s; marks 10 s
ns.OFFER_AGE, ns.PRICE_OLD = 6 * 3600, 86400                      -- a commitment this old takes any paying offer; prices this old get a reminder

local function shape(steps) local o = {}; for _, s in ipairs(steps or {}) do o[#o + 1] = s.spell .. "-" .. s.to end; return table.concat(o, " ") end
local function routeOf(steps) local o = {}; for _, s in ipairs(steps) do if not s.afterGap then o[#o + 1] = { spell = s.spell, from = s.from, to = s.to } end end; return o end
local function needOf(steps)
    local n = {}
    for _, s in ipairs(steps) do
        local r = ns.RECIPES[s.spell]
        for k = 1, #(r and r[10] or {}), 2 do n[r[10][k]] = (n[r[10][k]] or 0) + math.ceil(s.crafts or 0) * r[10][k + 1] end
    end
    return n
end
local function spellSet(steps) local o = {}; for _, s in ipairs(steps) do o[s.spell] = (o[s.spell] or 0) + (s.crafts or 0) end; return o end

-- what switching from `old` to `new` gains (net gold at today's prices, both costed the same way) and what it costs: the
-- threshold, the materials you hold that only the old route uses (bought price minus resale), 10s per changed recipe.
-- nil when the old route can't be costed any more (a recipe without a price or teacher): nothing to hold on to.
function ns.SwitchGain(line, old, new, ctx)
    local mo, mn = ns.RouteCost(line, routeOf(old), ctx), ns.RouteCost(line, routeOf(new), ctx)
    if mo.unknown > 0 then return nil end
    -- what you hold counts at its resale value, not its price: a route using your stock costs that much less; the
    -- stock only the old route uses is what switching wastes
    local no, nn, waste = needOf(old), needOf(new), 0
    local function credit(need)
        local c = 0
        if ctx.have then for id, q in pairs(need) do c = c + math.min(ctx.have(id), q) * math.max(0, (ctx.buy(id) or 0) - ns.ResaleValue(id, ctx)) end end
        return c
    end
    local co, cn = credit(no), credit(nn)
    if ctx.have then
        for id, q in pairs(no) do
            local spare = math.min(ctx.have(id), q) - (nn[id] or 0)
            if spare > 0 then waste = waste + spare * math.max(0, (ctx.buy(id) or 0) - ns.ResaleValue(id, ctx)) end
        end
    end
    local so, sn, changed = spellSet(old), spellSet(new), 0
    for s in pairs(sn) do if not so[s] then changed = changed + 1 end end
    for s in pairs(so) do if not sn[s] then changed = changed + 1 end end
    local cost = math.max(ns.SWITCH_MIN, ns.SWITCH_SHARE * math.max(0, mo.net - co)) + ns.SWITCH_STEP * changed -- waste is inside the credits
    return (mo.net - co) - (mn.net - cn), cost, { old = mo.net - co, new = mn.net - cn, waste = waste, changed = changed }
end

-- outside a commitment the route on screen stays unless the new one beats it by more than the
-- switching cost, at this price version AND again at a later, distinct one (back-to-back events carry no new evidence;
-- never A -> B -> A without a player action). The waiting challenger is saved in route[line].pending = {shape, gain,
-- priceV}, so it survives /reload; another challenger replaces it. Returns the old steps (re-priced) to keep, or nil.
local lastDecision = {}
local function decide(line, rule, info, newShape)
    local key = rule .. newShape
    if lastDecision[line] == key then return end -- one log entry per decision, not one per recompute
    lastDecision[line] = key
    ns.Log({ k = "route", why = "hysteresis", line = line, skill = ns.state.skill, rule = rule, new = newShape,
             gain = info and math.floor(info.old - info.new) or nil, waste = info and math.floor(info.waste) or nil, changed = info and info.changed or nil })
end
local function chapter(x) for _, cap in ipairs(ns.RANK_CAPS) do if cap > x then return cap end end return 300 end
function ns.HoldRoute(prev, steps, from, ctx, total)
    local line = prev.line
    CraftifyCharDB.route = CraftifyCharDB.route or {}
    local sv = CraftifyCharDB.route[line] or {}
    CraftifyCharDB.route[line] = sv
    if chapter(prev.from or from) ~= chapter(from) then sv.pending = nil; return nil end -- a new chapter: a breakpoint
    -- own stock and a finish from stock no longer win at once
    local old = ns.TrimSteps(prev.steps, from, ctx)
    local sh = shape(steps)
    if not old or shape(old) == sh then sv.pending = nil; return nil end
    local gain, cost, info = ns.SwitchGain(line, old, steps, ctx)
    if not gain then sv.pending = nil; decide(line, "hysteresis: old route impossible", nil, sh); return nil end
    local pv = ns.PlanV and ns.PlanV()[1] or 0
    local p = type(sv.pending) == "table" and sv.pending or nil
    if gain > cost then
        if p and p.shape == sh and pv > (p.priceV or pv) then sv.pending = nil; decide(line, "hysteresis: switch", info, sh); return nil end
        if not (p and p.shape == sh) then sv.pending = { shape = sh, gain = math.floor(gain), priceV = pv } end
        decide(line, "hysteresis: saving must hold at a newer price check", info, sh)
        return old
    end
    if p and p.shape == sh then sv.pending = nil end -- re-checked and gone
    decide(line, "hysteresis: kept (gain under switching cost)", info, sh)
    return old
end

-- ---------- what you see ----------
ns.routeBanner = nil -- { line, t, reason, kind = "info"/"forced"/"offer", diff, gain }
local pinned = {} -- an Undo: these steps hold for the line until they end, the target changes or you recalculate
function ns.PinnedSteps(line, from, ctx)
    local p = pinned[line]
    if not p then return nil end
    if ns.recalcWhy == "you asked" or p.to ~= ns.state.target then pinned[line] = nil; return nil end
    local s = ns.TrimSteps(p.steps, from, ctx)
    if not s then pinned[line] = nil end
    return s
end
local function redrawLater(sec) if C_Timer then C_Timer.After(sec + 0.5, function() if ns.Changed then ns.Changed() end end) end end

-- the diff of two routes: + new recipes, - removed ones, "12 -> 9" craft counts that moved by more than 2
local function diffOf(old, new)
    local so, sn, d = spellSet(old), spellSet(new), { added = {}, removed = {}, moved = {} }
    for _, s in ipairs(new) do if not so[s.spell] and not d.added[s.spell] then d.added[#d.added + 1] = s.spell; d.added[s.spell] = true end end
    for _, s in ipairs(old) do if not sn[s.spell] and not d.removed[s.spell] then d.removed[#d.removed + 1] = s.spell; d.removed[s.spell] = true end end
    for s, n in pairs(sn) do if so[s] and math.abs(so[s] - n) > 2 then d.moved[#d.moved + 1] = { s, math.ceil(so[s]), math.ceil(n) } end end
    table.sort(d.moved, function(a, b) return a[1] < b[1] end)
    return d
end
-- why a committed step can't go on (a fixed list)
local function forcedReason(spell, ctx)
    local r = ns.RECIPES[spell]
    if not r then return "price changed" end
    local _, _, missing = ns.RecipeCost(r, ctx)
    if missing then return "sold out" end
    if not ns.LearnCost(spell, r, ctx) then return "can't learn here" end
    return "price changed"
end
-- after every plan: a structural change gets one banner line with its reason and 10 s of diff marks; a committed step that
-- vanished is a forced change with Undo. Skill-ups are reality: the plan follows quietly.
function ns.NoteChange(prev, steps, from, committed, why, ctx)
    local old = {}
    for _, s in ipairs(prev.steps or {}) do if s.to > from then old[#old + 1] = s end end
    if shape(old) == shape(steps) or not old[1] then return end
    local now = safe(time) or 0
    local lost
    if committed and why ~= "you asked" then
        local has = spellSet(steps)
        for i, sp in ipairs(committed.spells or {}) do if (committed.to[i] or 0) > from and not has[sp] then lost = sp; break end end
    end
    if lost then
        ns.routeBanner = { line = prev.line, t = now, kind = "forced", reason = forcedReason(lost, ctx), diff = diffOf(old, steps), undo = old, to = prev.to }
        ns.Log({ k = "route", why = why, line = prev.line, skill = from, rule = "forced: " .. ns.routeBanner.reason, old = shape(old), new = shape(steps) })
        redrawLater(ns.UNDO_TIME)
    elseif why and not tostring(why):match("^skill") then
        ns.routeBanner = { line = prev.line, t = now, kind = "info", reason = why == "you asked" and "you asked"
                               or tostring(why):match("bought") and "cheaper with your mats" or "price changed", diff = diffOf(old, steps) }
        redrawLater(ns.DIFF_TIME)
    end
end

-- inside a commitment: when prices moved, look at the free route once; a committed reagent at 2x its price or a
-- route 2x cheaper (and the saving beats the switching cost) becomes an offer. One per 10 min, never during a cast or at the
-- auction; a rejected offer comes back only if it saves twice as much.
-- the offer state is saved per line (route[line].offer = {rejected = {shape -> {gain, priceV}}, offeredAt, checkedAt}),
-- so a /reload neither repeats a rejected offer nor forgets the 10-min gap. A rejected shape returns only at >= 2x its gain
-- and a newer priceV.
local function offerState(line)
    CraftifyCharDB.route = CraftifyCharDB.route or {}
    local sv = CraftifyCharDB.route[line] or {}
    CraftifyCharDB.route[line] = sv
    local o = type(sv.offer) == "table" and sv.offer or {}
    o.rejected = type(o.rejected) == "table" and o.rejected or {}
    sv.offer = o
    return o
end
function ns.OfferRejected(line, sh, gain)
    local r = offerState(line).rejected[sh]
    local pv = ns.PlanV and ns.PlanV()[1] or 0
    return type(r) == "table" and not ((gain or 0) >= 2 * (r.gain or 0) and pv > (r.priceV or pv))
end
local function busy()
    return (UnitCastingInfo and safe(UnitCastingInfo, "player")) or (AuctionHouseFrame and AuctionHouseFrame:IsShown())
end
function ns.OfferCheck(line, steps, from, ctx, stamp, committed)
    local os_ = offerState(line)
    if os_.checkedAt == stamp then return end
    os_.checkedAt = stamp
    local now = safe(time) or 0
    if (os_.offeredAt and now - os_.offeredAt < ns.OFFER_GAP) or busy() then return end
    local keep = { ctx.commitAt, ctx.prefer, ctx.hold, ctx.ownSpell }
    ctx.commitAt, ctx.prefer, ctx.hold, ctx.ownSpell = nil, nil, nil, nil
    local ok, alt, altTotal = pcall(ns.LevelPlan, line, from, ns.state.target, ctx)
    ctx.commitAt, ctx.prefer, ctx.hold, ctx.ownSpell = keep[1], keep[2], keep[3], keep[4]
    if not ok or not alt or shape(alt) == shape(steps) then return end
    local gain, cost, info = ns.SwitchGain(line, steps, alt, ctx)
    if not gain or gain <= cost or ns.OfferRejected(line, shape(alt), gain) then return end
    local doubled = false
    for id, p in pairs(committed.prices or {}) do local b = ctx.buy(id); if b and p > 0 and b >= 2 * p then doubled = true end end
    -- back hours later with a newer price check: any route that pays for the switch is offered, no shock needed
    local refreshed = committed.t and now - committed.t >= ns.OFFER_AGE and type(committed.planV) == "table"
        and (ns.PlanV and ns.PlanV()[1] or 0) > (committed.planV[1] or math.huge)
    if not (doubled or info.new * 2 <= info.old or refreshed) then return end
    os_.offeredAt = now
    ns.routeBanner = { line = line, t = now, kind = "offer", reason = "price changed", gain = gain, diff = diffOf(steps, alt), alt = alt, altTotal = altTotal }
    ns.Log({ k = "route", why = "offer", line = line, skill = from, rule = doubled and "offer: reagent x2" or info.new * 2 <= info.old and "offer: route 2x cheaper" or "offer: newer prices",
             old = shape(steps), new = shape(alt), gain = math.floor(gain) })
end

-- the scope ended; the carried-over list stays and the next stage's fresh plan is offered ([Show changes] [Keep my plan])
function ns.StageOffer(line, kept, alt, altTotal, from, ctx)
    if not alt or shape(alt) == shape(kept) then return end
    local gain = ns.SwitchGain(line, kept, alt, ctx)
    if gain and gain <= 0 then return end -- not cheaper: nothing worth a banner
    if ns.OfferRejected(line, shape(alt), gain) then return end -- "Keep my plan" holds across /reload
    ns.routeBanner = { line = line, t = safe(time) or 0, kind = "offer", reason = "stage finished", gain = math.max(0, gain or 0),
                       diff = diffOf(kept, alt), alt = alt, altTotal = altTotal }
    ns.Log({ k = "route", why = "offer", line = line, skill = from, rule = "offer: next stage", old = shape(kept), new = shape(alt) })
end

-- your answers
function ns.OfferAccept()
    local b = ns.routeBanner
    if not b then return end
    local sv = CraftifyCharDB.route and CraftifyCharDB.route[b.line]
    if b.kind == "offer" and sv then
        -- accept installs exactly the offered steps (no new plan): into the commitment, else as the frozen proposal
        local c = ns.CommitLeft() and sv.committed
        if c then
            ns.CommitPatch(b.line, function(cc) cc.steps, cc.total = ns.StepsSave(b.alt), ns.TotalSave(b.altTotal) or cc.total end)
        else
            sv.committed = nil
            sv.proposal = { steps = ns.StepsSave(b.alt), total = ns.TotalSave(b.altTotal) or (sv.proposal and sv.proposal.total),
                            planV = ns.PlanV(), to = sv.to, from = ns.state.skill }
        end
        sv.pending, sv.first = nil, nil
        sv.spells = {}; for _, s in ipairs(b.alt) do sv.spells[#sv.spells + 1] = s.spell end
        ns.Log({ k = "route", why = "you asked", line = b.line, rule = "offer taken" })
        ns.routeBanner = nil
        ns.recalcWhy = "offer taken"; ns.questCache = nil; ns.Recalc()
        return
    end
    ns.routeBanner = nil; ns.Changed()
end
function ns.OfferKeep()
    local b = ns.routeBanner
    if b and b.kind == "offer" then
        offerState(b.line).rejected[shape(b.alt)] = { gain = math.floor(b.gain or 0), priceV = ns.PlanV and ns.PlanV()[1] or 0 }
        ns.Log({ k = "route", why = "you asked", line = b.line, rule = "offer kept my plan" }) end
    ns.routeBanner = nil; ns.Changed()
end
function ns.RouteUndo()
    local b = ns.routeBanner
    if not (b and b.kind == "forced" and b.undo) then return end
    -- inside a commitment the Undo is written into it (a /reload keeps the old steps too); outside, a pin in memory
    if ns.CommitPatch and ns.CommitLeft() then ns.CommitPatch(b.line, function(c) c.steps = ns.StepsSave(b.undo) end)
    else pinned[b.line] = { steps = b.undo, to = b.to } end
    ns.Log({ k = "route", why = "you asked", line = b.line, rule = "undo forced change" })
    ns.routeBanner = nil; ns.questCache = nil; ns.Recalc()
end

local function names(list, fmt)
    local o = {}
    for i, sp in ipairs(list) do if i > 3 then o[#o + 1] = "…"; break end; o[#o + 1] = string.format(fmt, ns.SpellName(sp) or ("recipe " .. sp)) end
    return o
end
local REASON = { ["sold out"] = "sold out", ["price changed"] = "price changed", ["cheaper with your mats"] = "cheaper with your mats",
                 ["can't learn here"] = "can't learn here", ["you asked"] = "you asked", ["stage finished"] = "stage finished" }
-- the banner rows at the top of the Quest and Leveling lists (UI.lua's hint rows; clicks are the buttons)
function ns.RouteBanner(items)
    local b = ns.routeBanner
    if not (b and ns.plan and b.line == ns.plan.line) then
        -- no banner: prices checked over a day ago get a reminder, a fresh check may find a cheaper route
        local at = ns.plan and math.max(ns.plan.priceAge or 0, CraftifyDB.auctionatorAt or 0) or 0
        if at > 0 and (safe(time) or 0) - at >= ns.PRICE_OLD then
            table.insert(items, 1, { kind = "hint", text = "|cffff8c4d" .. ns.Tr("Prices are over a day old and may have changed. Open the Auction House and press Check prices (or run Auctionator's Scan): Craftify recalculates and offers a cheaper route if there is one.") .. "|r" })
        end
        return
    end
    if b.kind == "offer" and ns.Paused and ns.Paused() then return end -- an offer waits until you resume
    local age = (safe(time) or 0) - b.t
    local rows = {}
    local reason = ns.Tr(REASON[b.reason] or "price changed")
    if b.kind == "offer" then
        rows[#rows + 1] = { kind = "hint", text = "|cffffd100" .. string.format(ns.Tr("A cheaper route: saves ~%s (%s)."), ns.Money(b.gain), reason) .. "|r" }
        rows[#rows + 1] = { kind = "hint", text = "|cff9fd0ff" .. ns.Tr("[Show changes]") .. "|r", onClick = ns.OfferAccept }
        rows[#rows + 1] = { kind = "hint", text = "|cff9fd0ff" .. ns.Tr("[Keep my plan]") .. "|r", onClick = ns.OfferKeep }
    elseif b.kind == "forced" and age < ns.UNDO_TIME then
        rows[#rows + 1] = { kind = "hint", text = "|cffff8c4d" .. string.format(ns.Tr("Route changed: %s."), reason) .. "|r  |cff9fd0ff" .. ns.Tr("[OK]") .. "|r", onClick = ns.OfferAccept }
        rows[#rows + 1] = { kind = "hint", text = "|cff9fd0ff" .. string.format(ns.Tr("[Undo] (%d s)"), ns.UNDO_TIME - age) .. "|r", onClick = ns.RouteUndo }
    elseif b.kind == "info" and age < ns.DIFF_TIME then
        rows[#rows + 1] = { kind = "hint", text = "|cff9fd0ff" .. string.format(ns.Tr("Route changed: %s."), reason) .. "|r", onClick = ns.OfferAccept }
    else
        if b.kind ~= "offer" then ns.routeBanner = nil end
        return
    end
    if b.diff and age < ns.DIFF_TIME then -- diff marks: + new, - removed (grey), "12 -> 9"
        local parts = names(b.diff.added, "|cff7fd17f+ %s|r")
        for _, t in ipairs(names(b.diff.removed, "|cff808080- %s|r")) do parts[#parts + 1] = t end
        for i, m in ipairs(b.diff.moved) do if i <= 3 then parts[#parts + 1] = string.format("%s %d -> %d", ns.SpellName(m[1]) or ("recipe " .. m[1]), m[2], m[3]) end end
        if parts[1] then rows[#rows + 1] = { kind = "hint", text = table.concat(parts, "  ·  ") } end
    end
    for i = #rows, 1, -1 do table.insert(items, 1, rows[i]) end
end
