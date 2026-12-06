-- Craftify cooldown crafts (transmutes, Mooncloth, the Salt Shaker): an optional "unlock a cooldown" group at the end of the
-- quest page, ready times for every character (account-wide, CraftPathDB.cooldowns), one gentle chat line when one is
-- ready, and what one use is worth at today's prices. It never changes the route (Plan.lua skips cooldown recipes).
-- Facts: the recipes Fixes.lua flags `cooldown` (world DB / Forever). The lengths below are fallbacks only: the client's own
-- cooldown (recipe, spell or item) wins whenever it reports one. "?" = to confirm in game.
local _, ns = ...
local safe = ns.safe

local DAY = 86400
local CD_LEN = {
    [17187] = 2 * DAY,                -- Transmute: Arcanite, 2 days (classic)
    [11479] = 3600, [11480] = 3600,   -- Iron to Gold: 1 hour on Forever (Fixes.lua); Mithril to Truesilver ? assumed the same
    [17559] = DAY, [17560] = DAY, [17561] = DAY, [17562] = DAY, -- elemental transmutes: 1 day ?
    [17563] = DAY, [17564] = DAY, [17565] = DAY, [17566] = DAY,
    [25146] = DAY,                    -- Transmute: Elemental Fire, 1 day ?
    [18560] = 4 * DAY,                -- Mooncloth, 4 days (classic)
    [19566] = 3 * DAY,                -- Salt Shaker, 3 days (classic) ?
    -- 22430 Refined Scale of Onyxia: flagged by the world DB, length unknown - only the client's value is used
}
-- an item use with a cooldown, in the RECIPES layout: Salt Shaker (15846, made by engineers) turns Deeprock Salt into
-- Refined Deeprock Salt; needs Leatherworking 250 (classic). The use spell 19566 ? (the item's own cooldown is read too)
local ITEM_CDS = { [19566] = { 165, 15409, 1, 250, 250, 250, 250, "item", 15846, { 8150, 1 }, item = 15846 } }
local EXTRA_NEEDS = { [18560] = "a moonwell" } -- classic: Mooncloth is made at a moonwell ?
ns.COOLDOWN_LEN, ns.COOLDOWN_ITEMS = CD_LEN, ITEM_CDS

local all -- spell -> recipe row, built once (Fixes.lua has run: toc order)
local function cooldownRecipes()
    if not all then
        all = {}
        for spell, r in pairs(ns.RECIPES or {}) do if r.cooldown and (r[2] or 0) > 0 then all[spell] = r end end -- 818 (campfire): no product
        for spell, r in pairs(ITEM_CDS) do all[spell] = r end
    end
    return all
end
ns.CooldownRecipes = cooldownRecipes

local function charKey() return (safe(UnitName, "player") or "?") .. "-" .. (safe(GetRealmName) or "?") end
local function db()
    CraftPathDB.cooldowns = CraftPathDB.cooldowns or {}
    local k = charKey()
    local me = CraftPathDB.cooldowns[k] or {}
    CraftPathDB.cooldowns[k] = me
    me.name = safe(UnitName, "player") or me.name
    return me
end
local function money(c)
    local neg = (c or 0) < 0
    c = math.floor(math.abs(c or 0) + 0.5)
    local ok, s = pcall(GetCoinTextureString, c, 12)
    return (neg and "-" or "") .. (ok and s or ns.Money(c))
end
local function itemName(id) return ns.ClientItemName and ns.ClientItemName(id) or tostring(id) end
local function recipeName(spell, r) return (not r.item and ns.SpellName and ns.SpellName(spell)) or itemName(r.item or r[2]) end
function ns.CooldownLeftText(sec) -- "1d 4h", "3h 20m", "12m"
    sec = math.max(0, math.floor(sec))
    if sec >= DAY then return string.format(ns.Tr("%dd %dh"), math.floor(sec / DAY), math.floor(sec % DAY / 3600)) end
    if sec >= 3600 then return string.format(ns.Tr("%dh %dm"), math.floor(sec / 3600), math.floor(sec % 3600 / 60)) end
    return string.format(ns.Tr("%dm"), math.max(1, math.ceil(sec / 60)))
end

-- ---------- value: the product at the auction, the reagents, profit per use and per week, what to do with it ----------
local function usedOnAccount(id) -- the route on screen or another profession planned this session buys it
    for _, p in pairs(ns.planOf or {}) do for _, it in ipairs(p.shopping or {}) do if it.id == id then return true end end end
    for _, it in ipairs(ns.plan and ns.plan.shopping or {}) do if it.id == id then return true end end
    return false
end
function ns.CooldownValue(spell, ctx)
    local r = cooldownRecipes()[spell]
    if not r then return nil end
    ctx = ctx or (ns.plan and ns.plan.ctx) or ns.Ctx(true)
    local ah = ctx.auctionPrice and ctx.auctionPrice(r[2]) or nil
    local cost = 0
    for k = 1, #(r[10] or {}), 2 do
        local p = ctx.buy(r[10][k])
        if not p then cost = nil; break end
        cost = cost + p * r[10][k + 1]
    end
    local profit = ah and cost and math.floor(ah * (1 - ns.CUT) * (r[3] or 1) - cost + 0.5) or nil
    local len = CD_LEN[spell]
    -- shortcut: at most one use a day counts (a 1-hour transmute isn't cast 168 times a week), upgrade with play-time data
    local week = profit and len and profit * math.min(7, math.floor(7 * DAY / len)) or nil
    local sold = ns.ITEMS and ns.ITEMS[r[2]] and ns.ITEMS[r[2]][4] or 0
    local advice = usedOnAccount(r[2]) and "keep" or (profit and profit > 0 and sold >= 1) and "sell" or "guild"
    return { ah = ah, cost = cost, profit = profit, week = week, advice = advice, len = len }
end
local ADVICE = { sell = "sell at the AH", keep = "keep: your route uses it", guild = "offer it to your guild" }

-- ---------- 1. quest: an optional group at the end, never above the route's work (Quest.lua: q.cooldowns) ----------
-- the cooldown recipes of this profession your skill now reaches and you don't know: learnable ones first, best profit
function ns.CooldownUnlocks(line, skill, known, ctx, have, max)
    known, have = known or {}, have or ns.Have
    local out = {}
    for spell, r in pairs(cooldownRecipes()) do
        local owned = r.item and (have(r.item) or 0) > 0
        if r[1] == line and skill >= r[4] and not known[spell] and not owned then
            local cost
            if r.item then cost = ctx.buy(r.item) else cost = ns.LearnCost(spell, r, ctx) end
            if cost == 0 and not r.item then cost = nil end -- "known" by the planner's eyes only: not an unlock
            local v = ns.CooldownValue(spell, ctx)
            out[#out + 1] = { kind = "cooldown", spell = spell, cost = cost, profit = v and v.profit, value = v }
        end
    end
    table.sort(out, function(a, b)
        if (a.cost ~= nil) ~= (b.cost ~= nil) then return a.cost ~= nil end
        if (a.profit or -math.huge) ~= (b.profit or -math.huge) then return (a.profit or -math.huge) > (b.profit or -math.huge) end
        return a.spell < b.spell
    end)
    while #out > (max or 3) do table.remove(out) end
    return out
end
local function whereOf(spell, r, ctx)
    local id = r.item or (r[8] == "i" and r[9])
    if id then
        local price, npc = ns.Vendor(id, ns.Faction())
        local p = npc and ns.NPC_PLACES and ns.NPC_PLACES[npc]
        if p then return p[1] .. ", " .. (ns.ZoneName and ns.ZoneName(p[2]) or p[2]) end
        if price then return ns.Tr("a vendor") end
        if ctx.auctionPrice and ctx.auctionPrice(id) then return ns.Tr("the auction") end
        return string.format(ns.Tr("%s (see Rare recipes)"), itemName(id))
    end
    if r[8] == "t" then
        local t = ns.NearestTrainers and ns.NearestTrainers(r[1], r[4], 1, spell)[1]
        return t and (t[1] .. ", " .. (ns.ZoneName and ns.ZoneName(t[3]) or t[3])) or ns.Tr("your profession trainer")
    end
    return ns.Tr("source to confirm in game")
end
function ns.CooldownUnlockText(o, ctx)
    local r = cooldownRecipes()[o.spell]
    ctx = ctx or (ns.plan and ns.plan.ctx) or ns.Ctx(true)
    local fmt = r.item and "Unlock a cooldown: get %s from %s (%s) — ~%s per use at today's AH prices"
        or "Unlock a cooldown: learn %s from %s (%s) — ~%s per use at today's AH prices"
    local head = string.format(ns.Tr(fmt), recipeName(o.spell, r), whereOf(o.spell, r, ctx), o.cost and money(o.cost) or "?", o.profit and money(o.profit) or "?")
    local needs = {}
    if r.item then needs[1] = itemName(r.item) end
    for _, t in ipairs(not r.item and ns.ToolItems and ns.ToolItems(o.spell) or {}) do needs[#needs + 1] = itemName(t) end
    if EXTRA_NEEDS[o.spell] then needs[#needs + 1] = ns.Tr(EXTRA_NEEDS[o.spell]) end
    for k = 1, #(r[10] or {}), 2 do needs[#needs + 1] = itemName(r[10][k]) .. " ×" .. r[10][k + 1] end
    local len = CD_LEN[o.spell]
    return head, ns.Tr("Needs: ") .. table.concat(needs, ", ") .. (len and ("  ·  " .. string.format(ns.Tr("cooldown %s"), ns.CooldownLeftText(len))) or "")
end
function ns.CooldownQuestRows(out, q) -- UI.lua: after the objectives, before "next quest"
    if not (q and q.cooldowns and q.cooldowns[1]) then return end
    out[#out + 1] = { kind = "head", text = "Optional: unlock a cooldown", tipTitle = "Unlock a cooldown",
        tipText = "Crafts with a cooldown earn every few days. Optional: they don't change the route." }
    for _, o in ipairs(q.cooldowns) do
        local a, b = ns.CooldownUnlockText(o)
        out[#out + 1] = { kind = "hint", h = 58, text = a .. "\n|cffa8977a" .. b .. "|r" }
    end
end

-- ---------- 2. timers: read the client's cooldown, store the expiry (time()), say "ready" once ----------
local function remaining(spell, r) -- seconds left; nil when the client can't tell
    if r.item then
        local gc = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
        local start, dur = 0, 0
        if gc then start, dur = safe(gc, r.item) else return nil end
        return math.max(0, (start or 0) + (dur or 0) - (safe(GetTime) or 0))
    end
    if C_TradeSkillUI and C_TradeSkillUI.GetRecipeCooldown then
        local cd = safe(C_TradeSkillUI.GetRecipeCooldown, spell)
        if type(cd) == "number" then return math.max(0, cd) end
    end
    local start, dur
    if C_Spell and C_Spell.GetSpellCooldown then
        local info = safe(C_Spell.GetSpellCooldown, spell)
        if type(info) == "table" then start, dur = info.startTime, info.duration end
    elseif GetSpellCooldown then start, dur = safe(GetSpellCooldown, spell) end
    if not start or ns.Secret(start, dur) then return nil end -- secret in combat (Forever): the stored timer stays
    if (dur or 0) <= 1.5 then return 0 end -- the global cooldown is not a craft cooldown
    return math.max(0, start + dur - (safe(GetTime) or 0))
end
ns.CooldownRemaining = remaining
function ns.CooldownStore(spell, left, char) -- left: seconds; a ready one is stored as already said (no message for it)
    local me = char or db()
    local t = time() + math.floor(left + 0.5)
    local old = me[spell]
    me[spell] = { t = t, said = (left <= 0) or (type(old) == "table" and old.t == t and old.said) or nil }
end
local function knowsIt(spell, r)
    if r.item then return (ns.Have(r.item) or 0) > 0 and (ns.Skill and ns.Skill(r[1]) or 0) >= r[4] end
    return CraftPathCharDB and CraftPathCharDB.known and CraftPathCharDB.known[spell]
end
function ns.CooldownScan(justCast) -- the profession window opened (all you know) or a cooldown craft was cast
    for spell, r in pairs(cooldownRecipes()) do
        if (not justCast or spell == justCast) and (spell == justCast or knowsIt(spell, r)) then
            local left = remaining(spell, r)
            if justCast and (not left or left <= 0) then left = CD_LEN[spell] end -- the client didn't report it yet: the known length
            if left then ns.CooldownStore(spell, left) end
        end
    end
end
-- the cooldowns of every character, soonest first: { char, name, spell, left }
function ns.CooldownList()
    local out, now = {}, time()
    for key, c in pairs(CraftPathDB and CraftPathDB.cooldowns or {}) do
        for spell, e in pairs(c) do
            if type(spell) == "number" and type(e) == "table" and cooldownRecipes()[spell] then
                out[#out + 1] = { char = key, name = c.name or key:match("^[^-]+") or key, spell = spell, left = math.max(0, e.t - now), e = e }
            end
        end
    end
    table.sort(out, function(a, b) if a.left ~= b.left then return a.left < b.left end if a.spell ~= b.spell then return a.spell < b.spell end return a.char < b.char end)
    return out
end
function ns.CooldownLine(max) -- "Mooncloth ready (Main) · Arcanite Bar in 1d 4h (Alt)"
    local bits, list = {}, ns.CooldownList()
    max = max or 4
    for i = 1, math.min(max, #list) do
        local c = list[i]
        local name = itemName(cooldownRecipes()[c.spell][2])
        bits[i] = c.left <= 0 and string.format(ns.Tr("%s ready (%s)"), name, c.name) or string.format(ns.Tr("%s in %s (%s)"), name, ns.CooldownLeftText(c.left), c.name)
    end
    if #list > max then bits[#bits + 1] = "+" .. (#list - max) end
    return bits[1] and table.concat(bits, "  ·  ") or nil
end
function ns.CooldownTick() -- every minute: what became ready, one chat line (never a channel, never the guild)
    local ready = {}
    for _, c in ipairs(ns.CooldownList()) do
        if c.left <= 0 and not c.e.said then
            c.e.said = true
            ready[#ready + 1] = itemName(cooldownRecipes()[c.spell][2]) .. " (" .. c.name .. ")"
        end
    end
    if ready[1] and CraftPathDB.cdRemind ~= false then print(ns.CHAT .. string.format(ns.Tr("cooldown ready: %s"), table.concat(ready, ", "))) end
    return ready
end

-- ---------- the overview: a compact line, the values in its tooltip ----------
function ns.CooldownOverview(out)
    local line = CraftPathDB and CraftPathDB.cooldowns and ns.CooldownLine()
    if not line then return end
    local ctx = (ns.plan and ns.plan.ctx) or ns.Ctx(true)
    local tips, seen = { ns.Tr("Ready times of every character (read when the profession window opens or after a craft). One use at today's prices:") }, {}
    for _, c in ipairs(ns.CooldownList()) do
        if not seen[c.spell] then
            seen[c.spell] = true
            local v = ns.CooldownValue(c.spell, ctx)
            local r = cooldownRecipes()[c.spell]
            tips[#tips + 1] = string.format(ns.Tr("%s: AH %s, reagents %s, %s per use, %s a week — %s"), itemName(r[2]),
                v.ah and money(v.ah) or "?", v.cost and money(v.cost) or "?", v.profit and money(v.profit) or "?", v.week and money(v.week) or "?", ns.Tr(ADVICE[v.advice]))
        end
    end
    out[#out + 1] = { kind = "head", text = "Cooldowns", tipTitle = "Cooldowns", tipText = table.concat(tips, "\n") }
    out[#out + 1] = { kind = "hint", text = line }
end

-- ---------- 3. mastered: the target reached (Alchemy 300/300) - the cooldowns become the Quest tab and the tracker ----------
local makerOf = {} -- tool item -> the recipe of its line that makes it (Philosopher's Stone 9149: 11459), false = none
local function maker(id, line)
    if makerOf[id] == nil then
        makerOf[id] = false
        for spell, r in pairs(ns.RECIPES or {}) do if r[2] == id and r[1] == line and not r.cooldown then makerOf[id] = spell; break end end
    end
    return makerOf[id] or nil
end
-- nil while the route still has work; me (tests): { skill, max, known, have }
function ns.Mastered(me)
    local plan, st = ns.plan, ns.state or {}
    if not plan or plan.line == ns.FISHING then return nil end
    me = me or {}
    local skill = me.skill or st.skill or 0
    if skill <= 0 or skill < (plan.to or math.huge) then return nil end
    local known, have = me.known or (CraftPathCharDB and CraftPathCharDB.known) or {}, me.have or ns.Have
    local ctx = plan.ctx or ns.Ctx(true)
    local m = { line = plan.line, skill = skill, max = me.max or st.max or skill, known = known, ctx = ctx, tools = {}, timers = {},
                unlocks = ns.CooldownUnlocks(plan.line, skill, known, ctx, have, 6) }
    local seen = {}
    local function needTools(spell) -- what the craft needs and you don't carry (transmutes: the Philosopher's Stone)
        for _, t in ipairs(not cooldownRecipes()[spell].item and ns.ToolItems and ns.ToolItems(spell) or {}) do
            if not seen[t] and (have(t) or 0) <= 0 then seen[t] = true; m.tools[#m.tools + 1] = { id = t, spell = maker(t, plan.line) } end
        end
    end
    local mine = CraftPathDB and CraftPathDB.cooldowns and CraftPathDB.cooldowns[charKey()] or {}
    for spell, r in pairs(cooldownRecipes()) do
        local knows = r.item and (have(r.item) or 0) > 0 and skill >= r[4] or (not r.item and known[spell])
        if r[1] == plan.line and knows then
            local e = mine[spell]
            m.timers[#m.timers + 1] = { spell = spell, left = type(e) == "table" and math.max(0, e.t - time()) or nil }
            needTools(spell)
        end
    end
    table.sort(m.timers, function(a, b) return a.spell < b.spell end)
    for _, o in ipairs(m.unlocks) do needTools(o.spell) end
    return m
end
local function timerText(t)
    local nm = recipeName(t.spell, cooldownRecipes()[t.spell])
    if not t.left then return string.format(ns.Tr("%s: timer not read yet (open the profession window)"), nm) end
    if t.left <= 0 then return "|cff7fd17f" .. string.format(ns.Tr("%s: ready"), nm) .. "|r" end
    return string.format(ns.Tr("%s: ready in %s"), nm, ns.CooldownLeftText(t.left))
end
local function toolText(t, m)
    local r = t.spell and ns.RECIPES[t.spell]
    local head = string.format(ns.Tr("%s: these crafts need it (it stays in your bags)"), itemName(t.id))
    if not r then return head, string.format(ns.Tr("Get it from: %s"), whereOf(nil, { item = t.id }, m.ctx)) end
    local reag, cost = {}, 0
    for k = 1, #(r[10] or {}), 2 do
        reag[#reag + 1] = itemName(r[10][k]) .. " ×" .. r[10][k + 1]
        local p = m.ctx.buy(r[10][k]); cost = cost and p and cost + p * r[10][k + 1] or nil
    end
    local mats = table.concat(reag, ", ") .. " (~" .. (cost and money(cost) or "?") .. ")"
    if m.known[t.spell] then return head, string.format(ns.Tr("Craft it: %s"), mats) end
    local learn = ns.LearnCost(t.spell, r, m.ctx)
    return head, string.format(ns.Tr("Learn %s from %s (%s), then craft it at skill %d: %s"), r[8] == "i" and itemName(r[9]) or recipeName(t.spell, r),
        whereOf(t.spell, r, m.ctx), learn and learn > 0 and money(learn) or "?", r[4], mats)
end
function ns.MasteredRows(out, m) -- UI.lua, Quest tab: the route is done
    out[#out + 1] = { kind = "head", text = "Profession mastered", tipTitle = "Profession mastered",
        tipText = "The route is done. Crafts with a cooldown keep earning: learn them once, then craft each time the timer is ready." }
    out[#out + 1] = { kind = "hint", text = string.format(ns.Tr("Skill %d/%d: the goal is reached. What's left: cooldown crafts."), m.skill, m.max) }
    for _, t in ipairs(m.tools) do local a, b = toolText(t, m); out[#out + 1] = { kind = "hint", h = 58, text = a .. "\n|cffa8977a" .. b .. "|r" } end
    ns.CooldownQuestRows(out, { cooldowns = m.unlocks })
    if m.timers[1] then
        out[#out + 1] = { kind = "head", text = "Cooldown timers" }
        for _, t in ipairs(m.timers) do out[#out + 1] = { kind = "hint", text = timerText(t) } end
    end
    local earn = ns.EarnRows and ns.EarnRows(out, m) -- the best vendor arbitrage as steps (Profit.lua)
    if not (m.unlocks[1] or m.timers[1] or earn) then out[#out + 1] = { kind = "empty", text = "No cooldown craft for this profession: nothing left to do." } end
end
function ns.MasteredTrackerLines(m) -- UI.lua, the tracker: timers, then what to get, at most 6 lines
    local lines = {}
    for _, t in ipairs(m.timers) do lines[#lines + 1] = timerText(t) end
    for _, t in ipairs(m.tools) do lines[#lines + 1] = "- " .. string.format(ns.Tr("Get %s first (the cooldown crafts need it)"), itemName(t.id)) end
    for _, o in ipairs(m.unlocks) do
        local r = cooldownRecipes()[o.spell]
        lines[#lines + 1] = "- " .. string.format(ns.Tr(r.item and "Get %s: %s" or "Learn %s: %s"), recipeName(o.spell, r), whereOf(o.spell, r, m.ctx))
    end
    if ns.EarnTrackerLines then ns.EarnTrackerLines(lines, m) end -- Profit.lua
    while #lines > 6 do table.remove(lines) end
    return lines
end

-- ---------- events ----------
local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "TRADE_SKILL_SHOW", "UNIT_SPELLCAST_SUCCEEDED", "BAG_UPDATE_COOLDOWN" }) do ev:RegisterEvent(e) end
ev:SetScript("OnEvent", function(_, e, unit, _, spell)
    if not CraftPathDB then return end
    if e == "UNIT_SPELLCAST_SUCCEEDED" then
        if ns.Secret(unit, spell) then return end
        if unit == "player" and cooldownRecipes()[spell] then C_Timer.After(1, function() ns.Try("cooldowns", ns.CooldownScan, spell) end) end
    elseif e == "TRADE_SKILL_SHOW" then
        C_Timer.After(1.5, function() ns.Try("cooldowns", ns.CooldownScan) end) -- after Core.lua has read the known recipes
    elseif e == "BAG_UPDATE_COOLDOWN" then
        for spell, r in pairs(ITEM_CDS) do if knowsIt(spell, r) then local left = remaining(spell, r); if left and left > 0 then ns.CooldownStore(spell, left) end end end
    elseif e == "PLAYER_LOGIN" then
        ns.Try("cooldowns", ns.CooldownTick) -- what got ready while you were away: one line
        C_Timer.NewTicker(60, function() ns.Try("cooldowns", ns.CooldownTick) end)
    end
end)
