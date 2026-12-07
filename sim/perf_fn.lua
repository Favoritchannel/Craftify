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
fire("ADDON_LOADED", "Craftify")
fire("PLAYER_LOGIN")
local R, I = ns.RECIPES, ns.ITEMS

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
