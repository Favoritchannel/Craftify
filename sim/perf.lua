-- CraftPath speed check: how long re-planning, the quest and the panel take, per profession and skill.
-- Run from <project>\addons:  fuscript -l lua _sim/perf.lua   (JIT off: closer to the game's plain Lua)
if jit and jit.off then jit.off() end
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

-- ---------- the measurements ----------
local CAP = 150
function GetProfessionInfo() return "Prof", 0, SKILL, CAP, 0, 0, LINE end
C_TradeSkillUI.GetBaseProfessionInfo = function() return { professionID = LINE, skillLevel = SKILL, maxSkillLevel = CAP } end
UnitLevel = function() return 60 end
C_Container = { GetContainerNumFreeSlots = function() return 16, 0 end }
for id, it in pairs(ns.ITEMS) do if it[3] > 0 then CraftPathDB.scanned[id] = { it[3], NOW } end end
ns.PricesChanged()
local P = ns.Panel
local function ms(fn, n)
    n = n or 5
    local worst, sum = 0, 0
    for _ = 1, n do
        local t = os.clock(); fn(); local d = (os.clock() - t) * 1000
        sum = sum + d; if d > worst then worst = d end
    end
    return sum / n, worst
end
local LINES = { 171, 164, 333, 202, 165, 197, 185, 129 }
local rows = {}
local function measure(label)
    local worstSel, worstQ, worstR, worstChain = 0, 0, 0, 0
    for _, line in ipairs(LINES) do
        LINE = line
        for _, sk in ipairs({ 1, 60, 120, 180, 240, 290 }) do
            SKILL = sk; CAP = sk < 75 and 75 or sk < 150 and 150 or sk < 225 and 225 or 300
            CraftPathCharDB.route = {}
            local _, w1 = ms(function() ns.Select(line) end, 3)
            local _, w2 = ms(function() ns.BuildQuest() end, 3)
            P.overview, P.picked = false, true; P:Show()
            local w3 = 0
            for _, tab in ipairs({ "quest", "route", "shop" }) do P.tab = tab; local _, w = ms(function() P.Render() end, 3); w3 = math.max(w3, w) end
            -- the chain after one craft: skill moves -> Select -> listeners (panel, tracker, farm marks)
            CraftPathCharDB.track = true
            local _, w4 = ms(function() ns.Select(line) end, 3)
            CraftPathCharDB.track = nil
            worstSel, worstQ, worstR, worstChain = math.max(worstSel, w1), math.max(worstQ, w2), math.max(worstR, w3), math.max(worstChain, w4)
            rows[#rows + 1] = string.format("%-8s line %3d skill %3d  select %6.1f  quest %6.1f  render %6.1f  chain %6.1f ms", label, line, sk, w1, w2, w3, w4)
        end
    end
    out("%s: worst select %.1f ms, quest %.1f ms, render %.1f ms, whole chain after a craft %.1f ms", label, worstSel, worstQ, worstR, worstChain)
end
measure("buy")
CraftPathCharDB.farm = true; ns.PricesChanged()
measure("farm")
CraftPathCharDB.farm = nil
if os.getenv("VERBOSE") == "1" then for _, r in ipairs(rows) do out(r) end end
table.sort(rows, function(a, b) return tonumber(a:match("chain%s+([%d%.]+)")) > tonumber(b:match("chain%s+([%d%.]+)")) end)
out("slowest:"); for i = 1, 6 do out("  " .. rows[i]) end
