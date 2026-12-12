-- Craftify. Copyright (c) 2026 Favoritchannel. License: GPL-2.0-or-later (see LICENSE and NOTICE).
-- Craftify achievements: badges for what you already do with Craftify, on every character of the account.
-- Information only: nothing is automated. A badge goes to chat only when you click Share; a fresh unlock may go to the
-- guild under the Announce settings (Announce.lua), never a retroactive one. Facts come from data the addon keeps anyway:
-- profession skills per character (read on login and skill events), the journey ledger, the route log, stage summaries,
-- crafts (the craft log entries), writ orders and zone changes. No OnUpdate: everything moves on events.
-- Storage: CraftifyDB.ach = { [id] = { t = unlock time, char = "Name-Realm" }, prog = { chars, crafts, flags, ... } }.
local _, ns = ...
local safe = ns.safe

local TANARIS = ns.ZONE_MAP and ns.ZONE_MAP.Tanaris or 1446
local PRIMARY = { [171] = true, [164] = true, [333] = true, [202] = true, [165] = true, [197] = true } -- Family Business: not cooking / first aid (everyone has them)
local function charKey() return (safe(UnitName, "player") or "?") .. "-" .. (safe(GetRealmName) or "?") end
local function DB()
    if type(CraftifyDB.ach) ~= "table" then CraftifyDB.ach = {} end
    local a = CraftifyDB.ach
    if type(a.prog) ~= "table" then a.prog = {} end
    local p = a.prog
    p.chars = p.chars or {}; p.flags = p.flags or {}
    return a, p
end

-- ---------- the list ----------
local I, ROMAN = "Interface\\Icons\\", { "I", "II", "III" }
local L, byId = {}, {}
ns.ACH = L
local function add(d) d.icon = I .. d.icon; L[#L + 1] = d; byId[d.id] = d end
add({ id = "journeyman", icon = "INV_Misc_Book_11", name = "Journeyman", desc = "Bring a profession to 150.", goal = 150, val = function(g) return g.top end })
local MASTER = {
    [171] = { "Master Alchemist", "Trade_Alchemy", "Reach 300 in Alchemy." }, [164] = { "Master Blacksmith", "Trade_BlackSmithing", "Reach 300 in Blacksmithing." },
    [333] = { "Master Enchanter", "Trade_Engraving", "Reach 300 in Enchanting." }, [202] = { "Master Engineer", "Trade_Engineering", "Reach 300 in Engineering." },
    [165] = { "Master Leatherworker", "Trade_LeatherWorking", "Reach 300 in Leatherworking." }, [197] = { "Master Tailor", "Trade_Tailoring", "Reach 300 in Tailoring." },
    [185] = { "Master Chef", "INV_Misc_Food_15", "Reach 300 in Cooking." }, [129] = { "Master Medic", "Spell_Holy_SealOfSacrifice", "Reach 300 in First Aid." },
    [186] = { "Master Miner", "Trade_Mining", "Reach 300 in Mining." },
}
for _, line in ipairs(ns.LINES) do
    local m = MASTER[line]
    add({ id = "master" .. line, icon = m[2], name = m[1], desc = m[3], goal = 300, unit = "chars",
          val = function(g) return g.best[line] or 0 end, detail = function(g) return g.n300[line] end })
end
add({ id = "jack", icon = "INV_Misc_Gear_01", name = "Jack of All Trades", desc = "Reach 300 in all 8 professions across your characters.", goal = 8, val = function(g) return g.jack end })
for i, n in ipairs({ 2, 3, 5 }) do
    add({ id = "family" .. i, icon = "Spell_Holy_PrayerOfHealing", name = "Family Business", tier = ROMAN[i], desc = "The same profession on %d characters.", goal = n, unit = "chars", val = function(g) return g.maxHave end })
end
add({ id = "dynasty", icon = "INV_Misc_Head_Dragon_01", name = "Dynasty", desc = "Skill 300 on %d characters.", goal = 5, unit = "chars", val = function(g) return g.dyn end })
add({ id = "nocopper", icon = "INV_Misc_Coin_01", name = "Not a Copper Wasted", desc = "Reach 300 spending no more than the plan's estimate.", goal = 1, flag = true })
for i, n in ipairs({ 10, 50, 100 }) do
    add({ id = "penny" .. i, icon = "INV_Misc_Coin_05", name = "Penny Pincher", tier = ROMAN[i], desc = "Save %dg against the plain plan.", goal = n, unit = "saved", val = function(g) return math.floor(g.saved / 10000) end })
end
for i, n in ipairs({ 1000, 2000, 3000 }) do
    add({ id = "wholesale" .. i, icon = "INV_Misc_Bag_10", name = "Wholesaler", tier = ROMAN[i], desc = "Spend %dg on route materials, recipes and training.", goal = n, unit = "gold", val = function(g) return math.floor(g.spent / 10000) end })
end
add({ id = "nodetour", icon = "Ability_Rogue_Sprint", name = "No Detours", desc = "Finish a stage without leaving the zone.", goal = 1, flag = true })
add({ id = "onetrip", icon = "INV_Misc_Map_01", name = "One Trip", desc = "Finish a stage with one trip to Tanaris, buying there.", goal = 1, flag = true })
add({ id = "bythebook", icon = "INV_Misc_Book_09", name = "By the Book", desc = "Finish a stage without a single route change.", goal = 1, flag = true })
for i, n in ipairs({ 1000, 5000, 10000 }) do
    add({ id = "hammer" .. i, icon = "INV_Hammer_01", name = "Thousand Hammer Blows", tier = ROMAN[i], desc = "Craft %d profession recipes.", goal = n, unit = "crafts", val = function(g) return g.crafts end })
end
add({ id = "lucky", icon = "Spell_Nature_Lightning", name = "Lucky Streak", desc = "Get 5 skill-ups in a row from green recipes.", goal = 5, val = function(g) return g.streak end })
add({ id = "angler", icon = "Trade_Fishing", name = "Angler", desc = "Reach 300 in Fishing.", goal = 300, val = function(g) return g.best[ns.FISHING] or 0 end })
add({ id = "contractor", icon = "INV_Scroll_03", name = "Contractor", desc = "Complete %d supply orders (writs).", goal = 10, unit = "orders", val = function(g) return g.orders end })
add({ id = "midnight", icon = "Spell_Shadow_Twilight", name = "Midnight Anvil", desc = "Craft something between midnight and 1 a.m. server time.", goal = 1, flag = true, secret = true })
add({ id = "bookworm", icon = "INV_Misc_Book_07", name = "Bookworm", desc = "Know %d recipes on one character.", goal = 100, val = function(g) return g.maxKnown end, secret = true })
-- a nod to the Russian "300" rhyme; the text stays clean, players who know it get it
add({ id = "tractor", icon = "Ability_Mount_MechaStrider", name = "Tractor Driver", desc = "Know %d recipes on one character. You know the rest.", goal = 300, val = function(g) return g.maxKnown end, secret = true })
add({ id = "bigticket", icon = "INV_Misc_Coin_04", name = "Big Ticket", desc = "Spend 50g on the route in a single purchase.", goal = 1, flag = true, secret = true })

-- ---------- facts across the account ----------
function ns.AchAggregate()
    local _, p = DB()
    local g = { best = {}, n300 = {}, nHave = {}, top = 0, maxHave = 0, dyn = 0, jack = 0, spent = 0, saved = 0, maxKnown = 0,
                crafts = p.crafts or 0, orders = p.orders or 0, streak = p.bestStreak or 0, flags = p.flags }
    for _, c in pairs(p.chars) do
        local any300 = false
        for line, sk in pairs(c.sk or {}) do
            g.best[line] = math.max(g.best[line] or 0, sk)
            if sk > 0 and PRIMARY[line] then g.nHave[line] = (g.nHave[line] or 0) + 1 end
            if sk >= 300 then g.n300[line] = (g.n300[line] or 0) + 1; if line ~= ns.FISHING then any300 = true end end
        end
        if any300 then g.dyn = g.dyn + 1 end
        g.spent, g.saved, g.maxKnown = g.spent + (c.spent or 0), g.saved + (c.saved or 0), math.max(g.maxKnown, c.known or 0)
    end
    for _, line in ipairs(ns.LINES) do
        g.top = math.max(g.top, g.best[line] or 0)
        if line ~= ns.MINING and (g.n300[line] or 0) > 0 then g.jack = g.jack + 1 end -- the 8 crafts
        g.maxHave = math.max(g.maxHave, g.nHave[line] or 0)
    end
    return g
end
function ns.AchProgress(d, g)
    if d.flag then return g.flags[d.id] and 1 or 0 end
    return d.val(g) or 0
end
-- this character's facts into the account table; true = a first reading (history from before Craftify saw it: silent)
local function collect()
    local _, p = DB()
    local key, fresh = charKey(), false
    local c = p.chars[key]
    if not c then c = { sk = {} }; p.chars[key] = c; fresh = true end
    for _, line in ipairs(ns.LINES) do
        local sk = ns.Skill(line)
        -- shortcut: an unlearned profession keeps its last skill here; upgrade if unlearning should count down
        if sk > 0 then if not c.sk[line] and sk > 1 then fresh = true end; c.sk[line] = sk end
    end
    local f = ns.FISHING and ns.Skill(ns.FISHING) or 0
    if f > 0 then if not c.sk[ns.FISHING] and f > 1 then fresh = true end; c.sk[ns.FISHING] = f end
    local spent, saved = 0, 0
    for _, j in pairs(CraftifyCharDB.journey or {}) do
        if type(j) == "table" then
            local tot = ns.JourneyTotal(j)
            spent = spent + tot
            if j.done and j.plain then saved = saved + math.max(0, j.plain - tot) end
        end
    end
    local n = 0
    for s in pairs(CraftifyCharDB.known or {}) do if ns.RECIPES[s] then n = n + 1 end end
    c.spent, c.saved, c.known, c.t = spent, saved, math.max(c.known or 0, n), time()
    return fresh
end

-- ---------- unlocking ----------
local function name(d, english) return (english and d.name or ns.Tr(d.name)) .. (d.tier and (" " .. d.tier) or "") end
ns.AchName = name
-- the "— 3 characters" part of a share line (translated templates; RU/UA say "персонажей: 3", no plural forms needed)
local function detail(d, g, tr)
    if not d.unit then return nil end
    local v = d.detail and d.detail(g) or ns.AchProgress(d, g)
    if not v or v <= 0 then return nil end
    if d.unit == "chars" then return v == 1 and tr("1 character") or string.format(tr("%d characters"), v) end
    if d.unit == "saved" then return string.format(tr("%dg saved"), v) end
    if d.unit == "gold" then return string.format(tr("%dg"), v) end
    if d.unit == "crafts" then return string.format(tr("%d crafts"), v) end
    if d.unit == "orders" then return string.format(tr("%d orders"), v) end
end
function ns.AchShareLine(id)
    local d = byId[id]
    if not d then return nil end
    local en = ns.AnnounceSettings().english
    local function tr(s) return en and s or ns.Tr(s) end
    local s = "[Craftify] " .. string.format(tr("Achievement: %s"), name(d, en))
    local det = detail(d, ns.AchAggregate(), tr)
    return det and (s .. " — " .. det) or s
end
-- Share (a click): one line to the chat picked in the window; a whisper needs a name
function ns.AchShare(id)
    if not (CraftifyDB.ach and CraftifyDB.ach[id]) then return false end
    local chan, target = CraftifyDB.achChan or "GUILD", nil
    if chan == "WHISPER" then
        target = CraftifyDB.achWhisper
        if type(target) ~= "string" or target == "" then print(ns.CHAT .. ns.Tr("Type a name to whisper first.")); return false end
    end
    if ns.ChatLocked and ns.ChatLocked() then print(ns.CHAT .. ns.Tr("Chat is locked in combat and in instances: share it later.")); return false end
    return pcall(SendChatMessage, ns.AchShareLine(id), chan, nil, target)
end

local function celebrate(d)
    print(ns.CHAT .. string.format(ns.Tr("Achievement unlocked: %s"), name(d)))
    if CraftifyDB.achToasts ~= false and ns.AchToast then ns.AchToast(d) end
    local en = ns.AnnounceSettings().english
    if ns.Announce then ns.Announce(string.format(en and "achievement unlocked: %s!" or ns.Tr("achievement unlocked: %s!"), name(d, en))) end
end
-- every badge whose goal is met and not yet unlocked; silent = no toast, no chat, no guild (history)
function ns.AchEvaluate(silent)
    local a = DB()
    local g, new = ns.AchAggregate(), {}
    for _, d in ipairs(L) do
        if not a[d.id] and ns.AchProgress(d, g) >= d.goal then
            a[d.id] = { t = time(), char = charKey() }
            new[#new + 1] = d
        end
    end
    if not silent then for _, d in ipairs(new) do ns.Try("achievement", celebrate, d) end end
    if #new > 0 and ns.AchRender then ns.Try("achievements ui", ns.AchRender) end
    return new
end
-- read this character, then judge: the very first run and first readings unlock silently, with one summary toast
function ns.AchRefresh()
    if not (CraftifyDB and CraftifyCharDB) then return end
    local _, p = DB()
    local fresh = collect()
    local silent = fresh or not p.retro
    p.retro = 1
    local new = ns.AchEvaluate(silent)
    if silent and #new > 0 and CraftifyDB.achToasts ~= false and ns.AchToastSummary then ns.AchToastSummary(#new) end
    return new
end

-- ---------- where the facts come from ----------
-- crafts: Core.lua logs each one (skill before / after, its colour) a moment after the cast
local function onCraft(e)
    local _, p = DB()
    p.crafts = (p.crafts or 0) + 1
    if e.colour == "green" and (e.after or 0) > (e.before or 0) then p.streak = (p.streak or 0) + 1 else p.streak = 0 end
    p.bestStreak = math.max(p.bestStreak or 0, p.streak)
    local h = GetGameTime and safe(GetGameTime)
    if h == 0 then p.flags.midnight = true end
    ns.AchEvaluate()
end
local origLog = ns.Log
ns.Log = function(e, ...)
    origLog(e, ...)
    if type(e) ~= "table" or not CraftifyDB then return end
    if e.k == "craft" then ns.Try("achievements", onCraft, e)
    elseif e.k == "journey" then ns.Try("achievements", ns.AchRefresh) end -- a profession reached 300: its savings vs the plain plan
end

-- zone changes: the trip log a finished stage reads (No Detours, One Trip)
local function hereMap() return C_Map and C_Map.GetBestMapForUnit and safe(C_Map.GetBestMapForUnit, "player") end
local function zoneChanged()
    local z = hereMap()
    if not z or CraftifyCharDB.achZone == z then return end
    local first = CraftifyCharDB.achZone == nil
    CraftifyCharDB.achZone = z
    if first then return end -- where you logged in is not a trip
    local T = CraftifyCharDB.achTrips or {}
    CraftifyCharDB.achTrips = T
    T[#T + 1] = { t = time(), z = z }
    if #T > 100 then table.remove(T, 1) end
end

-- route money: totals for Wholesaler, one big purchase, money spent in Tanaris
local origSpend = ns.JourneySpend
ns.JourneySpend = function(line, kind, copper, id, n)
    origSpend(line, kind, copper, id, n)
    if not (CraftifyDB and type(copper) == "number" and copper > 0) then return end
    ns.Try("achievements", function()
        local _, p = DB()
        if copper >= 500000 then p.flags.bigticket = true end
        local T = CraftifyCharDB.achTrips
        local last = T and T[#T]
        if last and last.z == TANARIS and hereMap() == TANARIS then last.spent = true end
        ns.AchRefresh()
    end)
end

-- a finished stage (Quest.lua): replans in the route log, trips, and the plan's estimate against what it cost
local function stageDone(s)
    if type(s) ~= "table" or not s.line then return end
    local _, p = DB()
    local rec = type(CraftifyCharDB.quest) == "table" and CraftifyCharDB.quest[s.line]
    local t0 = rec and rec.t -- Quest.lua replaces the record only after this call: it is still the finished stage's
    local pl = CraftifyCharDB.achPlan or {}
    CraftifyCharDB.achPlan = pl
    local x = pl[s.line] or { est = 0, spent = 0 }
    pl[s.line] = x
    -- a stage whose spend is unknown can't vouch for the line
    if type(s.spent) ~= "number" or s.spent < 0 then x.unknown = true end
    x.est, x.spent = x.est + (s.estimate or 0), x.spent + math.max(0, tonumber(s.spent) or 0)
    if (s.to or 0) >= 300 and not x.unknown and x.est > 0 and x.spent <= x.est then p.flags.nocopper = true end
    if t0 and (s.to or 0) - (s.from or 0) >= 5 then -- a stage of a point or two proves nothing
        local replans = 0
        -- only real route changes count: not the "kept" hysteresis notes, a step ending at a skill-up, a target click or a
        -- refused offer; a forced change always counts
        for _, e in ipairs(CraftifyDB.log or {}) do
            if e.k == "route" and e.line == s.line and (e.t or 0) >= t0 and e.old and e.new then
                local why, rule = tostring(e.why or ""), tostring(e.rule or "")
                if rule:match("^forced") or not (why == "hysteresis" or why:match("^skill") or why == "target changed" or rule == "offer kept my plan") then
                    replans = replans + 1
                end
            end
        end
        if replans == 0 then p.flags.bythebook = true end
        local trips, tanaris, boughtThere = 0, 0, false
        for _, e in ipairs(CraftifyCharDB.achTrips or {}) do
            if e.t >= t0 then
                trips = trips + 1
                if e.z == TANARIS then tanaris = tanaris + 1; boughtThere = boughtThere or e.spent == true end
            end
        end
        if trips == 0 then p.flags.nodetour = true end
        if tanaris == 1 and boughtThere then p.flags.onetrip = true end
    end
    ns.AchRefresh()
end
local origDone = ns.OnQuestDone
ns.OnQuestDone = function(s, ...)
    if origDone then ns.Try("quest done", origDone, s, ...) end -- the summary's own error must not cost the badges
    ns.Try("achievements", stageDone, s)
end

local skillPending = false
local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "SKILL_LINES_CHANGED", "NEW_RECIPE_LEARNED", "ZONE_CHANGED_NEW_AREA", "QUEST_TURNED_IN" }) do pcall(ev.RegisterEvent, ev, e) end
ev:SetScript("OnEvent", function(_, e, a1)
    if not (CraftifyDB and CraftifyCharDB) then return end
    if e == "ZONE_CHANGED_NEW_AREA" then ns.Try("achievements", zoneChanged)
    elseif e == "QUEST_TURNED_IN" then
        if ns.WRITS and not ns.Secret(a1) and ns.WRITS[a1] then ns.Try("achievements", function() local _, p = DB(); p.orders = (p.orders or 0) + 1; ns.AchEvaluate() end) end
    elseif e == "PLAYER_LOGIN" then
        ns.Try("achievements", zoneChanged)
        C_Timer.After(3, function() ns.Try("achievements", ns.AchRefresh) end) -- professions are readable a moment after login
    elseif not skillPending then -- skill events come in bursts
        skillPending = true
        C_Timer.After(1, function() skillPending = false; ns.Try("achievements", ns.AchRefresh) end)
    end
end)
