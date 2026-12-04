-- Route changes the player can see (council ROUTE_STABILITY_RULES 8, 9, 12): plan-level hysteresis outside a commitment,
-- big-shock offers inside one ([Show changes] [Keep my plan]), forced changes with [OK] [Undo 60s], and 10 s diff marks.
-- Information only: every button is the player's click; nothing is bought or crafted.
local _, ns = ...
local safe = ns.safe

ns.SWITCH_MIN, ns.SWITCH_SHARE, ns.SWITCH_STEP = 2500, 0.07, 1000 -- 25s or 7% of the route, + 10s per changed step
ns.OFFER_GAP, ns.UNDO_TIME, ns.DIFF_TIME = 600, 60, 10            -- one optional offer per 10 min; Undo 60 s; marks 10 s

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
    -- what you hold counts at its resale value (rule 4), not its price: a route using your stock costs that much less; the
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

-- rule 8: outside a commitment the route on screen stays unless the new one beats it by more than the switching cost,
-- and that saving holds for 2 recomputes in a row (never A -> B -> A without a player action). Returns the old steps
-- (re-priced) to keep, or nil to take the new ones.
local waiting, lastDecision = {}, {}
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
    if chapter(prev.from or from) ~= chapter(from) then waiting[line] = nil; return nil end -- a new chapter: a breakpoint (rule 3)
    -- your own stock leading the route has its own hysteresis (5+ points, Plan.lua ownFirst / finish): it wins at once
    if (steps[1] and steps[1].own) or (total and total.finish) then waiting[line] = nil; return nil end
    local old = ns.TrimSteps(prev.steps, from, ctx)
    local sh = shape(steps)
    if not old or shape(old) == sh then waiting[line] = nil; return nil end
    local gain, cost, info = ns.SwitchGain(line, old, steps, ctx)
    if not gain then waiting[line] = nil; decide(line, "hysteresis: old route impossible", nil, sh); return nil end
    if gain > cost then
        if waiting[line] == sh then waiting[line] = nil; decide(line, "hysteresis: switch", info, sh); return nil end
        waiting[line] = sh
        decide(line, "hysteresis: saving must hold once more", info, sh)
        return old
    end
    waiting[line] = nil
    decide(line, "hysteresis: kept (gain under switching cost)", info, sh)
    return old
end

-- ---------- what the player sees ----------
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
-- why a committed step can't go on (rule 12's fixed list)
local function forcedReason(spell, ctx)
    local r = ns.RECIPES[spell]
    if not r then return "price changed" end
    local _, _, missing = ns.RecipeCost(r, ctx)
    if missing then return "sold out" end
    if not ns.LearnCost(spell, r, ctx) then return "can't learn here" end
    return "price changed"
end
-- after every plan: a structural change gets one banner line with its reason and 10 s of diff marks; a committed step that
-- vanished is a forced change with Undo. Skill-ups are reality: the plan follows quietly (rule 10).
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

-- rule 9, inside a commitment: when prices moved, look at the free route once; a committed reagent at 2x its price or a
-- route 2x cheaper (and the saving beats the switching cost) becomes an offer. One per 10 min, never during a cast or at the
-- auction; a rejected offer comes back only if it saves twice as much.
local checkedAt, offeredAt, rejected = {}, {}, {}
local function busy()
    return (UnitCastingInfo and safe(UnitCastingInfo, "player")) or (AuctionHouseFrame and AuctionHouseFrame:IsShown())
end
function ns.OfferCheck(line, steps, from, ctx, stamp, committed)
    if checkedAt[line] == stamp then return end
    checkedAt[line] = stamp
    local now = safe(time) or 0
    if (offeredAt[line] and now - offeredAt[line] < ns.OFFER_GAP) or busy() then return end
    local keep = { ctx.commitAt, ctx.prefer, ctx.hold, ctx.ownSpell }
    ctx.commitAt, ctx.prefer, ctx.hold, ctx.ownSpell = nil, nil, nil, nil
    local ok, alt = pcall(ns.LevelPlan, line, from, ns.state.target, ctx)
    ctx.commitAt, ctx.prefer, ctx.hold, ctx.ownSpell = keep[1], keep[2], keep[3], keep[4]
    if not ok or not alt or shape(alt) == shape(steps) then return end
    local gain, cost, info = ns.SwitchGain(line, steps, alt, ctx)
    if not gain or gain <= cost or gain < 2 * (rejected[line] or 0) then return end
    local doubled = false
    for id, p in pairs(committed.prices or {}) do local b = ctx.buy(id); if b and p > 0 and b >= 2 * p then doubled = true end end
    if not (doubled or info.new * 2 <= info.old) then return end
    offeredAt[line] = now
    ns.routeBanner = { line = line, t = now, kind = "offer", reason = "price changed", gain = gain, diff = diffOf(steps, alt), alt = alt }
    ns.Log({ k = "route", why = "offer", line = line, skill = from, rule = doubled and "offer: reagent x2" or "offer: route 2x cheaper",
             old = shape(steps), new = shape(alt), gain = math.floor(gain) })
end

-- the player's answers
function ns.OfferAccept()
    local b = ns.routeBanner
    if not b then return end
    local sv = CraftPathCharDB.route and CraftPathCharDB.route[b.line]
    if b.kind == "offer" and sv then
        sv.committed, sv.first = nil, nil
        sv.spells = {}; for _, s in ipairs(b.alt) do sv.spells[#sv.spells + 1] = s.spell end
        ns.Log({ k = "route", why = "you asked", line = b.line, rule = "offer taken" })
        ns.routeBanner = nil
        ns.recalcWhy = "you asked"; ns.questCache = nil; ns.Recalc()
        return
    end
    ns.routeBanner = nil; ns.Changed()
end
function ns.OfferKeep()
    local b = ns.routeBanner
    if b and b.kind == "offer" then rejected[b.line] = b.gain; ns.Log({ k = "route", why = "you asked", line = b.line, rule = "offer kept my plan" }) end
    ns.routeBanner = nil; ns.Changed()
end
function ns.RouteUndo()
    local b = ns.routeBanner
    if not (b and b.kind == "forced" and b.undo) then return end
    pinned[b.line] = { steps = b.undo, to = b.to }
    ns.Log({ k = "route", why = "you asked", line = b.line, rule = "undo forced change" })
    ns.routeBanner = nil; ns.questCache = nil; ns.Recalc()
end

local function names(list, fmt)
    local o = {}
    for i, sp in ipairs(list) do if i > 3 then o[#o + 1] = "…"; break end; o[#o + 1] = string.format(fmt, ns.SpellName(sp) or ("recipe " .. sp)) end
    return o
end
-- the banner rows at the top of the Quest and Leveling lists (UI.lua's hint rows; clicks are the buttons)
function ns.RouteBanner(items)
    local b = ns.routeBanner
    if not (b and ns.plan and b.line == ns.plan.line) then return end
    local age = (safe(time) or 0) - b.t
    local rows = {}
    local REASON = { ["sold out"] = "sold out", ["price changed"] = "price changed", ["cheaper with your mats"] = "cheaper with your mats",
                     ["can't learn here"] = "can't learn here", ["you asked"] = "you asked" }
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
