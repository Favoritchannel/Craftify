-- CraftPath, the game side: your professions and learned recipes, the plan for the profession you look at, and a
-- price check at the Auction House for just the materials of that plan. Information only: it never buys, crafts
-- or learns anything. Every handler runs in pcall and nothing runs in combat.
local ADDON, ns = ...

ns.state = { line = nil, skill = 0, max = 0, target = nil }
ns.ADDON = ADDON -- the folder name (media paths, metadata); the name players see is Craftify
ns.CHAT = "|cffffd100Craftify:|r " -- the prefix of every chat line
ns.makeMemo = {} -- item -> "make"/"buy", the last answer for the player's plans (this session)
local listeners = {}
function ns.On(fn) listeners[#listeners + 1] = fn end
function ns.Changed() for _, fn in ipairs(listeners) do pcall(fn) end end

-- call without letting an error escape; keeps every return value (GetProfessionInfo's 7th is the skill line)
local function ret(ok, ...) if ok then return ... end end
local function safe(fn, ...) return ret(pcall(fn, ...)) end
ns.safe = safe

-- Game names in the player's client language (the author: players use different clients); our English data name only when the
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

-- ---------- test log (the author: "keep a report while we test: what's taken, what changes and why") ----------
-- CraftPathDB.log: crafts with skill before/after and the chance we expected, route materials coming in and out of
-- the bags, auction purchases, and every change of the plan (what to buy, before -> after). /craftpath log = summary.
-- 5000 (the author 12-05: a whole 0-300 session in one log; Engineering 1-225 took ~2400): entries stay small, a step is 2 entries
local LOG_MAX = 5000 -- the test log stays bounded: saved-variable size slows login/logout (review)
function ns.Log(e)
    if not CraftPathDB then return end
    CraftPathDB.log = CraftPathDB.log or {}
    local L = CraftPathDB.log
    e.t = time(); L[#L + 1] = e
    while #L > LOG_MAX do table.remove(L, 1) end
end
-- the plan's expected price per unit of an item (its shopping row), nil when the plan doesn't buy it: the log compares
-- what a purchase really cost each with this and marks buys of items not on the list as off-plan
function ns.PlanUnit(id)
    for _, it in ipairs(ns.plan and ns.plan.shopping or {}) do
        if it.id == id and it.source ~= "craft" then return it.price or 0 end
    end
end
-- errors (the author: "a log of errors and changes, to see what glitches"): each distinct message once, with a count, where,
-- when, the add-on version and a short stack; kept in CraftPathDB.errors (50 newest) and in the log
function ns.LogError(where, err)
    ns.lastError = err
    if not CraftPathDB then return end
    local E = CraftPathDB.errors or {}
    CraftPathDB.errors = E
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
function ns.Try(where, fn, ...) -- pcall that leaves a trace
    local ok, err = pcall(fn, ...)
    if not ok then ns.LogError(where, err) end
    return ok
end
-- an event handler or a hook that logs its errors instead of losing them (review #11)
function ns.Guard(where, fn) return function(...) ns.Try(where, fn, ...) end end
ns.VERSION = (C_AddOns and C_AddOns.GetAddOnMetadata and safe(C_AddOns.GetAddOnMetadata, ADDON, "Version"))
    or (GetAddOnMetadata and safe(GetAddOnMetadata, ADDON, "Version")) or "?"
-- the leveling journey per profession (the author: "when I finish, how much did it really cost, and what did I save"):
-- the skill CraftPath first saw, then real money out: auction buys (the gold that left your bags), vendor buys of route
-- materials and recipes, trainer fees. Sales back are not counted, so it's compared with the guide's spend, not its net.
function ns.Journey(line, create)
    CraftPathCharDB.journey = CraftPathCharDB.journey or {}
    local j = CraftPathCharDB.journey[line]
    if not j and create then
        local sk = ns.Skill(line)
        if sk < 300 then j = { from = math.max(1, sk), t = time(), ah = 0, vendor = 0, trainer = 0 }; CraftPathCharDB.journey[line] = j end
    end
    return j
end
function ns.JourneySpend(line, kind, copper, id, n)
    local j = line and copper and copper > 0 and ns.Journey(line, true)
    if j and not j.done then
        -- n + e: units bought and the plan's expected unit price (paid each = c / n)
        j[kind] = (j[kind] or 0) + copper
        ns.Log({ k = "spend", line = line, kind = kind, c = copper, id = id, n = id and n or nil, e = id and ns.PlanUnit(id) or nil })
        if ns.LedgerMirror then ns.LedgerMirror(line) end -- QA 12-05 / L3: the account mirror followed sales only
        if ns.LedgerUpdate then ns.Try("ledger", ns.LedgerUpdate) end
    end
    -- the stage's own spend: its trainer fees and the items its rows buy; a later stage's materials count there (the author: 16g
    -- for Engineering 0-75). 200 bought for a stage that needs 20: the stage gets 20/200 of it (review #4)
    local rec = j and type(CraftPathCharDB.quest) == "table" and CraftPathCharDB.quest[line]
    local need = rec and rec.spent and kind ~= "trainer" and id and ns.StageNeed and ns.StageNeed(id)
    if rec and rec.spent and kind == "trainer" then rec.spent = rec.spent + copper
    elseif need then rec.spent = rec.spent + math.floor(copper * math.min(1, need / math.max(n or need, 1)) + 0.5) end
end
-- a purchase books only gold that really left (review #4: a failed buy was booked): the purse before the buy, then
-- 1.2 s after the last of a burst; overlapping buys share the drop in order, each takes at most its own price (cap)
-- QA L2: sales (Ledger.lua) and buys share one burst: selling crafts and buying thread in one merchant visit cancelled out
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
-- start the journey the first time a profession is looked at; close it at 300 with the guide's price for the same range
function ns.JourneyCheck(line, skill, max)
    if not line or line == ns.FISHING then return end
    local j = ns.Journey(line, max ~= 0) -- an unlearned profession (max 0) gets no journey just for being looked at (QA 12-05)
    if j and not j.done and skill >= 300 then
        j.done = time()
        j.guide, j.unknown = ns.GuideSpend(line, j.from, 300)
        ns.Log({ k = "journey", line = line, from = j.from, spent = ns.JourneyTotal(j), guide = j.guide })
        print(ns.CHAT .. string.format(ns.Tr("%s 300! From skill %d you spent %s."), ns.Tr(ns.LINE_NAMES[line]), j.from, ns.Money and ns.Money(ns.JourneyTotal(j)) or tostring(ns.JourneyTotal(j))))
    end
end
-- a profession you don't have (dropped, QA 12-05: Enchanting unlearned kept 16 "known" recipes and its journey "from 89"):
-- forget that line's known recipes and an unfinished journey that started above 1 or never spent anything. Only when the game
-- has profession data at all (at login GetProfessions can come back empty: wiping on that would lose the known list).
function ns.Unlearned(line)
    local any = false
    local slots = { safe(GetProfessions) }
    for i = 1, 6 do any = any or slots[i] ~= nil end
    if not any then return false end
    local known = CraftPathCharDB.known
    if known then for id in pairs(known) do local r = ns.RECIPES[id]; if r and r[1] == line then known[id] = nil end end end
    local j = CraftPathCharDB.journey and CraftPathCharDB.journey[line]
    if j and not j.done and (j.from > 1 or (ns.JourneyTotal and ns.JourneyTotal(j) or 0) == 0) then CraftPathCharDB.journey[line] = nil end
    return true
end
-- the reference route's spend for from-to at today's prices (its steps clipped to the range)
function ns.GuideSpend(line, from, to)
    local gd = ns.GUIDES and ns.GUIDES[line]
    if not gd then return nil end
    local route = {}
    for _, s in ipairs(gd.steps) do
        local r = ns.RECIPES[s[3]]
        local a, b = math.max(s[1], from), math.min(s[2], to)
        if r and b > a and not (ns.ROD_ITEMS[r[2]] and s[2] - s[1] <= 1) then route[#route + 1] = { from = a, to = b, spell = s[3] } end
    end
    local m = ns.AddRanks(ns.RouteCost(line, route, ns.Ctx(true)), line, from <= 1 and 0 or from, to)
    return m.cash, m.unknown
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
    -- the route's shape (recipes and where each ends, not the craft counts): a change gets a "route" entry with why (the author:
    -- "log every decision"): the trigger, old and new, the rule that decided, the commitment, the top 3 at this skill
    local parts, ends = {}, {}
    for _, s in ipairs(plan.steps) do parts[#parts + 1] = s.spell .. "-" .. s.to; ends[#ends + 1] = s.to end
    local shape = table.concat(parts, " ")
    -- the old shape without the steps already behind you: a step finishing at its border is not a route change (QA 12-05)
    local was = {}
    if old then for i, part in ipairs(old.parts or {}) do if (old.ends[i] or 0) > plan.from then was[#was + 1] = part end end end
    if old and table.concat(was, " ") ~= shape then
        local t, c = plan.total or {}, CraftPathCharDB.route and CraftPathCharDB.route[plan.line] and CraftPathCharDB.route[plan.line].committed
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

-- the profession open in the game window, and its learned recipes (kept per character between sessions)
local function readOpen()
    local api = C_TradeSkillUI
    if not api or not api.GetAllRecipeIDs then return end
    -- someone else's profession (a link in chat, a guild member's): not yours, don't overwrite what you know (review)
    if (api.IsTradeSkillLinked and safe(api.IsTradeSkillLinked)) or (api.IsTradeSkillGuild and safe(api.IsTradeSkillGuild)) then return end
    local known, line, learned = CraftPathCharDB.known, nil, {}
    local base = safe(api.GetBaseProfessionInfo)
    local skill = base and base.skillLevel
    for _, id in ipairs(safe(api.GetAllRecipeIDs) or {}) do
        local info = safe(api.GetRecipeInfo, id)
        local r = ns.RECIPES[id]
        if info and info.learned then learned[id] = true; if r then line = line or r[1] end end
        -- the game's colour vs our thresholds: only the differences are kept, to check the data later (the author's game, read-only)
        local game = info and info.relativeDifficulty
        if info and r and not CraftPathDB.recipeInfoKeys then -- what the client gives about a recipe (once: is the colour there?)
            local keys = {}
            for k, v in pairs(info) do keys[#keys + 1] = tostring(k) .. "=" .. tostring(v) end
            table.sort(keys); CraftPathDB.recipeInfoKeys = table.concat(keys, " ")
        end
        local grey = info and info.maxTrivialLevel -- the game's grey skill for every recipe, whatever your skill
        if r and type(grey) == "number" and grey > 0 then
            CraftPathDB.greyChecked = type(CraftPathDB.greyChecked) == "table" and CraftPathDB.greyChecked or {}
            CraftPathDB.greyChecked[r[1]] = true -- this profession's grey skills were compared
            if grey ~= r[7] then CraftPathDB.greyLog = CraftPathDB.greyLog or {}; CraftPathDB.greyLog[id] = { grey, r[7] } end
        end
        if r and skill and skill > 0 and type(game) == "number" then
            CraftPathDB.colorChecked = CraftPathDB.colorChecked or {}
            CraftPathDB.colorChecked[r[1]] = skill -- compared at this skill: an empty log then means "the data matches"
            local ours = skill < r[5] and 0 or skill < r[6] and 1 or skill < r[7] and 2 or 3
            if game ~= ours then CraftPathDB.colorLog = CraftPathDB.colorLog or {}; CraftPathDB.colorLog[id] = { skill, game, ours } end
        end
    end
    if base and base.professionID and ns.LINE_NAMES[base.professionID] then line = base.professionID end
    if line and next(learned) then
        for id in pairs(known) do local r = ns.RECIPES[id]; if r and r[1] == line then known[id] = nil end end
    end
    for id in pairs(learned) do known[id] = true end
    if line and line == ns.state.line then ns.ReplanSoon("profession window") elseif line then ns.Select(line) end
end

-- one craft fires a burst (recipe list, skill, bags): re-plan once after it settles, not three times (review)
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
                  [165] = "Leatherworking", [197] = "Tailoring", [185] = "Cooking", [129] = "First Aid", [356] = "Fishing" }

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
        ns.plan = nil; ns.Changed(); return -- not remembered: Fishing opens only when you ask for it (the author)
    end
    st.skill, st.max = ns.Skill(line)
    if st.max == 0 then pcall(ns.Unlearned, line) end
    pcall(ns.JourneyCheck, line, st.skill, st.max)
    ns.recalcWhy = ns.recalcWhy or ("skill " .. st.skill)
    if ns.lastSkill then ns.lastSkill[line] = st.skill end
    CraftPathCharDB.lastLine = line
    local saved = CraftPathCharDB.targets[line]
    st.target = (saved and saved > st.skill) and saved or ns.DefaultTarget(st.skill, st.max)
    ns.Recalc()
end

function ns.SetTarget(t)
    local st = ns.state
    if not st.line or t <= st.skill and st.skill < 300 then return end -- a mark below your skill: nothing to plan
    st.target = math.min(300, math.max(st.skill + 1, t))
    CraftPathCharDB.targets[st.line] = st.target
    if st.line == ns.FISHING then ns.Changed(); return end
    ns.recalcWhy = "target changed" -- the log says why the tail moved (QA 12-05: target clicks read as "update")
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
        local v = safe(Auctionator.API.v1.GetAuctionPriceByItemID, "CraftPath", id)
        if v and v > 0 then return v end
    end
end
-- Auctionator's price of an item it saw on the auction today or yesterday (writs change every day), or nil
function ns.AuctionatorRecent(id)
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if not (api and api.GetAuctionPriceByItemID) then return nil end
    local age = api.GetAuctionAgeByItemID and safe(api.GetAuctionAgeByItemID, "CraftPath", id)
    if type(age) ~= "number" or age > 1 then return nil end
    local v = safe(api.GetAuctionPriceByItemID, "CraftPath", id)
    if not (type(v) == "number" and v > 0) then return nil end
    return v, time() - math.floor(age * 86400) -- when Auctionator saw it (age in days)
end
-- an Auctionator price kept with its real time and the source "a": it's the cheapest lot, not your depth check, so it
-- never beats the vendor rule and ages honestly (engineer review: it used to pass as your own check, fresh for 3 days)
-- with how many Auctionator saw on sale today (its database's "a", when it has one) and how many you need: Prices.lua takes
-- the rest from the next source when the auction runs short
function ns.AuctionatorSupply(id)
    local db = Auctionator and Auctionator.Database
    local h = db and db.GetPriceHistory and safe(db.GetPriceHistory, db, tostring(id))
    local a = type(h) == "table" and h[1] and h[1].available
    return type(a) == "number" and a or nil
end
local function keepAuctionator(id, need)
    local a, seen = ns.AuctionatorRecent(id)
    if a then CraftPathDB.scanned[id] = { a, seen or time(), "a", nil, ns.AuctionatorSupply(id), need } end
    return a
end
function ns.ExternalSource()
    if Auctionator and Auctionator.API and Auctionator.API.v1 then return "Auctionator" end
end

local function mySpecs()
    local out = {}
    for name, spell in pairs(ns.SPEC_KNOWN_SPELL or {}) do
        local isKnown = IsPlayerSpell or IsSpellKnown or (C_SpellBook and C_SpellBook.IsSpellKnown)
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
    local farm -- own farm: what you can farm at your level costs time (Farm.lua); each material can be switched (the author)
    -- CraftPathCharDB.farm: nil = buy, true = farm, "auto" = whichever is cheaper per material at today's prices
    local pick = CraftPathCharDB.matMode or {}
    if not fresh and ns.FarmPrice and (CraftPathCharDB.farm or next(pick)) then
        local me = ns.FarmMe()
        farm = function(id, auctionPrice)
            local m = pick[id]
            if m == "buy" or (m ~= "farm" and not CraftPathCharDB.farm) then return nil end
            local fp = ns.FarmPrice(id, me)
            if fp and m ~= "farm" and CraftPathCharDB.farm == "auto" and auctionPrice and auctionPrice <= fp then return nil end -- buying is cheaper
            return fp
        end
    end
    local here, caps = ns.HereZone and ns.HereZone(), ns.CAPITALS[ns.Faction()]
    if caps and caps[here] then CraftPathCharDB.home = here end -- your home capital: the last one you stood in (Cooking trips, Plan.lua)
    return ns.MakeCtx({ faction = ns.Faction(), home = CraftPathCharDB.home, here = here, scanned = CraftPathDB.scanned, now = time(), sellMode = sellMode or CraftPathDB.sellMode, spec = mySpecs(), farm = farm,
                        level = safe(UnitLevel, "player"), hearth = ns.HearthZone(),
                        known = not fresh and CraftPathCharDB.known or nil, repOk = ns.RepOk, external = external,
                        have = not fresh and ns.Owned or nil,
                        makeMemo = not fresh and ns.makeMemo or nil, -- make-or-buy hysteresis (Plan.lua RecipeCost)
                        noRecipeItems = CraftPathDB.onlyNow })
end

-- the cost table doesn't depend on your skill or target: keep it until prices or the sell mode change
local costCache = {}
function ns.PricesChanged() costCache = {}; ns.pricesVersion = (ns.pricesVersion or 0) + 1 end

-- commit to the route on screen up to upTo (default: the Shopping scope's end - this stage, or the target): the list
-- you're buying from must not change under you when the purchase itself moves the prices (the author, Engineering 1/75)
function ns.CommitRoute(upTo)
    local st, plan = ns.state, ns.plan
    local saved = st.line and CraftPathCharDB.route and CraftPathCharDB.route[st.line]
    if not (plan and saved and plan.line == st.line and saved.to == st.target) then return end
    if not upTo then
        local q = not (ns.Panel and ns.Panel.shopScope == "all") and ns.BuildQuest and ns.BuildQuest()
        upTo = q and q.steps and q.steps[1] and q.to or st.target
    end
    -- the scope holds at least to the chapter's end (the author, Engineering 112: the stage ended, the route silently re-picked
    -- Silver Contact, then "learn Flying Tiger Goggles for 2 points" at 118)
    for _, cap in ipairs(ns.RANK_CAPS) do if cap > st.skill then upTo = math.max(upTo, cap); break end end
    upTo = math.min(upTo, st.target)
    local c = ns.CommitLeft() and saved.committed
    if c and c["until"] >= upTo then return end -- already committed this far: shopping goes on
    if st.skill >= upTo then return end
    c = { spells = {}, from = {}, to = {}, ["until"] = upTo, at = st.skill, t = time(), v = ns.COMMIT_V, own = plan.total and plan.total.own } -- own: crafted from stock (Plan.lua)
    c.prices = {} -- what its reagents cost at commit time: a reagent at 2x later is a big shock (rule 9, RouteChange.lua)
    for _, s in ipairs(plan.steps) do -- own-stock steps too: once started they hold, a shortfall is a top-up
        if s.from < upTo then
            local n = #c.spells + 1; c.spells[n], c.from[n], c.to[n] = s.spell, s.from, s.to
            local r = ns.RECIPES[s.spell]
            for k = 1, #(r and r[10] or {}), 2 do c.prices[r[10][k]] = c.prices[r[10][k]] or (plan.ctx.buy(r[10][k])) end
        end
    end
    saved.committed = c
    plan.commit = c -- stress F1: the plan on screen IS the commitment: the next recompute refreshes it, never re-picks
end

-- the commitment holds for its scope (the author: per stage / purchased scope, no time or scan expiry): it ends when the skill
-- reaches its end. Returns its end and start, or nil when there is none.
ns.COMMIT_V = 3 -- a commitment from an older planner is dropped (its recipes were picked by other rules)
-- a new rule or material choice: the current profession's saved route goes; the others keep their commitments (their
-- bought mats) and only their free picks are re-made (QA S12: Settings and the farm/buy toggle wiped every commitment)
function ns.ResetRoutes(line)
    local all = type(CraftPathCharDB.route) == "table" and CraftPathCharDB.route or {}
    for l, r in pairs(all) do if l ~= line and type(r) == "table" then r.spells, r.first = nil, nil end end
    if line then all[line] = nil end
    CraftPathCharDB.route = all
end
function ns.CommitLeft()
    local st = ns.state
    local saved = st.line and CraftPathCharDB.route and CraftPathCharDB.route[st.line]
    local c = saved and saved.committed
    if not c or c.v ~= ns.COMMIT_V or st.skill >= (c["until"] or 0) then return nil end
    -- QA S11: the skill fell below where the commitment began (profession unlearned and learned again): the old steps from
    -- 164 stayed on screen at skill 1 and the quest had nothing to do
    if st.skill < (c.at or 0) then saved.committed = nil; return nil end
    -- QA S9: a damaged record (from/to shorter than spells) crashed every Recalc and was never replaced
    if type(c.spells) ~= "table" or type(c.from) ~= "table" or type(c.to) ~= "table" then saved.committed = nil; return nil end
    for i = 1, #c.spells do if type(c.from[i]) ~= "number" or type(c.to[i]) ~= "number" then saved.committed = nil; return nil end end
    return c["until"], c.at
end

-- the plan for the selected profession: steps, totals, shopping, cost table, rare recipes
function ns.Recalc()
    local st = ns.state
    if not st.line then ns.plan = nil; ns.Changed(); return end
    local ctx = ns.Memo(ns.Ctx()) -- off again at the end (ns.plan.ctx outlives this frame)
    local from = math.max(1, st.skill)
    -- keep the route you started on: its recipes win unless another is clearly cheaper (the author: it re-planned after every
    -- craft, so what he had bought stopped matching)
    -- remembered per character, so it survives /reload and logging out
    CraftPathCharDB.route = CraftPathCharDB.route or {}
    local saved = CraftPathCharDB.route[st.line]
    -- the newest price you have (your auction check or Auctionator's scan): new prices = re-plan at them
    -- over ALL saved prices, not the saved route's materials: a stamp that depends on the route itself made two routes
    -- alternate 4 times in 3 s (the author's log 03:10, council)
    local stamp = 0
    for _, sc in pairs(CraftPathDB.scanned) do if type(sc) == "table" and (sc[2] or 0) > stamp then stamp = sc[2] end end
    -- a committed route (sent to Auctionator or a material bought, ns.CommitRoute): its recipes stay up to `until` whatever
    -- the prices do (the author: bought the list, a minute later it showed another one). Ends at `until` or a new target.
    local committed = ns.CommitLeft() and saved.committed
    if saved and saved.to == st.target and type(saved.spells) == "table" then
        -- same prices: the whole route stays (no flicker as you level). New prices: only what you're committed to stays,
        -- the recipe you're crafting and the ones whose materials you hold (any of them: a half-bought step stays); every
        -- other step is picked again at the new prices (the author: "work out what's best right now").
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
        -- hysteresis (the author hates the list jumping): the step you're on holds its points unless another is clearly cheaper
        if type(saved.first) == "table" then ctx.hold = { spell = saved.first[1], to = saved.first[2] } end
    end
    if committed then -- each point to its committed recipe; LevelPlan drops one only where it has no price or is grey
        ctx.commitAt, ctx.ownSpell = {}, committed.own
        for i, spell in ipairs(committed.spells) do
            if ns.RECIPES[spell] then
                for s = math.max(from, committed.from[i]), math.min(committed.to[i], committed["until"]) - 1 do ctx.commitAt[s] = spell end
            end
        end
    end
    -- inside a commitment: refresh, never re-pick (skill-ups, bags, prices, a learned recipe); "you asked" re-plans
    local steps, total, prev = nil, nil, ns.plan
    -- QA S10: back from another profession, this one's own last plan is the "previous" one (refresh inside a commitment,
    -- hysteresis outside); the other profession's plan made every switch a full re-pick (Engineering 12586 -> 3961)
    ns.planOf = ns.planOf or {}
    if not (prev and prev.line == st.line) then prev = ns.planOf[st.line] end
    local same, asked = prev and prev.line == st.line and prev.to == st.target, ns.recalcWhy == "you asked"
    if same and ns.PinnedSteps then steps = ns.PinnedSteps(st.line, from, ctx); total = steps and prev.total end -- an Undo (RouteChange.lua)
    if not steps and committed and same and prev.commit == committed and not asked then
        steps = ns.TrimSteps(prev.steps, from, ctx)
        total = steps and prev.total
        -- stress F7 / rule 2: the committed step's reagent sold out (no price after a scan, not in your bags): re-plan only
        -- its span, never silently (RouteChange.lua announces it as a forced change with Undo)
        local cur = steps and steps[1]
        local r = cur and ns.RECIPES[cur.spell]
        local missing = r and select(3, ns.RecipeCost(r, ctx))
        if missing then -- a reagent nobody sells or you can make: only a real shortfall counts (what you hold is enough = fine)
            local short = false
            for k = 1, #r[10], 2 do
                if (ctx.have and ctx.have(r[10][k]) or 0) < r[10][k + 1] * math.ceil(cur.crafts or 1) and not ctx.buy(r[10][k]) then short = true end
            end
            if short then
                for s, sp in pairs(ctx.commitAt or {}) do if sp == cur.spell then ctx.commitAt[s] = nil end end
                steps, total = nil, nil
            end
        end
        if steps and ns.OfferCheck then ns.Try("offer", ns.OfferCheck, st.line, steps, from, ctx, stamp, committed) end -- rule 9: big shocks
    end
    if not steps then
        steps, total = ns.LevelPlan(st.line, from, st.target, ctx)
        -- rule 8: plan-level hysteresis outside a commitment (a cleared saved route = a new rule or mode: a breakpoint)
        if same and saved and saved.to == st.target and not committed and not asked and ns.HoldRoute then
            local ok, held = pcall(ns.HoldRoute, prev, steps, from, ctx, total)
            if not ok then ns.LogError("hysteresis", held) elseif held then steps, total = held, prev.total end
        end
    end
    if same and ns.NoteChange then ns.Try("route change", ns.NoteChange, prev, steps, from, committed, ns.recalcWhy, ctx) end
    local spells = {}
    for _, s in ipairs(steps) do spells[#spells + 1] = s.spell end
    CraftPathCharDB.route[st.line] = { to = st.target, spells = spells, stamp = stamp, committed = committed or nil,
                                       first = steps[1] and { steps[1].spell, steps[1].to } or nil }
    local key = st.line .. ":" .. tostring(CraftPathDB.sellMode) .. ":" .. tostring(CraftPathDB.onlyNow)
    -- the cost table (Costs tab, overview, the guide comparison) is built when first read, not on every re-plan (stress: perf)
    local function buildCosts()
    if not costCache[key] then
        costCache[key] = ns.CostTable(st.line, ns.Memo(ns.Ctx(true)))
        local gd = ns.GUIDES and ns.GUIDES[st.line]
        if gd then -- the reference route at today's prices, from scratch like the rows (trust: "CraftPath vs a guide")
            local route, rod = {}, nil
            for _, s in ipairs(gd.steps) do
                local r = ns.RECIPES[s[3]]
                -- a rod made for its last point is a tool for later, not leveling (expert: Runed Arcanite Rod ~140g at 299)
                if r and ns.ROD_ITEMS[r[2]] and s[2] - s[1] <= 1 then rod = r else route[#route + 1] = { from = s[1], to = s[2], spell = s[3] } end
            end
            local gctx = ns.Memo(ns.Ctx(true))
            local gm = ns.AddRanks(ns.RouteCost(st.line, route, gctx), st.line, 0, 300) -- the same rank fees as our 1-300 row
            costCache[key].guide = { cash = gm.cash, net = gm.net, unknown = gm.unknown + (gd.missed or 0), url = gd.url,
                                     rod = rod and rod[2], rodCost = rod and (ns.RecipeCost(rod, gctx)) }
        end
        if st.line == 333 then -- Enchanting: every range also without disenchanting, to show what it saves (the author)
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
    -- the ranks still to train on the way (the trainer fee, or the book): part of what you need (engineer review)
    ns.AddRanks(money, st.line, st.max, st.target)
    local off = money.bags + money.farm
    money.cash, money.net, money.worst = math.max(0, money.cash - off), money.net - off, math.max(0, money.worst - off)
    ns.plan = { line = st.line, from = from, to = st.target, steps = steps, total = total, ctx = ctx,
                shopping = shopping, money = money, priceAge = ns.PriceAge(shopping),
                commit = committed or nil } -- the commitment this plan was made under (a refresh keeps its steps)
    ns.planOf[st.line] = ns.plan
    local line, side, target = st.line, ns.Faction(), st.target
    local function knownHere() local nk = 0; for id in pairs(CraftPathCharDB.known) do local r = ns.RECIPES[id]; if r and r[1] == line then nk = nk + 1 end end; return nk end
    -- the vendor-only alternative (for the warning) and the route without disenchanting: also built when first read
    local function vendorOnly()
        if CraftPathDB.sellMode == "vendor" or money.ahShare <= 0.5 then return nil end
        -- learning a recipe changes the safe route too; the skill in steps of 10, not every point (a full extra plan per craft - review)
        local vkey = "v:" .. key .. ":" .. math.floor(from / 10) .. ":" .. target .. ":" .. knownHere()
        if not costCache[vkey] then
            local vctx = ns.Memo(ns.Ctx(false, "vendor"))
            costCache[vkey] = ns.PlanMoney((ns.LevelPlan(line, from, target, vctx)), vctx)
        end
        local v = costCache[vkey] -- on the header's basis: ranks in, bags and own farm out (engineer: "Safer" compared apples and pears)
        return { cash = math.max(0, v.cash + money.rank - off), net = v.net + money.rank - off, worst = math.max(0, v.worst + money.rank - off), ahShare = v.ahShare }
    end
    local function noDE() -- Enchanting: the same route without disenchanting, so the quest can say what disenchanting saves (the author)
        local usesDE = false
        for _, s in ipairs(steps) do if ns.RECIPES[s.spell].de then usesDE = true end end
        if not usesDE then return nil end
        local dkey = "de:" .. key .. ":" .. from .. ":" .. target .. ":" .. knownHere() .. ":" .. (ns.pricesVersion or 0) -- same start as the plan (QA)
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
        local s = CraftPathDB.scanned[it.id]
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
    local need = ns.scan.need[id] or 1
    local price = ns.FillPrice(rows, need)
    local supply = 0
    for _, r in ipairs(rows) do supply = supply + r[2] end
    CraftPathDB.scanned[id] = { price or false, time(), nil, nil, supply, need } -- [5] units on sale for [6] needed (Prices.lua deep)
    if ns.IsDEItem and ns.IsDEItem(id) then -- a green to disenchant: its cheapest lots (unit price, how many) for the buy plan
        local lots = {}
        for i = 1, math.min(8, #rows) do lots[i] = { rows[i][1], rows[i][2] } end
        CraftPathDB.scanned[id][4] = lots
    end
end

local nextItem
local function readResults(id, timedOut)
    if current ~= id then return end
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
            -- buyoutAmount is already per unit (the author: a 1g 38s 51c writ read as 7s 29c = 1g 38s 51c / 19 in the lot)
            if r and r.buyoutAmount then rows[#rows + 1] = { r.buyoutAmount, r.quantity or 1 } end
        end
        table.sort(rows, function(a, b) return a[1] < b[1] end)
    end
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
            -- a vendor material that may be far cheaper at the auction (Lesser Magic Essence 8s vs ~1s89 - QA): check it too
            if it.source ~= "vendor" or (item and item[3] > 0 and item[4] >= 1000) then seen[it.id] = true; ids[#ids + 1] = it.id; need[it.id] = it.count end
        end
    end
    for _, s in ipairs(ns.plan.steps) do
        if s.afterGap then break end
        local r = ns.RECIPES[s.spell]
        if r[2] and r[2] > 0 and not seen[r[2]] then seen[r[2]] = true; ids[#ids + 1] = r[2]; need[r[2]] = 1 end
    end
    local known = CraftPathCharDB.known or {}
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
    -- (the author: our one-by-one search was slow next to Auctionator)
    local rest, fromA = {}, 0
    for _, id in ipairs(ids) do
        if keepAuctionator(id, need and need[id]) then fromA = fromA + 1 else rest[#rest + 1] = id end
    end
    ns.lastFromAuctionator = fromA
    if fromA > 0 then CraftPathDB.auctionatorAt = time() end -- the price line names where they came from
    if #rest == 0 then ns.scan = { done = 0, total = 0, running = false, need = need }; ns.PricesChanged(); if ns.plan then ns.Recalc() else ns.Changed() end; return end
    queue, busy = rest, true
    ns.scan = { done = 0, total = #rest, running = true, need = need, fromA = fromA }
    ns.Changed()
    nextItem()
end

-- the Writs tab: writs, the items they ask for, materials of the ones you craft, sealed writs
function ns.CheckWritPrices()
    if busy or InCombatLockdown() then return end
    local ids, need = ns.WritScanList(ns.Ctx(), ns.WritMe())
    ns.StartScan(ids, need)
end
function ns.WritMe()
    local skills = {}
    for _, line in ipairs(ns.LINES) do skills[line] = ns.Skill(line) end
    return { side = ns.Faction(), skills = skills }
end

-- ---------- Auctionator's full scan: notice it, pick its prices up when it's done ----------
-- the plan's and the writs' items Auctionator saw today: into our saved prices (no auction searches)
function ns.PullAuctionator()
    local ids, seen, need = {}, {}, {}
    local function add(id) if id and id > 0 and not seen[id] then seen[id] = true; ids[#ids + 1] = id end end
    if ns.plan then
        for _, it in ipairs(ns.plan.shopping or {}) do if it.source ~= "craft" then add(it.id); need[it.id] = it.count end end
        for _, st in ipairs(ns.plan.steps or {}) do local r = ns.RECIPES[st.spell]; add(r and r[2]) end
    end
    if ns.WritScanList and ns.WritMe then local w = ns.WritScanList(ns.Ctx(), ns.WritMe()); for _, id in ipairs(w) do add(id) end end
    local n = 0
    for _, id in ipairs(ids) do
        if keepAuctionator(id, need[id]) then n = n + 1 end
    end
    if n > 0 then CraftPathDB.auctionatorAt = time() end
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
    if arrivedPending then return end -- the list comes in several events: pull once (review)
    arrivedPending = true
    C_Timer.After(6, function()
        arrivedPending = false
        if scanTimer then scanTimer:Cancel(); scanTimer = nil end
        ns.auctionatorScanning = nil
        pcall(ns.PullAuctionator)
    end)
end
ns.ScanStarted, ns.ScanArrived = scanStarted, scanArrived -- the offline test calls these

-- ---------- what you own: this character (bags + bank), and your other characters (remembered when you play them) ----------
-- the game's count with the bank, reagent bank and warband bank where the client has them (extra arguments are ignored elsewhere)
function ns.Have(id) return safe(C_Item.GetItemCount, id, true, false, true, true) or 0 end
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
function ns.SlotsFor(id, n)
    local stack = select(8, safe(C_Item.GetItemInfo, id))
    return math.ceil((n or 0) / math.max(1, tonumber(stack) or 1))
end
-- crafting a step needs room for what it makes (the author: "Create All 17" with no room in the bags)
function ns.SpaceFor(st)
    local r = st and ns.RECIPES[st.spell]
    if not r or r[2] <= 0 then return nil end
    local need, free = ns.SlotsFor(r[2], st.crafts * r[3]), ns.FreeSlots()
    if need > free then return need, free end
end
function ns.InBags(id) return safe(C_Item.GetItemCount, id, false) or 0 end -- bags only: what you can craft with right now
-- in the mailbox when you last looked (rescanned whenever you take a letter, so taken items aren't counted twice)
function ns.InMail(id) local m = CraftPathCharDB.mail and CraftPathCharDB.mail.items; return m and m[id] or 0 end
-- yours, so not to buy: bags + bank + mailbox (the author: cloth still in the mail was on the buy list)
function ns.Owned(id) return ns.Have(id) + ns.InMail(id) end
local function charKey() return (safe(UnitName, "player") or "?") .. "-" .. (safe(GetRealmName) or "?") end
local mats -- every recipe material: the only items worth remembering per character
local function snapshot()
    if not mats then
        mats = {}
        for _, r in pairs(ns.RECIPES) do local m = r[10]; if m then for i = 1, #m, 2 do mats[m[i]] = true end end end
    end
    local items = {}
    for id in pairs(mats) do local n = ns.Have(id); if n > 0 then items[id] = n end end
    CraftPathDB.alts = CraftPathDB.alts or {}
    CraftPathDB.alts[charKey()] = { name = safe(UnitName, "player"), realm = safe(GetRealmName), side = ns.Faction(), t = time(), items = items }
end
ns.Snapshot = snapshot
-- your other characters on this realm and side (mail reaches them) who hold this item: { { name, count }, ... } most first
function ns.AltsHave(id)
    local out, me, realm, side = {}, charKey(), safe(GetRealmName), ns.Faction()
    if type(id) ~= "number" or id < 0 then return out end -- a stand-in ("greens to disenchant"): not an item to mail over
    for key, c in pairs(CraftPathDB.alts or {}) do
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
        if ns.plan and ns.FarmNeedUpdate then pcall(function() ns.FarmNeedUpdate(ns.BuildQuest()); ns.FarmPlatesRefresh() end) end -- QA: "need N more" went stale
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
    local _, _, _, s, e = UnitCastingInfo("player")
    if type(s) == "number" and type(e) == "number" and e > s then
        CraftPathDB.cast = CraftPathDB.cast or {}
        CraftPathDB.cast[spell] = (e - s) / 1000
    end
end

-- crafting time: your measured cast, else the cast table's, plus a short pause between crafts
function ns.CastTime(spell)
    local m = CraftPathDB and CraftPathDB.cast and CraftPathDB.cast[spell]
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
    end)
end
ns.OnCraft = onCraft -- the offline test
-- the logbook's steps (the author 12-05: compare the plan with what happened): "start" when a step becomes current, with the plan's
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
-- an auction purchase goes to the mailbox: count it there at once (the author: bought cloth sat in the mail, the list said buy)
-- confirmed purchases queue in order (two quick confirms used to overwrite each other); SUCCEEDED / FAILED take the oldest
local pendingBuys = {}
local function onBought()
    local b = table.remove(pendingBuys, 1)
    if not b then return end
    local id, n = b.id, b.n
    CraftPathCharDB.mail = CraftPathCharDB.mail or { t = time(), items = {} }
    CraftPathCharDB.mail.items[id] = (CraftPathCharDB.mail.items[id] or 0) + n
    -- q: the game's quote for the whole purchase; off: not on the plan's list (the spend entry carries the price per unit)
    local planned = ns.PlanUnit(id)
    ns.Log({ k = "buy", id = id, n = n, src = "ah", q = b.quote, off = (ns.plan and not planned) and 1 or nil })
    -- the gold that left for this purchase, never older purse changes: a failed buy left a stale "before" that took in
    -- everything bought since (the author: 16g); capped at 3x the known price
    local fresh, unit = b.at and time() - b.at <= 60, ns.plan and ns.plan.ctx.auctionPrice and ns.plan.ctx.auctionPrice(id)
    -- QA L1: the quote the game showed for this purchase (COMMODITY_PRICE_UPDATED total) caps it; with no price at all an
    -- unrelated expense in the same second (a deposit) was booked as route spend
    local cap = b.quote or (unit and unit * n * 3)
    if b.before and b.line and fresh and cap then ns.SpendConfirm(b.line, "ah", cap, id, n, b.before) end
    if b.line or (ns.RouteNeed and ns.RouteNeed(id) > 0) then ns.CommitRoute() end -- a route material: keep this route
    if ns.plan then ns.recalcWhy = "bought at the auction"; ns.Recalc() end
end
ns.PendingBuy = function(id, n, before, line, at) pendingBuys[#pendingBuys + 1] = { id = id, n = n, before = before, line = line, at = at, quote = ns.commodityQuote }; ns.commodityQuote = nil end -- the hook below; the offline test
ns.OnBought = onBought

-- /craftpath log: crafts by colour (skill-ups we got vs what we expected), plan changes, top-up asks
function ns.LogSummary()
    local L = CraftPathDB.log or {}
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

-- ---------- events ----------
local ev = CreateFrame("Frame")
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "SKILL_LINES_CHANGED", "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE",
                     "NEW_RECIPE_LEARNED", "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED", "AUCTION_HOUSE_CLOSED",
                     "AUCTION_HOUSE_SHOW", "REPLICATE_ITEM_LIST_UPDATE", "BAG_UPDATE_DELAYED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED",
                     "PLAYERBANKSLOTS_CHANGED", "PLAYER_LOGOUT", "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED","COMMODITY_PURCHASE_SUCCEEDED",
                     "COMMODITY_PURCHASE_FAILED", "COMMODITY_PRICE_UPDATED", "QUEST_TURNED_IN", "LEARNED_SPELL_IN_TAB", "SKILL_LINE_SPECS_RANKS_CHANGED" }) do
    pcall(ev.RegisterEvent, ev, e)
end
local pending, pendingSkill = false, false
ev:SetScript("OnEvent", function(...) ns.Try("core event", ns.CoreOnEvent, ...) end) -- errors logged (review #11)
ns.CoreOnEvent = (function(_, e, a1, a2, a3)
    if e == "ADDON_LOADED" then
        if a1 ~= ADDON then return end
        CraftPathDB = CraftPathDB or {}
        CraftPathDB.scanned = CraftPathDB.scanned or {}
        if CraftPathDB.scanVer ~= 2 then CraftPathDB.scanned = {}; CraftPathDB.scanVer = 2 end -- v1 divided lot prices by the lot size: re-check
        CraftPathCharDB = CraftPathCharDB or {}
        CraftPathCharDB.known = CraftPathCharDB.known or {}
        CraftPathCharDB.targets = CraftPathCharDB.targets or {}
        ns.ApplyRouteMode(CraftPathDB.routeMode) -- Budget / Balanced / Fast (Prices.lua)
        ns.ChanceBackfill(); ns.chanceAdj = nil -- the skill-up counts from the crafts already logged (once), this account's DB
        -- keep saved data from growing forever: old auction checks (2 weeks), characters not seen for 90 days (review)
        local now = time()
        for id, s in pairs(CraftPathDB.scanned) do if type(s) ~= "table" or now - (s[2] or 0) > 14 * 86400 then CraftPathDB.scanned[id] = nil end end
        for key, c in pairs(CraftPathDB.alts or {}) do if now - (c.t or 0) > 90 * 86400 then CraftPathDB.alts[key] = nil end end
        return
    end
    if e == "PLAYER_LOGOUT" then pcall(snapshot); return end
    if (e == "UNIT_SPELLCAST_START" or e == "UNIT_SPELLCAST_SUCCEEDED") and issecretvalue and (issecretvalue(a1) or issecretvalue(a3)) then return end
    if e == "UNIT_SPELLCAST_START" then if a1 == "player" and ns.RECIPES[a3] then pcall(onCastStart, a2, a3) end; return end
    if e == "UNIT_SPELLCAST_SUCCEEDED" then if a1 == "player" and ns.RECIPES[a3] then pcall(onCraft, a3, a2) end; return end
    if e == "COMMODITY_PURCHASE_SUCCEEDED" then pcall(onBought); return end
    if e == "COMMODITY_PURCHASE_FAILED" then table.remove(pendingBuys, 1); return end
    if e == "COMMODITY_PRICE_UPDATED" then ns.commodityQuote = type(a2) == "number" and a2 > 0 and a2 or nil; return end -- unitPrice, totalPrice
    if e == "BAG_UPDATE_DELAYED" or e == "BANKFRAME_OPENED" or e == "BANKFRAME_CLOSED" or e == "PLAYERBANKSLOTS_CHANGED" then snapSoon(); return end
    if e == "REPLICATE_ITEM_LIST_UPDATE" then if ns.auctionatorScanning then scanArrived() end; return end
    if e == "COMMODITY_SEARCH_RESULTS_UPDATED" then pcall(readResults, a1); return end
    if e == "ITEM_SEARCH_RESULTS_UPDATED" then
        local id = type(a1) == "table" and a1.itemID
        if id then pcall(readResults, id) end
        return
    end
    if e == "AUCTION_HOUSE_CLOSED" then queue = {}; if busy then finish() end; return end
    if (e == "TRADE_SKILL_SHOW" or e == "AUCTION_HOUSE_SHOW") and not ns.externalFresh and ns.ExternalSource() then
        ns.externalFresh = true; ns.PricesChanged()
    end
    if e == "AUCTION_HOUSE_SHOW" then return end -- the profession window isn't open: nothing to read
    if InCombatLockdown() and e ~= "PLAYER_LOGIN" then return end -- a /reload mid-fight must still set the hooks up (review)
    if e == "PLAYER_LOGIN" then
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
                if id and line and ns.RouteNeed and ns.RouteNeed(id) > 0 then ns.CommitRoute() end
                local n = qty or stack or 1
                if wanted and price then ns.SpendConfirm(line, (ns.RecipeItemOf and ns.RecipeItemOf(id) == line) and "recipe" or "vendor", math.floor(price * n / math.max(1, stack or 1) + 0.5), id, n) end -- booked once the gold left
                -- off-plan (the author 12-05 logbook): a material of this profession the list doesn't ask for; food or arrows aren't logged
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
        if CraftPathCharDB.lastLine == ns.FISHING then CraftPathCharDB.lastLine = nil end -- saved by an older version
        if CraftPathCharDB.lastLine then pcall(ns.Select, CraftPathCharDB.lastLine) end
    elseif e == "SKILL_LINES_CHANGED" or e == "QUEST_TURNED_IN" or e == "LEARNED_SPELL_IN_TAB" or e == "SKILL_LINE_SPECS_RANKS_CHANGED" then
        -- a skill point, or a new rank (a trainer, or a rank quest like Clamlette Surprise: the cap can update a moment
        -- after the event, so look again a second later; the author: the done quest came back)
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
        CraftPathCharDB.known[a1] = true
        if ns.state.line then ns.recalcWhy = "learned a recipe"; ns.Try("recalc", ns.Recalc) end
    elseif not pending then -- the recipe list comes in bursts while the window fills
        pending = true
        C_Timer.After(0.4, function() pending = false; if not InCombatLockdown() then ns.Try("readOpen", readOpen) end end)
    end
end)
