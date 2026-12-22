-- Craftify player simulation, every profession 1 -> 300, following the QUEST (ns.BuildQuest) step by step.
-- Run from the repository root:
-- lua5.1 sim/sim300.lua [lines] [seeds] [scenarios]
--   lines: comma list (default all 8: 171,164,333,202,165,197,185,129); seeds default 10; scenarios e.g. P0,P3 (default all)
-- env: JITOFF=1 (closer to WoW's plain Lua 5.1 for the timings), VERBOSE=1 (per-action log of seed 1),
--      KEEPTOOLS=1 (don't follow a "sell" objective for a tool the route still needs),
--      NOCREDIT=1 (A/B: Plan.lua's own-stock credit switched off in memory),
--      POLICY=quest|g0|g1|all (default quest: the Craftify quest player; g0 = plain-plan player, g1 = good fixed-list player;
--      the fixed-list players run P0 only), ITEMS=<path to a Data_Items.lua> (its auction prices become the scan: "old prices as a scan")
--      Ends with a "baseline (P0)" table: gold out, minutes, shopping trips, far trips, re-plans, flips, leftover %.
--      START=<skill> (the add-on is installed at that skill; KNOWN=trainer: every trainer recipe up to it is known),
--      STOPS=75,225 (the player logs out at each of these skills and logs in AWAY days later, default 3: the saved
--      variables stay, everything in memory is rebuilt; DRIFT=<percent>: prices moved by up to that much and were
--      scanned again on return)
-- Reads the addon from Craftify/ (never writes there). Information only, like the addon.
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
local G1OLD = os.getenv("G1OLD") == "1"
local G1AHPAT = os.getenv("G1AHPAT") == "1" -- the earlier g1 model (quest mats handed in), for the A/B
local KEEPTOOLS = os.getenv("KEEPTOOLS") == "1" -- the player ignores the quest's "sell" for a tool the route still needs (to see past that bug)
local TARGET = 300
local START = math.max(1, math.min(299, tonumber(os.getenv("START")) or 1))
local KNOWN_TRAINER = os.getenv("KNOWN") == "trainer"
local STOPS, AWAY, DRIFT = {}, tonumber(os.getenv("AWAY")) or 3, tonumber(os.getenv("DRIFT")) or 0
for x in (os.getenv("STOPS") or ""):gmatch("%d+") do STOPS[#STOPS + 1] = tonumber(x) end
table.sort(STOPS)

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
function GetCoinTextureString(c) return CraftifyNS.Money(c, true) end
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
CraftifyNS = ns
local R, I
local ITEMS_FILE = os.getenv("ITEMS") -- "old prices as a scan": another Data_Items.lua (release\stage0_work\sim_scan\Craftify)
local function boot(again) -- again = a later login: the saved variables stay, everything in memory is rebuilt
local out = again and function() end or out
if again then
    for k in pairs(ns) do ns[k] = nil end
    for i = #fired, 1, -1 do fired[i] = nil end
    for i = #timers, 1, -1 do timers[i] = nil end
end
for f in io.open("Craftify/Craftify.toc"):read("*a"):gmatch("[^\r\n]+") do
    if f:match("%.lua$") and not f:match("^#") then
        assert(loadfile((f == "Data_Items.lua" and ITEMS_FILE) or ("Craftify/" .. f)))("Craftify", ns)
    end
end
if ITEMS_FILE then out("ITEMS: prices from %s (as your own scan)", ITEMS_FILE) end
for _, k in ipairs({ "MARKET_SHARE", "EFFORT", "CAPITAL", "LUCK_Z", "LEARN_SPREAD", "OWN_MIN", "HOLD", "STICKY", "SPARE_MAX_PRICE", "MARGIN_SHARE", "MARGIN_MIN", "SHORT_NEAR", "DP_PICK", "MARGIN_FLOOR", "LEGACY_REPAIR", "TRAVEL_TABLE", "DP_CHANCE", "DP_EDGE", "CORE_EDGE", "CORE_MAX" }) do -- A/B tuning from the environment (in memory)
    if os.getenv(k) then ns[k] = tonumber(os.getenv(k)); out("tuning: %s = %s", k, os.getenv(k)) end
end
if os.getenv("NOTRIP") == "1" then ns.VendorTrip = function() return 0 end; out("NOTRIP: vendor trip penalty off (in memory)") end
if os.getenv("NODE") == "1" then -- A/B: the route without disenchanting (in memory)
    local base = ns.Ctx; ns.Ctx = function(...) local c = base(...); c.noDE = true; return c end; out("NODE: no disenchanting on the route (in memory)")
end
if os.getenv("NOCREDIT") == "1" then -- A/B: Plan.lua's stock credit off (in memory only; the addon files are not touched)
    local src = io.open("Craftify/Plan.lua"):read("*a")
    local fixed, n = src:gsub("pool%[id%] = %(not kept%[id%] and ctx%.have and ctx%.have%(id%)%) or 0", "pool[id] = 0")
    assert(n == 1, "NOCREDIT patch target not found"); assert(loadstring(fixed))("Craftify", ns)
    out("NOCREDIT: Plan.lua stock credit disabled (in memory)")
end
fire("ADDON_LOADED", "Craftify")
fire("PLAYER_LOGIN")
CraftifyDB.modeChosen = true -- the sim plays a player who picked the mode (its purse is 0)
-- the sim's default stays Fast; a fresh install no longer stores it
CraftifyDB.routeMode = os.getenv("MODE") or CraftifyDB.routeMode or "fast"; ns.ApplyRouteMode(CraftifyDB.routeMode)
out("route mode: %s", tostring(CraftifyDB.routeMode))
R, I = ns.RECIPES, ns.ITEMS
end
boot()
if START > 1 then out("start: skill %d, %s", START, KNOWN_TRAINER and "trainer recipes up to it known" or "only the starting recipes known") end
if STOPS[1] then out("stops: logout at %s, back %d days later, prices %s", table.concat(STOPS, ", "), AWAY, DRIFT > 0 and ("moved up to " .. DRIFT .. "% and scanned again") or "not scanned again") end

-- ---------- helpers ----------
local seed = 1
local function rnd() seed = (seed * 1103515245 + 12345) % 2147483648; return seed / 2147483648 end
local function have(id) return bags[id] or 0 end
local function name(id) return (I[id] and I[id][1] or "?") .. "#" .. id end
local function g(c) return ns.Money(c, true) end
local function sig(steps) local t = {}; for _, s in ipairs(steps) do if not s.afterGap then t[#t + 1] = s.spell .. "@" .. s.from .. "-" .. s.to end end; return table.concat(t, " ") end
local function spellsOnly(steps) local t = {}; for _, s in ipairs(steps) do if not s.afterGap and not s.over then t[#t + 1] = s.spell end end; return table.concat(t, ",") end -- an over-step (keep crafting the leftovers) is a refresh, not a re-plan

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
    LINE, SKILL, CAP = line, START, START <= 75 and 75 or START <= 150 and 150 or START <= 225 and 225 or 300
    NOW = NOW + 1000
    for k in pairs(bags) do bags[k] = nil end
    local stops = {}
    for _, x in ipairs(STOPS) do if x > START then stops[#stops + 1] = x end end
    CraftifyDB.scanned, CraftifyDB.sellMode, CraftifyDB.onlyNow, CraftifyDB.auctionatorAt = {}, nil, nil, nil
    CraftifyCharDB.known, CraftifyCharDB.targets, CraftifyCharDB.route, CraftifyCharDB.quest = {}, { [line] = TARGET }, {}, nil
    CraftifyCharDB.mail, CraftifyCharDB.farm, CraftifyCharDB.matMode = nil, scen == "P5" or nil, nil
    for spell, r in pairs(R) do
        if r[1] == line and (r[8] == "s" or (KNOWN_TRAINER and r[8] == "t" and r[4] <= START)) then CraftifyCharDB.known[spell] = true end
    end
    ns.questCache = nil
    local price = {}
    for id, p in pairs(BASE) do price[id] = scen == "P4" and math.floor(p * 1.25) or p end
    for id, p in pairs(price) do CraftifyDB.scanned[id] = { p, NOW } end
    ns.PricesChanged()

    local res = { spent = 0, rankGold = 0, income = 0, visits = 0, trips = 0, crafts = 0, makes = 0, restruct = 0, quiet = 0, flips = {},
                  quietWhy = {}, findings = {}, tSel = {}, tQ = {}, short = 0, shortGold = 0, iters = 0, farmTrips = 0, maxKills = 0, away = 0, far = 0, farZones = {} }
    local bought, paid = {}, {}
    local function find(kind, key, text) -- one entry per kind+key per run
        local k = kind .. "|" .. key
        if not res.findings[k] then res.findings[k] = { kind = kind, text = text, skill = SKILL } end
    end
    local log = {}
    local function L(...) if VERBOSE and sd == 1 then log[#log + 1] = string.format(...) end end
    local priceEvent = false -- set at a price shock, cleared after the next re-plan
    local prev -- previous plan steps (copied)
    local function copySteps(steps) local t = {}; for i, s in ipairs(steps) do t[i] = { spell = s.spell, from = s.from, to = s.to, afterGap = s.afterGap, over = s.over } end; return t end
    local function select(why)
        local t0 = os.clock()
        local ok, err = xpcall(function() ns.Select(line) end, debug.traceback)
        res.tSel[#res.tSel + 1] = (os.clock() - t0) * 1000
        if not ok then res.err = why .. ": " .. tostring(err); return false end
        local plan = ns.plan
        if plan.total.gaps[1] and plan.total.gaps[1] < TARGET then find("gap", tostring(plan.total.gaps[1]), "route has no usable recipe at skill " .. plan.total.gaps[1]) end
        if prev then
            local expect = {}
            for _, x in ipairs(prev) do if x.to > SKILL and not x.afterGap then expect[#expect + 1] = { spell = x.spell, from = math.max(x.from, SKILL), to = x.to, over = x.over } end end
            if spellsOnly(expect) ~= spellsOnly(plan.steps) then
                res.restruct = res.restruct + 1
                if not priceEvent then res.quiet = res.quiet + 1; res.quietWhy[why] = (res.quietWhy[why] or 0) + 1 end
                local a, b; for _, x in ipairs(expect) do if not x.over then a = x; break end end; for _, x in ipairs(plan.steps) do if not x.over then b = x; break end end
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
        -- the game commits the route on a purchase for this stage's net need (Core.lua onBought -> ns.CommitBuy)
        if ns.plan then if ns.CommitBuy then ns.CommitBuy(id, n) elseif ns.CommitRoute then ns.CommitRoute() end end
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
    if VERBOSE and sd == 1 then out("  ours %s first plan: %s", scen, res.firstRoute) end
    local shock = { P1 = 100, P2 = 150, P3 = 200 }
    local shocked = false
    local stall, lastSkill = 0, SKILL

    while SKILL < TARGET do
        res.iters = res.iters + 1
        if res.iters > 40000 then res.stuck = { SKILL, "loop: 40000 actions" }; break end
        if SKILL == lastSkill then stall = stall + 1 else stall, lastSkill = 0, SKILL end
        if stall > 3000 then res.stuck = { SKILL, "loop: 3000 actions without a skill point" }; break end
        if stops[1] and SKILL >= stops[1] then -- logout here, login AWAY days later
            table.remove(stops, 1)
            NOW = NOW + AWAY * 86400
            boot(true)
            if DRIFT > 0 then
                for id, p in pairs(price) do
                    price[id] = math.max(1, math.floor(p * (1 + (rnd() * 2 - 1) * DRIFT / 100)))
                    CraftifyDB.scanned[id] = { price[id], NOW }
                end
                ns.PricesChanged(); priceEvent = true
            end
            res.logins = (res.logins or 0) + 1
            if not select("login after a break") then break end
        end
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
                for id, gp in pairs(paid) do local s = CraftifyDB.scanned[id]; if s and s[1] and not ns.Vendor(id, "H") and gp > best then best, target = gp, id end end
            end
            if target then
                local beforeNeed = {}
                for _, it in ipairs(plan.shopping) do beforeNeed[it.id] = it.count end
                NOW = NOW + 60
                if scen == "P1" then price[target] = math.floor(price[target] * 1.6)
                elseif scen == "P2" then price[target] = math.floor(price[target] * 0.5)
                else price[target] = false end
                CraftifyDB.scanned[target] = { price[target], NOW }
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
            if o.kind == "craft" and not CraftifyCharDB.known[o.spell] and R[o.spell][8] ~= "t" and R[o.spell][8] ~= "i" then find("unknowncraft", tostring(o.spell), "craft of unlearnable " .. o.spell) end
        end
        local acted
        local zs = {} -- zones this action goes to (npc of the rows acted on): away = not Orgrimmar, far = not a Horde capital
        local function went(o) local z = o.npc and o.npc.zone; if z and z ~= "Orgrimmar" and z ~= "any capital" then zs[z] = true end end
        -- 1) trainer: rank, recipes, hand-in
        local trained = {}
        for _, o in ipairs(O) do
            if not o.done and (o.kind == "rank" or (o.kind == "turnin" and o.ready)) then
                local short = false -- the quest's materials are still on the shopping rows: buy first, hand in next
                for _, m in ipairs(not G1OLD and o.special and o.special.mats or {}) do
                    for _, b in ipairs(O) do short = short or ((b.kind == "ah" or b.kind == "vendor") and b.id == m[1] and not b.done and have(m[1]) < m[2]) end
                end
                if o.cap and o.cap > CAP and not short then
                    went(o); CAP = o.cap; res.rankGold = res.rankGold + ns.RankCost(line, o.cap); trained[#trained + 1] = "rank " .. o.cap
                    for _, m in ipairs(not G1OLD and o.special and o.special.mats or {}) do -- the hand-in takes the quest's materials
                        if have(m[1]) < m[2] then find("questmats", tostring(m[1]), "rank quest handed in without " .. name(m[1])) end
                        bags[m[1]] = math.max(0, have(m[1]) - m[2])
                    end
                end
            elseif not o.done and o.kind == "learn" then
                local r = R[o.spell]
                if o.at and SKILL < o.at then -- dated "from skill N": for a later visit
                elseif SKILL < r[4] then find("learnearly", tostring(o.spell), "learn " .. o.spell .. " needs skill " .. r[4]) else
                    went(o); CraftifyCharDB.known[o.spell] = true; res.spent = res.spent + (o.cost or 0); trained[#trained + 1] = tostring(o.spell) end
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
                    elseif n > 0 then went(o); buy(o.id, n, unit); got[#got + 1] = name(o.id) .. " x" .. n end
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
                    if have(o.id) > 0 and SKILL >= R[o.spell][4] then bags[o.id] = have(o.id) - 1; CraftifyCharDB.known[o.spell] = true; acted = "pattern"; L("%3d pattern %d", SKILL, o.spell)
                    elseif have(o.id) > 0 and SKILL < R[o.spell][4] then find("patternearly", tostring(o.spell), "pattern " .. o.spell .. " in the quest at skill " .. SKILL .. " < " .. R[o.spell][4]) end
                end
            end
        end
        if next(zs) then
            res.away = res.away + 1
            local f = {}
            for z in pairs(zs) do if not ns.CAPITALS.H[z] then f[#f + 1] = z; res.farZones[z] = (res.farZones[z] or 0) + 1 end end
            if f[1] then res.far = res.far + 1 end
            local all = {}; for z in pairs(zs) do all[#all + 1] = z end; table.sort(all)
            L("%3d   goes to: %s", SKILL, table.concat(all, ", "))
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
            if not CraftifyCharDB.known[spell] then find("craftunknown", tostring(spell), "quest says craft " .. spell .. " but it is not learned (how " .. r[8] .. ", skill " .. r[4] .. ")"); CraftifyCharDB.known[spell] = true end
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

-- ---------- fixed-list players: fixed recipe bands from ns.PlainSteps, no Craftify quest ----------
-- g0 "plain plan": average count + 0 margin, buys from the cheapest source wherever it is, re-buys when short, leftovers stay.
-- g1 "good fixed-list player": a fixed list picked once by price (guideSteps; the plain plan's newest-recipe bands made g1 a
-- strawman), own AH prices, +10% margin, crafts the leftovers while they still give points,
-- buys everything in the home capital (AH over a far vendor), one trip per far trainer per rank chapter.
-- g1's recipe list, written once from the prices at the start: from each border, of the trainer recipes and
-- vendor patterns you can learn there, the cheapest per expected point up to its green (>= 5 points when any recipe allows)
local function guideSteps(line, ctx, from)
    local cand = {}
    for spell, r in pairs(R) do
        -- (d) G1AHPAT=1: patterns on the auction too (own AH prices), not only vendor patterns (scan Tailoring 290-300: g1 paid
        -- 3581g for 5-Mooncloth crafts while the quest player bought Runecloth patterns at the AH)
        if r[1] == line and not r.cooldown and not ns.ROD_ITEMS[r[2]] and #r[10] > 0 and (r[8] == "t" or r[8] == "s"
            or (r[8] == "i" and (ns.VENDOR_MATS[r[9]] or (G1AHPAT and ctx.auctionPrice and ctx.auctionPrice(r[9]))))) then
            local fee, cost, _, missing = ns.LearnCost(spell, r, ctx), ns.RecipeCost(r, ctx)
            if fee and cost and not missing then cand[#cand + 1] = { spell, r, fee, cost } end
        end
    end
    table.sort(cand, function(a, b) return a[1] < b[1] end)
    local steps, s = {}, from or 1
    while s < TARGET do
        local best, bestE, bestPP, bestLong
        for _, c in ipairs(cand) do
            local r = c[2]
            if r[4] <= s and s < r[7] then
                local e = math.min(r[6] > s + 4 and r[6] or r[7], TARGET)
                local n = 0
                for x = s, e - 1 do n = n + 1 / math.max(ns.Chance(r, x), 0.05) end
                local pp, long = (c[4] * n + c[3]) / (e - s), e - s >= 5
                if not best or (long and not bestLong) or (long == bestLong and pp < bestPP) then best, bestE, bestPP, bestLong = c[1], e, pp, long end
            end
        end
        if not best then -- nothing priced here (no source for a material): the plain plan's recipe
            for _, p in ipairs(ns.PlainSteps(line)) do if p[1] <= s and s < p[2] then best, bestE = p[3], p[2] end end
        end
        if not best then break end
        steps[#steps + 1] = { s, bestE, best }
        s = bestE
    end
    return steps
end
-- the g1 model:
--  (a) the Cooking/First Aid ranks are a book and a quest in a far zone for g1 too (Fixes.lua RANK_SPECIAL), quest mats bought;
--  (b) g1 makes the in-between items its own pick priced as made (bolts, bars; it bought them at any price before) and pays
--      their trainer fee once; (c) P1-P4 for g1: prices move as for the quest player, g1 re-picks its list from where it
--      stands with the new prices at the next step (a good player re-checks; P3: the mat is gone).
local function guideRun(line, sd, BASE, pol, scen)
    scen = scen or "P0"
    seed = sd * 7919 + line
    LINE, SKILL, CAP = line, 1, 75
    NOW = NOW + 1000
    for k in pairs(bags) do bags[k] = nil end
    CraftifyDB.scanned, CraftifyDB.sellMode, CraftifyDB.onlyNow, CraftifyDB.auctionatorAt = {}, nil, nil, nil
    CraftifyCharDB.known, CraftifyCharDB.targets, CraftifyCharDB.route, CraftifyCharDB.quest = {}, { [line] = TARGET }, {}, nil
    for spell, r in pairs(R) do if r[1] == line and r[8] == "s" then CraftifyCharDB.known[spell] = true end end
    for id, p in pairs(BASE) do CraftifyDB.scanned[id] = { scen == "P4" and math.floor(p * 1.25) or p, NOW } end
    ns.PricesChanged()
    local ctx = ns.Ctx(true)
    local g1 = pol == "g1"
    local g1new = g1 and not G1OLD
    local res = { spent = 0, rankGold = 0, income = 0, visits = 0, trips = 0, crafts = 0, makes = 0, restruct = 0, flips = {},
                  short = 0, away = 0, far = 0, farZones = {}, findings = {} }
    local bought, paid, farSeen = {}, {}, {}
    local function went(zs) -- one action's zones: away = outside Orgrimmar, far = outside the Horde capitals (as run())
        local any, f = false, false
        for z in pairs(zs) do if z ~= "Orgrimmar" then any = true; if not ns.CAPITALS.H[z] then f = true end end end
        if any then res.away = res.away + 1 end
        if f then res.far = res.far + 1 end
    end
    local function price(id) -- unit price and the zone it is bought in (nil zone = home capital)
        local p, src = ctx.buy(id)
        if not p then return (BASE[id] or 0) * 2, nil, true end -- no source: bought at twice the scan (like run()'s ensure)
        if src == "vendor" then
            local t, zs = ctx.vendorTrip(id)
            if t > 0 and zs then
                local ap = g1 and ctx.auctionPrice(id)
                if ap then return ap, nil end -- g1: the home AH instead of a far vendor
                return p, zs[1]
            end
        end
        return p, nil
    end
    local function buy(list) -- list: { [id] = n } still missing; one shopping action
        local zs, any = {}, false
        for id, n in pairs(list) do
            if n > 0 then
                local p, z = price(id)
                bags[id] = have(id) + n; bought[id] = (bought[id] or 0) + n; paid[id] = (paid[id] or 0) + p * n
                res.spent = res.spent + p * n; any = true
                if z then zs[z] = true end
            end
        end
        if any then res.trips = res.trips + 1; went(zs) end
    end
    local function expand(spell, n, acc, est) -- raw materials for n crafts; in-between items of this line are made
        local r = R[spell]
        local made = {}
        if g1new then for _, pt in ipairs(select(2, ns.RecipeCost(r, ctx))) do if pt.sub and R[pt.sub][1] == line then made[pt.id] = pt.sub end end end
        for i = 1, #r[10], 2 do
            local id, q = r[10][i], r[10][i + 1] * n
            local m = made[id] or makerOf[id]
            if made[id] or (not ctx.buy(id) and m and R[m][1] == line) then
                if made[id] and not est and not CraftifyCharDB.known[m] then -- (b) its trainer fee, once
                    CraftifyCharDB.known[m] = true; res.spent = res.spent + (ns.LearnCost(m, R[m], ctx) or 0)
                end
                expand(m, math.ceil(q / math.max(1, R[m][3])), acc, est)
            else acc[id] = (acc[id] or 0) + q end
        end
        for _, tid in ipairs(ns.ToolItems(spell)) do if have(tid) <= 0 then acc[tid] = math.max(acc[tid] or 0, 1) end end
    end
    local function crafts(r, from, to) -- expected crafts from..to (g1: +10%)
        local e = 0
        for s = from, to - 1 do e = e + 1 / math.max(ns.Chance(r, s), 0.05) end
        return math.ceil(e * (g1 and 1.1 or 1))
    end
    local function shop(spell, n)
        local acc = {}
        expand(spell, n, acc)
        local miss = {}
        for id, k in pairs(acc) do miss[id] = math.max(0, k - have(id)) end
        buy(miss)
    end
    local function craftOnce(spell) -- as run()'s, without the findings
        local r = R[spell]
        for i = 1, #r[10], 2 do bags[r[10][i]] = have(r[10][i]) - r[10][i + 1] end
        if r[2] > 0 then bags[r[2]] = have(r[2]) + r[3] end
        if r[1] == line and SKILL < CAP and rnd() < ns.Chance(r, SKILL) then SKILL = SKILL + 1 end
    end
    local function ready(spell, depth) -- make missing in-between items from bags; true when one craft of spell is possible
        local r = R[spell]
        for i = 1, #r[10], 2 do
            local id, q = r[10][i], r[10][i + 1]
            while have(id) < q do
                local m = makerOf[id]
                if not (m and R[m][1] == line and depth < 3 and ready(m, depth + 1)) then return false end
                craftOnce(m); res.makes = res.makes + 1
            end
        end
        return true
    end
    local function trainerZone(skill, spell, cap)
        local t = ns.NearestTrainers(line, skill, 1, spell, cap)[1]
        return t and t[3] or "Orgrimmar"
    end
    local function visit(z) -- a trainer visit; g1 counts a far trainer once per rank chapter
        res.visits = res.visits + 1
        if g1 and not ns.CAPITALS.H[z] then
            local key = z .. "@" .. CAP
            if farSeen[key] then return end
            farSeen[key] = true
        end
        went({ [z] = true })
    end
    local steps = g1 and guideSteps(line, ctx) or ns.PlainSteps(line)
    if VERBOSE and sd == 1 then local t = {}; for _, x in ipairs(steps) do t[#t + 1] = x[3] .. "@" .. x[1] .. "-" .. x[2] end; out("  %s %s list: %s", pol, scen, table.concat(t, " ")) end
    -- (c) price moves as in run(): P1 +60% on the auction mat bought most so far (at 100), P2 -50% (150), P3 the auction mat
    -- the rest of the list spends most on is gone (200)
    local shockAt, shocked, repick = ({ P1 = 100, P2 = 150, P3 = 200 })[scen], false, false
    local function shockCheck()
        if not shockAt or shocked or SKILL < shockAt then return end
        shocked = true
        local target, best = nil, 0
        if scen == "P3" then
            local spend = {}
            for _, s in ipairs(steps) do
                if s[2] > SKILL then
                    local acc = {}
                    expand(s[3], crafts(R[s[3]], math.max(s[1], SKILL), math.min(s[2], TARGET)), acc, true)
                    for id, k in pairs(acc) do
                        local p, src = ctx.buy(id)
                        if p and src ~= "vendor" and CraftifyDB.scanned[id] and CraftifyDB.scanned[id][1] then spend[id] = (spend[id] or 0) + p * k end
                    end
                end
            end
            for id, v in pairs(spend) do if v > best or (v == best and target and id < target) then best, target = v, id end end
        else
            for id, gp in pairs(paid) do
                local s = CraftifyDB.scanned[id]
                if s and s[1] and not ns.Vendor(id, "H") and (gp > best or (gp == best and target and id < target)) then best, target = gp, id end
            end
        end
        if not target then return end
        NOW = NOW + 60
        local p = CraftifyDB.scanned[target][1]
        CraftifyDB.scanned[target] = { scen == "P1" and math.floor(p * 1.6) or scen == "P2" and math.floor(p * 0.5) or false, NOW }
        ns.PricesChanged()
        ctx = ns.Ctx(true)
        res.shockItem, repick = target, g1new
    end
    local guard = 0
    while SKILL < TARGET do
        guard = guard + 1
        if guard > 2000 then res.stuck = { SKILL, "fixed-list loop" }; break end
        shockCheck()
        if repick then repick = false; steps = guideSteps(line, ctx, SKILL) end -- (c) the list from here with today's prices
        if SKILL >= CAP then -- the next rank
            local cap = CAP + 75
            res.rankGold = res.rankGold + ns.RankCost(line, cap)
            local sp, p
            if not G1OLD and g1 then sp, p = ns.RankSpecial(line, cap, "H") end -- (a) book / quest in a far zone
            if sp and sp.mats then -- the quest's hand-in materials, bought at home and handed in
                local miss = {}
                for _, m in ipairs(sp.mats) do miss[m[1]] = math.max(0, m[2] - have(m[1])) end
                buy(miss)
                for _, m in ipairs(sp.mats) do bags[m[1]] = have(m[1]) - m[2] end
            end
            visit(p and p.zone or trainerZone(SKILL, nil, cap)); CAP = cap
        end
        local st
        for _, s in ipairs(steps) do if s[1] <= SKILL and SKILL < s[2] then st = s; break end end
        if not st then res.stuck = { SKILL, "the fixed list has no recipe here" }; break end
        local spell, r = st[3], R[st[3]]
        if not CraftifyCharDB.known[spell] then
            if r[8] == "i" then
                local p, z = price(r[9]); res.spent = res.spent + p; res.trips = res.trips + 1; went(z and { [z] = true } or {})
            else
                res.spent = res.spent + (ns.LearnCost(spell, r, ctx) or 0); visit(trainerZone(r[4], spell))
            end
            CraftifyCharDB.known[spell] = true
        end
        local to = math.min(st[2], CAP)
        local spent0 = res.spent
        shop(spell, crafts(r, SKILL, to))
        if VERBOSE and sd == 1 then out("  %s %s %3d-%3d %d: bought %s", pol, scen, SKILL, to, spell, g(res.spent - spent0)) end
        local first = true
        while SKILL < to do
            shockCheck() -- a re-buy after the shock pays the new price; the list changes at the next step
            if not ready(spell, 0) then
                if not first then res.stuck = { SKILL, "can't craft " .. spell .. " after a re-buy" }; break end
                shop(spell, crafts(r, SKILL, to)); res.short = res.short + 1; first = false -- re-buy when short
            else
                craftOnce(spell); res.crafts = res.crafts + 1; first = true
            end
        end
        if res.stuck then break end
        if g1 then -- the leftovers: craft what the bags still allow while it can give a point
            while SKILL < CAP and ns.Chance(r, SKILL) > 0 and ready(spell, 0) do craftOnce(spell); res.crafts = res.crafts + 1 end
        end
    end
    res.endSkill = SKILL
    local left = 0
    for id, n in pairs(bought) do local k = math.min(n, have(id)); if k > 0 then left = left + k * paid[id] / n end end
    for id, n in pairs(bags) do -- what was made goes to the vendor at the end (a fixed-list player doesn't post auctions)
        if n > 0 and not bought[id] then res.income = res.income + n * (ctx.vendorSell(id) or 0) end
    end
    res.leftGold = left
    return res
end

-- the same yardstick for every policy: minutes = casts (2.4 s) + a minute per shopping or trainer visit + travel
-- (another capital 4 min, a far zone 10 min; Prices.lua's trip values)
local function minutesOf(r)
    return ((r.crafts + r.makes) * 2.4 + (r.trips + r.visits) * 60 + (r.away - r.far) * 240 + r.far * 600) / 60
end
local POLICY = os.getenv("POLICY") or "quest"
local BASELINE = {}

-- ---------- report ----------
local function stats(t)
    if #t == 0 then return 0, 0, 0 end
    local s, mx = 0, t[1]
    for _, v in ipairs(t) do s = s + v; if v > mx then mx = v end end
    return s / #t, mx
end
local SCENS = { "P0", "P1", "P2", "P3", "P4", "P5" }
local allFind = {}
local function baseRow(line, pol, rs) -- one baseline row from a policy's P0 runs
    local n, b = #rs, { line = line, pol = pol, n300 = 0, runs = #rs, gold = 0, net = 0, min = 0, trips = 0, far = 0, restr = 0, flips = 0, left = 0, out = 0, est = 0, nest = 0 }
    for _, r in ipairs(rs) do
        if r.endSkill == TARGET then b.n300 = b.n300 + 1 end
        local gold = r.spent + r.rankGold
        b.gold = b.gold + gold / n; b.net = b.net + (gold - r.income) / n; b.min = b.min + minutesOf(r) / n
        b.trips = b.trips + r.trips / n; b.far = b.far + r.far / n; b.restr = b.restr + r.restruct / n; b.flips = b.flips + #r.flips / n
        b.left = b.left + (r.leftGold or 0); b.out = b.out + r.spent
        if r.estCash and r.estCash > 0 then b.est = b.est + (gold - r.estCash) / r.estCash; b.nest = b.nest + 1 end
    end
    b.leftPct = b.out > 0 and 100 * b.left / b.out or 0
    b.estErr = b.nest > 0 and 100 * b.est / b.nest or nil
    BASELINE[#BASELINE + 1] = b
    return b
end
local function baseLine(b)
    return string.format("| %s | %s | %d/%d | %s | %s | %.0f | %.1f | %.1f | %.1f | %.1f | %.1f%% | %s |", ns.LINE_NAMES[b.line], b.pol, b.n300, b.runs,
        g(b.gold), g(b.net), b.min, b.trips, b.far, b.restr, b.flips, b.leftPct, b.estErr and string.format("%+.0f%%", b.estErr) or "-")
end
local BASEHEAD = "| Profession | Policy | 300 | Gold out | Net (- sales) | Minutes | Shop trips | Far trips | Re-plans | Flips | Leftover | Est. error |" .. NL ..
                 "|---|---|---|---|---|---|---|---|---|---|---|---|"
local runQuest = POLICY == "quest" or POLICY == "all"
for _, line in ipairs(LINES) do
    local BASE = lineItems(line)
    local selAll, qAll, qwhy = {}, {}, {}
    out("=== %s (%d) ===", ns.LINE_NAMES[line], line)
    for _, pol in ipairs({ "g0", "g1" }) do
        for _, scen in ipairs({ "P0", "P1", "P2", "P3", "P4" }) do -- g1 also in the price-move scenarios asked for (g0: P0 only)
            if (POLICY == pol or POLICY == "all") and (scen == "P0" or (pol == "g1" and ONLY[scen])) then
                local rs = {}
                for sd = 1, SEEDS do
                    local ok, r = xpcall(function() return guideRun(line, sd, BASE, pol, scen) end, debug.traceback)
                    if not ok then out("  %s %s seed %d ERROR %s", pol, scen, sd, tostring(r)) else
                        rs[#rs + 1] = r
                        if r.stuck then out("  %s %s seed %d stuck at %d: %s", pol, scen, sd, r.stuck[1], r.stuck[2]) end
                    end
                end
                local a, b = guideRun(line, 1, BASE, pol, scen), guideRun(line, 1, BASE, pol, scen) -- same seed, same run (deterministic)
                assert(a.spent == b.spent and a.crafts == b.crafts and a.trips == b.trips and a.endSkill == b.endSkill, pol .. " is not deterministic per seed")
                out("%s", baseLine(baseRow(line, pol .. (scen ~= "P0" and " " .. scen or ""), rs)))
            end
        end
    end
    if runQuest then out("scen reached  stuck@  visits trips  crafts makes  spent(avg)  estimate  rank fees  income  short  leftover  restr quiet flips  wasted@shock") end
    for _, scen in ipairs(SCENS) do
        if runQuest and (not next(ONLY) or ONLY[scen]) then
            local p0runs = {}
            local n300, stuckAt, why = 0, {}, {}
            local acc = { away = {}, far = {}, fz = {}, visits = {}, trips = {}, crafts = {}, makes = {}, spent = {}, rank = {}, income = {}, short = {}, left = {}, restr = {}, quiet = {}, flips = {}, wasted = {} }
            local first
            for sd = 1, SEEDS do
                local r = run(line, scen, sd, BASE)
                first = first or r
                p0runs[#p0runs + 1] = r
                if r.err then out("  %s seed %d ERROR %s", scen, sd, r.err) end
                if r.endSkill == TARGET then n300 = n300 + 1 end
                if scen == "P5" then out("  P5 seed %d: reached %d, farm trips %d, biggest trip %d kills", sd, r.endSkill or 0, r.farmTrips or 0, r.maxKills or 0) end
                if r.stuck then stuckAt[#stuckAt + 1] = r.stuck[1]; why[r.stuck[2]] = (why[r.stuck[2]] or "") .. " s" .. sd end
                for _, v in ipairs({ "visits", "trips", "crafts", "makes", "spent", "income", "left", "restr", "quiet" }) do end
                local A = acc
                A.away[#A.away + 1] = r.away; A.far[#A.far + 1] = r.far
                for z, n in pairs(r.farZones) do A.fz[z] = (A.fz[z] or 0) + n end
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
            local fzl = {}; for z, n in pairs(acc.fz) do fzl[#fzl + 1] = z .. " " .. n end; table.sort(fzl)
            out("     zone trips (avg): away %.1f far %.1f  [%s]", a(acc.away), a(acc.far), table.concat(fzl, ", "))
            if scen == "P0" then
                out("     leftovers seed 1: %s", first.leftList ~= "" and first.leftList or "none")
                out("%s", baseLine(baseRow(line, "ours", p0runs)))
            elseif scen ~= "P5" then out("%s", baseLine(baseRow(line, "ours " .. scen, p0runs))) end
        end
    end
    local qw = {}; for w, n in pairs(qwhy) do qw[#qw + 1] = w .. " " .. n end; table.sort(qw)
    out("restructures without a price change, by what came just before (all runs): %s", table.concat(qw, ", "))
    local sa, sm = stats(selAll)
    local qa, qm = stats(qAll)
    out("timing: Select avg %.2f ms worst %.1f ms (%d calls); BuildQuest avg %.2f ms worst %.1f ms (%d calls)", sa, sm, #selAll, qa, qm, #qAll)
end
out("=== baseline (P0, mode %s%s) ===", tostring(CraftifyDB.routeMode), ITEMS_FILE and ", old prices as a scan" or "")
out("%s", BASEHEAD)
for _, b in ipairs(BASELINE) do out("%s", baseLine(b)) end
-- ours vs g1 per profession and scenario, gold out and net, minutes; claim = <= -10% at <= +0 min
out("=== ours vs g1 (gold out %%, net %%, minutes) ===")
out("| Profession | Scen | Gold out vs G1 | Net vs G1 | Minutes vs G1 | Claim (gold out) | Claim (net) |" .. NL .. "|---|---|---|---|---|---|---|")
do
    local g1of = {}
    for _, b in ipairs(BASELINE) do local p, sc = b.pol:match("^(%S+)%s*(%S*)$"); if p == "g1" then g1of[b.line .. (sc ~= "" and sc or "P0")] = b end end
    for _, b in ipairs(BASELINE) do
        local p, sc = b.pol:match("^(%S+)%s*(%S*)$")
        sc = sc ~= "" and sc or "P0"
        local gb = p == "ours" and g1of[b.line .. sc]
        if gb then
            local dg, dn, dm = 100 * (b.gold - gb.gold) / gb.gold, 100 * (b.net - gb.net) / math.max(1, math.abs(gb.net)), b.min - gb.min
            local okT = dm <= 0.5 -- minutes are printed rounded
            out("| %s | %s | %+.1f%% | %+.1f%% | %+.0f | %s | %s |", ns.LINE_NAMES[b.line], sc, dg, dn, dm,
                (dg <= -10 and okT) and "holds" or "fails", (dn <= -10 and okT) and "holds" or "fails")
        end
    end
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
