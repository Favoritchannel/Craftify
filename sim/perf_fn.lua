-- Craftify per-function speed + garbage (perf_fn.lua; setup copied from perf.lua).
-- Craftify speed check: how long re-planning, the quest and the panel take, per profession and skill.
-- Run from the repository root: lua5.1 sim/perf.lua
if jit and jit.off then jit.off() end
setfenv(1, _G)
io.stdout:setvbuf("no")
local NL = string.char(10)
local function out(...) io.write(string.format(...) .. NL) end
local SEEDS = tonumber(arg and arg[1]) or 20
local VERBOSE = os.getenv("VERBOSE") == "1"
local LINE, START, TARGET = 165, 113, 150

-- ---------- fake WoW API (copied from Craftify_ui_test.lua, trimmed) ----------
local fired, timers, bags = {}, {}, {}
local NOW = tonumber(os.getenv("NOW")) or 1800000000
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
function GetCoinTextureString(c) return CraftifyNS.Money(c, true) end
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
CraftifyNS = ns
local DIR = os.getenv("ADDON_DIR") or "Craftify" -- EQ=1 against a backup copy: same outputs?
for f in io.open(DIR .. "/Craftify.toc"):read("*a"):gmatch("[^\r\n]+") do
    if f:match("%.lua$") and not f:match("^#") then assert(loadfile(DIR .. "/" .. f))("Craftify", ns) end
end
if os.getenv("PATCH") == "1" then -- try the suggested fix in memory only: the <5-point merge applies to recipes you still have to buy
    local src = io.open("Craftify/Plan.lua"):read("*a")
    local fixed, n = src:gsub("if st%.to %- st%.from < 5 then", "if st.to - st.from < 5 and st.learn > 0 then")
    assert(n == 1, "patch target not found"); assert(loadstring(fixed))("Craftify", ns)
    out("PATCH: Plan.lua merge rule limited to st.learn > 0 (in memory)")
end
-- SV=<copy of SavedVariables/Craftify.lua> [SVC=<per-character copy>]: start from real saved data (never the live WTF files)
local function loadSV(path, name)
    if not path then return end
    local env = {}
    local chunk = assert(loadfile(path)); setfenv(chunk, env); chunk()
    _G[name] = env[name]
end
loadSV(os.getenv("SV"), "CraftifyDB"); loadSV(os.getenv("SVC"), "CraftifyCharDB")
-- EVENTS=1: what each game event costs: the handler itself, then every timer it set off (one timer = one frame's work)
local EVT = {}
local function flush()
    local total, worst, n = 0, 0, 0
    while timers[1] and n < 2000 do
        local fn = table.remove(timers, 1); n = n + 1
        local t = os.clock(); pcall(fn); local d = (os.clock() - t) * 1000
        total, worst = total + d, math.max(worst, d)
        if d >= 5 and VERBOSE then local i = debug.getinfo(fn, "S"); EVT[#EVT + 1] = string.format("    timer %s:%d %.1f ms", i.short_src:match("[^/\\]+$"), i.linedefined, d) end
    end
    return total, worst, n
end
local API = {}
local function countApi() -- every C_* namespace function and Auctionator's API counted by name (idempotent)
    local function wrap(tbl, prefix)
        for k, fn in pairs(tbl) do
            if type(fn) == "function" and not API[fn] then
                local name = prefix .. k
                local w = function(...) API[name] = (API[name] or 0) + 1; return fn(...) end
                API[w] = true; tbl[k] = w
            end
        end
    end
    for k, v in pairs(_G) do if type(k) == "string" and k:match("^C_") and type(v) == "table" then wrap(v, k .. ".") end end
    if Auctionator then wrap(Auctionator.API.v1, "Auctionator.") end
end
local function apiReport()
    local o = {}
    for k, n in pairs(API) do if type(k) == "string" then o[#o + 1] = k .. "=" .. n end end
    table.sort(o)
    for k in pairs(API) do if type(k) == "string" then API[k] = nil end end
    return #o > 0 and ("    game API: " .. table.concat(o, " ")) or nil
end
local function timed(label, e, ...)
    countApi()
    local at = #EVT + 1
    local t = os.clock()
    local done = {} -- a frame is in `fired` once per event it registered: call it once, as the game does
    for _, f in ipairs(fired) do
        if f._events[e] and f._scripts.OnEvent and not done[f] then
            done[f] = true
            local t1 = os.clock(); f._scripts.OnEvent(f, e, ...); local d = (os.clock() - t1) * 1000
            if d >= 5 and VERBOSE then local i = debug.getinfo(f._scripts.OnEvent, "S"); EVT[#EVT + 1] = string.format("    handler %s:%d %.1f ms", i.short_src:match("[^/\\]+$"), i.linedefined, d) end
        end
    end
    local h = (os.clock() - t) * 1000
    local total, worst, n = flush()
    table.insert(EVT, at, string.format("%-34s handler %8.1f ms | then %3d timers %8.1f ms, worst one %7.1f ms", label, h, n, total, worst))
    local a = apiReport(); if a and VERBOSE then EVT[#EVT + 1] = a end
end
timed("ADDON_LOADED", "ADDON_LOADED", "Craftify")
timed("PLAYER_LOGIN", "PLAYER_LOGIN")
timed("PLAYER_ENTERING_WORLD", "PLAYER_ENTERING_WORLD")
local R, I = ns.RECIPES, ns.ITEMS

if os.getenv("EVENTS") == "1" then
    local CAPE = 300
    function GetProfessionInfo() return "Prof", 0, SKILL, CAPE, 0, 0, LINE end
    GetProfessions = function() return 1 end
    UnitLevel = function() return 60 end
    LINE, SKILL = tonumber(os.getenv("LINE")) or 197, tonumber(os.getenv("SKILL")) or 250
    -- Auctionator present (the external price source): the first AH / profession open flushes the cost cache
    Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) local it = ns.ITEMS[id]; return it and it[3] > 0 and it[3] or nil end,
                                   GetAuctionAgeByItemID = function() return 0 end } } }
    -- the profession window: every recipe of the line, the way the client lists them
    local ids, calls = {}, 0
    for id, r in pairs(ns.RECIPES) do if r[1] == LINE then ids[#ids + 1] = id end end
    table.sort(ids)
    C_TradeSkillUI = {
        GetAllRecipeIDs = function() return ids end,
        GetRecipeInfo = function(id) calls = calls + 1; local r = ns.RECIPES[id]
            return { recipeID = id, name = "Recipe " .. id, learned = r[4] <= SKILL, maxTrivialLevel = r[7], categoryID = 1, numSkillUps = 1,
                     relativeDifficulty = SKILL < r[5] and 0 or SKILL < r[6] and 1 or SKILL < r[7] and 2 or 3 } end,
        GetRecipeSchematic = function(id) calls = calls + 1; local r = ns.RECIPES[id]; local slots = {}
            for k = 1, #r[10], 2 do slots[#slots + 1] = { reagents = { { itemID = r[10][k] } }, quantityRequired = r[10][k + 1] } end
            return { outputItemID = r[2], quantityMin = 1, quantityMax = 1, reagentSlotSchematics = slots } end,
        GetRecipeSourceText = function() return nil end,
        GetBaseProfessionInfo = function() return { professionID = LINE, skillLevel = SKILL, maxSkillLevel = CAPE } end }
    ProfessionsFrame = CreateFrame("Frame", "ProfessionsFrame"); ProfessionsFrame.CraftingPage = CreateFrame("Frame")
    AuctionHouseFrame = CreateFrame("Frame", "AuctionHouseFrame")
    local browse = {}
    for id in pairs(ns.WritSeedIds()) do if #browse < 30 then browse[#browse + 1] = { itemKey = { itemID = id }, minPrice = 5000, totalQuantity = 3 } end end
    for id in pairs(ns.ITEMS) do if #browse < 100 then browse[#browse + 1] = { itemKey = { itemID = id }, minPrice = 100, totalQuantity = 20 } end end
    C_AuctionHouse.GetBrowseResults = function() return browse end
    local names = {}
    C_Item.GetItemNameByID = function(id) local w = ns.WritSeedIds()[id]; return w and ("Craftsman's Writ: item " .. id) or ("item" .. id) end
    for round = 1, 2 do
        local tag = round == 1 and " (first)" or " (again)"
        AuctionHouseFrame:Show(); timed("AUCTION_HOUSE_SHOW" .. tag, "AUCTION_HOUSE_SHOW")
        timed("AH_BROWSE_RESULTS_UPDATED" .. tag, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
        countApi(); local t = os.clock(); pcall(ns.PullAuctionator); local d = (os.clock() - t) * 1000; local tot, worst = flush()
        EVT[#EVT + 1] = string.format("%-34s handler %8.1f ms | then timers %8.1f ms, worst one %7.1f ms", "Auctionator DB update" .. tag, d, tot, worst)
        local a = apiReport(); if a and VERBOSE then EVT[#EVT + 1] = a end
        AuctionHouseFrame:Hide(); timed("AUCTION_HOUSE_CLOSED" .. tag, "AUCTION_HOUSE_CLOSED")
        calls = 0
        ProfessionsFrame:Show(); timed("TRADE_SKILL_SHOW" .. tag, "TRADE_SKILL_SHOW")
        for _ = 1, 3 do timed("TRADE_SKILL_LIST_UPDATE x1" .. tag, "TRADE_SKILL_LIST_UPDATE") end
        EVT[#EVT + 1] = string.format("  recipe API calls while the window was open: %d (%d recipes)", calls, #ids)
        ProfessionsFrame:Hide()
    end
    for _, l in ipairs(EVT) do out(l) end
    if os.getenv("SV_OUT") then -- the saved data as the game would write it, after this session's migration
        local function key(k) return type(k) == "string" and ('["' .. k .. '"]') or ("[" .. tostring(k) .. "]") end
        local function ser(v, o)
            if type(v) ~= "table" then o[#o + 1] = type(v) == "string" and string.format("%q", v) or tostring(v); return end
            o[#o + 1] = "{\r\n"
            local n = #v
            for i = 1, n do ser(v[i], o); o[#o + 1] = ",\r\n" end
            for k, x in pairs(v) do if not (type(k) == "number" and k >= 1 and k <= n and k % 1 == 0) then o[#o + 1] = key(k) .. " = "; ser(x, o); o[#o + 1] = ",\r\n" end end
            o[#o + 1] = "}"
        end
        local o = { "CraftifyDB = " }; ser(CraftifyDB, o)
        local f = io.open(os.getenv("SV_OUT"), "wb"); f:write(table.concat(o)); f:close()
        local sizes = {}
        for k, v in pairs(CraftifyDB) do local b = {}; ser(v, b); sizes[#sizes + 1] = { k, #table.concat(b) } end
        table.sort(sizes, function(a, b) return a[2] > b[2] end)
        out("account saved data: %d KB", math.floor(#table.concat(o) / 1024))
        for i = 1, math.min(8, #sizes) do out("  %-14s %7d KB", sizes[i][1], math.floor(sizes[i][2] / 1024)) end
    end
    return
end
-- ---------- the measurements ----------
local CAP = 150
function GetProfessionInfo() return "Prof", 0, SKILL, CAP, 0, 0, LINE end
C_TradeSkillUI.GetBaseProfessionInfo = function() return { professionID = LINE, skillLevel = SKILL, maxSkillLevel = CAP } end
UnitLevel = function() return 60 end
C_Container = { GetContainerNumFreeSlots = function() return 16, 0 end }
for id, it in pairs(ns.ITEMS) do if it[3] > 0 then CraftifyDB.scanned[id] = { it[3], NOW } end end
ns.PricesChanged()

-- ---------- per-function timing and garbage ----------
-- Each function is called N times per (profession, skill); time = os.clock total / calls; garbage = KB allocated per call
-- with the collector stopped. PROFILE=1 adds a line-sampling profile of the Select chain.
local N = tonumber(os.getenv("N")) or 3
local SKILLS = { 1, 60, 120, 180, 240, 290 }
local LINES = { 171, 164, 333, 202, 165, 197, 185, 129 }
local stats = {}
local ONLY = os.getenv("ONLY")
local function bench(name, fn)
    if ONLY and name ~= ONLY then return end
    collectgarbage("collect"); collectgarbage("stop")
    local k0, t0 = collectgarbage("count"), os.clock()
    BENCH_ON = true
    for _ = 1, N do fn() end
    BENCH_ON = false
    local dt, dk = os.clock() - t0, collectgarbage("count") - k0
    collectgarbage("restart")
    local s = stats[name] or { t = 0, kb = 0, n = 0 }
    s.t, s.kb, s.n = s.t + dt, s.kb + dk, s.n + N
    stats[name] = s
end
local function runAll()
    for _, line in ipairs(LINES) do
        LINE = line
        for _, sk in ipairs(SKILLS) do
            SKILL = sk; CAP = sk < 75 and 75 or sk < 150 and 150 or sk < 225 and 225 or 300
            CraftifyCharDB.route = {}
            ns.Select(line)
            bench("Select(Recalc)", function() ns.Select(line) end)
            local plan = ns.plan
            local tgt = plan.to
            bench("LevelPlan", function() ns.LevelPlan(line, math.max(1, sk), tgt, plan.ctx) end)
            bench("Shopping", function() ns.Shopping(plan.steps, plan.ctx) end)
            bench("BuildQuest(nocache)", function() ns.questCache = nil; ns.BuildQuest() end)
            bench("BuildQuest(cached)", function() ns.BuildQuest() end)
            bench("CostTable", function() ns.CostTable(line, ns.Memo and ns.Memo(ns.Ctx(true)) or ns.Ctx(true)) end)
        end
    end
end
local function report(label)
    local names = {}
    for k in pairs(stats) do names[#names + 1] = k end
    table.sort(names)
    for _, k in ipairs(names) do local s = stats[k]; out("%-8s %-20s %8.3f ms/call %9.1f KB/call", label, k, s.t * 1000 / s.n, s.kb / s.n) end
end

if os.getenv("EQ") == "1" then -- dump every output to compare two versions (numbers to 9 significant digits)
    local buf = {}
    local function ser(v, seen)
        local t = type(v)
        if t == "number" then return string.format("%.9g", v) end
        if t ~= "table" then return tostring(v) end
        if seen[v] then return "<cycle>" end
        seen[v] = true
        local keys = {}
        for k, x in pairs(v) do if type(x) ~= "function" and k ~= "ctx" and k ~= "r" and k ~= "parts" then keys[#keys + 1] = k end end
        table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
        local o = {}
        for _, k in ipairs(keys) do o[#o + 1] = tostring(k) .. "=" .. ser(v[k], seen) end
        seen[v] = nil
        return "{" .. table.concat(o, ",") .. "}"
    end
    for pass = 1, 2 do
        if pass == 2 then CraftifyCharDB.farm = true; ns.PricesChanged() end
        for _, line in ipairs(LINES) do
            LINE = line
            for _, sk in ipairs({ 1, 30, 60, 90, 120, 150, 180, 210, 240, 270, 290 }) do
                SKILL = sk; CAP = sk < 75 and 75 or sk < 150 and 150 or sk < 225 and 225 or 300
                CraftifyCharDB.route = {}
                ns.Select(line); ns.Select(line)
                local p = ns.plan
                local tag = pass .. " " .. line .. " " .. sk
                buf[#buf + 1] = tag .. " plan " .. ser({ steps = p.steps, total = p.total, shopping = p.shopping, costs = p.costs, money = p.money, rare = p.rare, vendorOnly = p.vendorOnly, noDE = p.noDE }, {})
                ns.questCache = nil
                buf[#buf + 1] = tag .. " quest " .. ser(ns.BuildQuest(), {})
                buf[#buf + 1] = tag .. " alt " .. ser(ns.Alternatives(line, math.max(1, sk), p.ctx, 6), {})
                local fs, ft = ns.LevelPlan(line, math.max(1, sk), 300, ns.Ctx(true))
                buf[#buf + 1] = tag .. " fresh " .. ser({ fs, ft }, {})
                buf[#buf + 1] = tag .. " profit " .. ser(ns.ProfitIdeasNow(line, sk), {})
            end
        end
    end
    local f = io.open(os.getenv("EQ_OUT") or "_sim/eq_out.txt", "w"); f:write(table.concat(buf, "\n")); f:close()
    out("EQ dump: %d lines", #buf)
    return
end

if os.getenv("GARB") == "1" then -- inclusive KB and ms per ns function during the Select chain (wrapping in place)
    local acc = {}
    local names = {}
    for w in (os.getenv("FNS") or "Recalc,LevelPlan,Shopping,PlanMoney,RareRecipes,Ctx,MakeCtx,RecipeCost,Changed,PriceAge,AddRanks,CostTable,BuildQuest,TrackerUpdate,FarmNeedUpdate,JourneyCheck,Skill,Log"):gmatch("[^,]+") do names[#names + 1] = w end
    for _, nm in ipairs(names) do
        local f = ns[nm]
        if f then
            local a = { kb = 0, t = 0, n = 0, depth = 0 }
            acc[nm] = a
            ns[nm] = function(...)
                a.depth = a.depth + 1
                local k0, t0 = collectgarbage("count"), os.clock()
                local r = { f(...) }
                if a.depth == 1 then a.kb, a.t = a.kb + collectgarbage("count") - k0, a.t + os.clock() - t0 end
                a.n = a.n + 1; a.depth = a.depth - 1
                return unpack(r)
            end
        end
    end
    collectgarbage("stop")
    local calls = 0
    for _, line in ipairs(LINES) do
        LINE = line
        for _, sk in ipairs({ 1, 60, 120, 180, 240, 290 }) do
            SKILL = sk; CAP = sk < 75 and 75 or sk < 150 and 150 or sk < 225 and 225 or 300
            CraftifyCharDB.route = {}
            ns.Select(line)
            for _ = 1, 5 do ns.Select(line); calls = calls + 1 end
            collectgarbage("collect"); collectgarbage("stop")
        end
    end
    for _, nm in ipairs(names) do local a = acc[nm]; if a then out("%-16s %8d calls %9.1f KB/select %8.3f ms/select", nm, a.n, a.kb / calls, a.t * 1000 / calls) end end
    return
end
if os.getenv("PROFILE") == "1" then
    local hits = {}
    debug.sethook(function()
        local info = BENCH_ON and debug.getinfo(2, "Sl")
        if info then local key = info.short_src:sub(-14) .. ":" .. (os.getenv("BYFN") == "1" and info.linedefined or info.currentline or 0); hits[key] = (hits[key] or 0) + 1 end
    end, "", 1000)
    runAll()
    debug.sethook()
    local keys = {}
    for k, v in pairs(hits) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return hits[a] > hits[b] end)
    for i = 1, math.min(40, #keys) do out("%6d %s", hits[keys[i]], keys[i]) end
    return
end
runAll(); report("buy")
stats = {}
CraftifyCharDB.farm = true; ns.PricesChanged()
runAll(); report("farm")
CraftifyCharDB.farm = nil
