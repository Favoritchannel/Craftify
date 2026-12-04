-- CraftPath player simulation, every profession 1 -> 300, following the QUEST (ns.BuildQuest) step by step.
-- Run from <project>\addons:
--   "C:\Program Files\Blackmagic Design\DaVinci Resolve\fuscript.exe" -l lua _sim/sim300.lua [lines] [seeds] [scenarios]
--   lines: comma list (default all 8: 171,164,333,202,165,197,185,129); seeds default 10; scenarios e.g. P0,P3 (default all)
-- env: JITOFF=1 (closer to WoW's plain Lua 5.1 for the timings), VERBOSE=1 (per-action log of seed 1),
--      KEEPTOOLS=1 (don't follow a "sell" objective for a tool the route still needs),
--      NOCREDIT=1 (A/B: Plan.lua's own-stock credit switched off in memory)
-- Reads the addon from CraftPath/ (never writes there). Information only, like the addon.
setfenv(1, _G)
io.stdout:setvbuf("no")
if os.getenv("JITOFF") == "1" and jit then jit.off() end
local NL = string.char(10)
local function out(...) io.write(string.format(...) .. NL) end
local LINES = { 171, 164, 333, 202, 165, 197, 185, 129 }
if arg and arg[1] and arg[1] ~= "all" then LINES = {}; for x in arg[1]:gmatch("%d+") do LINES[#LINES + 1] = tonumber(x) end end
local SEEDS = tonumber(arg and arg[2]) or 10
local ONLY = {}
if arg and arg[3] then for x in arg[3]:gmatch("P%d") do ONLY[x] = true end end
local VERBOSE = os.getenv("VERBOSE") == "1"
local KEEPTOOLS = os.getenv("KEEPTOOLS") == "1" -- the player ignores the quest's "sell" for a tool the route still needs (to see past that bug)
local TARGET = 300

-- ---------- fake WoW API ----------
local fired, timers, bags = {}, {}, {}
local NOW = 1800000000
local LINE, SKILL, CAP = 165, 1, 75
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
function UnitLevel() return 60 end
function GetMoney() return 0 end
function GetRealZoneText() return "Orgrimmar" end
function GetCoinTextureString(c) return CraftPathNS.Money(c, true) end
function GetProfessions() return 1 end
function GetProfessionInfo() return "Prof", 0, SKILL, CAP, 0, 0, LINE end
C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end,
            NewTicker = function() return { Cancel = function() end } end,
            NewTimer = function() return { Cancel = function() end } end }
C_Item = { GetItemIconByID = function() return 134400 end, GetItemQualityByID = function() return 1 end,
           GetItemNameByID = function(id) return "item" .. id end, GetItemCount = function(id) return bags[id] or 0 end,
           GetItemInfo = function(id) return "item" .. id, nil, 1, 1, 1, "", "", 20 end }
C_Container = { GetContainerNumFreeSlots = function() return 16, 0 end } -- plenty of room: bag space is not under test
C_Spell = { GetSpellName = function(id) return "Spell " .. id end, GetSpellTexture = function() return 136243 end }
C_TradeSkillUI = { GetAllRecipeIDs = function() return {} end, GetRecipeInfo = function() return nil end,
                   GetBaseProfessionInfo = function() return { professionID = LINE, skillLevel = SKILL, maxSkillLevel = CAP } end }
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
for _, k in ipairs({ "MARKET_SHARE", "EFFORT", "CAPITAL", "LUCK_Z", "LEARN_SPREAD", "OWN_MIN", "HOLD", "STICKY", "SPARE_MAX_PRICE", "MARGIN_SHARE", "MARGIN_MIN" }) do -- A/B tuning from the environment (in memory)
    if os.getenv(k) then ns[k] = tonumber(os.getenv(k)); out("tuning: %s = %s", k, os.getenv(k)) end
end
if os.getenv("NOTRIP") == "1" then ns.VendorTrip = function() return 0 end; out("NOTRIP: vendor trip penalty off (in memory)") end
if os.getenv("NOCREDIT") == "1" then -- A/B: Plan.lua's stock credit off (in memory only; the addon files are not touched)
    local src = io.open("CraftPath/Plan.lua"):read("*a")
    local fixed, n = src:gsub("pool%[id%] = %(not kept%[id%] and ctx%.have and ctx%.have%(id%)%) or 0", "pool[id] = 0")
    assert(n == 1, "NOCREDIT patch target not found"); assert(loadstring(fixed))("CraftPath", ns)
    out("NOCREDIT: Plan.lua stock credit disabled (in memory)")
end
fire("ADDON_LOADED", "CraftPath")
fire("PLAYER_LOGIN")
local R, I = ns.RECIPES, ns.ITEMS

-- ---------- helpers ----------
local seed = 1
local function rnd() seed = (seed * 1103515245 + 12345) % 2147483648; return seed / 2147483648 end
local function have(id) return bags[id] or 0 end
local function name(id) return (I[id] and I[id][1] or "?") .. "#" .. id end
local function g(c) return ns.Money(c, true) end
local function sig(steps) local t = {}; for _, s in ipairs(steps) do if not s.afterGap then t[#t + 1] = s.spell .. "@" .. s.from .. "-" .. s.to end end; return table.concat(t, " ") end
local function spellsOnly(steps) local t = {}; for _, s in ipairs(steps) do if not s.afterGap then t[#t + 1] = s.spell end end; return table.concat(t, ",") end

-- every item a line can touch: products, reagents, recipe items, tools, and reagents of the in-between recipes (2 deep)
local makerOf = {}
for spell, r in pairs(R) do if r[2] > 0 and not makerOf[r[2]] then makerOf[r[2]] = spell end end
local function lineItems(line)
    local ids = { [5956] = true, [6219] = true, [9149] = true, [6218] = true, [6339] = true, [11130] = true, [11145] = true, [16207] = true }
    local function addRecipe(r, depth)
        ids[r[2]] = true
        if r[8] == "i" then ids[r[9]] = true end
        for i = 1, #r[10], 2 do
            local id = r[10][i]
            ids[id] = true
            local m = depth < 2 and makerOf[id]
            if m then addRecipe(R[m], depth + 1) end
        end
    end
    for _, r in pairs(R) do if r[1] == line then addRecipe(r, 0) end end
    local price = {}
    for id in pairs(ids) do local it = I[id]; if it and it[3] > 0 then price[id] = it[3] end end
    return price
end

-- ---------- one player run ----------
local SC = { P0 = "snapshot as own check", P1 = "top AH mat +60% at ~100", P2 = "top AH mat -50% at ~150",
             P3 = "an AH mat disappears at ~200", P4 = "all AH +25% from start", P5 = "own farm (one trip at a time)" }
local function run(line, scen, sd, BASE)
    seed = sd * 7919 + line
    LINE, SKILL, CAP = line, 1, 75
    NOW = NOW + 1000
    for k in pairs(bags) do bags[k] = nil end
    CraftPathDB.scanned, CraftPathDB.sellMode, CraftPathDB.onlyNow, CraftPathDB.auctionatorAt = {}, nil, nil, nil
    CraftPathCharDB.known, CraftPathCharDB.targets, CraftPathCharDB.route, CraftPathCharDB.quest = {}, { [line] = TARGET }, {}, nil
    CraftPathCharDB.mail, CraftPathCharDB.farm, CraftPathCharDB.matMode = nil, scen == "P5" or nil, nil
    for spell, r in pairs(R) do if r[1] == line and r[8] == "s" then CraftPathCharDB.known[spell] = true end end
    ns.questCache = nil
    local price = {}
    for id, p in pairs(BASE) do price[id] = scen == "P4" and math.floor(p * 1.25) or p end
    for id, p in pairs(price) do CraftPathDB.scanned[id] = { p, NOW } end
    ns.PricesChanged()

    local res = { spent = 0, rankGold = 0, income = 0, visits = 0, trips = 0, crafts = 0, makes = 0, restruct = 0, quiet = 0, flips = {},
                  quietWhy = {}, findings = {}, tSel = {}, tQ = {}, short = 0, shortGold = 0, iters = 0, farmTrips = 0, maxKills = 0 }
    local bought, paid = {}, {}
    local function find(kind, key, text) -- one entry per kind+key per run
        local k = kind .. "|" .. key
        if not res.findings[k] then res.findings[k] = { kind = kind, text = text, skill = SKILL } end
    end
    local log = {}
    local function L(...) if VERBOSE and sd == 1 then log[#log + 1] = string.format(...) end end
    local priceEvent = false -- set at a price shock, cleared after the next re-plan
    local prev -- previous plan steps (copied)
    local function copySteps(steps) local t = {}; for i, s in ipairs(steps) do t[i] = { spell = s.spell, from = s.from, to = s.to, afterGap = s.afterGap } end; return t end
    local function select(why)
        local t0 = os.clock()
        local ok, err = xpcall(function() ns.Select(line) end, debug.traceback)
        res.tSel[#res.tSel + 1] = (os.clock() - t0) * 1000
        if not ok then res.err = why .. ": " .. tostring(err); return false end
        local plan = ns.plan
        if plan.total.gaps[1] and plan.total.gaps[1] < TARGET then find("gap", tostring(plan.total.gaps[1]), "route has no usable recipe at skill " .. plan.total.gaps[1]) end
        if prev then
            local expect = {}
            for _, x in ipairs(prev) do if x.to > SKILL and not x.afterGap then expect[#expect + 1] = { spell = x.spell, from = math.max(x.from, SKILL), to = x.to } end end
            if spellsOnly(expect) ~= spellsOnly(plan.steps) then
                res.restruct = res.restruct + 1
                if not priceEvent then res.quiet = res.quiet + 1; res.quietWhy[why] = (res.quietWhy[why] or 0) + 1 end
                local a, b = expect[1], plan.steps[1]
                if a and b and a.spell ~= b.spell and not priceEvent then
                    res.flips[#res.flips + 1] = string.format("skill %d after %s: now %d(%d-%d) -> %d(%d-%d)", SKILL, why, a.spell, a.from, a.to, b.spell, b.from, b.to)
                    L("FLIP %s", res.flips[#res.flips])
                end
                if VERBOSE and sd == 1 then L("RESTRUCT at %d after %s%s: [%s] -> [%s]", SKILL, why, priceEvent and " (price)" or "", spellsOnly(expect), spellsOnly(plan.steps))
                end
            end
        end
        prev = copySteps(plan.steps)
        priceEvent = false
        return true
    end
    local function quest()
        local t0 = os.clock()
        local ok, q = xpcall(function() return ns.BuildQuest() end, debug.traceback)
        res.tQ[#res.tQ + 1] = (os.clock() - t0) * 1000
        if not ok then res.err = "BuildQuest: " .. tostring(q); return nil end
        ns.QuestTrack(q) -- the quest tab tracks it on every render, like in game
        return q
    end
    local function buy(id, n, unit)
        bags[id] = have(id) + n
        bought[id] = (bought[id] or 0) + n
        paid[id] = (paid[id] or 0) + unit * n
        res.spent = res.spent + unit * n
        if ns.CommitRoute and ns.plan then ns.CommitRoute() end -- the game commits the route on a route-material purchase (Core.lua onBought)
    end
    local function craftOnce(spell)
        local r = R[spell]
        for i = 1, #r[10], 2 do bags[r[10][i]] = have(r[10][i]) - r[10][i + 1] end
        if r[2] > 0 then bags[r[2]] = have(r[2]) + r[3] end
        if r[1] == line then
            if SKILL >= CAP then find("capcraft", tostring(spell), "crafted " .. spell .. " at the rank cap " .. CAP .. " (no skill possible)") end
            if SKILL < CAP and rnd() < ns.Chance(r, SKILL) then SKILL = SKILL + 1 end
        end
        for _, tid in ipairs(ns.ToolItems(spell)) do
            if have(tid) <= 0 then find("tool", tostring(tid), "crafted " .. spell .. " without tool " .. name(tid) .. " in bags (quest never asked for it)") end
        end
    end

    if not select("start") then return res end
    local p0 = ns.plan
    res.estCash, res.estNet, res.estCrafts = p0.money.cash, p0.money.net, p0.total.crafts
    res.firstRoute = sig(p0.steps)
    local shock = { P1 = 100, P2 = 150, P3 = 200 }
    local shocked = false
    local stall, lastSkill = 0, SKILL

    while SKILL < TARGET do
        res.iters = res.iters + 1
        if res.iters > 40000 then res.stuck = { SKILL, "loop: 40000 actions" }; break end
        if SKILL == lastSkill then stall = stall + 1 else stall, lastSkill = 0, SKILL end
        if stall > 3000 then res.stuck = { SKILL, "loop: 3000 actions without a skill point" }; break end
        -- price shocks
        if shock[scen] and not shocked and SKILL >= shock[scen] then
            shocked = true
            local plan = ns.plan
            local target
            if scen == "P3" then -- the auction material the rest of the route spends most on
                local best = 0
                for _, it in ipairs(plan.shopping) do if (it.source == "ah") and it.total > best then best, target = it.total, it.id end end
            else -- the auction material bought most (gold) so far
                local best = 0
                for id, gp in pairs(paid) do local s = CraftPathDB.scanned[id]; if s and s[1] and not ns.Vendor(id, "H") and gp > best then best, target = gp, id end end
            end
            if target then
                local beforeNeed = {}
                for _, it in ipairs(plan.shopping) do beforeNeed[it.id] = it.count end
                NOW = NOW + 60
                if scen == "P1" then price[target] = math.floor(price[target] * 1.6)
                elseif scen == "P2" then price[target] = math.floor(price[target] * 0.5)
                else price[target] = false end
                CraftPathDB.scanned[target] = { price[target], NOW }
                ns.PricesChanged(); priceEvent = true
                local spBefore = spellsOnly(plan.steps)
                if not select("price shock") then break end
                local need = {}
                for _, it in ipairs(ns.plan.shopping) do need[it.id] = it.count end
                local wasted, wl = 0, {}
                for id, n in pairs(bags) do
                    local extra = math.min(n, bought[id] or 0) - (need[id] or 0)
                    if extra > 0 and beforeNeed[id] then
                        local unit = (paid[id] or 0) / math.max(1, bought[id])
                        wasted = wasted + extra * unit; wl[#wl + 1] = string.format("%s x%d", name(id), extra)
                    end
                end
                res.shock = { at = SKILL, item = target, before = spBefore, after = spellsOnly(ns.plan.steps), wasted = wasted, list = table.concat(wl, ", ") }
            end
        end
        local q = quest()
        if not q then res.stuck = res.stuck or { SKILL, res.err or "no quest (plan has no step: " .. (ns.plan and ns.plan.total.gaps[1] and "gap at " .. ns.plan.total.gaps[1] or "?") .. ")" }; break end
        local plan = ns.plan
        local O = q.objectives
        if os.getenv("DUMPQ") and tonumber(os.getenv("DUMPQ")) == SKILL and sd == 1 and (res.dumped or 0) < 6 then -- debug: the quest at one skill
            res.dumped = (res.dumped or 0) + 1
            local t = {}
            for _, o in ipairs(O) do t[#t + 1] = o.kind .. ":" .. tostring(o.id or o.spell) .. " " .. tostring(o.got) .. "/" .. tostring(o.need) .. (o.done and "v" or "") .. (o.ahead and (" +" .. o.ahead) or "") end
            out("Q@%d %s", SKILL, table.concat(t, " | "))
        end
        -- sanity checks on what the quest asks
        local onRoute, routeMats, between = {}, {}, {}
        for _, s in ipairs(plan.steps) do onRoute[s.spell] = true; local r = R[s.spell]; for k = 1, #r[10], 2 do routeMats[r[10][k]] = true end end
        for _, it in ipairs(plan.shopping) do if it.source == "craft" then between[it.id] = true end end
        for _, o in ipairs(O) do
            if o.kind == "learn" and not onRoute[o.spell] then find("offroute", tostring(o.spell), "learn " .. o.spell .. " not on the route") end
            if (o.kind == "ah" or o.kind == "vendor") and not o.done and have(o.id) >= o.need then find("owned", tostring(o.id), o.kind .. " buy " .. name(o.id) .. " already owned " .. have(o.id) .. "/" .. o.need) end
            if o.kind == "ah" then
                local vp = ns.Vendor(o.id, "H")
                if vp then vp = vp + math.floor(ns.VendorTrip(o.id, "H", "Orgrimmar") / 20) end -- a far vendor's trip share (Prices.lua)
                if vp then
                    local ap = plan.ctx.auctionPrice(o.id)
                    if not (ap and ap <= vp * ns.VENDOR_EDGE) then find("vendorah", tostring(o.id), "auction buy of vendor item " .. name(o.id) .. " (vendor " .. vp .. ", ah " .. tostring(ap) .. ")") end
                end
            end
            if o.kind == "sell" then
                for _, s in ipairs(plan.steps) do for _, tid in ipairs(ns.ToolItems(s.spell)) do
                    if tid == o.id then find("selltool", tostring(o.id), "sell " .. name(o.id) .. ", a tool route step " .. s.spell .. " still needs") end
                end end
            end
            if o.kind == "sell" and not o.surplus and not o.unused and not o.keep and (between[o.id] or routeMats[o.id]) then find("sellmat", tostring(o.id), "sell " .. name(o.id) .. " which the route still uses") end
            if o.kind == "make" and R[o.spell][1] ~= line then find("otherprof", tostring(o.spell), "make " .. name(o.id) .. " needs another profession (spell " .. o.spell .. ", line " .. R[o.spell][1] .. ")") end
            if o.kind == "craft" and not CraftPathCharDB.known[o.spell] and R[o.spell][8] ~= "t" and R[o.spell][8] ~= "i" then find("unknowncraft", tostring(o.spell), "craft of unlearnable " .. o.spell) end
        end
        local acted
        -- 1) trainer: rank, recipes, hand-in
        local trained = {}
        for _, o in ipairs(O) do
            if not o.done and (o.kind == "rank" or (o.kind == "turnin" and o.ready)) then
                if o.cap and o.cap > CAP then CAP = o.cap; res.rankGold = res.rankGold + ns.RankCost(line, o.cap); trained[#trained + 1] = "rank " .. o.cap end
            elseif not o.done and o.kind == "learn" then
                local r = R[o.spell]
                if SKILL < r[4] then find("learnearly", tostring(o.spell), "learn " .. o.spell .. " needs skill " .. r[4]) else
                    CraftPathCharDB.known[o.spell] = true; res.spent = res.spent + (o.cost or 0); trained[#trained + 1] = tostring(o.spell) end
            end
        end
        if #trained > 0 then res.visits = res.visits + 1; L("%3d trainer: %s", SKILL, table.concat(trained, " ")); acted = "trainer" end
        -- 2) one shopping trip: everything the stretch's buy objectives still miss
        if not acted then
            local got, none = {}, {}
            for _, o in ipairs(O) do
                if not o.done and (o.kind == "ah" or o.kind == "vendor") then
                    local unit = plan.ctx.buy(o.id)
                    local n = o.need - (o.got or 0)
                    if not unit then none[#none + 1] = name(o.id)
                    elseif n > 0 then buy(o.id, n, unit); got[#got + 1] = name(o.id) .. " x" .. n end
                end
            end
            local kills = 0 -- own farm: one trip gets what the stage's farm objectives miss
            for _, o in ipairs(O) do
                if not o.done and o.kind == "farm" then
                    local n = o.need - (o.got or 0)
                    if n > 0 then
                        bags[o.id] = (bags[o.id] or 0) + n; got[#got + 1] = "farm " .. name(o.id) .. " x" .. n
                        kills = kills + (o.best and o.best.chance > 0 and n * 100 / o.best.chance or 0)
                    end
                end
            end
            if kills > 0 then res.farmTrips = res.farmTrips + 1; res.maxKills = math.max(res.maxKills, kills) end
            if #none > 0 then find("unbuyable", table.concat(none, ","), "buy objective with no price: " .. table.concat(none, ", ")) end
            if #got > 0 then res.trips = res.trips + 1; L("%3d buy: %s", SKILL, table.concat(got, ", ")); acted = "buy" end
        end
        -- 3) patterns from the bags
        if not acted then
            for _, o in ipairs(O) do
                if not o.done and o.kind == "pattern" then
                    if have(o.id) > 0 and SKILL >= R[o.spell][4] then bags[o.id] = have(o.id) - 1; CraftPathCharDB.known[o.spell] = true; acted = "pattern"; L("%3d pattern %d", SKILL, o.spell)
                    elseif have(o.id) > 0 and SKILL < R[o.spell][4] then find("patternearly", tostring(o.spell), "pattern " .. o.spell .. " in the quest at skill " .. SKILL .. " < " .. R[o.spell][4]) end
                end
            end
        end
        if acted then
            if not select(acted) then break end
        else
            -- 4) sell what the quest says to sell
            local isTool = {}
            if KEEPTOOLS then for _, s in ipairs(plan.steps) do for _, tid in ipairs(ns.ToolItems(s.spell)) do isTool[tid] = true end end end
            for _, o in ipairs(O) do
                if not o.done and o.kind == "sell" and not o.keep and not o.surplus and have(o.id) >= o.need and not isTool[o.id] then bags[o.id] = have(o.id) - o.need; res.income = res.income + (o.each or 0) * o.need end
            end
            -- 5) one craft: an in-between item the quest asks to make, else the current step
            local spell, why
            for _, o in ipairs(O) do
                if not spell and not o.done and o.kind == "make" then
                    local r, ok = R[o.spell], true
                    for k = 1, #r[10], 2 do if have(r[10][k]) < r[10][k + 1] then ok = false end end
                    if ok then spell, why = o.spell, "make" end
                end
            end
            if not spell then
                for _, o in ipairs(O) do if not spell and not o.done and o.kind == "craft" then spell, why = o.spell, "craft" end end
            end
            if not spell then
                local open = {}
                for _, o in ipairs(O) do if not o.done then open[#open + 1] = o.kind .. (o.id and (":" .. o.id) or "") .. (o.ready == false and "(not ready)" or "") end end
                res.stuck = { SKILL, "quest with no actionable objective (cap " .. CAP .. ", open: " .. (#open > 0 and table.concat(open, " ") or "none") ..
                              ", stop " .. tostring(q.stopWhy) .. " " .. tostring(q.stopCap or q.stopSpell) .. ")" }
                break
            end
            local r = R[spell]
            if not CraftPathCharDB.known[spell] then find("craftunknown", tostring(spell), "quest says craft " .. spell .. " but it is not learned (how " .. r[8] .. ", skill " .. r[4] .. ")"); CraftPathCharDB.known[spell] = true end
            if why == "craft" then -- reagents for the step: make missing in-between items, else buy outside the quest (a finding)
                local function ensure(id, n, depth)
                    while have(id) < n do
                        local m = makerOf[id]
                        local isBetween = false
                        for _, it in ipairs(plan.shopping) do if it.id == id and it.source == "craft" then isBetween = true; m = it.spell end end
                        if isBetween and depth < 3 then
                            local mr = R[m]
                            for k = 1, #mr[10], 2 do ensure(mr[10][k], mr[10][k + 1], depth + 1) end
                            craftOnce(m); res.makes = res.makes + 1
                            find("makeshort", tostring(id), "had to make " .. name(id) .. " though no make objective was open")
                        else
                            local unit = plan.ctx.buy(id) or (BASE[id] or 0) * 2
                            local k = n - have(id)
                            buy(id, k, unit); res.short = res.short + 1; res.shortGold = res.shortGold + unit * k
                            find("short", tostring(id), "ran out of " .. name(id) .. " crafting " .. spell .. " with no open buy objective")
                        end
                    end
                end
                for k = 1, #r[10], 2 do ensure(r[10][k], r[10][k + 1], 0) end
            end
            local before = SKILL
            craftOnce(spell)
            if why == "make" then res.makes = res.makes + 1 else res.crafts = res.crafts + 1 end
            L("%3d %s %d -> %d", before, why, spell, SKILL)
            if not select(why) then break end
        end
    end
    res.endSkill = SKILL
    local left, ll = 0, {}
    for id, n in pairs(bought) do
        local k = math.min(n, have(id))
        if k > 0 then local v = k * paid[id] / n; left = left + v; ll[#ll + 1] = { v, string.format("%s x%d", name(id), k) } end
    end
    table.sort(ll, function(a, b) return a[1] > b[1] end)
    local lt = {}; for i = 1, math.min(3, #ll) do lt[i] = ll[i][2] end
    res.leftGold, res.leftList = left, table.concat(lt, ", ")
    res.log = log
    return res
end

-- ---------- report ----------
local function stats(t)
    if #t == 0 then return 0, 0, 0 end
    local s, mx = 0, t[1]
    for _, v in ipairs(t) do s = s + v; if v > mx then mx = v end end
    return s / #t, mx
end
local SCENS = { "P0", "P1", "P2", "P3", "P4", "P5" }
local allFind = {}
for _, line in ipairs(LINES) do
    local BASE = lineItems(line)
    local selAll, qAll, qwhy = {}, {}, {}
    out("=== %s (%d) ===", ns.LINE_NAMES[line], line)
    out("scen reached  stuck@  visits trips  crafts makes  spent(avg)  estimate  rank fees  income  short  leftover  restr quiet flips  wasted@shock")
    for _, scen in ipairs(SCENS) do
        if not next(ONLY) or ONLY[scen] then
            local n300, stuckAt, why = 0, {}, {}
            local acc = { visits = {}, trips = {}, crafts = {}, makes = {}, spent = {}, rank = {}, income = {}, short = {}, left = {}, restr = {}, quiet = {}, flips = {}, wasted = {} }
            local first
            for sd = 1, SEEDS do
                local r = run(line, scen, sd, BASE)
                first = first or r
                if r.err then out("  %s seed %d ERROR %s", scen, sd, r.err) end
                if r.endSkill == TARGET then n300 = n300 + 1 end
                if scen == "P5" then out("  P5 seed %d: reached %d, farm trips %d, biggest trip %d kills", sd, r.endSkill or 0, r.farmTrips or 0, r.maxKills or 0) end
                if r.stuck then stuckAt[#stuckAt + 1] = r.stuck[1]; why[r.stuck[2]] = (why[r.stuck[2]] or "") .. " s" .. sd end
                for _, v in ipairs({ "visits", "trips", "crafts", "makes", "spent", "income", "left", "restr", "quiet" }) do end
                local A = acc
                A.visits[#A.visits + 1] = r.visits; A.trips[#A.trips + 1] = r.trips; A.crafts[#A.crafts + 1] = r.crafts; A.makes[#A.makes + 1] = r.makes
                A.spent[#A.spent + 1] = r.spent; A.rank[#A.rank + 1] = r.rankGold; A.income[#A.income + 1] = r.income; A.short[#A.short + 1] = r.shortGold
                A.left[#A.left + 1] = r.leftGold or 0; A.restr[#A.restr + 1] = r.restruct; A.quiet[#A.quiet + 1] = r.quiet; A.flips[#A.flips + 1] = #r.flips
                if r.shock then A.wasted[#A.wasted + 1] = r.shock.wasted end
                for w, n in pairs(r.quietWhy) do qwhy[w] = (qwhy[w] or 0) + n end
                for _, v in ipairs(r.tSel) do selAll[#selAll + 1] = v end
                for _, v in ipairs(r.tQ) do qAll[#qAll + 1] = v end
                for k, f in pairs(r.findings) do
                    local key = line .. "|" .. k
                    local e = allFind[key] or { line = line, kind = f.kind, text = f.text, n = 0, rep = scen .. " seed " .. sd .. " skill " .. f.skill, scens = {} }
                    e.n = e.n + 1; e.scens[scen] = true; allFind[key] = e
                end
                if #r.flips > 0 then
                    local key = line .. "|flip|" .. scen
                    allFind[key] = allFind[key] or { line = line, kind = "flip", text = r.flips[1], n = 0, rep = scen .. " seed " .. sd, scens = { [scen] = true } }
                    allFind[key].n = allFind[key].n + #r.flips
                end
                if VERBOSE and sd == 1 then for _, l in ipairs(r.log) do out("    %s", l) end end
            end
            local function a(t) return (stats(t)) end
            local sw = #acc.wasted > 0 and g(a(acc.wasted)) or "-"
            local sa = #stuckAt > 0 and table.concat(stuckAt, ",") or "-"
            out("%-4s %4d/%-3d %-7s %5.1f %5.1f %7.0f %5.0f %11s %9s %9s %7s %6s %9s %5.1f %5.1f %5.1f  %s",
                scen, n300, SEEDS, sa:sub(1, 7), a(acc.visits), a(acc.trips), a(acc.crafts), a(acc.makes), g(a(acc.spent)), g(first.estCash or 0),
                g(a(acc.rank)), g(a(acc.income)), g(a(acc.short)), g(a(acc.left)), a(acc.restr), a(acc.quiet), a(acc.flips), sw)
            for w, s in pairs(why) do out("     stuck: %s [%s]", w, s) end
            if first.shock then out("     shock at %d on %s: wasted %s (%s)", first.shock.at, name(first.shock.item), g(first.shock.wasted), first.shock.list ~= "" and first.shock.list or "none") end
            if scen == "P0" then out("     leftovers seed 1: %s", first.leftList ~= "" and first.leftList or "none") end
        end
    end
    local qw = {}; for w, n in pairs(qwhy) do qw[#qw + 1] = w .. " " .. n end; table.sort(qw)
    out("restructures without a price change, by what came just before (all runs): %s", table.concat(qw, ", "))
    local sa, sm = stats(selAll)
    local qa, qm = stats(qAll)
    out("timing: Select avg %.2f ms worst %.1f ms (%d calls); BuildQuest avg %.2f ms worst %.1f ms (%d calls)", sa, sm, #selAll, qa, qm, #qAll)
end
out("=== findings (kind: text | runs | first repro) ===")
local keys = {}
for k in pairs(allFind) do keys[#keys + 1] = k end
table.sort(keys)
for _, k in ipairs(keys) do
    local e = allFind[k]
    local sc = {}; for s in pairs(e.scens) do sc[#sc + 1] = s end; table.sort(sc)
    out("[%d %s] %s | n=%d %s | %s", e.line, e.kind, e.text, e.n, table.concat(sc, ","), e.rep)
end
