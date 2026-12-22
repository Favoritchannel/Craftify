-- Craftify. Copyright (c) 2026 Favoritchannel. License: GPL-2.0-or-later (see LICENSE and NOTICE).
-- Craftify, the game side: your professions and learned recipes, the plan for the profession you look at, and a
-- price check at the Auction House for just the materials of that plan. Information only: it never buys, crafts
-- or learns anything. Every handler runs in pcall and nothing runs in combat.
local ADDON, ns = ...

ns.state = { line = nil, skill = 0, max = 0, target = nil }
ns.ADDON = ADDON -- the folder name (media paths, metadata); the name players see is Craftify
ns.CHAT = "|cffffd100Craftify:|r " -- the prefix of every chat line
ns.makeMemo = {} -- item -> "make"/"buy", the last answer for your plans (this session)
local listeners = {}
function ns.On(fn) listeners[#listeners + 1] = fn end
-- one re-plan or one redraw asks the game for each item's count once (it asked ~1400 times per profession list update);
-- the scope ends with the call, so a later bag change is always read fresh
local counts
function ns.CountScope(fn, ...)
    if counts then return fn(...) end
    counts = {}
    local ok, a, b, c = pcall(fn, ...)
    counts = nil
    if not ok then error(a, 0) end
    return a, b, c
end
local function changed() for _, fn in ipairs(listeners) do pcall(fn) end end
function ns.Changed() ns.CountScope(changed) end

-- secret values (Forever, modern engine: unit names, chat text, cooldowns in combat or instances) can't be compared, indexed,
-- used as table keys or in arithmetic. true when any argument is one (issecretvalue read each call: the offline test stubs it)
function ns.Secret(...)
    if not issecretvalue then return false end
    for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
    return false
end
-- call without letting an error escape; keeps every return value (GetProfessionInfo's 7th is the skill line); a secret
-- return comes back as nil, so every caller's "or fallback" covers it
local function ret(ok, ...)
    if not ok then return end
    if not ns.Secret(...) then return ... end
    local n, t = select("#", ...), { ... }
    for i = 1, n do if issecretvalue(t[i]) then t[i] = nil end end
    return unpack(t, 1, n)
end
local function safe(fn, ...) return ret(pcall(fn, ...)) end
ns.safe = safe

-- Game names in the player's client language; our English data name only when the
-- client gives nothing. An item the client hasn't cached yet is asked for; when it arrives the window redraws once.
-- Matching (merchant, trainer, auction, bags) goes by item and spell ids, never by these names.
local namesWaiting, redrawSoon = {}, false
function ns.ClientItemName(id)
    local n = C_Item and C_Item.GetItemNameByID and safe(C_Item.GetItemNameByID, id)
    if type(n) == "string" and n ~= "" then return n end
    if not namesWaiting[id] and Item and Item.CreateFromItemID and type(id) == "number" and id > 0 then
        namesWaiting[id] = true
        local it = safe(Item.CreateFromItemID, Item, id)
        if it and it.ContinueOnItemLoad then
            pcall(it.ContinueOnItemLoad, it, function()
                if redrawSoon or not C_Timer then return end
                redrawSoon = true
                C_Timer.After(0.3, function() redrawSoon = false; ns.Changed() end)
            end)
        end
    end
    local d = ns.ITEMS and ns.ITEMS[id]
    return d and d[1] or ("item " .. tostring(id))
end
function ns.SpellName(spell)
    local n = C_Spell and C_Spell.GetSpellName and safe(C_Spell.GetSpellName, spell)
    if not n and GetSpellInfo then n = safe(GetSpellInfo, spell) end
    return type(n) == "string" and n ~= "" and n or nil
end
function ns.ZoneName(zone) -- our English zone key -> the client's map name
    local id = zone and ns.ZONE_MAP and ns.ZONE_MAP[zone]
    local info = id and C_Map and C_Map.GetMapInfo and safe(C_Map.GetMapInfo, id)
    return info and type(info.name) == "string" and info.name ~= "" and info.name or zone
end

function ns.Faction() return UnitFactionGroup("player") == "Alliance" and "A" or "H" end

-- ---------- test log ----------
-- CraftifyDB.log: crafts with skill before/after and the chance we expected, route materials coming in and out of
-- the bags, auction purchases, and every change of the plan (what to buy, before -> after). /craftpath log = summary.
-- The newest LOG_MAX entries (~2 days of steady crafting), plus the older ones something still reads: your sales for the
-- sell-through (Ledger.lua, 14 days), stage and step ends (report), route changes (achievements), for LOG_KEEP_DAYS.
-- The whole saved file is read at every login and written at every logout: 5000 entries were ~0.9 MB of it.
local LOG_MAX, LOG_KEEP_DAYS = 1500, 30
local function kept(e) return e.k == "post" or e.k == "sold" or e.k == "expired" or e.k == "income" or e.k == "incomeEst"
    or e.k == "route" or e.k == "journey" or e.k == "rank" or (e.k == "quest" and e.estimate) or (e.k == "step" and e.ph == "end") end
function ns.LogTrim(L)
    if type(L) ~= "table" or #L <= LOG_MAX then return L end
    local out, cut, since = {}, #L - LOG_MAX, time() - LOG_KEEP_DAYS * 86400
    for i, e in ipairs(L) do
        if i > cut or (type(e) == "table" and kept(e) and (e.t or 0) >= since) then out[#out + 1] = e end
    end
    return out
end
function ns.Log(e)
    if not CraftifyDB then return end
    CraftifyDB.log = CraftifyDB.log or {}
    local L = CraftifyDB.log
    e.t = time(); L[#L + 1] = e
    if #L > LOG_MAX + 200 then CraftifyDB.log = ns.LogTrim(L) end -- one pass every 200 entries (table.remove(L, 1) moved all 5000 each time)
end
-- the plan's expected price per unit of an item (its shopping row), nil when the plan doesn't buy it: the log compares
-- what a purchase really cost each with this and marks buys of items not on the list as off-plan
function ns.PlanUnit(id)
    for _, it in ipairs(ns.plan and ns.plan.shopping or {}) do
        if it.id == id and it.source ~= "craft" then return it.price or 0 end
    end
end
-- errors: each distinct message once, with a count, where,
-- when, the add-on version and a short stack; kept in CraftifyDB.errors (50 newest) and in the log
function ns.LogError(where, err)
    ns.lastError = err
    if not CraftifyDB then return end
    local E = CraftifyDB.errors or {}
    CraftifyDB.errors = E
    local msg = tostring(err):sub(1, 300)
    for _, x in ipairs(E) do
        if x.msg == msg then x.n, x.last = x.n + 1, time(); return end
    end
    local stack = debugstack and safe(debugstack, 2, 6, 0) or nil
    E[#E + 1] = { msg = msg, where = where, n = 1, first = time(), last = time(), v = ns.VERSION,
                  line = ns.state.line, skill = ns.state.skill, max = ns.state.max, stack = stack and stack:sub(1, 600) or nil }
    if #E > 50 then table.remove(E, 1) end
    ns.Log({ k = "error", where = where, msg = msg })
end
-- /craftify perf: any handler or timer slower than PERF_MS is kept (CraftifyDB.perfLog, the 50 newest) - off by default
ns.PERF_MS = 30
function ns.PerfNote(where, ms)
    if ms < ns.PERF_MS then return end
    local L = CraftifyDB.perfLog or {}
    CraftifyDB.perfLog = L
    L[#L + 1] = { where, math.floor(ms + 0.5), time() }
    if #L > 50 then table.remove(L, 1) end
end
function ns.Try(where, fn, ...) -- pcall that leaves a trace
    local t0 = CraftifyDB and CraftifyDB.perf and debugprofilestop and debugprofilestop()
    local ok, err = pcall(fn, ...)
    if not ok then ns.LogError(where, err) end
    if t0 then ns.PerfNote(where:find("event$") and (where .. " " .. tostring((select(2, ...)))) or where, debugprofilestop() - t0) end
    return ok
end
-- an event handler or a hook that logs its errors instead of losing them
function ns.Guard(where, fn) return function(...) ns.Try(where, fn, ...) end end
ns.COPYRIGHT = "Copyright (c) 2026 Favoritchannel. GPL-2.0-or-later: copies and changed versions must stay open source and keep this notice."
ns.VERSION = (C_AddOns and C_AddOns.GetAddOnMetadata and safe(C_AddOns.GetAddOnMetadata, ADDON, "Version"))
    or (GetAddOnMetadata and safe(GetAddOnMetadata, ADDON, "Version")) or "?"
-- the leveling journey per profession:
-- the skill Craftify first saw, then real money out: auction buys (the gold that left your bags), vendor buys of route
-- materials and recipes, trainer fees. Sales back are not counted, so it's compared with the plain plan's spend, not its net.
function ns.Journey(line, create)
    CraftifyCharDB.journey = CraftifyCharDB.journey or {}
    local j = CraftifyCharDB.journey[line]
    if not j and create then
        local sk = ns.Skill(line)
        if sk < 300 then j = { from = math.max(1, sk), t = time(), ah = 0, vendor = 0, trainer = 0 }; CraftifyCharDB.journey[line] = j end
    end
    return j
end
function ns.JourneySpend(line, kind, copper, id, n)
    local j = line and copper and copper > 0 and ns.Journey(line, true)
    if j and not j.done then
        -- n + e: units bought and the plan's expected unit price (paid each = c / n)
        j[kind] = (j[kind] or 0) + copper
        ns.Log({ k = "spend", line = line, kind = kind, c = copper, id = id, n = id and n or nil, e = id and ns.PlanUnit(id) or nil })
        if ns.LedgerMirror then ns.LedgerMirror(line) end -- the account mirror follows buys as well as sales
        if ns.LedgerUpdate then ns.Try("ledger", ns.LedgerUpdate) end
    end
    -- the stage's own spend: its trainer fees and the items its rows buy; a later stage's materials count there
    -- 200 bought for a stage that needs 20: the stage gets 20/200 of it
    local rec = j and type(CraftifyCharDB.quest) == "table" and CraftifyCharDB.quest[line]
    local need = rec and rec.spent and kind ~= "trainer" and id and ns.StageNeed and ns.StageNeed(id)
    if rec and rec.spent and kind == "trainer" then rec.spent = rec.spent + copper
    elseif need then rec.spent = rec.spent + math.floor(copper * math.min(1, need / math.max(n or need, 1)) + 0.5) end
end
-- a purchase books only gold that really left (a failed buy must not count): the purse before the buy, then
-- 1.2 s after the last of a burst; overlapping buys share the drop in order, each takes at most its own price (cap)
-- sales (Ledger.lua) and buys share one burst: otherwise selling crafts and buying thread in one merchant visit cancel out
-- (spent 0, sold short). When the purse moved by exactly what the burst expects, every entry books its own amount.
local moneyQ, moneyBase, moneyToken = {}, nil, 0
function ns.MoneyConfirm(sign, line, kind, cap, id, n, before, book)
    if not (line and cap and cap > 0 and GetMoney) then return end
    if #moneyQ == 0 then moneyBase = before or GetMoney() end
    moneyQ[#moneyQ + 1] = { sign, line, kind, cap, id, n, book }
    moneyToken = moneyToken + 1
    local token = moneyToken
    C_Timer.After(1.2, function()
        if token ~= moneyToken then return end -- another buy or sale came in: its timer settles the burst
        local delta = (safe(GetMoney) or moneyBase or 0) - (moneyBase or 0)
        local expect = 0
        for _, b in ipairs(moneyQ) do expect = expect + b[1] * b[4] end
        local drop, rise = math.max(0, -delta), math.max(0, delta)
        for _, b in ipairs(moneyQ) do
            local c
            if delta == expect then c = b[4]
            elseif b[1] < 0 then c = math.min(b[4], drop); drop = drop - c
            else c = math.min(b[4], rise); rise = rise - c end
            if c > 0 then b[7](b[2], b[3], c, b[5], b[6]) end
        end
        moneyQ = {}
    end)
end
function ns.SpendConfirm(line, kind, cap, id, n, before)
    ns.MoneyConfirm(-1, line, kind, cap, id, n, before, function(...) ns.JourneySpend(...) end)
end
function ns.JourneyTotal(j) return (j.ah or 0) + (j.vendor or 0) + (j.trainer or 0) + (j.recipe or 0) + (j.deposit or 0) end -- deposit: auction posting fees (Ledger.lua)
local recipeItemLine
function ns.RecipeItemOf(id) -- the profession a recipe item teaches, if it is one
    if not recipeItemLine then
        recipeItemLine = {}
        for _, r in pairs(ns.RECIPES) do if r[8] == "i" and r[9] then recipeItemLine[r[9]] = r[1] end end
    end
    return recipeItemLine[id]
end
function ns.RecipeItemLineReset() recipeItemLine = nil end
-- start the journey the first time a profession is looked at; close it at 300 with the plain plan's price for the same range
function ns.JourneyCheck(line, skill, max)
    if not line or line == ns.FISHING then return end
    local j = ns.Journey(line, max ~= 0) -- an unlearned profession (max 0) gets no journey just for being looked at
    if j and not j.done and skill >= 300 then
        j.done = time()
        j.plain, j.unknown = ns.PlainSpend(line, j.from, 300)
        ns.Log({ k = "journey", line = line, from = j.from, spent = ns.JourneyTotal(j), plain = j.plain })
        print(ns.CHAT .. string.format(ns.Tr("%s 300! From skill %d you spent %s."), ns.Tr(ns.LINE_NAMES[line]), j.from, ns.Money and ns.Money(ns.JourneyTotal(j)) or tostring(ns.JourneyTotal(j))))
    end
    if j and j.done and j.plain == nil then j.plain, j.unknown = ns.PlainSpend(line, j.from, 300); j.guide = nil end -- older journeys were measured against an outside figure
end
-- a profession you don't have:
-- forget that line's known recipes and an unfinished journey that started above 1 or never spent anything. Only when the game
-- has profession data at all (at login GetProfessions can come back empty: wiping on that would lose the known list).
function ns.Unlearned(line)
    local any = false
    local slots = { safe(GetProfessions) }
    for i = 1, 6 do any = any or slots[i] ~= nil end
    if not any then return false end
    local known = CraftifyCharDB.known
    if known then for id in pairs(known) do local r = ns.RECIPES[id]; if r and r[1] == line then known[id] = nil end end end
    local j = CraftifyCharDB.journey and CraftifyCharDB.journey[line]
    if j and not j.done and (j.from > 1 or (ns.JourneyTotal and ns.JourneyTotal(j) or 0) == 0) then CraftifyCharDB.journey[line] = nil end
    return true
end
-- the plain plan (our own baseline): what a player does without Craftify. At each skill the
-- newest trainer or starting recipe, orange up to its yellow (else on into its green), switching as soon as a newer one
-- is learnable; a vendor's pattern only where no trainer recipe gives points; every material bought.
-- { { from, to, spell } }, it may stop short of 300 (the rest is "unknown")
function ns.PlainSteps(line)
    local trainer, vendor = {}, {}
    for _, spell in ipairs(ns.LineSpells(line)) do -- ascending spell order, so both lists come out sorted
        local r = ns.RECIPES[spell]
        if not r.cooldown and not ns.ROD_ITEMS[r[2]] and #r[10] > 0 then
            if r[8] == "t" or r[8] == "s" then trainer[#trainer + 1] = spell
            elseif r[8] == "i" and ns.VENDOR_MATS[r[9]] then vendor[#vendor + 1] = spell end
        end
    end
    local function pick(list, s)
        local best, br, nextLearn
        for _, sp in ipairs(list) do
            local r = ns.RECIPES[sp]
            if r[4] > s then nextLearn = math.min(nextLearn or 300, r[4])
            elseif s < r[7] then
                local sure, bsure = r[5] > s, br and br[5] > s
                if not br or (sure and not bsure) or (sure == bsure and r[4] > br[4]) then best, br = sp, r end
            end
        end
        return best, br, nextLearn
    end
    local steps, s = {}, 1
    while s < 300 do
        local best, br, nextLearn = pick(trainer, s)
        if not best then
            local nl = nextLearn
            best, br, nextLearn = pick(vendor, s)
            nextLearn = math.min(nextLearn or 300, nl or 300)
        end
        if not best then break end
        local e = math.min(br[5] > s and br[5] or br[7], nextLearn or 300, 300)
        steps[#steps + 1] = { s, e, best }
        s = e
    end
    return steps
end
-- the plain plan's spend for from-to at today's prices (its steps clipped to the range); points it can't cover are unknown
function ns.PlainSpend(line, from, to)
    local route, last = {}, from
    for _, s in ipairs(ns.PlainSteps(line)) do
        local a, b = math.max(s[1], from), math.min(s[2], to)
        if b > a then route[#route + 1] = { from = a, to = b, spell = s[3] }; last = b end
    end
    if not route[1] then return nil end
    local m = ns.AddRanks(ns.RouteCost(line, route, ns.Ctx(true)), line, from <= 1 and 0 or from, to)
    return m.cash, m.unknown + (to - last)
end
local lastPlan = {} -- per profession: steps signature and what was left to buy
local function logPlan(plan, why)
    if not plan or not plan.steps[1] then return end
    local sig = {}
    for _, s in ipairs(plan.steps) do sig[#sig + 1] = s.spell .. "@" .. s.from .. "-" .. s.to .. "x" .. s.crafts end
    sig = table.concat(sig, " ")
    local left, diff, any = {}, {}, false
    for _, it in ipairs(plan.shopping) do
        if it.source ~= "craft" then left[it.id] = ns.LeftToBuy(it, plan.ctx.have and plan.ctx.have(it.id) or 0) end
    end
    local old = lastPlan[plan.line]
    for id, n in pairs(left) do local o = old and old.left[id] or 0; if o ~= n then diff[id] = { o, n }; any = true end end
    if old then for id, o in pairs(old.left) do if not left[id] and o > 0 then diff[id] = { o, 0 }; any = true end end end
    -- the route's shape (recipes and where each ends, not the craft counts): a change gets a "route" entry with why:
    -- the trigger, old and new, the rule that decided, the commitment, the top 3 at this skill
    local parts, ends = {}, {}
    for _, s in ipairs(plan.steps) do parts[#parts + 1] = s.spell .. "-" .. s.to; ends[#ends + 1] = s.to end
    local shape = table.concat(parts, " ")
    -- the old shape without the steps already behind you: a step finishing at its border is not a route change
    local was = {}
    if old then for i, part in ipairs(old.parts or {}) do if (old.ends[i] or 0) > plan.from then was[#was + 1] = part end end end
    if old and table.concat(was, " ") ~= shape then
        local t, c = plan.total or {}, CraftifyCharDB.route and CraftifyCharDB.route[plan.line] and CraftifyCharDB.route[plan.line].committed
        local alts = {}
        for _, a in ipairs(ns.Alternatives(plan.line, plan.from, plan.ctx, 3)) do
            alts[#alts + 1] = string.format("%d ch=%.2f pp=%d spend=%d learn=%d", a.spell, a.chance, a.perPoint, a.spend, a.learn)
        end
        ns.Log({ k = "route", why = why, line = plan.line, skill = plan.from, old = old.shape, new = shape, buy = diff,
                 rule = (t.own and ("ownFirst " .. t.own)) or (t.finish and "finish") or t.rules or (plan.ctx.commitAt and "commit") or "cheapest",
                 commit = c and string.format("%s-%s own=%s v%s", tostring(c.at), tostring(c["until"]), tostring(c.own), tostring(c.v)) or nil,
                 alts = table.concat(alts, " | ") })
    end
    if old and old.sig == sig and not any then return end
    ns.Log({ k = "plan", why = why, line = plan.line, skill = plan.from, to = plan.to, steps = sig, cash = plan.money.cash, buy = diff,
             routeChanged = old and old.sig:match("^%d+") ~= sig:match("^%d+") or nil })
    lastPlan[plan.line] = { sig = sig, left = left, shape = shape, parts = parts, ends = ends }
end

-- skill and cap of a profession line from the spellbook's profession list
function ns.Skill(line)
    local slots = { safe(GetProfessions) } -- prof1, prof2, archaeology, fishing, cooking, first aid; any can be nil
    for i = 1, 6 do
        local index = slots[i]
        if index then
            local _, _, skill, max, _, _, l = safe(GetProfessionInfo, index)
            if l == line then return skill or 0, max or 0 end
        end
    end
    local info = safe(C_TradeSkillUI.GetBaseProfessionInfo)
    if info and info.professionID == line then return info.skillLevel or 0, info.maxSkillLevel or 0 end
    return 0, 0
end
-- the profession's name as this client writes it (trainer services name their skill line in the client's language)
function ns.LineClientName(line)
    local slots = { safe(GetProfessions) }
    for i = 1, 6 do
        if slots[i] then
            local name, _, _, _, _, _, l = safe(GetProfessionInfo, slots[i])
            if l == line then return name end
        end
    end
end

-- the profession open in the game window, and its learned recipes (kept per character between sessions).
-- Read when the window opens, and again only when the skill or the recipe count moved (the list update fires on every
-- craft, filter and scroll); READ_PER_FRAME recipes a frame, so a long list never stalls one frame.
local READ_PER_FRAME, lastRead, readToken = 80, nil, 0
local function readOpen(force)
    local api = C_TradeSkillUI
    if not api or not api.GetAllRecipeIDs then return end
    -- someone else's profession (a link in chat, a guild member's): not yours, don't overwrite what you know
    if (api.IsTradeSkillLinked and safe(api.IsTradeSkillLinked)) or (api.IsTradeSkillGuild and safe(api.IsTradeSkillGuild)) then return end
    local known, line, learned = CraftifyCharDB.known, nil, {}
    local base = safe(api.GetBaseProfessionInfo)
    local skill = base and base.skillLevel
    local ids = safe(api.GetAllRecipeIDs) or {}
    local key = tostring(base and base.professionID) .. ":" .. tostring(skill) .. ":" .. #ids
    if not force and key == lastRead then return end
    lastRead = key
    readToken = readToken + 1
    local token, i = readToken, 0
    local finish
    local function step()
        if token ~= readToken then return end -- a newer read took over
        for _ = 1, READ_PER_FRAME do
            i = i + 1
            local id = ids[i]
            if not id then return finish() end
        local info = safe(api.GetRecipeInfo, id)
        local r = ns.RECIPES[id]
        if info and info.learned then learned[id] = true; if r then line = line or r[1] end end
        -- the game's colour vs our thresholds: only the differences are kept, to check the data later
        local game = info and info.relativeDifficulty
        if info and r and not CraftifyDB.recipeInfoKeys then -- what the client gives about a recipe (once: is the colour there?)
            local keys = {}
            for k, v in pairs(info) do keys[#keys + 1] = tostring(k) .. "=" .. tostring(v) end
            table.sort(keys); CraftifyDB.recipeInfoKeys = table.concat(keys, " ")
        end
        local grey = info and info.maxTrivialLevel -- the game's grey skill for every recipe, whatever your skill
        if r and type(grey) == "number" and grey > 0 then
            CraftifyDB.greyChecked = type(CraftifyDB.greyChecked) == "table" and CraftifyDB.greyChecked or {}
            CraftifyDB.greyChecked[r[1]] = true -- this profession's grey skills were compared
            if grey ~= r[7] then CraftifyDB.greyLog = CraftifyDB.greyLog or {}; CraftifyDB.greyLog[id] = { grey, r[7] } end
        end
        if r and skill and skill > 0 and type(game) == "number" then
            CraftifyDB.colorChecked = CraftifyDB.colorChecked or {}
            CraftifyDB.colorChecked[r[1]] = skill -- compared at this skill: an empty log then means "the data matches"
            local ours = skill < r[5] and 0 or skill < r[6] and 1 or skill < r[7] and 2 or 3
            if game ~= ours then CraftifyDB.colorLog = CraftifyDB.colorLog or {}; CraftifyDB.colorLog[id] = { skill, game, ours } end
            ns.gameColour[id] = { skill, game } -- the live chance at this skill (Plan.lua ns.ObservedChance)
            if game == 3 and ours < 3 then -- grey here before the data's grey (the game's own colour first)
                CraftifyCharDB.greyHere = type(CraftifyCharDB.greyHere) == "table" and CraftifyCharDB.greyHere or {}
                local gh = CraftifyCharDB.greyHere
                if not (type(gh[id]) == "table" and (gh[id].skill or 999) <= skill) then gh[id] = { skill = skill, at = time(), ups = 0, game = true } end
            end
        end
        end
        C_Timer.After(0, function() ns.Try("readOpen", step) end)
    end
    function finish()
        if InCombatLockdown() then lastRead = nil; return end -- a fight began meanwhile: read again next time
        if base and base.professionID and ns.LINE_NAMES[base.professionID] then line = base.professionID end
        if line and next(learned) then
            for id in pairs(known) do local r = ns.RECIPES[id]; if r and r[1] == line then known[id] = nil end end
        end
        for id in pairs(learned) do known[id] = true end
        if line and line == ns.state.line then ns.ReplanSoon("profession window") elseif line then ns.Select(line) end
    end
    step()
end

-- one craft fires a burst (recipe list, skill, bags): re-plan once after it settles, not three times
local replanPending = false
function ns.ReplanSoon(why)
    ns.recalcWhy = ns.recalcWhy or why
    if replanPending then return end
    replanPending = true
    C_Timer.After(0.5, function()
        replanPending = false
        if not InCombatLockdown() and ns.state.line then ns.Try("replan", ns.Select, ns.state.line) end
    end)
end

ns.LINE_NAMES = { [171] = "Alchemy", [164] = "Blacksmithing", [333] = "Enchanting", [202] = "Engineering",
                  [165] = "Leatherworking", [197] = "Tailoring", [185] = "Cooking", [129] = "First Aid", [356] = "Fishing", [186] = "Mining" }

-- next trainer rank above the skill (75/150/225/300), never above what the game lets you reach
function ns.DefaultTarget(skill, max)
    for _, cap in ipairs(ns.RANK_CAPS) do if cap > skill then return cap end end
    return 300 -- at 300 the plan is empty: "nothing to do"
end

function ns.Select(line)
    local st = ns.state
    local was = st.line
    st.line = line
    if was ~= line and (was == ns.FISHING or line == ns.FISHING) and ns.FishMapRender then -- the fishing spots follow the pick (open map)
        C_Timer.After(0, function() pcall(ns.FishMapRender) end)
    end
    if line == ns.FISHING then -- no recipes: its own page (Fishing.lua + fishItems in UI.lua)
        st.skill, st.max = ns.FishSkill()
        st.target = ns.DefaultTarget(st.skill, st.max)
        ns.plan = nil; ns.Changed(); return -- not remembered: Fishing opens only when you ask for it
    end
    st.skill, st.max = ns.Skill(line)
    if st.max == 0 then pcall(ns.Unlearned, line) end
    pcall(ns.JourneyCheck, line, st.skill, st.max)
    ns.recalcWhy = ns.recalcWhy or ("skill " .. st.skill)
    if ns.lastSkill then ns.lastSkill[line] = st.skill end
    CraftifyCharDB.lastLine = line
    local saved = CraftifyCharDB.targets[line]
    st.target = (saved and saved > st.skill) and saved or ns.DefaultTarget(st.skill, st.max)
    ns.Recalc()
end

function ns.SetTarget(t)
    local st = ns.state
    if not st.line or t <= st.skill and st.skill < 300 then return end -- a mark below your skill: nothing to plan
    st.target = math.min(300, math.max(st.skill + 1, t))
    CraftifyCharDB.targets[st.line] = st.target
    if st.line == ns.FISHING then ns.Changed(); return end
    ns.recalcWhy = "target changed" -- the log says why the tail moved
    ns.Recalc()
end

-- is your standing with a faction at least `need` (game reaction id)? The Horde earns the twin of an Alliance faction.
function ns.RepOk(fid, need)
    local info = ns.FACTIONS and ns.FACTIONS[fid]
    if info and info.horde and ns.Faction() == "H" then fid = info.horde end
    local d = safe(C_Reputation.GetFactionDataByID, fid)
    local st = d and d.reaction
    if not st and GetFactionInfoByID then st = select(3, safe(GetFactionInfoByID, fid)) end
    return st ~= nil and st >= need
end

-- auction prices from Auctionator when it is installed (read-only API)
local function external(id)
    if Auctionator and Auctionator.API and Auctionator.API.v1 and Auctionator.API.v1.GetAuctionPriceByItemID then
        local v = safe(Auctionator.API.v1.GetAuctionPriceByItemID, "Craftify", id)
        if v and v > 0 then return v end
    end
end
-- Auctionator's price of an item it saw on the auction today or yesterday (writs change every day), or nil
function ns.AuctionatorRecent(id)
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if not (api and api.GetAuctionPriceByItemID) then return nil end
    local age = api.GetAuctionAgeByItemID and safe(api.GetAuctionAgeByItemID, "Craftify", id)
    if type(age) ~= "number" or age > 1 then return nil end
    local v = safe(api.GetAuctionPriceByItemID, "Craftify", id)
    if not (type(v) == "number" and v > 0) then return nil end
    return v, time() - math.floor(age * 86400) -- when Auctionator saw it (age in days)
end
-- an Auctionator price kept with its real time and the source "a": it's the cheapest lot, not your depth check, so it
-- never beats the vendor rule and ages honestly (it must not pass as your own check, fresh for 3 days)
-- with how many Auctionator saw on sale today (its database's "a", when it has one) and how many you need: Prices.lua takes
-- the rest from the next source when the auction runs short
function ns.AuctionatorSupply(id)
    local db = Auctionator and Auctionator.Database
    local h = db and db.GetPriceHistory and safe(db.GetPriceHistory, db, tostring(id))
    local a = type(h) == "table" and h[1] and h[1].available
    return type(a) == "number" and a or nil
end
-- price history: the lowest unit price seen each day, from your own checks
-- (CraftifyDB.priceDay[id][day] = copper, 35 days) merged with Auctionator's own daily history when it's installed
ns.PRICE_DAYS = 35
function ns.PriceDayNote(id, price, t)
    if not (type(id) == "number" and type(price) == "number" and price > 0) then return end
    CraftifyDB.priceDay = CraftifyDB.priceDay or {}
    local h = CraftifyDB.priceDay[id] or {}
    local d = math.floor((t or time()) / 86400)
    if not h[d] or price < h[d] then h[d] = math.floor(price + 0.5) end
    CraftifyDB.priceDay[id] = h
end
-- { { day, copper }, ... } oldest first, the last n days (default 30); Auctionator's days are placed by its own age of the newest one
function ns.PriceSeries(id, n)
    local today, by = math.floor(time() / 86400), {}
    for d, p in pairs(CraftifyDB.priceDay and CraftifyDB.priceDay[id] or {}) do by[d] = p end
    local db, api = Auctionator and Auctionator.Database, Auctionator and Auctionator.API and Auctionator.API.v1
    local h = db and db.GetPriceHistory and safe(db.GetPriceHistory, db, tostring(id))
    local age = api and api.GetAuctionAgeByItemID and safe(api.GetAuctionAgeByItemID, "Craftify", id)
    local top = type(h) == "table" and h[1] and tonumber(h[1].rawDay)
    if top and type(age) == "number" then
        for _, e in ipairs(h) do
            local raw, p = tonumber(e.rawDay), tonumber(e.minSeen)
            if raw and p and p > 0 then
                local d = today - math.floor(age) - (top - raw)
                if not by[d] or p < by[d] then by[d] = p end
            end
        end
    end
    local out = {}
    for d, p in pairs(by) do if today - d < (n or 30) then out[#out + 1] = { d, p } end end
    table.sort(out, function(a, b) return a[1] < b[1] end)
    return out
end
-- the price chart in an item's tooltip: now, low and high, change over 7 and 30 days, one bar a day (green up, red down)
local BAR = "Interface/Buttons/WHITE8X8" -- the game takes / in texture paths too
function ns.PriceChart(series)
    local lo, hi = math.huge, 0
    for _, e in ipairs(series) do lo, hi = math.min(lo, e[2]), math.max(hi, e[2]) end
    local H, bars = 18, {}
    for i, e in ipairs(series) do
        local h = hi > lo and math.floor(3 + (e[2] - lo) / (hi - lo) * (H - 3) + 0.5) or math.floor(H / 2)
        local prev = series[i - 1] and series[i - 1][2]
        local r, g, b = 150, 150, 150
        if prev and e[2] > prev then r, g, b = 90, 210, 90 elseif prev and e[2] < prev then r, g, b = 230, 80, 70 end
        bars[#bars + 1] = string.format("|T%s:%d:3:0:%d:8:8:0:8:0:8:%d:%d:%d|t|T%s:1:1:0:0:8:8:0:8:0:8:0:0:0|t", BAR, h, math.floor((h - H) / 2), r, g, b, BAR)
    end
    return table.concat(bars), lo, hi
end
local function change(series, days) -- "+12%" coloured, from the price days ago to the last one
    local last = series[#series]
    local base
    for _, e in ipairs(series) do if last[1] - e[1] >= days then base = e end end
    if not base and days >= 30 and series[1] ~= last then base = series[1] end -- 30 days: from the first day we have
    if not base or base[2] <= 0 then return nil end
    local pc = (last[2] - base[2]) / base[2] * 100
    local col = pc > 0.5 and "|cff5ad25a+" or pc < -0.5 and "|cffe65046" or "|cffaaaaaa"
    return col .. string.format("%.0f%%", pc) .. "|r"
end
function ns.PriceTip(tt, id)
    local series = ns.PriceSeries(id, 30)
    if #series < 3 then return end -- a chart needs a few days
    local bars, lo, hi = ns.PriceChart(series)
    local w, m = change(series, 7), change(series, 30)
    tt:AddLine(string.format(ns.Tr("Craftify price, %d days: now %s, low %s, high %s"), series[#series][1] - series[1][1] + 1, ns.Money(series[#series][2]), ns.Money(lo), ns.Money(hi)), 1, 0.82, 0, true)
    local parts = {}
    if w then parts[#parts + 1] = string.format(ns.Tr("7 days: %s"), w) end
    if m then parts[#parts + 1] = string.format(ns.Tr("30 days: %s"), m) end
    tt:AddLine(bars .. (parts[1] and ("  " .. table.concat(parts, "  ")) or ""), 1, 1, 1)
end
local function keepAuctionator(id, need)
    local a, seen = ns.AuctionatorRecent(id)
    if not a then return nil end
    local old = CraftifyDB.scanned[id] -- changed: a price the plan hasn't used yet (new, different, or the old one had gone stale)
    local changed = type(old) ~= "table" or old[1] ~= a or old[3] ~= "a" or time() - (old[2] or 0) > ns.FRESH
    CraftifyDB.scanned[id] = { a, seen or time(), "a", nil, ns.AuctionatorSupply(id), need }
    return a, changed
end
function ns.ExternalSource()
    if Auctionator and Auctionator.API and Auctionator.API.v1 then return "Auctionator" end
end

local function mySpecs()
    local out = {}
    local isKnown = IsPlayerSpell or IsSpellKnown or (C_SpellBook and C_SpellBook.IsSpellKnown)
    for name, spell in pairs(ns.SPEC_KNOWN_SPELL or {}) do
        if isKnown and safe(isKnown, spell) then out[name] = true end
    end
    return out
end

-- the capital your Hearthstone (6948) is set to, while it's in your bags and ready (trips home cost less, Prices.lua)
function ns.HearthZone()
    if (safe(C_Item.GetItemCount, 6948) or 0) == 0 then return nil end
    local gc = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
    local start, dur = 0, 0
    if gc then start, dur = safe(gc, 6948) end
    if (dur or 0) > 0 and (start or 0) + dur - (safe(GetTime) or 0) > 60 then return nil end
    local bind = safe(GetBindLocation)
    for zone in pairs(bind and ns.CAPITALS[ns.Faction()] or {}) do
        local info = ns.ZONE_MAP[zone] and C_Map and C_Map.GetMapInfo and safe(C_Map.GetMapInfo, ns.ZONE_MAP[zone])
        if bind == zone or (info and info.name == bind) then return zone end -- the bind name is in the client's language
    end
end

function ns.Ctx(fresh, sellMode)
    local farm -- own farm: what you can farm at your level costs time (Farm.lua); each material can be switched
    -- CraftifyCharDB.farm: nil = buy, true = farm, "auto" = whichever is cheaper per material at today's prices
    local pick = CraftifyCharDB.matMode or {}
    if not fresh and ns.FarmPrice and (CraftifyCharDB.farm or next(pick)) then
        local me = ns.FarmMe()
        farm = function(id, auctionPrice)
            local m = pick[id]
            if m == "buy" or (m ~= "farm" and not CraftifyCharDB.farm) then return nil end
            local fp = ns.FarmPrice(id, me)
            if fp and m ~= "farm" and CraftifyCharDB.farm == "auto" and auctionPrice and auctionPrice <= fp then return nil end -- buying is cheaper
            return fp
        end
    end
    local here, caps = ns.HereZone and ns.HereZone(), ns.CAPITALS[ns.Faction()]
    if caps and caps[here] then CraftifyCharDB.home = here end -- your home capital: the last one you stood in (Cooking trips, Plan.lua)
    -- stock an older commitment of another profession holds is not yours to plan with (that line keeps it; this one tops up)
    local have = not fresh and ns.Owned or nil
    local res = have and ns.state.line and ns.ReservedMap(ns.state.line)
    if res and next(res) then local owned = have; have = function(id) return math.max(0, owned(id) - (res[id] or 0)) end end
    return ns.MakeCtx({ faction = ns.Faction(), home = CraftifyCharDB.home, here = here, scanned = CraftifyDB.scanned, now = time(), sellMode = sellMode or CraftifyDB.sellMode, spec = mySpecs(), farm = farm,
                        level = safe(UnitLevel, "player"), hearth = ns.HearthZone(),
                        known = not fresh and CraftifyCharDB.known or nil, repOk = ns.RepOk, external = external,
                        have = have,
                        makeMemo = not fresh and ns.makeMemo or nil, -- make-or-buy hysteresis (Plan.lua RecipeCost)
                        noRecipeItems = CraftifyDB.onlyNow })
end

-- the cost table doesn't depend on your skill or target: keep it until prices or the sell mode change
local costCache = {}
-- planVersion. Counters (never timestamps) in CraftifyDB.ver; a line's plan keeps the values it was made at
-- (route[line].planV = {priceV, chanceV, graphV, writV}). priceV moves only on a finished price check, an Auctionator
-- pull, a rule/setting change (all call PricesChanged) and a breakpoint; a single AH search or a purchase never moves it.
function ns.Ver()
    local v = CraftifyDB and type(CraftifyDB.ver) == "table" and CraftifyDB.ver or { price = 0, chance = 0, graph = 0, writ = 0 }
    if CraftifyDB then CraftifyDB.ver = v end
    return v
end
function ns.PlanV() local v = ns.Ver(); return { v.price, v.chance, v.graph, v.writ } end
function ns.SameV(a, b) return type(a) == "table" and type(b) == "table" and a[1] == b[1] and a[2] == b[2] and a[3] == b[3] and a[4] == b[4] end
-- breakpoint: what waited is merged (chance factors; taxi and writ values once they are collected), every part moves
function ns.Breakpoint()
    local v = ns.Ver()
    v.price, v.chance, v.graph, v.writ = v.price + 1, v.chance + 1, v.graph + 1, v.writ + 1
    if ns.ChanceMerge then ns.ChanceMerge() end
    if ns.GreyClear then ns.GreyClear() end -- grey-here clears only here (2 points from that recipe)
    if ns.TaxiFreeze then ns.TaxiFreeze() end -- collected flight paths reach the planner only here
    costCache = {}
end
function ns.PricesChanged() costCache = {}; ns.pricesVersion = (ns.pricesVersion or 0) + 1; local v = ns.Ver(); v.price = v.price + 1 end
-- Pause (per character): live counts only. No arrow, centre messages, announcements or new commitment;
-- offers wait in ns.routeBanner (RouteChange.lua). A commitment you already have stays and keeps counting purchases.
function ns.Paused() return type(CraftifyCharDB) == "table" and CraftifyCharDB.pause == true end
function ns.SetPaused(on)
    CraftifyCharDB.pause = on and true or nil
    if on and ns.mapTarget and ns.mapTarget.auto then ns.mapTarget = nil end -- the quest's own arrow goes; a pin you set stays hidden (Nav.lua)
    if ns.Log then ns.Log({ k = "pause", on = on and 1 or 0, line = ns.state and ns.state.line }) end
    ns.questCache = nil
    if ns.Changed then ns.Changed() end
end

-- commit to the route on screen up to upTo (default: the Shopping scope's end - this stage, or the target): the list
-- you're buying from must not change under you when the purchase itself moves the prices
-- more: the purchase was bigger than this stage's net need: the scope runs to the next chapter as well
function ns.CommitRoute(upTo, more)
    if ns.Paused() then return end -- paused = no new commitment (an existing one keeps its scope)
    local st, plan = ns.state, ns.plan
    local saved = st.line and CraftifyCharDB.route and CraftifyCharDB.route[st.line]
    if not (plan and saved and plan.line == st.line and saved.to == st.target) then return end
    if not upTo then
        local q = not (ns.Panel and ns.Panel.shopScope == "all") and ns.BuildQuest and ns.BuildQuest()
        upTo = q and q.steps and q.steps[1] and q.to or st.target
    end
    -- the scope holds at least to the chapter's end
    for _, cap in ipairs(ns.RANK_CAPS) do if cap > st.skill then upTo = math.max(upTo, cap); break end end
    if more then for _, cap in ipairs(ns.RANK_CAPS) do if cap > upTo then upTo = cap; break end end end
    upTo = math.min(upTo, st.target)
    local c = ns.CommitLeft() and saved.committed
    if c and c["until"] >= upTo then return end -- already committed this far: shopping goes on
    if st.skill >= upTo then return end
    local old = c
    c = { ["until"] = upTo, at = st.skill, t = time(), v = ns.COMMIT_V, own = plan.total and plan.total.own } -- own: crafted from stock (Plan.lua)
    -- v4: the live step list itself (the whole route on screen; the scope is `until`), so a /reload or relog refreshes
    -- exactly these steps; plus what the later rules need frozen: unit prices (for price shocks), chance factors, the
    -- bags at commit (the own-stock cap), what was bought for it since (bought), the estimate (plan-vs-fact audit)
    c.steps, c.total, c.planV = ns.StepsSave(plan.steps), ns.TotalSave(plan.total), ns.PlanV()
    c.prices, c.chance, c.bags, c.bought = {}, {}, {}, old and old.bought or {}
    for _, s in ipairs(plan.steps) do -- own-stock steps too: once started they hold, a shortfall is a top-up
        local r = s.from < upTo and ns.RECIPES[s.spell]
        if r then
            c.chance[s.spell] = c.chance[s.spell] or ns.Chance(r, s.from)
            for k = 1, #r[10], 2 do
                local id = r[10][k]
                c.prices[id] = c.prices[id] or (plan.ctx.buy(id))
                c.bags[id] = c.bags[id] or (old and old.bags and old.bags[id]) or ns.Owned(id)
            end
        end
    end
    c.est = { gold = plan.money and plan.money.cash, crafts = plan.total and plan.total.crafts,
              minutes = plan.total and plan.total.crafts and math.floor(plan.total.crafts * 2.4 / 60 + 0.5) }
    ns.CommitIndex(c)
    saved.committed = c
    plan.commit = c -- the plan on screen IS the commitment: the next recompute refreshes it, never re-picks
end
-- c.spells/from/to: the in-scope steps as an index for the older readers (NoteChange's lost-step check, Settings, UI)
function ns.CommitIndex(c)
    c.spells, c.from, c.to = {}, {}, {}
    for _, s in ipairs(c.steps or {}) do
        if s.from < (c["until"] or 0) then local n = #c.spells + 1; c.spells[n], c.from[n], c.to[n] = s.spell, s.from, s.to end
    end
end
-- the only writer of a commitment after it is made (forced span, Undo, an accepted offer, the v3 migration; later
-- the over-step, slide and top-up latches). fn(c) edits c.steps; the index follows.
function ns.CommitPatch(line, fn)
    local sv = line and CraftifyCharDB.route and CraftifyCharDB.route[line]
    local c = sv and sv.committed
    if type(c) ~= "table" then return nil end
    fn(c)
    c.v = ns.COMMIT_V
    ns.CommitIndex(c)
    return c
end

-- the commitment holds for its scope: it ends when the skill
-- reaches its end. Returns its end and start, or nil when there is none.
ns.COMMIT_V = 4 -- v4: c.steps. A v3 record is migrated once (Recalc), never dropped; older ones are dropped
-- a new rule or material choice: the current profession's saved route goes; the others keep their commitments (their
-- bought mats) and only their free picks are re-made (Settings and the farm/buy toggle must not wipe every commitment)
function ns.ResetRoutes(line)
    local all = type(CraftifyCharDB.route) == "table" and CraftifyCharDB.route or {}
    for l, r in pairs(all) do if l ~= line and type(r) == "table" then r.spells, r.first, r.proposal = nil, nil, nil end end
    if line then all[line] = nil end
    CraftifyCharDB.route = all
end
-- an over-step (`over = true`) still open past `until` keeps the scope alive
local function overLeft(c, skill)
    for _, s in ipairs(type(c.steps) == "table" and c.steps or {}) do if s.over and (s.to or 0) > skill then return true end end
    return false
end
function ns.CommitLeft()
    local st = ns.state
    local saved = st.line and CraftifyCharDB.route and CraftifyCharDB.route[st.line]
    local c = saved and saved.committed
    if not c or (c.v ~= ns.COMMIT_V and c.v ~= 3) or (st.skill >= (c["until"] or 0) and not overLeft(c, st.skill)) then return nil end
    -- the skill fell below where the commitment began (profession unlearned and learned again): its old steps would stay
    -- on screen at skill 1 with nothing for the quest to do
    if st.skill < (c.at or 0) then saved.committed = nil; return nil end
    -- a damaged record (from/to shorter than spells) would crash every Recalc and never be replaced
    if type(c.spells) ~= "table" or type(c.from) ~= "table" or type(c.to) ~= "table" then saved.committed = nil; return nil end
    for i = 1, #c.spells do if type(c.from[i]) ~= "number" or type(c.to[i]) ~= "number" then saved.committed = nil; return nil end end
    if c.steps ~= nil and not ns.StepsLoad(c.steps) then c.steps = nil end -- a damaged step list: migrated again from the index
    return c["until"], c.at
end

-- reservation ledger: what the OLDER commitments of your other professions still need of item id (commit order, older
-- first; writ orders and tasks come after every route, so they never reduce a route's stock). A line's "have" is
-- Owned - this. shortcut: another line's remaining need is its saved steps from that line's last known skill, scaled for
-- the current step; upgrade when lines refresh each other's c.steps.
function ns.ReservedMap(line)
    local all, out = CraftifyCharDB and CraftifyCharDB.route, {}
    local mine = type(all) == "table" and type(all[line]) == "table" and all[line].committed
    local myT = type(mine) == "table" and mine.t or math.huge
    for l, rec in pairs(type(all) == "table" and all or {}) do
        local c = l ~= line and type(rec) == "table" and rec.committed
        if type(c) == "table" and type(c.steps) == "table" and ((c.t or 0) < myT or ((c.t or 0) == myT and l < (line or 0))) then
            local skill = ns.lastSkill and ns.lastSkill[l] or c.at or 0
            for _, s in ipairs(c.steps) do
                local r = ns.RECIPES[s.spell or 0]
                if r and s.to > skill and s.from < (c["until"] or 0) and type(s.crafts) == "number" then
                    local share = s.from < skill and (s.to - skill) / math.max(1, s.to - s.from) or 1
                    local n = math.ceil(s.crafts * share - 1e-9)
                    for k = 1, #r[10], 2 do out[r[10][k]] = (out[r[10][k]] or 0) + n * r[10][k + 1] end
                end
            end
        end
    end
    return out
end
function ns.Reserved(id, line) return ns.ReservedMap(line or ns.state.line)[id] or 0 end
-- sold out = your own search of this item (a price check or one you opened) found no lot in the last 2 h, and no
-- vendor sells it. A partial scan that never looked at the item is not evidence.
ns.SOLD_OUT_AGE = 7200
function ns.SoldOut(id, ctx)
    local s = CraftifyDB and type(CraftifyDB.scanned) == "table" and CraftifyDB.scanned[id]
    if type(s) ~= "table" or s[1] ~= false or time() - (s[2] or 0) > ns.SOLD_OUT_AGE then return false end
    if ns.VENDOR_MATS and ns.VENDOR_MATS[id] then return false end
    local _, src = ctx and ctx.buy and ctx.buy(id)
    return src ~= "vendor"
end

-- does a purchase of id serve this stage? stageNeed (the current stage's shopping) - what older commitments of other
-- lines reserve - writ orders - tasks. > 0: the purchase commits the route; else (order mats, another line's stock) never.
function ns.StageNet(id)
    local st, plan = ns.state, ns.plan
    if not (id and plan and plan.line == st.line and plan.steps) then return 0 end
    local q = ns.BuildQuest and ns.BuildQuest()
    local stageTo = q and q.to or plan.to
    local stage = {}
    for _, s in ipairs(plan.steps) do if s.from < stageTo and not s.afterGap then stage[#stage + 1] = s end end
    local need = 0
    for _, it in ipairs(stage[1] and ns.Shopping(stage, plan.ctx) or {}) do if it.id == id and it.source ~= "craft" then need = need + (it.count or 0) end end
    if need <= 0 then return 0 end
    need = need - ns.Reserved(id, st.line)
    for _, o in ipairs(ns.OrderNeeds and ns.OrderNeeds() or {}) do if o.id == id then need = need - (o.need or 0) end end
    for _, b in ipairs(ns.TaskBuys and ns.TaskBuys() or {}) do if b.id == id then need = need - (b.need or 0) end end
    return need
end

-- the plan for the selected profession: steps, totals, shopping, cost table, rare recipes
local recalc
function ns.Recalc() return ns.CountScope(recalc) end
function recalc()
    local st = ns.state
    if not st.line then ns.plan = nil; ns.Changed(); return end
    local asked = ns.recalcWhy == "you asked"
    if asked then ns.Breakpoint() end -- "Recalculate route": waiting values are merged, every version part moves
    -- this character's very first plan (no route of any line yet) picks the mode by the purse, once
    if ns.PurseDefault and not CraftifyDB.modeChosen and CraftifyCharDB.purse == nil and not (type(CraftifyCharDB.route) == "table" and next(CraftifyCharDB.route)) then
        ns.Try("purse default", ns.PurseDefault, st.line, math.max(1, st.skill), st.target)
    end
    local ctx = ns.Memo(ns.Ctx()) -- off again at the end (ns.plan.ctx outlives this frame)
    local from = math.max(1, st.skill)
    -- keep the route you started on: its recipes win unless another is clearly cheaper
    -- remembered per character, so it survives /reload and logging out
    CraftifyCharDB.route = CraftifyCharDB.route or {}
    local saved = CraftifyCharDB.route[st.line]
    -- the plan version, not the newest scan time: a single AH search or a purchase must not re-plan
    -- stamp = priceV.
    local pv = ns.PlanV()
    local stamp = pv[1]
    local chapterOf = ns.DefaultTarget -- the next rank cap above x
    -- scope end: past `until` with no over-step open, the rest of the committed list becomes the frozen proposal (no
    -- jump); the next stage's fresh plan is only an offer (RouteChange.lua ns.StageOffer)
    local scopeEnd = false
    local oc = saved and saved.committed
    -- the over-step first: the scope's last step ending with leftovers gets its over-step before the scope can end
    local ocSteps = type(oc) == "table" and type(oc.steps) == "table" and oc.v == ns.COMMIT_V and saved.to == st.target and not asked
        and st.skill >= (oc["until"] or 0) and not ns.CommitLeft() and ns.OverCheck and ns.StepsLoad(oc.steps)
    if ocSteps then
        local ok, err = pcall(ns.OverCheck, st.line, oc, ocSteps, from, ctx)
        if not ok then ns.LogError("ladder", err) end
    end
    if type(oc) == "table" and type(oc.steps) == "table" and saved.to == st.target and not ns.CommitLeft()
        and st.skill >= (oc["until"] or 0) and st.skill >= (oc.at or 0) then
        saved.proposal = { steps = oc.steps, total = oc.total, planV = pv, to = saved.to, from = from }
        saved.committed, scopeEnd = nil, true
        ns.Log({ k = "route", why = "scope end", line = st.line, skill = st.skill, rule = "scope end" })
    end
    -- a committed route (sent to Auctionator or a material bought, ns.CommitRoute): its recipes stay up to `until` whatever
    -- the prices do. Ends at `until` or a new target.
    local committed = ns.CommitLeft() and saved.committed
    if saved and saved.to == st.target and type(saved.spells) == "table" then
        -- same prices: the whole route stays (no flicker as you level). New prices: only what you're committed to stays,
        -- the recipe you're crafting and the ones whose materials you hold (any of them: a half-bought step stays); every
        -- other step is picked again at the new prices.
        local fresh = (saved.stamp or 0) ~= stamp and not committed
        ctx.prefer = {}
        for i, spell in ipairs(saved.spells) do
            local r = ns.RECIPES[spell]
            local keep = r and (not fresh or i == 1)
            if r and not keep and ctx.have then
                for k = 1, #(r[10] or {}), 2 do if ctx.have(r[10][k]) > 0 then keep = true end end
            end
            if keep then ctx.prefer[spell] = true end
        end
        -- hysteresis: the step you're on holds its points unless another is clearly cheaper
        if type(saved.first) == "table" then ctx.hold = { spell = saved.first[1], to = saved.first[2] } end
    end
    local cList = committed and ns.StepsLoad(committed.steps) -- nil: a v3 record (migrated below)
    if committed then -- each point to its committed recipe (used only when the span is re-planned or a v3 record migrates)
        ctx.commitAt, ctx.ownSpell = {}, committed.own
        -- ctx.farDrop is gone (a committed later recipe sold in another zone stays; buying it is the tour's job)
        if cList then
            for _, s in ipairs(cList) do
                if s.from < committed["until"] then for x = math.max(from, s.from), math.min(s.to, committed["until"]) - 1 do ctx.commitAt[x] = s.spell end end
            end
        else
            for i, spell in ipairs(committed.spells) do
                if ns.RECIPES[spell] then
                    for s = math.max(from, committed.from[i]), math.min(committed.to[i], committed["until"]) - 1 do ctx.commitAt[s] = spell end
                end
            end
        end
    end
    local steps, total, prev = nil, nil, ns.plan
    -- back from another profession, this one's own last plan is the "previous" one (refresh inside a commitment,
    -- hysteresis outside); taking the other profession's plan would make every switch a full re-pick
    ns.planOf = ns.planOf or {}
    if not (prev and prev.line == st.line) then prev = ns.planOf[st.line] end
    local same = prev and prev.line == st.line and prev.to == st.target
    if same and ns.PinnedSteps then steps = ns.PinnedSteps(st.line, from, ctx); total = steps and prev.total end -- an Undo (RouteChange.lua)
    -- inside a commitment = refresh its SAVED steps, never re-pick: after a skill-up, a bag change, a /reload or a
    -- relog alike (it used to need this session's previous plan, so a /reload re-planned the commitment)
    if not steps and committed and cList and not asked then
        -- the "what next" ladder: keep crafting the leftovers (an over-step), then the border slide; each latched in c.steps
        for _, fn in ipairs({ ns.OverCheck, ns.SlideCheck }) do
            local ok, l = pcall(fn, st.line, committed, cList, from, ctx)
            if not ok then ns.LogError("ladder", l) elseif l then cList = l end
        end
        steps = ns.TrimSteps(cList, from, ctx)
        total = steps and committed.total
        -- the committed step's reagent sold out (your own search found none, no vendor) and less than
        -- one craft in the bags: re-plan only its span, never silently (RouteChange.lua: forced change with Undo). Not proven
        -- sold out = the step stays ("none on the auction now", Quest.lua)
        local cur = steps and steps[1]
        local r = cur and ns.RECIPES[cur.spell]
        local missing = r and select(3, ns.RecipeCost(r, ctx))
        if missing then -- a reagent nobody sells or you can make: only a real shortfall counts (what you hold is enough = fine)
            local short = false
            for k = 1, #r[10], 2 do
                local id = r[10][k]
                if ns.InBags(id) < r[10][k + 1] and not ctx.buy(id) and (ns.SoldOut(id, ctx) or not CraftifyDB.scanned[id]) then short = true end
            end
            if short then
                for s, sp in pairs(ctx.commitAt or {}) do if sp == cur.spell then ctx.commitAt[s] = nil end end
                steps, total = nil, nil
            end
        end
        if steps and ns.OfferCheck then ns.Try("offer", ns.OfferCheck, st.line, steps, from, ctx, stamp, committed) end -- big shocks
    end
    -- no commitment = the frozen proposal. Skill, bag, mail and window events only refresh it; a full plan runs at a
    -- breakpoint (none stored, a newer planV, a chapter crossed, Recalculate) and replaces it only through HoldRoute
    local prop = not committed and not steps and saved and saved.to == st.target and type(saved.proposal) == "table" and saved.proposal or nil
    local propSteps = prop and ns.StepsLoad(prop.steps)
    local kept = propSteps and ns.TrimSteps(propSteps, from, ctx)
    local frozen, planned = false, false
    if kept and not asked and not scopeEnd and ns.SameV(prop.planV, pv) and chapterOf(prop.from or from) == chapterOf(from) then
        steps, total, frozen = kept, prop.total, true
    end
    if not steps then
        planned = true
        local h = ctx.have
        if committed and h and type(committed.bags) == "table" then -- own-stock steps see only the stock at commit + bought for it
            local bags, bought = committed.bags, committed.bought or {}
            ctx.have = function(id) return math.min(h(id), (bags[id] or 0) + (bought[id] or 0)) end
        end
        steps, total = ns.LevelPlan(st.line, from, st.target, ctx)
        -- pass 2 prices auction items at the fill price of the route's whole need (no third pass); a
        -- committed plan keeps pass 1
        local qty = not committed and ns.QtyNeed and ns.QtyNeed(steps, ctx)
        if qty then ctx.qty = qty; ns.Memo(ctx); steps, total = ns.LevelPlan(st.line, from, st.target, ctx) end
        ctx.have = h
        if committed then -- (the span re-plan / migration is written into the commitment below)
        elseif scopeEnd and kept then -- the carried-over list stays on screen, the next stage's plan is an offer
            local alt, altTotal = steps, total
            steps, total, planned = kept, prop.total, false
            if ns.StageOffer then ns.Try("offer", ns.StageOffer, st.line, kept, alt, altTotal, from, ctx) end
        elseif kept and not asked and ns.HoldRoute then -- the stored proposal is the incumbent
            local ok, held = pcall(ns.HoldRoute, { line = st.line, from = prop.from or from, steps = propSteps }, steps, from, ctx, total)
            if not ok then ns.LogError("hysteresis", held) elseif held then steps, total = held, prop.total end
        end
    end
    -- a saved list from before totals were saved (or a damaged one): empty totals rather than a crash downstream
    if type(total) ~= "table" then total = { cost = 0, spend = 0, crafts = 0, learn = 0, recipes = 0, gaps = {}, ranks = {} } end
    if same and ns.NoteChange then ns.Try("route change", ns.NoteChange, prev, steps, from, committed, ns.recalcWhy, ctx) end
    if committed and planned then -- the new list IS the commitment from here (only through CommitPatch)
        local migrate = not cList
        ns.CommitPatch(st.line, function(c)
            c.steps, c.total = ns.StepsSave(steps), ns.TotalSave(total)
            if migrate then -- v3 -> v4: prices kept when it had them, the rest taken now (never dropped silently)
                c.prices, c.chance, c.bags, c.bought, c.planV = c.prices or {}, {}, {}, c.bought or {}, pv
                for _, s in ipairs(steps) do
                    local r = s.from < c["until"] and ns.RECIPES[s.spell]
                    if r then
                        c.chance[s.spell] = c.chance[s.spell] or ns.Chance(r, s.from)
                        for k = 1, #r[10], 2 do
                            local id = r[10][k]
                            c.prices[id] = c.prices[id] or ctx.buy(id)
                            c.bags[id] = c.bags[id] or ns.Owned(id)
                        end
                    end
                end
            end
        end)
        if migrate or not asked then
            ns.Log({ k = "route", why = ns.recalcWhy, line = st.line, skill = from, rule = migrate and "migrate" or "forced span" })
        end
    end
    local spells = {}
    for _, s in ipairs(steps) do spells[#spells + 1] = s.spell end
    local proposal
    if not committed then
        proposal = (frozen or (scopeEnd and not planned and kept)) and prop
            or { steps = ns.StepsSave(steps), total = ns.TotalSave(total), planV = pv, to = st.target, from = from }
    end
    local keepPending = saved and saved.to == st.target and not asked
    CraftifyCharDB.route[st.line] = { to = st.target, spells = spells, stamp = stamp, committed = committed or nil,
                                       first = steps[1] and { steps[1].spell, steps[1].to } or nil, planV = pv, proposal = proposal,
                                       pending = keepPending and saved.pending or nil, offer = saved and saved.offer or nil }
    local key = st.line .. ":" .. tostring(CraftifyDB.sellMode) .. ":" .. tostring(CraftifyDB.onlyNow)
    -- the cost table (Costs tab, overview, the plain-plan comparison) is built when first read, not on every re-plan
    local function buildCosts()
    if not costCache[key] then
        costCache[key] = ns.CostTable(st.line, ns.Memo(ns.Ctx(true)))
        local route = {}
        for _, s in ipairs(ns.PlainSteps(st.line)) do route[#route + 1] = { from = s[1], to = s[2], spell = s[3] } end
        if route[1] then -- the plain plan at today's prices, from scratch like the rows (trust: "Craftify vs no Craftify")
            local gm = ns.AddRanks(ns.RouteCost(st.line, route, ns.Memo(ns.Ctx(true))), st.line, 0, 300) -- the same rank fees as our 1-300 row
            costCache[key].plain = { cash = gm.cash, net = gm.net, unknown = gm.unknown + (300 - route[#route].to) }
        end
        if st.line == 333 then -- Enchanting: every range also without disenchanting, to show what it saves
            local nctx = ns.Memo(ns.Ctx(true)); nctx.noDE = true
            local without = ns.CostTable(st.line, nctx)
            for i, rw in ipairs(costCache[key]) do if without[i] then rw.noDE, rw.noDECash = without[i].cost, without[i].spend end end
        end
    end
    return costCache[key]
    end
    local shopping = ns.Shopping(steps, ctx)
    local money = ns.PlanMoney(steps, ctx)
    -- what's already in your bags is paid for: "gold needed now" is only what's left to buy (the Shopping tab's numbers)
    money.bags = 0
    if ctx.have then
        for _, it in ipairs(shopping) do
            if it.source ~= "craft" and it.price then money.bags = money.bags + it.price * (it.count - ns.LeftToBuy(it, ctx.have(it.id))) end
        end
    end
    -- what you farm yourself costs no gold: out of "gold needed now" (its planning price is time, Farm.lua)
    money.farm = 0
    for _, it in ipairs(shopping) do
        if it.source == "farm" then money.farm = money.farm + (it.price or 0) * ns.LeftToBuy(it, ctx.have and ctx.have(it.id) or 0) end
    end
    -- the ranks still to train on the way (the trainer fee, or the book): part of what you need
    ns.AddRanks(money, st.line, st.max, st.target)
    local off = money.bags + money.farm
    money.cash, money.net, money.worst = math.max(0, money.cash - off), money.net - off, math.max(0, money.worst - off)
    ns.plan = { line = st.line, from = from, to = st.target, steps = steps, total = total, ctx = ctx,
                shopping = shopping, money = money, priceAge = ns.PriceAge(shopping),
                commit = committed or nil } -- the commitment this plan was made under (a refresh keeps its steps)
    ns.planOf[st.line] = ns.plan
    local line, side, target = st.line, ns.Faction(), st.target
    local function knownHere() local nk = 0; for id in pairs(CraftifyCharDB.known) do local r = ns.RECIPES[id]; if r and r[1] == line then nk = nk + 1 end end; return nk end
    -- the vendor-only alternative (for the warning) and the route without disenchanting: also built when first read
    local function vendorOnly()
        if CraftifyDB.sellMode == "vendor" or money.ahShare <= 0.5 then return nil end
        -- learning a recipe changes the safe route too; the skill in steps of 10, not every point (not a full extra plan per craft)
        local vkey = "v:" .. key .. ":" .. math.floor(from / 10) .. ":" .. target .. ":" .. knownHere()
        if not costCache[vkey] then
            local vctx = ns.Memo(ns.Ctx(false, "vendor"))
            costCache[vkey] = ns.PlanMoney((ns.LevelPlan(line, from, target, vctx)), vctx)
        end
        local v = costCache[vkey] -- on the header's basis: ranks in, bags and own farm out ("Safer" compared apples and pears)
        return { cash = math.max(0, v.cash + money.rank - off), net = v.net + money.rank - off, worst = math.max(0, v.worst + money.rank - off), ahShare = v.ahShare }
    end
    local function noDE() -- Enchanting: the same route without disenchanting, so the quest can say what disenchanting saves
        local usesDE = false
        for _, s in ipairs(steps) do if ns.RECIPES[s.spell].de then usesDE = true end end
        if not usesDE then return nil end
        local dkey = "de:" .. key .. ":" .. from .. ":" .. target .. ":" .. knownHere() .. ":" .. (ns.pricesVersion or 0) -- same start as the plan
        if not costCache[dkey] then
            local dctx = ns.Memo(ns.Ctx()); dctx.noDE = true
            costCache[dkey] = ns.PlanMoney((ns.LevelPlan(line, from, target, dctx)), dctx)
        end
        return costCache[dkey]
    end
    -- plan.rare is built when first read (only the Rare and Reputation pages do): half of a re-plan's time and garbage
    local lazy = { rare = function() return ns.RareRecipes(line, side, ctx) end, costs = buildCosts, vendorOnly = vendorOnly, noDE = noDE }
    setmetatable(ns.plan, { __index = function(t, k)
        local f = lazy[k]
        if not f then return nil end
        lazy[k] = nil -- built once; nil stays nil (readers test "~= nil")
        local v = f()
        if v ~= nil then rawset(t, k, v) end
        return v
    end })
    pcall(logPlan, ns.plan, ns.recalcWhy or "update"); ns.recalcWhy = nil
    ns.Changed()
    ctx.memo = nil
end

-- how old the prices behind a plan are: "checked" with the oldest own check, or "snapshot"
function ns.PriceAge(shopping)
    local oldest, any = nil, false
    for _, it in ipairs(shopping) do
        local s = CraftifyDB.scanned[it.id]
        if it.source == "ah" and s then any = true; oldest = math.min(oldest or s[2], s[2]) end
    end
    return any and oldest or nil
end

-- ---------- the Auction House check: only the materials (and products) of the plan ----------
local queue, busy, current, timer = {}, false, nil, nil
ns.scan = { done = 0, total = 0, running = false }

local function finish()
    busy, current = false, nil
    ns.scan.running = false
    ns.PricesChanged()
    if ns.plan then ns.Recalc() else ns.Changed() end
end

local function store(id, rows)
    local old = CraftifyDB.scanned[id]
    local need = ns.scan.need and ns.scan.need[id] or (type(old) == "table" and old[6]) or 1 -- a search you opened yourself: the last need
    local price = ns.FillPrice(rows, need)
    local supply = 0
    for _, r in ipairs(rows) do supply = supply + r[2] end
    CraftifyDB.scanned[id] = { price or false, time(), nil, nil, supply, need } -- [5] units on sale for [6] needed (Prices.lua deep)
    -- every price level (unit price, how many), cheapest first: exact cost of N units and how many sit under a cap
    local lots = {}
    for i = 1, math.min(40, #rows) do lots[i] = { rows[i][1], rows[i][2] } end
    CraftifyDB.scanned[id][4] = lots
    if rows[1] then ns.PriceDayNote(id, rows[1][1]) end -- the day's lowest lot, for the price chart
    if price then -- your own price history, a ring of 28 (Quest.lua ns.PriceMedian, the price-timing hint)
        CraftifyDB.priceHist = CraftifyDB.priceHist or {}
        local h = CraftifyDB.priceHist[id] or {}
        h[#h + 1] = { math.floor(price + 0.5), time() }
        while #h > 28 do table.remove(h, 1) end
        CraftifyDB.priceHist[id] = h
    end
end

local nextItem
local function readResults(id, timedOut)
    -- an item you opened yourself at the auction (no check running): keep its price levels too
    local passive = current ~= id
    if passive and (current ~= nil or type(id) ~= "number") then return end
    current = nil -- a second results event for the same item must not start another chain
    local rows = {}
    local n = safe(C_AuctionHouse.GetNumCommoditySearchResults, id) or 0
    if n > 0 then
        for i = 1, n do
            local r = safe(C_AuctionHouse.GetCommoditySearchResultInfo, id, i)
            if r and r.unitPrice then rows[#rows + 1] = { r.unitPrice, r.quantity or 1 } end
        end
    else
        local key = safe(C_AuctionHouse.MakeItemKey, id)
        local m = key and safe(C_AuctionHouse.GetNumItemSearchResults, key) or 0
        for i = 1, m do
            local r = safe(C_AuctionHouse.GetItemSearchResultInfo, key, i)
            -- buyoutAmount is already per unit
            if r and r.buyoutAmount then rows[#rows + 1] = { r.buyoutAmount, r.quantity or 1 } end
        end
        table.sort(rows, function(a, b) return a[1] < b[1] end)
    end
    if passive then if #rows > 0 then pcall(store, id, rows); ns.Changed() end; return end
    if timer then timer:Cancel(); timer = nil end
    C_Timer.After(0.05, nextItem)
    ns.scan.done = ns.scan.done + 1
    if #rows > 0 or not timedOut then pcall(store, id, rows) end -- no answer in time: keep what we knew
    ns.Changed()
end
ns.ReadResults = readResults

nextItem = function()
    if not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) then queue = {}; finish(); return end
    local id = table.remove(queue, 1)
    if not id then finish(); return end
    if C_AuctionHouse.IsThrottledMessageSystemReady and not safe(C_AuctionHouse.IsThrottledMessageSystemReady) then
        table.insert(queue, 1, id); C_Timer.After(0.3, nextItem); return
    end
    current = id
    local key = safe(C_AuctionHouse.MakeItemKey, id)
    local sorts = { { sortOrder = Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 0, reverseSort = false } }
    if not key or not safe(function() C_AuctionHouse.SendSearchQuery(key, sorts, true) return true end) then
        ns.scan.done = ns.scan.done + 1; C_Timer.After(0.1, nextItem); return
    end
    timer = C_Timer.NewTimer(2, function() timer = nil; if current == id then readResults(id, true) end end) -- no answer: read what's there
end

-- start checking: plan materials to buy at the auction, recipe items, and what the plan sells there
function ns.CheckPrices()
    if busy or not ns.plan or InCombatLockdown() then return end
    local ids, need, seen = {}, {}, {}
    for _, it in ipairs(ns.plan.shopping) do
        local b = it.id < 0 and ns.DEBand and ns.DEBand(it.id)
        if b then -- "greens to disenchant": check the cheapest of that band instead
            for i, row in ipairs(ns.DERows(b, ns.plan.ctx.live, ns.plan.ctx.vendorOnly)) do
                if i > 20 then break end -- the 20 least-loss ones: their real lots make the buy plan
                if not seen[row.id] then seen[row.id] = true; ids[#ids + 1] = row.id; need[row.id] = 1 end
            end
        elseif it.source ~= "craft" and not seen[it.id] then
            local item = ns.ITEMS[it.id]
            -- a vendor material that may be far cheaper at the auction (Lesser Magic Essence 8s vs ~1s89): check it too
            if it.source ~= "vendor" or (item and item[3] > 0 and item[4] >= 1000) then seen[it.id] = true; ids[#ids + 1] = it.id; need[it.id] = it.count end
        end
    end
    for _, s in ipairs(ns.plan.steps) do
        if s.afterGap then break end
        local r = ns.RECIPES[s.spell]
        if r[2] and r[2] > 0 and not seen[r[2]] then seen[r[2]] = true; ids[#ids + 1] = r[2]; need[r[2]] = 1 end
    end
    local known = CraftifyCharDB.known or {}
    for spell, r in pairs(ns.RECIPES) do
        local it = r[8] == "i" and ns.ITEMS[r[9]]
        if it and r[1] == ns.plan.line and not known[spell] and r[4] < ns.plan.to and r[7] > ns.plan.from and it[3] > 0 and it[4] < ns.RARE_PATTERN_DAY
            and not ns.Vendor(r[9], ns.Faction()) and not seen[r[9]] then seen[r[9]] = true; ids[#ids + 1] = r[9]; need[r[9]] = 1 end
    end
    ns.StartScan(ids, need)
end

function ns.StartScan(ids, need)
    if busy or #ids == 0 or InCombatLockdown() then return end
    -- what Auctionator's full scan saw today or yesterday comes from there (instant); we search only the rest
    local rest, fromA = {}, 0
    for _, id in ipairs(ids) do
        if keepAuctionator(id, need and need[id]) then fromA = fromA + 1 else rest[#rest + 1] = id end
    end
    ns.lastFromAuctionator = fromA
    if fromA > 0 then CraftifyDB.auctionatorAt = time() end -- the price line names where they came from
    if #rest == 0 then ns.scan = { done = 0, total = 0, running = false, need = need }; ns.PricesChanged(); if ns.plan then ns.Recalc() else ns.Changed() end; return end
    queue, busy = rest, true
    ns.scan = { done = 0, total = #rest, running = true, need = need, fromA = fromA }
    ns.Changed()
    nextItem()
end

-- the Writs tab: writs, the items they ask for, materials of the ones you craft, sealed writs
function ns.CheckWritPrices()
    if busy or ns.sweep or InCombatLockdown() then return end
    local function depth() local ids, need = ns.WritScanList(ns.Ctx(), ns.WritMe()); ns.StartScan(ids, need) end
    if not ns.WritSweep(depth) then depth() end
end
-- the Writs tab's "Check prices" first sweeps the auction by name: one browse query per word (the client's
-- "Craftsman's Writ", then "Waylaid"), paged up to SWEEP_PAGES pages 0.3 s apart; every writ seen is recorded (Collect.lua
-- SeenBrowse). It stops when you search yourself (a fresh result list while we only asked for more), close the auction or
-- enter combat. A completed sweep marks known writs it didn't see (CraftifyDB.writNone[id] = priceV), moves priceV and
-- writV, then runs the depth scan. Read-only: browse queries only, from the button click.
ns.SWEEP_PAGES = 20
function ns.WritSweep(onDone)
    local ah = C_AuctionHouse
    if ns.sweep or InCombatLockdown() or not (ah and ah.SendBrowseQuery and AuctionHouseFrame and AuctionHouseFrame:IsShown()) then return false end
    local c, loc = CraftifyDB.collect or {}, (GetLocale and safe(GetLocale)) or "enUS"
    local s = { words = { (c.writPrefix and c.writPrefix[loc]) or "Craftsman's Writ", (c.cratePrefix and c.cratePrefix[loc]) or "Waylaid" },
                w = 0, page = 0, seen = {}, onDone = onDone }
    ns.sweep = s
    ns.scan = { done = 0, total = ns.SWEEP_PAGES, running = true }
    ns.SweepNext()
    ns.Changed()
    return true
end
local function sweepEnd(completed)
    local s = ns.sweep
    if not s then return end
    ns.sweep = nil
    ns.scan = { done = 0, total = 0, running = false }
    if completed then
        CraftifyDB.writNone = CraftifyDB.writNone or {}
        ns.PricesChanged()
        local v = ns.Ver(); v.writ = v.writ + 1
        for _, w in pairs(ns.WRITS or {}) do if not s.seen[w[1]] then CraftifyDB.writNone[w[1]] = v.price else CraftifyDB.writNone[w[1]] = nil end end
        if s.onDone then s.onDone() end
    end
    ns.Changed()
end
function ns.SweepNext() -- the next word's first page
    local s = ns.sweep
    s.w, s.page = s.w + 1, 0
    local word = s.words[s.w]
    if not word then sweepEnd(true); return end
    s.expect = "UPDATED"
    local q = { searchString = word, sorts = { { sortOrder = Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 0, reverseSort = false } }, filters = {}, itemClassFilters = {} }
    if not safe(function() C_AuctionHouse.SendBrowseQuery(q) return true end) then sweepEnd(false) end
end
function ns.SweepEvent(e)
    local s = ns.sweep
    if not s then return end
    if e == "AUCTION_HOUSE_CLOSED" or e == "PLAYER_REGEN_DISABLED" then sweepEnd(false); return end
    local kind = e == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" and "ADDED" or "UPDATED"
    if s.expect == "ADDED" and kind == "UPDATED" then sweepEnd(false); return end -- you started a search of your own
    local list = safe(C_AuctionHouse.GetBrowseResults)
    for _, r in ipairs(type(list) == "table" and list or {}) do
        local id = type(r) == "table" and r.itemKey and r.itemKey.itemID
        if type(id) == "number" then s.seen[id] = true end
    end
    s.page = s.page + 1
    ns.scan.done = math.min(ns.SWEEP_PAGES, ns.scan.done + 1)
    ns.Changed()
    local full = safe(C_AuctionHouse.HasFullBrowseResults)
    local w = s.w
    C_Timer.After(0.3, function()
        if ns.sweep ~= s or s.w ~= w then return end
        if full ~= false or s.page >= ns.SWEEP_PAGES then ns.SweepNext(); return end
        s.expect = "ADDED"
        if not safe(function() C_AuctionHouse.RequestMoreBrowseResults() return true end) then ns.SweepNext() end
    end)
end
function ns.WritMe()
    local skills = {}
    for _, line in ipairs(ns.LINES) do skills[line] = ns.Skill(line) end
    return { side = ns.Faction(), skills = skills }
end

-- ---------- Auctionator's full scan: notice it, pick its prices up when it's done ----------
-- Auctionator's second net over the writ id range (known writ ids ± 300, at most 1200 ids). A writ it saw
-- today joins the board as collected (ns.SeenItem, src "auctionator"); an item the client hasn't cached is asked for, so
-- the next pull can name it. Returns the writ ids found.
local notWrit = {} -- WritNet: ids seen with a name that is no writ (true), or asked to load their name (false, once)
function ns.WritNet()
    local lo, hi
    local function span(id) if type(id) == "number" and id > 0 then lo, hi = math.min(lo or id, id), math.max(hi or id, id) end end
    for id in pairs(ns.WritSeedIds and ns.WritSeedIds() or {}) do span(id) end
    for id in pairs(CraftifyDB.collect and CraftifyDB.collect.writs or {}) do span(id) end
    local out = {}
    if not lo then return out end
    ns.SeenBatch(function()
        for id = lo - 300, math.min(hi + 300, lo - 300 + 1199) do
            if notWrit[id] ~= true and ns.AuctionatorRecent(id) then
                local kind = ns.SeenItem and ns.SeenItem(id, nil, "auctionator")
                if kind == "writ" then out[#out + 1] = id
                elseif not kind then
                    local named = C_Item and C_Item.GetItemNameByID and safe(C_Item.GetItemNameByID, id)
                    if named then notWrit[id] = true -- named and not a writ or crate: never one (this session)
                    elseif notWrit[id] == nil and C_Item and C_Item.RequestLoadItemDataByID then notWrit[id] = false; safe(C_Item.RequestLoadItemDataByID, id) end
                end
            end
        end
    end)
    return out
end
-- the plan's and the writs' items Auctionator saw today: into our saved prices (no auction searches)
local writNetAt
function ns.PullAuctionator(full)
    local ids, seen, need = {}, {}, {}
    local function add(id) if id and id > 0 and not seen[id] then seen[id] = true; ids[#ids + 1] = id end end
    if ns.plan then
        for _, it in ipairs(ns.plan.shopping or {}) do if it.source ~= "craft" then add(it.id); need[it.id] = it.count end end
        for _, st in ipairs(ns.plan.steps or {}) do local r = ns.RECIPES[st.spell]; add(r and r[2]) end
    end
    -- the second net first: a writ found there joins the scan list below. Auctionator writes after every search of yours: the net is cast
    -- after its full scan, else at most every 5 minutes (it asked Auctionator ~2400 times per search)
    local now = GetTime and GetTime() or 0
    if full or not writNetAt or now - writNetAt >= 300 then writNetAt = now; for _, id in ipairs(ns.WritNet()) do add(id) end end
    if ns.WritScanList and ns.WritMe then local w = ns.WritScanList(ns.Ctx(), ns.WritMe()); for _, id in ipairs(w) do add(id) end end
    local n, changed = 0, 0
    for _, id in ipairs(ids) do
        local a, ch = keepAuctionator(id, need[id])
        if a then n = n + 1 end
        if ch then changed = changed + 1 end
    end
    if n > 0 then CraftifyDB.auctionatorAt = time() end
    -- Auctionator writes after every search: re-plan only when a price we use moved (a full re-plan is 20-130 ms)
    if changed == 0 then ns.Changed(); return n end
    ns.PricesChanged()
    if ns.plan then ns.Recalc() else ns.Changed() end
    return n
end
local scanTimer
local function scanStarted() -- Auctionator (or anything) asked the game for the whole auction
    ns.auctionatorScanning = true; ns.Changed()
    if scanTimer then scanTimer:Cancel() end
    scanTimer = C_Timer.NewTimer(120, function() ns.auctionatorScanning = nil; ns.Changed() end) -- never stuck
end
local arrivedPending = false
local function scanArrived() -- the game handed the auction over; give Auctionator a few seconds to store it
    if arrivedPending then return end -- the list comes in several events: pull once
    arrivedPending = true
    C_Timer.After(6, function()
        arrivedPending = false
        if scanTimer then scanTimer:Cancel(); scanTimer = nil end
        ns.auctionatorScanning = nil
        ns.Try("auctionator scan", ns.PullAuctionator, true)
    end)
end
ns.ScanStarted, ns.ScanArrived = scanStarted, scanArrived -- the offline test calls these

-- ---------- what you own: this character (bags + bank), and your other characters (remembered when you play them) ----------
-- the game's count with the bank, reagent bank and warband bank where the client has them (extra arguments are ignored elsewhere)
-- what the bank held at your last visit (CraftifyCharDB.bankSnap[id]) is a floor for the count with the bank.
-- shortcut: bank count fallback until the Forever client is checked (remove if GetItemCount includes the bank at login)
function ns.Have(id)
    local m = counts and id and counts[id]
    if m then return m end
    local n = safe(C_Item.GetItemCount, id, true, false, true, true) or 0
    local snap = not ns.bankOpen and type(CraftifyCharDB) == "table" and type(CraftifyCharDB.bankSnap) == "table" and CraftifyCharDB.bankSnap[id]
    if type(snap) == "number" and snap > 0 then n = math.max(n, ns.InBags(id) + snap) end
    if counts and id then counts[id] = n end
    return n
end
-- the bank is open: what it holds now, per material and recipe item (the open bank is the truth, so no floor meanwhile)
function ns.BankSnap()
    if not ns.bankOpen then return end
    local snap = {}
    for id in pairs(ns.LineItems and ns.LineItems() or {}) do
        local all, bags = safe(C_Item.GetItemCount, id, true, false, true, true) or 0, safe(C_Item.GetItemCount, id, false) or 0
        if all > bags then snap[id] = all - bags end
    end
    CraftifyCharDB.bankSnap = snap
end
-- letters you send. The open send form's attachments are read on MAIL_SEND_INFO_UPDATE (no hooks, no calls that
-- send); MAIL_SEND_SUCCESS keeps the route materials and recipes among them for 24 h: CraftifyCharDB.sent[id] = {n, to, t}
ns.SENT_KEEP = 86400
function ns.MailDraft()
    local items = {}
    for i = 1, (ATTACHMENTS_MAX_SEND or 12) do
        local _, id, _, count = safe(GetSendMailItem, i) -- (name, itemID, texture, count) on this client family
        local link = GetSendMailItemLink and safe(GetSendMailItemLink, i)
        local fromLink = type(link) == "string" and not ns.Secret(link) and tonumber(link:match("item:(%d+)"))
        if fromLink then id = fromLink end -- the link is the safest id (older clients return a texture in that place)
        if type(id) == "number" and not ns.Secret(id, count) and (ns.LineItems and ns.LineItems()[id]) then items[id] = (items[id] or 0) + (tonumber(count) or 1) end
    end
    local box = rawget(_G, "SendMailNameEditBox")
    local to = box and box.GetText and safe(box.GetText, box)
    ns.mailDraft = next(items) and { items = items, to = type(to) == "string" and not ns.Secret(to) and to or nil } or nil
end
function ns.MailSent(now)
    local d = ns.mailDraft
    ns.mailDraft = nil
    now = now or time()
    local sent = type(CraftifyCharDB.sent) == "table" and CraftifyCharDB.sent or {}
    for id, s in pairs(sent) do if type(s) ~= "table" or now - (s.t or 0) > ns.SENT_KEEP then sent[id] = nil end end
    for id, n in pairs(d and d.items or {}) do
        local old = sent[id]
        sent[id] = { n = n + (old and old.to == d.to and old.n or 0), to = d.to, t = now }
    end
    CraftifyCharDB.sent = sent
    if d then ns.questCache = nil; if ns.Changed then ns.Changed() end end -- only the rows' text changes; never a re-plan
end
-- recent mail-out of an item (nil when none in the last 24 h)
function ns.SentOf(id)
    local s = type(CraftifyCharDB) == "table" and type(CraftifyCharDB.sent) == "table" and CraftifyCharDB.sent[id]
    return type(s) == "table" and time() - (s.t or 0) <= ns.SENT_KEEP and s or nil
end
-- free slots in ordinary bags (not profession bags: crafted gear can't go there)
function ns.FreeSlots()
    local f = C_Container and C_Container.GetContainerNumFreeSlots or GetContainerNumFreeSlots
    local n = 0
    for bag = 0, 4 do
        local ok, free, family = pcall(f, bag)
        if ok and type(free) == "number" and (family == nil or family == 0) then n = n + free end
    end
    return n
end
-- slots that n of an item take (gear doesn't stack; unknown items count as 1 a slot, the careful guess)
-- how many fit one slot. Elixirs stack, but an item not yet in the client's cache would read as 1 a slot (40 crafts =
-- "free 40 slots"); the by-ID call answers without the cache, and a load is asked so the next look knows
function ns.StackOf(id)
    local stack = tonumber((select(8, safe(C_Item.GetItemInfo, id))))
    if not stack and C_Item.GetItemMaxStackSizeByID then stack = tonumber((safe(C_Item.GetItemMaxStackSizeByID, id))) end
    if not stack and C_Item.RequestLoadItemDataByID then safe(C_Item.RequestLoadItemDataByID, id) end
    return math.max(1, stack or 1)
end
function ns.SlotsFor(id, n)
    return math.ceil((n or 0) / ns.StackOf(id))
end
-- crafting a step needs room for what it makes. The product's
-- partial stack in the bags takes its share first. Reagents that run out free their slots only part-way through a batch,
-- so they are not counted (the careful side: a warning too many, never a Create All that stops on full bags)
function ns.SpaceFor(st)
    local r = st and ns.RECIPES[st.spell]
    if not r or r[2] <= 0 then return nil end
    local stack = ns.StackOf(r[2])
    local held = stack > 1 and ns.InBags(r[2]) % stack or 0
    local room = held > 0 and stack - held or 0
    local need, free = math.ceil(math.max(0, st.crafts * r[3] - room) / stack), ns.FreeSlots()
    if need > free then return need, free end
end
-- grey (Poor) items in the bags that a vendor buys, in bag order: { {bag, slot, id, n, each}, ... }, the
-- count and their worth. Locked slots and crafting materials are skipped (the game's quality wins over our data, so a grey
-- material such as leather scraps is never offered). Read-only: selling is your own click on the Sell greys button
local function reagentIds() -- every recipe material, built once (the grey filter, the per-character snapshot)
    if not ns.reagentIds then
        ns.reagentIds = {}
        for _, r in pairs(ns.RECIPES) do local m = r[10]; if m then for i = 1, #m, 2 do ns.reagentIds[m[i]] = true end end end
    end
    return ns.reagentIds
end
function ns.Greys()
    local api, out, worth = C_Container, {}, 0
    if not (api and api.GetContainerNumSlots and api.GetContainerItemInfo) then return out, 0, 0 end
    reagentIds()
    for bag = 0, 4 do
        for slot = 1, safe(api.GetContainerNumSlots, bag) or 0 do
            local info = safe(api.GetContainerItemInfo, bag, slot)
            if type(info) == "table" and info.quality == 0 and not info.hasNoValue and not info.isLocked and type(info.itemID) == "number"
                and not ns.reagentIds[info.itemID] then
                local each = tonumber((select(11, safe(C_Item.GetItemInfo, info.itemID)))) or 0
                local n = tonumber(info.stackCount) or 1
                out[#out + 1] = { bag, slot, info.itemID, n, each }
                worth = worth + each * n
            end
        end
    end
    return out, #out, worth
end
function ns.InBags(id) -- bags only: what you can craft with right now
    local m = counts and type(id) == "number" and counts[-id]
    if m then return m end
    local n = safe(C_Item.GetItemCount, id, false) or 0
    if counts and type(id) == "number" then counts[-id] = n end
    return n
end
-- in the mailbox when you last looked (rescanned whenever you take a letter, so taken items aren't counted twice)
function ns.InMail(id) local m = CraftifyCharDB.mail and CraftifyCharDB.mail.items; return m and m[id] or 0 end
-- yours, so not to buy: bags + bank + mailbox
function ns.Owned(id) return ns.Have(id) + ns.InMail(id) end
local function charKey() return (safe(UnitName, "player") or "?") .. "-" .. (safe(GetRealmName) or "?") end
local function snapshot()
    local items = {} -- recipe materials: the only items worth remembering per character
    for id in pairs(reagentIds()) do local n = ns.Have(id); if n > 0 then items[id] = n end end
    CraftifyDB.alts = CraftifyDB.alts or {}
    CraftifyDB.alts[charKey()] = { name = safe(UnitName, "player"), realm = safe(GetRealmName), side = ns.Faction(), t = time(), items = items }
end
ns.Snapshot = snapshot
-- every recipe material and recipe item (bank snapshot, mail-out): built once
function ns.LineItems()
    if ns.lineItems then return ns.lineItems end
    local t = {}
    for _, r in pairs(ns.RECIPES) do
        local m = r[10]
        if m then for i = 1, #m, 2 do t[m[i]] = true end end
        if r[8] == "i" and type(r[9]) == "number" then t[r[9]] = true end
    end
    ns.lineItems = t
    return t
end
-- your other characters on this realm and side (mail reaches them) who hold this item: { { name, count }, ... } most first
function ns.AltsHave(id)
    local out, me, realm, side = {}, charKey(), safe(GetRealmName), ns.Faction()
    if type(id) ~= "number" or id < 0 then return out end -- a stand-in ("greens to disenchant"): not an item to mail over
    for key, c in pairs(CraftifyDB.alts or {}) do
        local n = key ~= me and c.realm == realm and c.side == side and c.items and c.items[id]
        if n and n > 0 then out[#out + 1] = { c.name or key, n } end
    end
    table.sort(out, function(a, b) return a[2] > b[2] end)
    return out
end
-- test log: route materials in and out of bags + bank (taken from the mail, bought, used up by a craft)
local lastHave = {}
local function logBags()
    local plan = ns.plan
    if not plan then return end
    local d, any = {}, false
    for _, it in ipairs(plan.shopping) do
        local n, o = ns.Have(it.id), lastHave[it.id]
        if o and o ~= n then d[it.id] = { o, n }; any = true end
        lastHave[it.id] = n
    end
    if any then ns.Log({ k = "bags", d = d }) end
end
local snapPending, altsPending = false, false
local function snapSoon() -- bags change in bursts: remember once they settle
    if not altsPending then -- the alts' copy reads every recipe material (~1000 item counts): once per 30 s, logout always
        altsPending = true
        C_Timer.After(30, function() altsPending = false; pcall(snapshot) end)
    end
    if snapPending then return end
    snapPending = true
    C_Timer.After(2, function()
        snapPending = false; pcall(logBags)
        ns.questCache = nil -- counts in the quest come from the bags
        if ns.TrackerUpdate then pcall(ns.TrackerUpdate) end -- the on-screen tracker follows even with the panel closed
        if ns.plan and ns.FarmNeedUpdate then pcall(function() ns.FarmNeedUpdate(ns.BuildQuest()); ns.FarmPlatesRefresh() end) end -- keeps "need N more" current
        if ns.BagsRefresh then pcall(ns.BagsRefresh) end
    end)
end
-- test log: each craft, the skill before and after (read a moment later: the skill-up arrives just after the cast)
ns.lastSkill = {}
local castSkill = {} -- skill when the cast started (the skill-up can land before the "succeeded" event)
local function onCastStart(guid, spell)
    local r = ns.RECIPES[spell]
    if r then castSkill[guid or "?"] = ns.Skill(r[1]) end
    -- how long this craft really takes for you (casts are long; the generated cast table is the fallback)
    local _, _, _, s, e = safe(UnitCastingInfo, "player")
    if type(s) == "number" and type(e) == "number" and e > s then
        CraftifyDB.cast = CraftifyDB.cast or {}
        CraftifyDB.cast[spell] = (e - s) / 1000
    end
end

-- crafting time: your measured cast, else the cast table's, plus a short pause between crafts
function ns.CastTime(spell)
    local m = CraftifyDB and CraftifyDB.cast and CraftifyDB.cast[spell]
    if m then return m end
    local t = ns.CAST and ns.CAST[spell]
    return t and t / 10 or 3
end
function ns.CraftSeconds(spell, crafts) return math.ceil((crafts or 0) * (ns.CastTime(spell) + 0.5)) end
function ns.Duration(sec)
    sec = math.max(0, math.floor(sec + 0.5))
    if sec < 60 then return string.format(ns.Tr("~%d sec"), sec) end
    local m = math.floor(sec / 60 + 0.5)
    if m < 60 then return string.format(ns.Tr("~%d min"), m) end
    if m >= 600 then return string.format(ns.Tr("~%d h"), math.floor(m / 60 + 0.5)) end -- 10 h+: the minutes don't fit the field
    return string.format(ns.Tr("~%d h %d min"), math.floor(m / 60), m % 60)
end
local function onCraft(spell, guid)
    local r = ns.RECIPES[spell]
    if not r then return end
    ns.lastCast = spell -- the quest's progress message names this recipe only (UI.lua QuestFeedback)
    local line = r[1]
    local before = castSkill[guid or "?"] or ns.lastSkill[line] or ns.Skill(line)
    castSkill[guid or "?"] = nil
    C_Timer.After(0.8, function()
        local after = ns.Skill(line)
        ns.lastSkill[line] = after
        local chance = ns.Chance(r, before) -- before learning from this craft
        local counted = ns.StepTrack(line, spell)
        ns.Log({ k = "craft", spell = spell, line = line, before = before, after = after, colour = ns.Colour(r, before),
                 chance = math.floor(chance * 100 + 0.5), off = not counted and not ns.OnPlan(spell, line) and 1 or nil })
        if ns.ChanceLearn then ns.ChanceLearn(r, before, after) end
        if ns.GreyStreak then ns.GreyStreak(spell, r, before, after) end -- fallback: no game colour at this skill
    end)
end
ns.OnCraft = onCraft -- the offline test
-- the logbook's steps: "start" when a step becomes current, with the plan's
-- crafts (margin included) and gold; "end" when the plan moves on, with the crafts done and the step's reagents still owned.
-- Two small entries per step. Returns true when this craft counted for the step it was the recipe of.
ns.stepNow = {}
function ns.StepTrack(line, spell)
    local plan = ns.plan
    local s = plan and plan.line == line and plan.steps[1] or nil
    local cur, counted = ns.stepNow[line], false
    if cur and spell == cur.spell then cur.done = cur.done + 1; counted = true end -- the craft that finished it counts there
    if cur and s and s.spell == cur.spell then cur.to = s.to end -- the same recipe: its end moves with luck
    if cur and s and s.spell ~= cur.spell then
        local mats, regs = {}, ns.RECIPES[cur.spell] and ns.RECIPES[cur.spell][10] or {}
        for i = 1, #regs, 2 do mats[regs[i]] = ns.Have(regs[i]) end
        ns.Log({ k = "step", ph = "end", line = line, spell = cur.spell, from = cur.from, to = cur.to, x = cur.x, done = cur.done, mats = mats })
        cur = nil
    end
    if s and not cur then
        cur = { spell = s.spell, from = s.from, to = s.to, x = s.crafts, done = 0 }
        if spell == s.spell and not counted then cur.done, counted = 1, true end
        ns.Log({ k = "step", ph = "start", line = line, spell = s.spell, from = s.from, to = s.to, x = s.crafts,
                 c = math.floor((s.unit or 0) * (s.crafts or 0) + (s.learn or 0) + 0.5) })
    end
    ns.stepNow[line] = cur
    return counted
end
-- a craft the plan asked for: the current step's recipe, its in-between makes, or anything the list makes (bolts, powder)
function ns.OnPlan(spell, line)
    local plan = ns.plan
    local s = plan and plan.line == line and plan.steps[1]
    if not s or s.spell == spell then return true end -- no plan for this profession: nothing to compare with
    local r = ns.RECIPES[spell]
    for _, sb in ipairs(s.subs or {}) do if sb.r == r then return true end end
    for _, it in ipairs(plan.shopping or {}) do if it.spell == spell then return true end end
    return false
end
-- any reagent of any recipe of the profession (an off-plan vendor buy is logged only for those)
local lineMats
function ns.IsLineMat(id, line)
    if not lineMats then
        lineMats = {}
        for _, r in pairs(ns.RECIPES) do
            local m = lineMats[r[1]] or {}
            lineMats[r[1]] = m
            for i = 1, #(r[10] or {}), 2 do m[r[10][i]] = true end
        end
    end
    return lineMats[line] and lineMats[line][id] or false
end
-- an auction purchase goes to the mailbox: count it there at once
-- confirmed purchases queue in order (two quick confirms used to overwrite each other); SUCCEEDED / FAILED take the oldest
local pendingBuys = {}
local function onBought()
    local b = table.remove(pendingBuys, 1)
    if not b then return end
    local id, n = b.id, b.n
    CraftifyCharDB.mail = CraftifyCharDB.mail or { t = time(), items = {} }
    CraftifyCharDB.mail.items[id] = (CraftifyCharDB.mail.items[id] or 0) + n
    -- q: the game's quote for the whole purchase; off: not on the plan's list (the spend entry carries the price per unit)
    local planned = ns.PlanUnit(id)
    ns.Log({ k = "buy", id = id, n = n, src = "ah", q = b.quote, off = (ns.plan and not planned) and 1 or nil })
    -- the gold that left for this purchase, never older purse changes: a failed buy left a stale "before" that took in
    -- everything bought since; capped at 3x the known price
    local fresh, unit = b.at and time() - b.at <= 60, ns.plan and ns.plan.ctx.auctionPrice and ns.plan.ctx.auctionPrice(id)
    -- the quote the game showed for this purchase (COMMODITY_PRICE_UPDATED total) caps it; with no price at all an
    -- unrelated expense in the same second (a deposit) was booked as route spend
    local cap = b.quote or (unit and unit * n * 3)
    local order = ns.OrderBuy and ns.OrderBuy(id, n) -- for a writ order only: never route spend, never a commit or re-plan
    if order then ns.Changed(); return end
    if b.before and b.line and fresh and cap then ns.SpendConfirm(b.line, "ah", cap, id, n, b.before) end
    ns.CommitBuy(id, n) -- this stage's material: keep this route
    if ns.plan then ns.recalcWhy = "bought at the auction"; ns.Recalc() end
end
-- a purchase commits only for the current stage's net need (ns.StageNet > 0); more than that need commits the next
-- chapter too. What it bought is kept in c.bought (the own-stock cap). Order mats and another line's stock never commit.
function ns.CommitBuy(id, n)
    local net = ns.StageNet(id)
    if net <= 0 then return false end
    ns.CommitRoute(nil, (n or 0) > net)
    local sv = ns.CommitLeft() and CraftifyCharDB.route[ns.state.line]
    local c = sv and sv.committed
    if c then c.bought = c.bought or {}; c.bought[id] = (c.bought[id] or 0) + (n or 0) end
    return true
end
ns.PendingBuy = function(id, n, before, line, at) pendingBuys[#pendingBuys + 1] = { id = id, n = n, before = before, line = line, at = at, quote = ns.commodityQuote }; ns.commodityQuote = nil end -- the hook below; the offline test
ns.OnBought = onBought

-- /craftpath log: crafts by colour (skill-ups we got vs what we expected), plan changes, top-up asks
function ns.LogSummary()
    local L = CraftifyDB.log or {}
    local by, plans, buys, routeCh = {}, 0, 0, 0
    for _, e in ipairs(L) do
        if e.k == "craft" and e.colour then
            local b = by[e.colour] or { n = 0, up = 0, exp = 0 }
            b.n, b.up, b.exp = b.n + 1, b.up + ((e.after or 0) > (e.before or 0) and 1 or 0), b.exp + (e.chance or 0) / 100
            by[e.colour] = b
        elseif e.k == "plan" then plans = plans + 1; if e.routeChanged then routeCh = routeCh + 1 end
        elseif e.k == "buy" then buys = buys + 1 end
    end
    local P0 = "|cffffd100Craftify log:|r "
    print(P0 .. string.format(ns.Tr("%d entries. Plan updates %d (recipe changed %d), auction purchases %d."), #L, plans, routeCh, buys))
    for _, c in ipairs({ "orange", "yellow", "green", "grey" }) do
        local b = by[c]
        if b then print(P0 .. string.format(ns.Tr("%s: %d crafts, %d skill-ups (expected %.1f)"), ns.Tr(c), b.n, b.up, b.exp)) end
    end
    print(P0 .. ns.Tr("Full log is saved with the addon's settings (on /reload or logout)."))
end

-- Before 2.1 the folder was "CraftPath": both loaded means two of everything (two auction buttons). An addon
-- cannot delete files, so the old one is switched off for good and you are asked to reload once.
function ns.RetireOld()
    local A = C_AddOns or {}
    local isLoaded, off = A.IsAddOnLoaded or IsAddOnLoaded, A.DisableAddOn or DisableAddOn
    if not (isLoaded and off and isLoaded("CraftPath")) then return end
    pcall(off, "CraftPath"); pcall(off, "CraftPath", UnitName and UnitName("player")) -- all characters, and this one
    if not StaticPopupDialogs then return true end
    StaticPopupDialogs.CRAFTIFY_OLD_COPY = { text = ns.Tr("An old copy of this addon (the CraftPath folder) was also running. It is turned off now. Reload the interface to finish."), button1 = RELOADUI or "Reload UI", button2 = CANCEL,
        OnAccept = function() ReloadUI() end, timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3 }
    C_Timer.After(3, function() StaticPopup_Show("CRAFTIFY_OLD_COPY") end)
    return true
end

-- ---------- events ----------
local ev = CreateFrame("Frame")
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "SKILL_LINES_CHANGED", "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE",
                     "NEW_RECIPE_LEARNED", "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED", "AUCTION_HOUSE_CLOSED",
                     "AUCTION_HOUSE_SHOW", "REPLICATE_ITEM_LIST_UPDATE", "BAG_UPDATE_DELAYED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED",
                     "PLAYERBANKSLOTS_CHANGED", "PLAYER_LOGOUT", "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED","COMMODITY_PURCHASE_SUCCEEDED",
                     "COMMODITY_PURCHASE_FAILED", "COMMODITY_PRICE_UPDATED", "QUEST_TURNED_IN", "LEARNED_SPELL_IN_TAB", "SKILL_LINE_SPECS_RANKS_CHANGED",
                     "MAIL_SEND_INFO_UPDATE", "MAIL_SEND_SUCCESS", "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED",
                     "PLAYER_REGEN_DISABLED" }) do
    pcall(ev.RegisterEvent, ev, e)
end
local pending, pendingSkill, openForce = false, false, false
ev:SetScript("OnEvent", function(...) ns.Try("core event", ns.CoreOnEvent, ...) end) -- errors logged
ns.CoreOnEvent = (function(_, e, a1, a2, a3)
    if e == "ADDON_LOADED" then
        if a1 ~= ADDON then return end
        CraftifyDB = CraftifyDB or {}
        CraftifyDB.scanned = CraftifyDB.scanned or {}
        if CraftifyDB.scanVer ~= 2 then CraftifyDB.scanned = {}; CraftifyDB.scanVer = 2 end -- v1 divided lot prices by the lot size: re-check
        CraftifyCharDB = CraftifyCharDB or {}
        CraftifyCharDB.known = CraftifyCharDB.known or {}
        CraftifyCharDB.targets = CraftifyCharDB.targets or {}
        -- a fresh install stores no mode here; its first plan picks one by the purse (ns.PurseDefault: Fast or
        -- Balanced with a reason), Balanced values until then. Someone who already used it keeps Balanced, the old default.
        if CraftifyDB.routeMode == nil and CraftifyDB.welcomed then CraftifyDB.routeMode = "balanced" end
        ns.ApplyRouteMode(ns.RouteMode()) -- Budget / Balanced / Fast (Prices.lua)
        ns.ChanceBackfill(); ns.chanceAdj = nil -- the skill-up counts from the crafts already logged (once), this account's DB
        CraftifyDB.log = ns.LogTrim(CraftifyDB.log)
        if ns.CompactCollect then ns.CompactCollect() end -- Collect.lua: players keep only what the add-on reads back
        -- keep saved data from growing forever: old auction checks (2 weeks), characters not seen for 90 days
        local now = time()
        for id, s in pairs(CraftifyDB.scanned) do
            if type(s) ~= "table" or now - (s[2] or 0) > 14 * 86400 then CraftifyDB.scanned[id] = nil
            elseif now - (s[2] or 0) > 7 * 86400 then s[4] = nil end -- price levels: a week, the price itself two
        end
        for id, h in pairs(CraftifyDB.priceHist or {}) do -- price history: an item not checked for 2 weeks goes
            if type(h) ~= "table" or not h[#h] or now - (h[#h][2] or 0) > 14 * 86400 then CraftifyDB.priceHist[id] = nil end
        end
        local cut = math.floor(now / 86400) - ns.PRICE_DAYS
        for id, h in pairs(CraftifyDB.priceDay or {}) do -- the chart's days: 35 kept
            for d in pairs(h) do if d < cut then h[d] = nil end end
            if next(h) == nil then CraftifyDB.priceDay[id] = nil end
        end
        for key, c in pairs(CraftifyDB.alts or {}) do if now - (c.t or 0) > 90 * 86400 then CraftifyDB.alts[key] = nil end end
        -- cooldown timers of a character gone that long (or deleted), or that ran out 90 days ago: nobody will cast them
        for key, c in pairs(CraftifyDB.cooldowns or {}) do
            local fresh = false
            for _, e in pairs(type(c) == "table" and c or {}) do if type(e) == "table" and now - (e.t or 0) <= 90 * 86400 then fresh = true end end
            if not fresh or (CraftifyDB.alts and not CraftifyDB.alts[key] and next(CraftifyDB.alts)) then CraftifyDB.cooldowns[key] = nil end
        end
        ns.RetireOld()
        return
    end
    if e == "PLAYER_LOGOUT" then pcall(snapshot); return end
    if (e == "UNIT_SPELLCAST_START" or e == "UNIT_SPELLCAST_SUCCEEDED") and ns.Secret(a1, a2, a3) then return end
    if e == "UNIT_SPELLCAST_START" then if a1 == "player" and ns.RECIPES[a3] then pcall(onCastStart, a2, a3) end; return end
    if e == "UNIT_SPELLCAST_SUCCEEDED" then if a1 == "player" and ns.RECIPES[a3] then pcall(onCraft, a3, a2) end; return end
    if e == "COMMODITY_PURCHASE_SUCCEEDED" then pcall(onBought); return end
    if e == "COMMODITY_PURCHASE_FAILED" then table.remove(pendingBuys, 1); return end
    if e == "COMMODITY_PRICE_UPDATED" then ns.commodityQuote = type(a2) == "number" and not ns.Secret(a2) and a2 > 0 and a2 or nil; return end -- unitPrice, totalPrice
    if e == "MAIL_SEND_INFO_UPDATE" then pcall(ns.MailDraft); return end
    if e == "MAIL_SEND_SUCCESS" then pcall(ns.MailSent); return end
    if e == "BAG_UPDATE_DELAYED" or e == "BANKFRAME_OPENED" or e == "BANKFRAME_CLOSED" or e == "PLAYERBANKSLOTS_CHANGED" then
        if e == "BANKFRAME_OPENED" then ns.bankOpen = true elseif e == "BANKFRAME_CLOSED" then ns.bankOpen = nil end
        if ns.bankOpen then pcall(ns.BankSnap) end -- the open bank is counted as it changes
        snapSoon(); return
    end
    if e == "REPLICATE_ITEM_LIST_UPDATE" then if ns.auctionatorScanning then scanArrived() end; return end
    if e == "COMMODITY_SEARCH_RESULTS_UPDATED" then pcall(readResults, a1); return end
    if e == "ITEM_SEARCH_RESULTS_UPDATED" then
        local id = type(a1) == "table" and a1.itemID
        if id then pcall(readResults, id) end
        return
    end
    if e:find("^AUCTION_HOUSE_BROWSE") or e == "PLAYER_REGEN_DISABLED" then ns.SweepEvent(e); return end
    if e == "AUCTION_HOUSE_CLOSED" then ns.SweepEvent(e); queue = {}; if busy then finish() end; return end
    if (e == "TRADE_SKILL_SHOW" or e == "AUCTION_HOUSE_SHOW") and not ns.externalFresh and ns.ExternalSource() then
        ns.externalFresh = true; ns.PricesChanged()
    end
    if e == "AUCTION_HOUSE_SHOW" then return end -- the profession window isn't open: nothing to read
    if InCombatLockdown() and e ~= "PLAYER_LOGIN" then return end -- a /reload mid-fight must still set the hooks up
    if e == "PLAYER_LOGIN" then
        if ns.ApplyTrainerGone then ns.Try("trainer gone", ns.ApplyTrainerGone) end -- before the first plan
        snapSoon() -- this character's materials, for your other characters' Shopping lists
        if C_AuctionHouse and C_AuctionHouse.ConfirmCommoditiesPurchase then -- what you buy lands in the mailbox
            pcall(hooksecurefunc, C_AuctionHouse, "ConfirmCommoditiesPurchase", function(id, n) ns.Try("hook confirm", function()
                if id and n then ns.PendingBuy(id, n, GetMoney(), ns.RouteNeed and ns.RouteNeed(id) > 0 and ns.state.line or nil, time()) end
            end) end)
        end
        if BuyMerchantItem then -- a vendor: only route materials and recipes count (not food or arrows)
            pcall(hooksecurefunc, "BuyMerchantItem", function(index, qty) ns.Try("hook merchant", function()
                local id = GetMerchantItemID and safe(GetMerchantItemID, index)
                local info = C_MerchantFrame and C_MerchantFrame.GetItemInfo and safe(C_MerchantFrame.GetItemInfo, index)
                local price, stack = info and info.price, info and info.stackCount
                if not price and GetMerchantItemInfo then local _, _, p, q = safe(GetMerchantItemInfo, index); price, stack = p, q end
                local line = ns.state.line
                local wanted = id and line and ((ns.RouteNeed and ns.RouteNeed(id) > 0) or (ns.PatternsToLearn and ns.PatternsToLearn()[id]) or ns.RecipeItemOf and ns.RecipeItemOf(id) == line)
                local n = qty or stack or 1
                if id and line and not (ns.OrderBuy and ns.OrderBuy(id, 0)) then ns.CommitBuy(id, n) end -- a writ order's buy never commits
                if wanted and price then ns.SpendConfirm(line, (ns.RecipeItemOf and ns.RecipeItemOf(id) == line) and "recipe" or "vendor", math.floor(price * n / math.max(1, stack or 1) + 0.5), id, n) end -- booked once the gold left
                -- off-plan: a material of this profession the list doesn't ask for; food or arrows aren't logged
                if id and line and price and not wanted and ns.IsLineMat(id, line) then
                    ns.Log({ k = "buy", id = id, n = n, src = "vendor", c = math.floor(price * n / math.max(1, stack or 1) + 0.5), off = 1, line = line })
                end
            end) end)
        end
        if BuyTrainerService then -- a trainer fee for the profession you're leveling
            pcall(hooksecurefunc, "BuyTrainerService", function(index) ns.Try("hook trainer", function()
                local cost = GetTrainerServiceCost and safe(GetTrainerServiceCost, index)
                local line = ns.state.line
                local skillName = GetTrainerServiceSkillLine and safe(GetTrainerServiceSkillLine, index)
                if line and cost and (not skillName or skillName == ns.LineClientName(line) or skillName == ns.LINE_NAMES[line]) then ns.SpendConfirm(line, "trainer", cost) end
            end) end)
        end
        if C_AuctionHouse and C_AuctionHouse.ReplicateItems then pcall(hooksecurefunc, C_AuctionHouse, "ReplicateItems", ns.Guard("hook scan", scanStarted)) end
        -- Auctionator stored new prices (its scan, a search, a shopping list): pull them in, no /reload; once per burst
        local api = Auctionator and Auctionator.API and Auctionator.API.v1
        if api and api.RegisterForDBUpdate then
            local due = false
            pcall(api.RegisterForDBUpdate, "Craftify", function()
                if due then return end
                due = true
                C_Timer.After(3, function() due = false; ns.Try("auctionator update", ns.PullAuctionator) end)
            end)
        end
        -- Auctionator's prices fresh from the start: before, the first auction or profession window flushed every cost and
        -- threw away the overview planned after login (that window then planned it all again)
        if not ns.externalFresh and ns.ExternalSource() then ns.externalFresh = true; ns.PricesChanged() end
        if CraftifyCharDB.lastLine == ns.FISHING then CraftifyCharDB.lastLine = nil end -- saved by an older version
        if CraftifyCharDB.lastLine then pcall(ns.Select, CraftifyCharDB.lastLine) end
    elseif e == "SKILL_LINES_CHANGED" or e == "QUEST_TURNED_IN" or e == "LEARNED_SPELL_IN_TAB" or e == "SKILL_LINE_SPECS_RANKS_CHANGED" then
        -- a skill point, or a new rank (a trainer, or a rank quest like Clamlette Surprise: the cap can update a moment
        -- after the event, so look again a second later
        local function check()
            local line = ns.state.line
            if line and line ~= ns.FISHING then -- only when the profession you're looking at moved (not mining, weapons…)
                local sk, mx = ns.Skill(line)
                if sk ~= ns.state.skill or mx ~= ns.state.max then
                    if mx ~= ns.state.max then ns.Log({ k = "rank", line = line, from = ns.state.max, to = mx, skill = sk, via = e }) end
                    ns.questCache = nil; ns.ReplanSoon("skill " .. sk .. "/" .. mx)
                end
            end
        end
        check()
        if e ~= "SKILL_LINES_CHANGED" then C_Timer.After(1.5, check) end
    elseif e == "NEW_RECIPE_LEARNED" and a1 and ns.RECIPES[a1] then -- learned at the trainer (the profession window is shut)
        CraftifyCharDB.known[a1] = true; lastRead = nil
        if ns.state.line then ns.recalcWhy = "learned a recipe"; ns.Try("recalc", ns.Recalc) end
    else -- the recipe list comes in bursts while the window fills
        openForce = openForce or e == "TRADE_SKILL_SHOW"
        if pending then return end
        pending = true
        C_Timer.After(0.4, function()
            local force = openForce
            pending, openForce = false, false
            if not InCombatLockdown() then ns.Try("readOpen", readOpen, force) end
        end)
    end
end)
