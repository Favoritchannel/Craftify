-- CraftPath player simulation: Leatherworking 113 -> 150, craft by craft, with a fake WoW API.
-- Run from <project>\addons:  "C:\Program Files\Blackmagic Design\DaVinci Resolve\fuscript.exe" -l lua _sim/sim.lua [seeds]
-- Reads the addon from CraftPath/ (never writes there). Prints a per-scenario summary; set VERBOSE=1 env for per-craft rows.
setfenv(1, _G)
io.stdout:setvbuf("no")
local NL = string.char(10)
local function out(...) io.write(string.format(...) .. NL) end
local SEEDS = tonumber(arg and arg[1]) or 20
local VERBOSE = os.getenv("VERBOSE") == "1"
local LINE, START, TARGET = 165, 113, 150

-- ---------- fake WoW API (copied from CraftPath_ui_test.lua, trimmed) ----------
local fired, timers, bags = {}, {}, {}
local NOW = 1800000000
local SKILL = START
local function frame(kind)
    local o = { _scripts = {}, _shown = false, _events = {}, _h = 600, _w = 384, _kind = kind }
    setmetatable(o, { __index = function(t, k) return function() return t end end })
    o.SetScript = function(self, k, fn) self._scripts[k] = fn end
    o.GetScript = function(self, k) return self._scripts[k] end
    o.HookScript = function(self, k, fn) local old = self._scripts[k]; self._scripts[k] = function(...) if old then old(...) end fn(...) end end
    o.RegisterEvent = function(self, e) self._events[e] = true; fired[#fired + 1] = self end
    o.RegisterUnitEvent = o.RegisterEvent
    o.Show = function(self) local was = self._shown; self._shown = true; if not was and self._scripts.OnShow then self._scripts.OnShow(self) end end
    o.Hide = function(self) local was = self._shown; self._shown = false; if was and self._scripts.OnHide then self._scripts.OnHide(self) end end
    o.SetShown = function(self, v) if v then self:Show() else self:Hide() end end
    o.IsShown = function(self) return self._shown end
    o.IsVisible = o.IsShown
    o.SetHeight = function(self, h) self._h = h end
    o.GetHeight = function(self) return self._h end
    o.GetWidth = function(self) return self._w end
    o.SetText = function(self, t) self._text = t end
    o.GetText = function(self) return self._text end
    o.GetStringWidth = function() return 100 end
    o.GetStringHeight = function() return 14 end
    o.GetFrameLevel = function() return 1 end
    o.CreateTexture = function() return frame("tex") end
    o.CreateMaskTexture = function() return frame("mask") end
    o.CreateFontString = function() return frame("fs") end
    o.CreateAnimationGroup = function() return frame("ag") end
    o.CreateAnimation = function() return frame("anim") end
    return o
end
function CreateFrame(kind, name, parent, template)
    local f = frame(kind)
    if name then _G[name] = f end
    if template == "UIPanelScrollFrameTemplate" then f.ScrollBar = frame() end
    return f
end
local function fire(e, ...) for _, f in ipairs(fired) do if f._events[e] and f._scripts.OnEvent then f._scripts.OnEvent(f, e, ...) end end end
UIParent = frame(); GameTooltip = frame(); SlashCmdList = {}
function hooksecurefunc() end
function GetTime() return NOW end
function time() return NOW end
function print() end
function InCombatLockdown() return false end
function UnitFactionGroup() return "Horde" end
function GetRealZoneText() return "Orgrimmar" end
function GetCoinTextureString(c) return CraftPathNS.Money(c, true) end
function GetProfessions() return 1 end
function GetProfessionInfo() return "Leatherworking", 0, SKILL, 150, 0, 0, LINE end
C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end,
            NewTicker = function() return { Cancel = function() end } end,
            NewTimer = function() return { Cancel = function() end } end }
C_Item = { GetItemIconByID = function() return 134400 end, GetItemQualityByID = function() return 1 end,
           GetItemNameByID = function(id) return "item" .. id end, GetItemCount = function(id) return bags[id] or 0 end }
C_Spell = { GetSpellName = function(id) return "Spell " .. id end, GetSpellTexture = function() return 136243 end }
C_TradeSkillUI = { GetAllRecipeIDs = function() return {} end, GetRecipeInfo = function() return nil end,
                   GetBaseProfessionInfo = function() return { professionID = LINE, skillLevel = SKILL, maxSkillLevel = 150 } end }
C_Map = { GetAreaInfo = function(id) return "Area " .. id end, GetMapChildrenInfo = function() return {} end }
C_QuestLog = { GetTitleForQuestID = function(id) return "Quest " .. id end }
C_Reputation = { GetFactionDataByID = function() return nil end }
C_AuctionHouse = { MakeItemKey = function(id) return { itemID = id } end }
ITEM_QUALITY_COLORS = { [1] = { r = 1, g = 1, b = 1 }, [2] = { r = 0.1, g = 1, b = 0 }, [3] = { r = 0, g = 0.4, b = 1 } }
Enum = { AuctionHouseSortOrder = { Price = 0 } }

local ns = {}
CraftPathNS = ns
for f in io.open("CraftPath/CraftPath.toc"):read("*a"):gmatch("[^\r\n]+") do
    if f:match("%.lua$") and not f:match("^#") then assert(loadfile("CraftPath/" .. f))("CraftPath", ns) end
end
if os.getenv("PATCH") == "1" then -- try the suggested fix in memory only: the <5-point merge applies to recipes you still have to buy
    local src = io.open("CraftPath/Plan.lua"):read("*a")
    local fixed, n = src:gsub("if st%.to %- st%.from < 5 then", "if st.to - st.from < 5 and st.learn > 0 then")
    assert(n == 1, "patch target not found"); assert(loadstring(fixed))("CraftPath", ns)
    out("PATCH: Plan.lua merge rule limited to st.learn > 0 (in memory)")
end
fire("ADDON_LOADED", "CraftPath")
fire("PLAYER_LOGIN")
local R, I = ns.RECIPES, ns.ITEMS

-- ---------- helpers ----------
local seed = 1
local function rnd() seed = (seed * 1103515245 + 12345) % 2147483648; return seed / 2147483648 end
local function have(id) return bags[id] or 0 end
local function sig(steps) -- route signature: spell@from-to
    local t = {}
    for _, s in ipairs(steps) do t[#t + 1] = s.spell .. "@" .. s.from .. "-" .. s.to end
    return table.concat(t, " ")
end
local function spellsOnly(steps) local t = {}; for _, s in ipairs(steps) do t[#t + 1] = s.spell end; return table.concat(t, ",") end
local errors = {}
local function recalc(where)
    local ok, err = xpcall(function() ns.Select(LINE) end, debug.traceback)
    if not ok then errors[#errors + 1] = where .. ": " .. tostring(err) end
    return ok
end
local function shopLeft(plan) -- what the Shopping tab ("Whole route") still shows to buy, by source
    local ah, vendor, craftRows, badVendor = 0, 0, 0, {}
    for _, it in ipairs(ns.Shopping(plan.steps, plan.ctx)) do
        local left = ns.LeftToBuy(it, have(it.id)) -- the addon rule: top up only below the average need
        if it.source == "vendor" then vendor = vendor + it.price * left
        elseif it.source == "craft" then craftRows = craftRows + 1
        else
            ah = ah + it.price * left
            if ns.Vendor(it.id, "H") then badVendor[#badVendor + 1] = it.id .. "(" .. it.source .. ")" end
        end
    end
    return ah + vendor, ah, vendor, craftRows, badVendor
end
-- trainer fees only: a recipe item's price is already a row of the Shopping list
local function learnLeft(plan) local n = 0; for _, s in ipairs(plan.steps) do if R[s.spell][8] == "t" then n = n + (s.learn or 0) end end; return n end
local function toolLeft(plan) local n = 0; for _, s in ipairs(plan.steps) do n = n + (s.toolCost or 0) end; return n end

-- prices: every reagent/product/recipe item of LW recipes in reach, at the bundled snapshot price
local PRICE = {}
for spell, r in pairs(R) do
    if r[1] == LINE and r[4] < TARGET and r[7] > START then
        local ids = { r[2] }
        for i = 1, #r[10], 2 do ids[#ids + 1] = r[10][i] end
        for _, id in ipairs(ids) do local it = I[id]; if it and it[3] > 0 then PRICE[id] = it[3] end end
    end
end
local KNOWN0 = {} -- Journeyman at 113: starting recipes + trainer recipes up to orange 110
for spell, r in pairs(R) do if r[1] == LINE and (r[8] == "s" or (r[8] == "t" and r[4] <= 110)) then KNOWN0[spell] = true end end

-- ---------- one player run ----------
-- opts: mode "scan"|"external"; bags0; priceChangeAt = skill; reloadAt = skill; buy "all"|"next"
local function run(opts)
    seed = opts.seed * 7919 + 17
    SKILL = START
    for k in pairs(bags) do bags[k] = nil end
    for id, n in pairs(opts.bags0 or {}) do bags[id] = n end
    CraftPathDB.scanned, CraftPathDB.sellMode, CraftPathDB.onlyNow = {}, nil, nil
    CraftPathCharDB.known, CraftPathCharDB.targets, CraftPathCharDB.route = {}, {}, {}
    for k in pairs(KNOWN0) do CraftPathCharDB.known[k] = true end
    local price = {}
    for id, p in pairs(PRICE) do price[id] = p end
    local function applyPrices()
        if opts.mode == "external" then
            CraftPathDB.scanned = {}
            Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) return price[id] end } } }
        else
            Auctionator = nil
            for id, p in pairs(price) do CraftPathDB.scanned[id] = { p, NOW } end
        end
        ns.PricesChanged()
    end
    applyPrices()
    errors = {}
    if not recalc("start") then return { errors = errors } end
    local p0 = ns.plan
    local res = { firstCash = p0.money.cash, firstBags = p0.money.bags, firstSpend = p0.total.spend, firstCrafts = p0.total.crafts,
                  firstRoute = sig(p0.steps), firstShop = (shopLeft(p0)), firstLearn = learnLeft(p0),
                  spent = 0, learnPaid = 0, crafts = 0, topups = 0, topupGold = 0, shortBuys = 0, shortGold = 0,
                  nowFlips = 0, routeChanges = 0, spellChanges = 0, gapMax = 0, rows = {}, errors = errors, wasted = 0 }
    local bought = {}
    local function buy(id, n, unit, kind)
        if n <= 0 then return end
        bags[id] = have(id) + n
        bought[id] = (bought[id] or 0) + n
        res.spent = res.spent + unit * n
        if kind == "topup" then res.topups = res.topups + 1; res.topupGold = res.topupGold + unit * n
        elseif kind == "short" then res.shortBuys = res.shortBuys + 1; res.shortGold = res.shortGold + unit * n end
    end
    local function shopBuy(kind) -- buy exactly what the Shopping tab says is left
        local plan = ns.plan
        local steps = plan.steps
        if opts.buy == "next" then steps = { plan.steps[1] } end
        for _, it in ipairs(ns.Shopping(steps, plan.ctx)) do
            if it.source ~= "craft" and it.source ~= "none" then buy(it.id, ns.LeftToBuy(it, have(it.id)), it.price, kind) end
        end
    end
    shopBuy("initial")
    local initialSpent = res.spent
    -- header staleness: after buying, before any Recalc (the addon only re-renders on BAG_UPDATE_DELAYED)
    fire("BAG_UPDATE_DELAYED"); for _ = 1, 50 do local fn = table.remove(timers, 1); if not fn then break end; pcall(fn) end -- the real event path
    res.staleHeader = ns.plan.money.cash
    recalc("after initial buy")
    res.headerAfterBuy = ns.plan.money.cash
    res.shopAfterBuy = (shopLeft(ns.plan))
    res.learnAfterBuy = learnLeft(ns.plan)
    local makerOf = {}
    for spell, r in pairs(R) do if r[1] == LINE then makerOf[r[2]] = makerOf[r[2]] or spell end end
    local prevSig, prevNow, prevSteps, prevSpells
    local reloaded, changed = false, false
    local function craft(spell)
        local r = R[spell]
        for i = 1, #r[10], 2 do bags[r[10][i]] = have(r[10][i]) - r[10][i + 1] end
        bags[r[2]] = have(r[2]) + r[3]
        res.crafts = res.crafts + 1
        if rnd() < ns.Chance(r, SKILL) then SKILL = SKILL + 1 end
    end
    local function ensure(id, n, depth)
        while have(id) < n do
            local plan = ns.plan
            local made
            for _, it in ipairs(plan.shopping) do if it.id == id and it.source == "craft" then made = it.spell end end
            if made and depth < 3 then
                local r = R[made]
                for i = 1, #r[10], 2 do ensure(r[10][i], r[10][i + 1], depth + 1) end
                craft(made)
            else
                local unit = plan.ctx.buy(id) or 0
                buy(id, n - have(id), unit, "short")
            end
        end
    end
    local guard = 0
    while SKILL < TARGET and guard < 2000 do
        guard = guard + 1
        local plan = ns.plan
        local st = plan.steps[1]
        if not st or st.afterGap then res.stuck = SKILL; break end
        -- consistency: header vs Shopping (whole route) + trainer fees/tools still to pay
        local shop, ah, vend, craftRows, badVendor = shopLeft(plan)
        local learn, tools = learnLeft(plan), toolLeft(plan)
        local gap = plan.money.cash - (shop + learn + tools)
        if math.abs(gap) > math.abs(res.gapMax) then res.gapMax, res.gapAt = gap, SKILL end
        if #badVendor > 0 then res.badVendor = table.concat(badVendor, " ") end
        local s = sig(plan.steps)
        if prevSig then
            -- a finished step drops off the front; otherwise the rest of the route should stay the same
            local expect = {}
            for _, x in ipairs(prevSteps) do if x.to > SKILL then expect[#expect + 1] = { spell = x.spell, from = math.max(x.from, SKILL), to = x.to } end end
            if sig(expect) ~= s then res.routeChanges = res.routeChanges + 1 end
            local sp = spellsOnly(plan.steps)
            local expSp = spellsOnly(expect)
            if sp ~= expSp then
                res.spellChanges = res.spellChanges + 1
                res.spellLog = res.spellLog or {}
                if #res.spellLog < 4 then res.spellLog[#res.spellLog + 1] = SKILL .. ": [" .. expSp .. "] -> [" .. sp .. "]" end
            end
            if prevNow ~= st.spell and (prevSteps[1].to > SKILL) then res.nowFlips = res.nowFlips + 1 end
        end
        prevSig, prevNow, prevSteps = s, st.spell, plan.steps
        res.rows[#res.rows + 1] = string.format("skill %3d now %-6d cash %6d bags %6d shop %6d learn %5d  %s", SKILL, st.spell,
            math.floor(plan.money.cash), math.floor(plan.money.bags or 0), math.floor(shop), learn, s)
        -- price change mid-way
        if opts.priceChangeAt and not changed and SKILL >= opts.priceChangeAt then
            changed = true
            local beforeSpells, beforeShop = spellsOnly(plan.steps), {}
            for _, it in ipairs(plan.shopping) do beforeShop[it.id] = it.count end
            price[4234] = math.floor(price[4234] * 1.3)
            applyPrices(); recalc("price change")
            res.changeBefore, res.changeAfter, res.changeAt = beforeSpells, spellsOnly(ns.plan.steps), SKILL
            local need = {}
            for _, it in ipairs(ns.plan.shopping) do need[it.id] = it.count end
            res.strandedAtChange = {}
            for id, n in pairs(bags) do
                if n > (need[id] or 0) and beforeShop[id] and n > 0 then
                    local extra = n - (need[id] or 0)
                    res.strandedAtChange[#res.strandedAtChange + 1] = string.format("%s x%d", (I[id] and I[id][1]) or id, extra)
                end
            end
            prevSig, prevSteps = sig(ns.plan.steps), ns.plan.steps
            plan = ns.plan; st = plan.steps[1]
        end
        -- /reload mid-way: forget the plan and the panel state, keep saved variables
        if opts.reloadAt and not reloaded and SKILL >= opts.reloadAt then
            reloaded = true
            local before = sig(plan.steps)
            ns.plan = nil; ns.state = { line = nil, skill = 0, max = 0, target = nil }
            ns.PricesChanged()
            recalc("reload")
            res.reloadSame = sig(ns.plan.steps) == before
            if not res.reloadSame then res.reloadDiff = before .. "  =>  " .. sig(ns.plan.steps) end
            plan = ns.plan; st = plan.steps[1]
        end
        -- buy what's still missing (whole route), learn, craft once
        shopBuy("topup")
        recalc("after topup")
        plan = ns.plan; st = plan.steps[1]
        local r = R[st.spell]
        if not CraftPathCharDB.known[st.spell] then
            if r[8] == "t" then res.learnPaid = res.learnPaid + r[9]; res.spent = res.spent + r[9]
            elseif r[8] == "i" then if have(r[9]) > 0 then bags[r[9]] = have(r[9]) - 1 else buy(r[9], 1, plan.ctx.buy(r[9]) or 0, "short"); bags[r[9]] = bags[r[9]] - 1 end end
            CraftPathCharDB.known[st.spell] = true
            recalc("learned")
            plan = ns.plan
            if plan.steps[1].spell ~= st.spell then res.nowFlips = res.nowFlips + 1 end
            st = plan.steps[1]; r = R[st.spell]
        end
        for i = 1, #r[10], 2 do ensure(r[10][i], r[10][i + 1], 0) end
        craft(st.spell)
        recalc("craft " .. st.spell)
    end
    res.endSkill = SKILL
    -- leftovers: bought materials still in bags at the end
    local left, lines = 0, {}
    for id, n in pairs(bought) do
        local k = math.min(n, have(id))
        if k > 0 then left = left + k * ((ns.plan and ns.plan.ctx.buy(id)) or 0); lines[#lines + 1] = string.format("%s x%d", (I[id] and I[id][1]) or id, k) end
    end
    table.sort(lines)
    res.leftGold, res.leftList = left, table.concat(lines, ", ")
    res.initialSpent = initialSpent
    return res
end

-- ---------- scenarios ----------
local function g(c) return ns.Money(c, true) end
local function stats(t) table.sort(t); local s = 0; for _, v in ipairs(t) do s = s + v end; return t[1], s / #t, t[#t] end
local ONLY = os.getenv("SCEN")
local function scenario(name, base)
    if ONLY and name:sub(1, 1) ~= ONLY then return end
    out("=== %s ===", name)
    local spent, left, topups, crafts, flips, rchg, schg, short = {}, {}, {}, {}, {}, {}, {}, {}
    local r1
    for sd = 1, SEEDS do
        local o = {}; for k, v in pairs(base) do o[k] = v end; o.seed = sd
        local r = run(o)
        if #r.errors > 0 then out("seed %d ERRORS:%s%s", sd, NL, table.concat(r.errors, NL)); return end
        r1 = r1 or r
        spent[#spent + 1] = r.spent; left[#left + 1] = r.leftGold; topups[#topups + 1] = r.topupGold; crafts[#crafts + 1] = r.crafts
        flips[#flips + 1] = r.nowFlips; rchg[#rchg + 1] = r.routeChanges; schg[#schg + 1] = r.spellChanges; short[#short + 1] = r.shortGold
        if r.stuck then out("seed %d stuck at %d", sd, r.stuck) end
        if r.endSkill < TARGET then out("seed %d ended at %d", sd, r.endSkill) end
        if base.reloadAt and not r.reloadSame then out("seed %d RELOAD CHANGED ROUTE: %s", sd, r.reloadDiff) end
        if r.spellLog and sd <= 3 then out("seed %d recipe-order changes: %s", sd, table.concat(r.spellLog, " | ")) end
        if base.priceChangeAt and sd <= 3 then
            out("seed %d price +30%% at %d: [%s] -> [%s]; bags beyond new need: %s", sd, r.changeAt or -1, r.changeBefore or "?", r.changeAfter or "?",
                r.strandedAtChange and #r.strandedAtChange > 0 and table.concat(r.strandedAtChange, ", ") or "none")
        end
        if VERBOSE and sd == 1 then for _, row in ipairs(r.rows) do out("  %s", row) end end
    end
    out("first plan: cash %s (bags %s), spend %s, %d crafts, learn %s, shop %s", g(r1.firstCash), g(r1.firstBags), g(r1.firstSpend), r1.firstCrafts, g(r1.firstLearn), g(r1.firstShop))
    out("first route: %s", r1.firstRoute)
    out("after initial buy: stale header %s -> after Recalc %s; shop left %s; learn left %s", g(r1.staleHeader), g(r1.headerAfterBuy), g(r1.shopAfterBuy), g(r1.learnAfterBuy))
    out("max |header - (shop + learn + tools)|: %s at skill %s (seed 1)", g(r1.gapMax), tostring(r1.gapAt))
    if r1.badVendor then out("VENDOR ITEM ON AUCTION LIST: %s", r1.badVendor) end
    local a, m, b = stats(spent); out("gold spent: min %s avg %s max %s (first estimate %s)", g(a), g(m), g(b), g(r1.firstCash))
    a, m, b = stats(crafts); out("crafts: min %d avg %.1f max %d (plan %d)", a, m, b, r1.firstCrafts)
    a, m, b = stats(topups); out("extra buys after the first shopping trip: min %s avg %s max %s", g(a), g(m), g(b))
    a, m, b = stats(short); out("short at the crafting window (bought outside the list): min %s avg %s max %s", g(a), g(m), g(b))
    a, m, b = stats(left); out("leftover bought materials at 150: min %s avg %s max %s; seed 1: %s", g(a), g(m), g(b), r1.leftList ~= "" and r1.leftList or "none")
    a, m, b = stats(flips); out("NOW recipe flips mid-step: min %d avg %.2f max %d", a, m, b)
    a, m, b = stats(schg); out("recipe-order changes (not a finished step): min %d avg %.2f max %d", a, m, b)
    a, m, b = stats(rchg); out("step-boundary changes (incl. recipe changes): min %d avg %.2f max %d", a, m, b)
end

-- vendor rule unit checks
do
    CraftPathDB.scanned = { [2321] = { 95, NOW } }   -- 5% under the 1s vendor price: stays at the vendor
    local p, s = ns.Ctx().buy(2321); out("Fine Thread, own check 95c vs vendor 1s: %s %s", tostring(p), s)
    CraftPathDB.scanned = { [2321] = { 89, NOW } }   -- 11% under: auction
    p, s = ns.Ctx().buy(2321); out("Fine Thread, own check 89c: %s %s", tostring(p), s)
    CraftPathDB.scanned = {}
    Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function() return 50 end } } }
    p, s = ns.Ctx().buy(2321); out("Fine Thread, Auctionator 50c: %s %s", tostring(p), s)
    Auctionator = nil
end

scenario("A: own price check, buy whole route once, /reload at 131", { mode = "scan", reloadAt = 131 })
scenario("B: Auctionator/snapshot prices only", { mode = "external" })
scenario("C: buy only the next step each time", { mode = "scan", buy = "next" })
scenario("D: Heavy Leather +30% at 131 (after buying)", { mode = "scan", priceChangeAt = 131 })
scenario("E: starting with 35 Heavy Leather, 4 Fine Thread, 20 Medium Leather in bags", { mode = "scan", bags0 = { [4234] = 35, [2321] = 4, [2319] = 20 } })
