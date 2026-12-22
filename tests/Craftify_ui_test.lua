-- Offline smoke test of Craftify's game side (Core.lua + UI.lua) with a fake WoW API. Run from the repository root: lua5.1 tests/Craftify_ui_test.lua
setfenv(1, _G)
io.stdout:setvbuf("no") -- a failed check must show, not vanish in the buffer
local fired = {}       -- event frames
local NOW = 1800000000
local FITS = {} -- every font string, for the text-fit dump (CP_FIT_OUT): font, size, width, wrap, max lines
-- ---------- the taint guard: protected actions fail the run ----------
-- Extend these lists when a new protected call shows up in the error log or taint.log. Every call is recorded (an addon pcall
-- would swallow the error) and section 106 fails if anything is in forbiddenCalls.
local FORBIDDEN = { "SetRaidTarget", "CastSpell", "CastSpellByName", "CastSpellByID", "UseAction", "TargetUnit", "RunMacroText", "RunMacro",
                    "ClearOverrideBindings", "SetOverrideBinding", "SetOverrideBindingClick", "SetOverrideBindingSpell", "SetOverrideBindingMacro",
                    "SetOverrideBindingItem", "PickupContainerItem", "UseContainerItem", "UseInventoryItem", "SpellStopCasting" }
local FORBIDDEN_IN = { C_Container = { "PickupContainerItem", "UseContainerItem" }, C_TradeSkillUI = { "CraftRecipe" } }
local FORBIDDEN_METHODS = { SetPassThroughButtons = true, SetPropagateMouseClicks = true, SetPropagateKeyboardInput = true }
local COMBAT_ONLY_SECURE = { SetAttribute = true, Show = true, Hide = true, SetPoint = true, ClearAllPoints = true, SetSize = true, SetParent = true, SetShown = true }
local forbiddenCalls = {}
local regenDisabledNow = false -- PLAYER_REGEN_DISABLED: the game's last moment before lockdown, secure frames may still change
local function forbidden(name) return function() forbiddenCalls[#forbiddenCalls + 1] = name; error("protected call: " .. name, 2) end end
local function armForbidden() -- again before section 106: tests swap whole API tables
    for _, n in ipairs(FORBIDDEN) do _G[n] = forbidden(n) end
    for tbl, list in pairs(FORBIDDEN_IN) do if _G[tbl] then for _, n in ipairs(list) do _G[tbl][n] = forbidden(tbl .. "." .. n) end end end
end
armForbidden()
-- ---------- a permissive fake frame ----------
local function frame(kind)
    local o = { _scripts = {}, _shown = false, _events = {}, _h = 600, _w = 384, _kind = kind }
    setmetatable(o, { __index = function(t, k) if FORBIDDEN_METHODS[k] then return forbidden(k) end return function() return t end end })
    o.SetScript = function(self, k, fn) self._scripts[k] = fn end
    o.GetScript = function(self, k) return self._scripts[k] end
    o.HookScript = function(self, k, fn) local old = self._scripts[k]; self._scripts[k] = function(...) if old then old(...) end fn(...) end end
    o.RegisterEvent = function(self, e) self._events[e] = true; fired[#fired + 1] = self end
    o.RegisterUnitEvent = o.RegisterEvent
    o.Show = function(self) local was = self._shown; self._shown = true; self._hid = false; if not was and self._scripts.OnShow then self._scripts.OnShow(self) end end
    o.Hide = function(self) local was = self._shown; self._shown = false; self._hid = true; if was and self._scripts.OnHide then self._scripts.OnHide(self) end end
    o.SetShown = function(self, v) if v then self:Show() else self:Hide() end end
    o.IsShown = function(self) return self._shown end
    o.IsVisible = o.IsShown
    o.SetHeight = function(self, h) self._h = h end
    o.GetHeight = function(self) return self._h end
    o.GetWidth = function(self) return self._w end
    o.SetText = function(self, t) self._text = t; local fs = rawget(self, "_fs"); if fs then fs._text = t end end -- a button draws its text in its font string
    o.SetFontString = function(self, fs) self._fs = fs end
    o._attr = {}
    o.SetAttribute = function(self, k, v) rawget(self, "_attr")[k] = v end -- secure buttons (their tests read the attributes back)
    o.GetAttribute = function(self, k) return rawget(self, "_attr")[k] end
    o.GetText = function(self) return self._text end
    o.GetStringWidth = function(self) -- about half the font size per letter (the fit dump needs real-ish widths)
        local t = rawget(self, "_text")
        if type(t) ~= "string" then return 100 end
        t = t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("[\128-\191]", "") -- one count per UTF-8 letter
        return #t * (rawget(self, "_size") or 13) * 0.5
    end
    o.GetStringHeight = function() return 14 end
    o.GetFrameLevel = function() return 1 end
    o.CreateTexture = function() return frame("tex") end
    o.CreateMaskTexture = function() return frame("mask") end
    o.CreateFontString = function(_, _, _, tpl)
        local f = frame("fs"); f._tpl = tpl; FITS[#FITS + 1] = f
        f.SetFont = function(self, path, size) self._font, self._size = path, size; return true end
        f.SetWidth = function(self, w) self._fw = w end
        f.SetWordWrap = function(self, v) self._wrap = v end
        f.SetMaxLines = function(self, n) self._maxl = n end
        return f
    end
    o.CreateAnimationGroup = function() return frame("ag") end
    o.CreateAnimation = function() return frame("anim") end
    return o
end
function CreateFrame(kind, name, parent, template)
    local f = frame(kind)
    if name then _G[name] = f end
    if type(template) == "string" and template:find("Secure", 1, true) then -- a secure button: moved, shown or set only out of combat
        for m in pairs(COMBAT_ONLY_SECURE) do
            local plain = f[m]
            f[m] = function(self, ...)
                if InCombatLockdown() and not regenDisabledNow then forbiddenCalls[#forbiddenCalls + 1] = "secure " .. m .. " in combat"; error("blocked: secure " .. m .. " in combat", 2) end
                return plain(self, ...)
            end
        end
        if parent and parent ~= UIParent then forbiddenCalls[#forbiddenCalls + 1] = "secure button parented to " .. tostring(name) end
    end
    if template == "UIPanelScrollFrameTemplate" then f.ScrollBar = frame() end
    return f
end
local function fire(e, ...)
    regenDisabledNow = e == "PLAYER_REGEN_DISABLED"
    for _, f in ipairs(fired) do if f._events[e] and f._scripts.OnEvent then f._scripts.OnEvent(f, e, ...) end end
    regenDisabledNow = false
end
UIParent = frame(); GameTooltip = frame(); SlashCmdList = {}
function hooksecurefunc() end
function GetTime() return NOW end
date = date or os.date -- the game has date() too
function time() return NOW end
function print() end
function InCombatLockdown() return false end
function UnitFactionGroup() return "Horde" end
function GetRealZoneText() return "Orgrimmar" end
function GetCoinTextureString(c) return CraftifyNS.Money(c, true) end
function GetProfessions() return 1 end
function GetProfessionInfo() return "Tailoring", 0, 142, 150, 0, 0, 197 end
local timers = {}
C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end,
            NewTicker = function() return { Cancel = function() end } end,
            NewTimer = function(_, fn) return { Cancel = function() end } end }
local timerNow = false -- inside a C_Timer callback: no hardware event
local function runTimers()
    for _ = 1, 200 do
        local fn = table.remove(timers, 1)
        if not fn then return end
        timerNow = true; local ok, err = pcall(fn); timerNow = false
        if not ok then error(err, 0) end
    end
end
local bags = {}
C_Item = { GetItemIconByID = function() return 134400 end, GetItemQualityByID = function() return 1 end,
           GetItemNameByID = function(id) return nil end, GetItemCount = function(id) return bags[id] or 0 end } -- names not cached: our English data names (a test below stubs a Russian client)
C_Spell = { GetSpellName = function(id) return "Spell " .. id end, GetSpellTexture = function() return 136243 end }
C_TradeSkillUI = { GetAllRecipeIDs = function() return { 2387 } end, GetRecipeInfo = function() return { learned = true } end,
                   GetBaseProfessionInfo = function() return { professionID = 197, skillLevel = 142, maxSkillLevel = 150 } end }
C_Map = { GetAreaInfo = function(id) return "Area " .. id end, GetMapChildrenInfo = function() return {} end }
C_QuestLog = { GetTitleForQuestID = function(id) return "Quest " .. id end }
C_Reputation = { GetFactionDataByID = function() return nil end }
ITEM_QUALITY_COLORS = { [1] = { r = 1, g = 1, b = 1 }, [2] = { r = 0.1, g = 1, b = 0 }, [3] = { r = 0, g = 0.4, b = 1 } }
Enum = { AuctionHouseSortOrder = { Price = 0 } }
local results = {}
C_AuctionHouse = {
    MakeItemKey = function(id) return { itemID = id } end,
    SendSearchQuery = function(key) results.last = key.itemID end,
    IsThrottledMessageSystemReady = function() return true end,
    GetNumCommoditySearchResults = function(id) return id == results.last and 2 or 0 end,
    GetCommoditySearchResultInfo = function(id, i) return { unitPrice = i == 1 and 11 or 15, quantity = 50 } end,
    GetNumItemSearchResults = function() return 0 end,
}
Minimap = frame() -- the minimap button's parent (Minimap.lua)
local cvars = {}
C_CVar = { GetCVar = function(k) return cvars[k] end,
           SetCVar = function(k, v) if InCombatLockdown() then forbiddenCalls[#forbiddenCalls + 1] = "SetCVar in combat " .. tostring(k) end; cvars[k] = v end }
SetCVar = C_CVar.SetCVar
-- item and unit tooltips the modern way (TooltipDataProcessor): the callbacks are kept so section 106 can call them
local tipPost = {}
Enum.TooltipDataType = { Item = 0, Unit = 2 }
TooltipDataProcessor = { AddTooltipPostCall = function(kind, fn) tipPost[kind] = tipPost[kind] or {}; table.insert(tipPost[kind], fn) end }

-- ---------- load the addon like the game does ----------
local ns = {}
CraftifyNS = ns
local globalsBefore = {}
for k in pairs(_G) do globalsBefore[k] = true end
local ADDON_FILES = {}
for f in io.open("Craftify/Craftify.toc"):read("*a"):gmatch("[^\r\n]+") do -- the files in the toc's order, like the game
    if f:match("%.lua$") and not f:match("^#") then ADDON_FILES[#ADDON_FILES + 1] = f; assert(loadfile("Craftify/" .. f))("Craftify", ns) end
end
CraftifyDB = { routeMode = "balanced", modeChosen = true } -- (a mode picked, the purse default has its own test) the suite was written for Balanced; the Fast default is tested at the end
fire("ADDON_LOADED", "Craftify")
fire("PLAYER_LOGIN")
local SOFT = os.getenv("CP_SOFT") -- list every failure in one run instead of stopping at the first
local function check(c, msg) if SOFT and not c then io.write("FAIL " .. tostring(msg) .. string.char(10)); return end assert(c, msg); io.write("ok  " .. msg .. string.char(10)) end
do -- no stray globals: a leaked name (or a Blizzard one overwritten) taints whoever reads it. Ours start with Craftify/Craftify
    local bad = {}
    for k in pairs(_G) do
        if not globalsBefore[k] and type(k) == "string" and not (k:find("^Craftify") or k:find("^Craftify") or k:find("^SLASH_CRAFTIFY") or k == "BINDING_HEADER_CRAFTIFY" or k:find("^BINDING_NAME_CLICK Craftify")) then bad[#bad + 1] = k end
    end
    table.sort(bad)
    check(#bad == 0, "load + login leave no stray globals (" .. table.concat(bad, ", ") .. ")")
end
check(ns.Guide.pending and CraftifyDB.welcomed, "fresh install: the first-login guide is queued")
check(#CraftifyAchievements.tiles == 0, "login builds no badge tiles: the achievements window makes them on its first open")
ns.Guide.pending = nil -- parked: the flow below runs as before; the guide is tested at the end (99.)

-- 1. no profession yet: the panel alone shows the picker
SlashCmdList.CRAFTIFY()
check(ns.Panel:IsShown() and ns.lastError == nil, "panel opens alone with the profession picker " .. tostring(ns.lastError))
-- 2. open tailoring at 142/150
ProfessionsFrame = frame(); ProfessionsFrame.CraftingPage = frame(); ProfessionsFrame.CraftingPage:Show()
ProfessionsFrame:Show()
fire("TRADE_SKILL_SHOW"); runTimers()
do -- the game's colour differs from our data: logged for a later check (Linen Cloak is grey at 142 in our data)
    local gi = C_TradeSkillUI.GetRecipeInfo
    C_TradeSkillUI.GetRecipeInfo = function() return { learned = true, relativeDifficulty = 0, maxTrivialLevel = 61 } end
    fire("TRADE_SKILL_SHOW"); runTimers()
    local e = CraftifyDB.colorLog and CraftifyDB.colorLog[2387]
    check(e and e[1] == 142 and e[2] == 0 and e[3] == 3, "colour log: game orange, ours grey at 142")
    local gl = CraftifyDB.greyLog and CraftifyDB.greyLog[2387]
    check(gl and gl[1] == 61 and gl[2] == 60, "grey log: game 61, ours 60")
    C_TradeSkillUI.GetRecipeInfo = gi; CraftifyDB.colorLog, CraftifyDB.greyLog, CraftifyDB.greyChecked, CraftifyDB.recipeInfoKeys = nil, nil, nil, nil
end
check(ns.state.line == 197 and ns.state.skill == 142 and ns.state.target == 150, "tailoring 142 found, target the next rank 150")
check(ns.plan and #ns.plan.steps > 0 and ns.plan.money.cash > 0, "plan 142 -> 150: " .. #ns.plan.steps .. " step(s), need " .. ns.Money(ns.plan.money.cash, true))
for _, tab in ipairs({ "route", "shop", "rep", "rare", "costs" }) do
    ns.Panel.tab = tab; ns.lastError = nil; ns.Panel.Render()
    check(ns.lastError == nil, "tab " .. tab .. " renders without errors " .. tostring(ns.lastError))
end
do -- a reputation quest names its giver and a click pins it on the map
    local n, withGiver, placed = 0, 0, 0
    for _, list in pairs(ns.REP_QUESTS or {}) do for _, q in ipairs(list) do
        n = n + 1
        if (q[7] or 0) > 0 then withGiver = withGiver + 1; if ns.NPC_PLACES[q[7]] then placed = placed + 1 end end
    end end
    check(withGiver >= n / 2 and placed == withGiver, string.format("rep quests: %d of %d have a giver, %d of them on the map", withGiver, n, placed))
    local saveFn = ns.REP_QUESTS
    ns.Panel.tab = "rep"; CraftifyDB.repOpen = nil; ns.Panel.Render()
    local row
    for _, r in ipairs(ns.Panel.lastRows) do if r.kind == "quest" and r.d.q and (r.d.q[7] or 0) > 0 then row = r break end end
    if row then check(row.frame._scripts.OnClick ~= nil, "rep quest row with a giver: a click pins it (" .. row.d.q[2] .. ")") end
end
ns.SetTarget(225); ns.Panel.tab = "route"; ns.Panel.Render()
check(ns.state.target == 225 and ns.lastError == nil, "target 225 renders (rank divider at 150) " .. tostring(ns.lastError))
CraftifyDB.sellMode = "vendor"; ns.PricesChanged(); ns.Recalc()
check(ns.plan.money.ahShare == 0, "vendor-only mode: nothing counts on the auction")
CraftifyDB.sellMode = nil; ns.PricesChanged(); ns.Recalc()
-- 3. Auction House: panel docks on Shopping, price check fills the saved prices
AuctionHouseFrame = frame()
ns.Panel:Hide(); fire("AUCTION_HOUSE_SHOW"); AuctionHouseFrame:Show()
check(ns.Panel:IsShown() and ns.Panel.tab == "writs" and ns.Panel.mode == "ah" and CraftifyAHButton:IsShown(), "at the auction the panel opens by itself on Writs")
CraftifyAHButton._scripts.OnClick(CraftifyAHButton); check(not ns.Panel:IsShown(), "the Craftify button closes it")
CraftifyAHButton._scripts.OnClick(CraftifyAHButton); check(ns.Panel:IsShown() and ns.Panel.tab == "writs", "and opens it again")
ns.Panel.tab = "shop" -- the price check below works with the shopping list
ns.CheckPrices()
for _ = 1, 40 do
    if not ns.scan.running then break end
    fire("COMMODITY_SEARCH_RESULTS_UPDATED", results.last); runTimers()
end
local n = 0; for _ in pairs(CraftifyDB.scanned) do n = n + 1 end
check(not ns.scan.running and n > 0 and ns.lastError == nil, "price check finished, " .. n .. " prices saved")
check(ns.plan.priceAge ~= nil, "plan now says prices are your own check")
-- bags full of everything to buy at the auction -> the hint to go to a vendor
for _, it in ipairs(ns.Shopping(ns.plan.steps, ns.plan.ctx)) do if it.source ~= "vendor" then bags[it.id] = 99999 end end
ns.Panel.shopScope = "all"; ns.Panel.Render()
check(ns.lastError == nil, "shopping with the auction part done renders")
-- 4. trainer helper
AuctionHouseFrame:Hide()
ClassTrainerFrame = frame(); ClassTrainerFrame:Show()
local names = {}
for _, st in ipairs(ns.plan.steps) do names[#names + 1] = "Spell " .. st.spell end
names[#names + 1] = "Expert Tailoring"; names[#names + 1] = "Spell 3915"
function GetNumTrainerServices() return #names end
function GetTrainerServiceInfo(i) return names[i], "", "available" end
function GetTrainerServiceCost() return 500 end
fire("TRAINER_SHOW"); runTimers()
check(ns.Panel:IsShown() and ns.Panel.mode == "trainer" and ns.Panel.tab == "quest", "trainer: our panel opens on the quest, docked to it")
fire("TRAINER_CLOSED"); ClassTrainerFrame:Hide()
check(not ns.Panel:IsShown(), "trainer closed: the panel closes with it")
-- Settings "Opens by itself": unticked, the auction and the trainer keep the panel shut (the AH button stays)
do
    CraftifyDB.autoAH, CraftifyDB.autoTrainer = false, false
    AuctionHouseFrame:Hide(); ns.Panel:Hide(); AuctionHouseFrame:Show(); fire("AUCTION_HOUSE_SHOW")
    local ah = not ns.Panel:IsShown() and CraftifyAHButton:IsShown()
    AuctionHouseFrame:Hide(); ClassTrainerFrame:Show(); fire("TRAINER_SHOW"); runTimers()
    local tr = not ns.Panel:IsShown()
    fire("TRAINER_CLOSED"); ClassTrainerFrame:Hide()
    CraftifyDB.autoAH, CraftifyDB.autoTrainer = nil, nil
    check(ah and tr, "Opens by itself unticked: no panel at the auction (button stays) or the trainer")
end
-- 5. regressions
do
    -- skill with the profession window closed: GetProfessions has holes, cooking sits in slot 5
    local saveBase = C_TradeSkillUI.GetBaseProfessionInfo
    C_TradeSkillUI.GetBaseProfessionInfo = function() return nil end
    GetProfessions = function() return 1, nil, nil, nil, 5, nil end
    GetProfessionInfo = function(i) if i == 5 then return "Cooking", 0, 210, 225, 0, 0, 185 end return "Tailoring", 0, 142, 150, 0, 0, 197 end
    local a, b = ns.Skill(197); local c, d = ns.Skill(185)
    check(a == 142 and b == 150 and c == 210 and d == 225, "skill read with the window closed (tailoring 142, cooking 210 in slot 5)")
    C_TradeSkillUI.GetBaseProfessionInfo = saveBase
    GetProfessions = function() return 1 end
    GetProfessionInfo = function() return "Tailoring", 0, 142, 150, 0, 0, 197 end
    -- the AH: a doubled results event counts once; a timeout keeps the old price
    ns.Select(197)
    AuctionHouseFrame:Show(); CraftifyDB.scanned = {}
    ns.CheckPrices()
    local total = ns.scan.total
    for _ = 1, 80 do
        if not ns.scan.running then break end
        local id = results.last
        fire("COMMODITY_SEARCH_RESULTS_UPDATED", id); fire("COMMODITY_SEARCH_RESULTS_UPDATED", id); runTimers()
    end
    check(ns.scan.done == total, "doubled AH events: " .. ns.scan.done .. " of " .. total .. " items counted once")
    CraftifyDB.scanned = { [2589] = { 13, time() } }
    ns.scan.need = { [2589] = 10 }
    C_AuctionHouse.GetNumCommoditySearchResults = function() return 0 end
    ns.ReadResults(2589, true) -- not current: ignored
    check(CraftifyDB.scanned[2589][1] == 13, "a timeout doesn't overwrite a known price with 'nobody sells it'")
    AuctionHouseFrame:Hide()
end
-- 6. docked panel: clears the side tabs by default; dragged, it remembers the spot per window
do
    local P, pts = ns.Panel, {}
    P.SetPoint = function(_, a, rel, b, x, y) pts[#pts + 1] = { a, rel, b, x, y } end
    ProfessionsFrame:Hide(); ProfessionsFrame:Show(); runTimers()
    check(P.mode == "dock" and pts[#pts][4] == 40, "docked 40 px right of the profession window (side tabs free)")
    ProfessionsFrame.GetRight = function() return 500 end; ProfessionsFrame.GetTop = function() return 700 end
    ProfessionsFrame.GetEffectiveScale = function() return 1 end
    P.GetLeft = function() return 620 end; P.GetTop = function() return 650 end; P.GetEffectiveScale = function() return 1 end
    P:GetScript("OnDragStop")(P)
    check(CraftifyDB.dock.dock[1] == 120 and CraftifyDB.dock.dock[2] == -50, "drag saved the offset 120, -50")
    ProfessionsFrame:Hide(); ProfessionsFrame:Show(); runTimers()
    check(pts[#pts][4] == 120 and pts[#pts][5] == -50 and pts[#pts][2] == ProfessionsFrame, "reopened where it was dragged")
    -- closed with X: gone for this visit only, back by itself next time the profession opens
    P.closedNow = true; P:Hide(); P.ShowReopen() -- what the X button does when docked
    check(CraftifyReopen:IsShown(), "after closing, the small Craftify button sits on the profession window")
    ProfessionsFrame:Hide(); ProfessionsFrame:Show(); runTimers()
    check(P:IsShown() and not P.closedNow, "next time the profession opens, the panel opens by itself")
end
-- 7. item tooltip: one Craftify line + where, only for items the route needs
do
    local lines = {}
    local tt = { AddLine = function(_, t) lines[#lines + 1] = t end }
    local it = ns.plan.shopping[1]
    for _, x in ipairs(ns.plan.shopping) do if x.id > 0 and ns.Have(x.id) == 0 and not x.recipe then it = x; break end end -- one you don't hold yet (a material: a pattern also glows)
    ns.RouteTip(tt, it.id)
    check((#lines == 2 or (#lines == 3 and ns.Have(it.id) > 0)) and lines[1]:find("Craftify %(to %d+%): need " .. it.count), "tooltip on a route item: " .. tostring(lines[1]) .. " / " .. tostring(lines[2]) .. " / " .. tostring(lines[3]) .. " n=" .. #lines .. " count " .. tostring(it.count) .. " id " .. it.id)
    lines = {}; ns.RouteTip(tt, 999999)
    check(#lines == 0, "tooltip on an item the route doesn't need: nothing added")
    -- a looted material says "don't sell"; the bag slot gets the profession icon
    bags[it.id] = 1; ns.questCache = nil
    lines = {}; ns.RouteTip(tt, it.id)
    check(lines[3] and lines[3]:find("Don't sell"), "a route material in the bags: " .. tostring(lines[3]))
    check(ns.RouteNeed(it.id) == it.count and ns.RouteNeed(999999) == 0, "RouteNeed: route material vs not")
    bags[it.id] = it.count + 5
    lines = {}; ns.RouteTip(tt, it.id)
    check(lines[3] and lines[3]:find("Keep " .. it.count) and not lines[3]:find("Don't sell"), "more than the route needs: " .. tostring(lines[3]))
    bags[it.id] = 1
    local btn = CreateFrame("Button"); btn.GetID = function() return 1 end; btn.GetBagID = function() return 0 end
    local made = {}
    btn.CreateTexture = function() local t = CreateFrame("Frame"); t.SetTexture = function() end; t.SetShown = function(self, v) self.on = v end; made[#made + 1] = t; return t end
    local slotItem = it.id
    local oldC = C_Container; C_Container = { GetContainerItemID = function() return slotItem end }
    local bagF = CreateFrame("Frame"); bagF.IsShown = function() return true end
    bagF.EnumerateValidItems = function() local done; return function() if not done then done = true; return 1, btn end end end
    _G.ContainerFrame1 = bagF; ns.BagsRefresh()
    check(made[1] and made[1].on == true, "bag slot with a route material: the icon shows")
    slotItem = 999999; ns.BagsRefresh()
    check(#made == 1 and made[1].on == false, "the slot now holds something else: the icon hides")
    C_Container = oldC; _G.ContainerFrame1 = nil; bags[it.id] = nil; ns.questCache = nil
end
-- 8. fishing: formulas, zones, route, page, fish tooltip
do
    check(ns.FishChance(74, -20) == 99 and ns.FishChance(75, -20) == 100 and ns.FishChance(129, 130) == 0 and ns.FishChance(130, 130) == 5, "catch chance: zone skill + 95 = 100%, nothing below the zone skill")
    check(ns.FishSkillUp(50) == 1 and math.abs(ns.FishSkillUp(150) - 0.25) < 1e-9 and ns.FishCatches(1, 75) == 74, "skill-up per fish: every fish below 75, 25% at 150")
    local total = ns.FishCatches(1, 300)
    check(total > 1000 and total < 2500, "about " .. total .. " fish from 1 to 300")
    local z = ns.FishZones({ skill = 84, mod = 0, side = "H", cont = 1, cook = 0 })[1]
    check(z and z.chance == 100 and z.zone[3] == 1 and z.zone[4] ~= "A" and #z.zone[6] > 0, "skill 84, Horde in Kalimdor: fish in " .. (z and z.zone[1] or "?") .. " at 100%")
    local route = ns.FishRoute({ skill = 84, mod = 0, side = "H", cont = 1, cook = 0 })
    local ok, txt = #route >= 3, {}
    for i, s in ipairs(route) do txt[#txt + 1] = s.from .. "-" .. s.to .. " " .. s.zone.zone[1] .. " " .. s.zone.chance .. "%"; ok = ok and s.zone.chance == 100 and (i == 1 or s.from == route[i - 1].to) end
    check(ok and route[#route].to == 300, "route 84 -> 300 at 100% all the way: " .. table.concat(txt, ", "))
    local alliance = ns.FishZones({ skill = 30, mod = 0, side = "A", cont = 0, cook = 0 })[1]
    check(alliance.zone[4] ~= "H" and alliance.zone[3] == 0, "Alliance in the Eastern Kingdoms at 30: " .. alliance.zone[1])
    -- clean data: classic world DB zones only; Forever-only ones (Mount Hyjal) come from in-game catches later
    check(ns.FISH_ZONES[616] == nil and ns.FISH_ZONES[17] and ns.FISH_ZONES[17][5] == -20, "clean fishing data: classic zones with their skill, no Forever-only zone bundled")
    ns.Select(ns.FISHING); ns.Panel:Show(); ns.lastError = nil; ns.Panel.Render()
    local kinds = {}
    for _, r in ipairs(ns.Panel.lastRows) do kinds[r.kind] = (kinds[r.kind] or 0) + 1 end
    check(ns.lastError == nil and kinds.fish == 1 and (kinds.fstep or 0) >= 3, "fishing page renders: a now card and the route " .. tostring(ns.lastError))
    local lines = {}
    ns.FishTip({ AddLine = function(_, t) lines[#lines + 1] = t end }, 6358)
    check(lines[1] and lines[1]:find("Oily") == nil and lines[1]:find("Craftify fishing: "), "fish tooltip: " .. tostring(lines[1]))
    SlashCmdList.CRAFTIFY("fish"); check(ns.state.line == ns.FISHING and ns.Panel:IsShown(), "/craftpath fish opens the fishing page")
end
-- 9. fishing map: blue areas on a zone map, pins on the continent
C_Map = C_Map or {}
do
    local barrens = ns.FISH_ZONES[17]
    local map = barrens[2]
    WorldMapFrame = frame(); WorldMapFrame.ScrollContainer = frame(); WorldMapFrame.ScrollContainer.Child = frame()
    WorldMapFrame.ScrollContainer.Child.GetWidth = function() return 1000 end
    WorldMapFrame.GetMapID = function() return map end
    CreateVector2D = function(x, y) return { x = x, y = y } end
    C_Map.GetMapPosFromWorldPos = function(cont, v, ui) return ui, { x = 0.5 + (v.y % 7) / 100, y = 0.5 + (v.x % 5) / 100 } end
    C_Map.GetMapInfoAtPosition = function() return { mapID = map } end
    C_Map.GetMapRectOnMap = function() return 0.4, 0.5, 0.4, 0.5 end
    fire("PLAYER_LOGIN"); WorldMapFrame:Show()
    GetProfessions = function() return 1, nil, nil, 4 end
    GetProfessionInfo = function(i) if i == 4 then return "Fishing", 0, 84, 150, 0, 0, 356, 0 end return "Tailoring", 0, 142, 150, 0, 0, 197 end
    ns.lastError = nil; ns.FishMapRender()
    local spots = ns.FishSpots(map, barrens[3])
    check(ns.lastError == nil and #spots > 0, "zone map: " .. #spots .. " school spots drawn in The Barrens " .. tostring(ns.lastError))
    WorldMapFrame.GetMapID = function() return 1414 end
    ns.FishMapRender(); check(ns.lastError == nil, "continent map: fishing pins without errors " .. tostring(ns.lastError))
    CraftifyDB.fishMap = false; ns.FishMapRender(); check(ns.lastError == nil, "fishing map can be hidden")
    CraftifyDB.fishMap = nil
    -- the fishing spots stay hidden until you tick "Fishing spots" on the map (also with Fishing picked)
    local was = ns.state.line
    ns.state.line = 197; local offTailoring = ns.FishMapOn()
    ns.state.line = ns.FISHING; local onFishing = ns.FishMapOn()
    WorldMapFrame.GetMapID = function() return map end; ns.FishMapRender()
    local box = _G.CraftifyFishToggle
    local boxShown = box and box:IsShown()
    if box then box:SetChecked(true); box._scripts.OnClick(box) end
    local ticked = ns.FishMapOn()
    ns.state.line = 197; CraftifyDB.fishMap = nil
    ns.state.line = was
    check(not offTailoring and not onFishing and boxShown and ticked, "fishing spots: hidden by default (Fishing picked too); the map's box shows them ")
    check(CraftifyDB.gatherMap == nil, "gathering for crafting: off until its box on the map is ticked")
end
-- 10. languages: RU and UA on screen, names from the game untouched
do
    check(ns.Tr("Route") == "Route", "English by default (enUS client)")
    ns.SetLang("ru")
    check(ns.Tr("Route") == "Маршрут" and ns.Tr("Skill 84 / 150") == "Навык 84 / 150", "RU: labels and phrases")
    check(ns.Tr("Orange to 10, yellow to 20, green to 30, grey from 40") == "Оранжевый до 10, жёлтый до 20, зелёный до 30, серый с 40", "RU: patterns keep the numbers")
    local line = ns.Tr("GOLD NEEDED NOW  ·  113 – 150")
    check(line == "НУЖНО ЗОЛОТА СЕЙЧАС  —  113 – 150" and not ns.Tr("Search recipes…"):find("…"), "Cyrillic lines: no signs the Cyrillic font lacks (· « » …): " .. line)
    check(ns.Tr("Hillman's Cloak  ·  125") == "Hillman's Cloak  ·  125", "a line without Cyrillic keeps its dot")
    check(ns.Tr("Mooncloth Bonnet") == "Mooncloth Bonnet" and ns.Tr("Raw Brilliant Smallfish") == "Raw Brilliant Smallfish", "item names stay English")
    ns.Select(197); ns.Panel.tab = "route"; ns.lastError = nil; ns.Panel.Render()
    check(ns.lastError == nil, "RU route renders " .. tostring(ns.lastError))
    ns.Select(ns.FISHING); ns.lastError = nil; ns.Panel.Render()
    check(ns.lastError == nil and ns.Panel.title._text == "Рыбалка", "RU fishing page renders")
    local seen = {}
    local before = rawget(GameTooltip, "AddLine")
    GameTooltip.AddLine = function(_, t) seen[#seen + 1] = t end
    local row = ns.Panel.lastRows[#ns.Panel.lastRows].frame
    row._scripts.OnEnter(row)
    check(#seen > 0 and seen[#seen]:find("[А-Яа-я]") ~= nil and rawget(GameTooltip, "AddLine") ~= nil, "RU tooltip lines translated, the game's tooltip left alone: " .. tostring(seen[#seen]))
    GameTooltip.AddLine = before
    ns.SetLang("ua")
    check(ns.Tr("Route") == "Маршрут" and ns.Tr("Costs") == "Вартість" and ns.Tr("Map") == "Мапа", "UA: its own words")
    check(ns.NextLang() == "de", "button cycles EN -> RU -> UA -> DE")
    ns.SetLang("pt"); check(ns.NextLang() == "en", "... -> PT -> EN")
    for _, l in ipairs({ "de", "fr", "es", "pt" }) do
        ns.SetLang(l)
        check(ns.Tr("Costs") ~= "Costs", l .. ": Costs translated: " .. ns.Tr("Costs"))
        check(ns.Tr("Done") == "Done" or not ns.Tr("Done"):find("[89]"), l .. ": no Cyrillic leaks")
    end
    ns.SetLang("ua")
    ns.SetLang("en"); check(ns.Tr("Costs") == "Costs", "back to English")
end
-- 11. first open after login: the game creates its profession window late
do
    local P = ns.Panel
    local old = ProfessionsFrame
    P:Hide(); ProfessionsFrame = nil
    fire("TRADE_SKILL_SHOW"); for _ = 1, 3 do local fn = table.remove(timers, 1); if fn then fn() end end -- window not there yet
    ProfessionsFrame = frame(); ProfessionsFrame.CraftingPage = frame(); ProfessionsFrame.CraftingPage:Show(); ProfessionsFrame:Show() -- it shows up a moment later
    runTimers()
    check(P:IsShown() and P.mode == "dock" and P.host == ProfessionsFrame, "first open: the panel docks once the window exists")
    P:Hide(); ProfessionsFrame:Hide()
    ProfessionsFrame = frame(); ProfessionsFrame.CraftingPage = frame(); ProfessionsFrame.CraftingPage:Show()
    fire("ADDON_LOADED", "Blizzard_Professions"); ProfessionsFrame:Show()
    check(P:IsShown() and P.host == ProfessionsFrame, "hooked the moment the game loads its profession window")
    ProfessionsFrame:Hide(); ProfessionsFrame = old
end
-- 12. all professions: the game's Professions book docks the overview; a row switches; "All" button in the panel
do
    local P = ns.Panel
    GetProfessions = function() return 1, nil, nil, 4 end
    GetProfessionInfo = function(i) if i == 4 then return "Fishing", 0, 84, 150, 0, 0, 356, 0 end return "Leatherworking", 0, 113, 150, 0, 0, 165 end
    ns.PricesChanged()
    P:Hide(); ProfessionsBookFrame = frame()
    if ProfessionsFrame then ProfessionsFrame:Hide() end -- the recipe window closed: the book shows the overview
    fire("ADDON_LOADED", "Blizzard_ProfessionsBook"); ProfessionsBookFrame:Show(); runTimers() -- the overview plans one profession a frame
    local kinds, mine = {}, nil
    for _, r in ipairs(P.lastRows) do kinds[r.kind] = (kinds[r.kind] or 0) + 1 end
    check(P:IsShown() and P.mode == "book" and P.overview and (kinds.prof or 0) >= 8 and ns.lastError == nil, "Professions book: overview with " .. (kinds.prof or 0) .. " professions " .. tostring(ns.lastError))
    for _, r in ipairs(P.lastRows) do if r.kind == "prof" and r.frame.name._text == "Leatherworking" then mine = r.frame end end
    check(mine and mine.a._text:find("to 150") and mine.b._text:find("to 300"), "your profession: cost to the next rank and to 300: " .. tostring(mine and mine.a._text))
    mine._scripts.OnClick(mine)
    check(not P.overview and ns.state.line == 165 and ns.plan ~= nil, "clicking a row switches the panel to that profession")
    ProfessionsBookFrame:Hide(); check(not P:IsShown(), "closing the book closes the overview")
    ns.ShowAlone(); check(P.overview and ns.lastError == nil, "/craftpath opens Every profession")
    P.all._scripts.OnClick(P.all); check(not P.overview, "Back: the profession")
    P.all._scripts.OnClick(P.all); check(P.overview, "All: the overview again"); P.all._scripts.OnClick(P.all)
    ns.SetLang("ru"); P.overview = true; P.Render(); runTimers(); check(ns.lastError == nil and P.title._text == "Профессии", "RU overview"); ns.SetLang("en"); P.overview = false
end
-- 13. click a craft: selected in the game's profession window (list first, then the window's search, then OpenRecipe)
do
    local picked, searched, opened = {}, nil, nil
    local cur, asked
    local gi = C_TradeSkillUI.GetRecipeInfo -- the recipe the NOW card clicks (the step, or a material made first)
    C_TradeSkillUI.GetRecipeInfo = function(id) asked = id; return gi(id) end
    ProfessionsFrame = frame(); ProfessionsFrame:Show()
    ProfessionsFrame.CraftingPage = { RecipeList = { SelectRecipe = function(_, info) picked[#picked + 1] = info end,
                                                     SearchBox = { SetText = function(_, t) searched = t end } },
                                      SchematicForm = { GetRecipeInfo = function() return cur and { recipeID = asked } end } }
    C_TradeSkillUI.OpenRecipe = function(id) opened = id end
    ns.Select(197); ns.Panel.tab = "route"; ns.Panel:Show(); ns.Panel.Render()
    local nowRow
    for _, r in ipairs(ns.Panel.lastRows) do if r.kind == "now" then nowRow = r.frame end end
    local spell = ns.plan.steps[1].spell
    CraftifyCharDB.known[spell] = true; ns.Panel.Render() -- a known recipe: the click selects it (unknown: where to learn it)
    for _, r in ipairs(ns.Panel.lastRows) do if r.kind == "now" then nowRow = r.frame end end
    cur = true
    nowRow._scripts.OnClick(nowRow)
    check(#picked == 0 and not searched and not opened, "already selected: nothing touched")
    cur = nil; picked = {}
    nowRow._scripts.OnClick(nowRow); runTimers()
    -- taint: never Blizzard's list select or search box, only OpenRecipe
    check(#picked == 0 and not searched and opened == asked, "not selected: only the game's OpenRecipe, Blizzard's list and search untouched")
    -- the game picks it only if its list shows it; still not picked half a second later -> the chat says why
    local said, pr = {}, print
    print = function(...) said[#said + 1] = table.concat({ ... }, " ") end
    local saveP = rawget(_G, "Professions")
    Professions = { IsUsingDefaultFilters = function() return false end }
    nowRow._scripts.OnClick(nowRow); runTimers()
    Professions = nil
    nowRow._scripts.OnClick(nowRow); runTimers()
    print, Professions = pr, saveP
    check(said[1] and said[1]:find("filters", 1, true) and said[2] and said[2]:find("search box", 1, true) and CraftifyDB.openDiag.spell == asked,
        "not picked after the click: the chat says why (filters, else the search box): " .. tostring(said[1]) .. " / " .. tostring(said[2]))
    C_TradeSkillUI.GetRecipeInfo = gi
end
-- 14. scroll bar: drag the thumb to the end, click the track to jump
do
    local P = ns.Panel
    local cy = 500
    GetCursorPosition = function() return 0, cy end
    for _, f in ipairs({ P.track, P.thumb }) do f.GetEffectiveScale = function() return 1 end end
    P.track.GetTop = function() return 600 end; P.track.GetHeight = function() return 400 end
    ns.Select(197); P.overview = false; P.tab, P.rareFilter, P.offset = "rare", "all", 0; P:Show(); P.Render()
    check(P.maxOffset > 0 and P.thumb:IsShown(), "long list: a scroll bar with " .. P.maxOffset .. " rows to scroll")
    P.thumb._scripts.OnMouseDown(P.thumb); cy = -2000; P.thumb._scripts.OnUpdate(P.thumb); P.thumb._scripts.OnMouseUp(P.thumb)
    check(P.offset == P.maxOffset, "dragging the thumb down reaches the end")
    cy = 600; P.track._scripts.OnClick(P.track); check(P.offset == 0, "a click at the top of the track jumps to the top")
    cy = 400; P.track._scripts.OnClick(P.track); check(math.abs(P.offset - P.maxOffset / 2) <= 1, "a click in the middle jumps to the middle")
end
-- 15-22, 24 (writs v2): the board runs over Data_Writs.lua plus what Collect.lua
-- learns in game. 15 (writ quests on the Reputation tab) is retired: in the clean data writs are no reputation quests.
WRITS_ON = next(ns.WRITS) ~= nil
do local n = 0; for _ in pairs(ns.WRITS) do n = n + 1 end; check(n == 150, "writ data: the 150 writs of a player's auction scan ship; rewards and places are learned in game (" .. n .. ")") end
-- 16. Writs tab v2: after a price check every writ is on the board, grouped by profession, one state each; crafting
-- counted when you can and it's cheaper
if WRITS_ON then
    local P = ns.Panel
    GetProfessions = function() return 1 end
    GetProfessionInfo = function() return "Leatherworking", 0, 250, 300, 0, 0, 165 end
    ns.Select(165); P.overview = false; P.tab, P.offset = "writs", 0; P:Show()
    CraftifyDB.scanned = {}; ns.PricesChanged(); P.Render()
    check(ns.lastError == nil and P.lastRows[1].kind == "hint", "before a check: a hint to press Check prices " .. tostring(ns.lastError))
    local keys, n = {}, 0
    for k in pairs(ns.WRITS) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do
        local w = ns.WRITS[k]; n = n + 1
        CraftifyDB.scanned[w[1]] = { 1000 * n, time() }                     -- writs get dearer down the list
        if w[2] > 0 then CraftifyDB.scanned[w[2]] = { 500000, time() } end -- every item dear to buy: crafting should win where possible
    end
    ns.PricesChanged()
    local me = ns.WritMe()
    local rows, sum = ns.WritBoard(ns.Ctx(), me)
    local st, crafted, list = {}, 0, {}
    for _, r in ipairs(rows) do st[r.state] = (st[r.state] or 0) + 1; if r.costSrc == "craft" then crafted = crafted + 1; assert(r.cost < 500000) end end
    for k, v in pairs(st) do list[#list + 1] = k .. " " .. v end
    table.sort(list)
    check(sum.total == 150 and sum.onAH == 150 and st.buy and st.skill and (st.learn or st.recipe), "board v2: 150 writs on the auction; states " .. table.concat(list, ", "))
    check(crafted > 0, crafted .. " orders cheaper to craft yourself than to buy the item")
    local groups = ns.WritGroups(rows, me)
    check(groups[1].key == 165 and groups[1].mine and #groups >= 5, "grouped by profession: Leatherworking (yours) first, " .. #groups .. " sections")
    local oldH, oldListH = P.GetHeight, P.list._h
    P.list._h = 20000; P.GetHeight = function() return 20000 end; P.Render()
    local other, lw, head = false, 0, nil
    for _, r in ipairs(P.lastRows) do
        if r.kind == "writ" then if r.d.row.line == 165 then lw = lw + 1 elseif not ((me.skills[r.d.row.line or 0] or 0) > 0) then other = true end end
        if r.kind == "head" and r.d.open == false and not head then head = r end
    end
    check(ns.lastError == nil and lw == #groups[1].rows and not other, "your profession's section open (" .. lw .. " rows), the others folded")
    head.frame._scripts.OnClick(head.frame)
    local opened = 0
    for _, r in ipairs(P.lastRows) do if r.kind == "writ" and not ((me.skills[r.d.row.line or 0] or 0) > 0) then opened = opened + 1 end end
    check(opened > 0 and next(CraftifyDB.writsOpen) ~= nil, "a click on a folded section opens it (" .. opened .. " rows)")
    CraftifyDB.writsOpen = nil
    P.GetHeight, P.list._h = oldH, oldListH; P.Render()
    check(ns.lastError == nil and P.lastRows[#P.lastRows].kind ~= nil, "Writs tab renders the board")
    -- the board's order: least gold per reputation point, or most reputation first; "cheap" is the default
    do
        local function open(rows) local o = {}; for _, r in ipairs(rows) do if not r.order and r.state ~= "done" then o[#o + 1] = r end end return o end
        CraftifyDB.writSort = "value"
        local okV, prev, gap = true, nil, false
        for _, r in ipairs(open(ns.WritBoard(ns.Ctx(), me))) do
            local rep = r.rep or r.repEst
            local m = r.est and rep and rep > 0 and r.est / rep or nil
            if not m then gap = true elseif gap or (prev and m < prev - 1e-9) then okV = false else prev = m end
        end
        CraftifyDB.writSort = "rep"
        local okR, last = true, nil
        gap = false
        for _, r in ipairs(open(ns.WritBoard(ns.Ctx(), me))) do
            local rep = r.rep or r.repEst
            if not rep then gap = true elseif gap or (last and rep > last) then okR = false else last = rep end
        end
        CraftifyDB.writSort = nil
        check(okV and okR and prev and last, "writ order: gold per reputation rising, or reputation falling; unknown last")
        P.list._h = 20000; P.GetHeight = function() return 20000 end; P.Render()
        local tog, learnShown, craftHidden = nil, 0, true
        for _, r in ipairs(P.lastRows) do
            if r.kind == "toggle" then tog = r end
            if r.kind == "writ" then
                local s = r.d.row.state
                if (s == "learn" or s == "recipe") and r.frame.learn._shown then learnShown = learnShown + 1; r.frame.learn._scripts.OnClick(r.frame.learn) end
                if (s == "craft" or s == "buy" or s == "ready") and r.frame.learn._shown then craftHidden = false end
            end
        end
        check(tog and learnShown > 0 and craftHidden and ns.lastError == nil, "a writ whose recipe you can learn has Where to learn (" .. learnShown .. " rows); the others don't")
        do -- a reused row: after a row with the action button on the right, three options sit side by side again
            local K, pts = ns.KINDS, {}
            local f = tog.frame
            local realSP = f.c.SetPoint; f.c.SetPoint = function(_, p) pts[#pts + 1] = p end
            do
                K.toggle.fill(f, { value = "a", options = { { key = "a", label = "A" }, { key = "b", label = "B" } }, action = { label = "X", tip = "x", onClick = function() end }, set = function() end })
                K.toggle.fill(f, tog.d)
            end
            f.c.SetPoint = realSP
            check(pts[#pts] == "LEFT", "a reused toggle row puts its third option back on the left")
        end
        tog.frame.b._scripts.OnClick(tog.frame.b)
        check(CraftifyDB.writSort == "value", "the Writs tab's order buttons set the order")
        tog.frame.a._scripts.OnClick(tog.frame.a)
        check(CraftifyDB.writSort == nil, "Cheapest first is the default (nothing stored)")
        P.GetHeight, P.list._h = oldH, oldListH; P.Render()
        local scans = 0; local real2 = ns.StartScan; ns.StartScan = function() scans = scans + 1 end
        check(P.check._shown and not AuctionHouseFrame:IsShown(), "Check prices stays in sight on the Writs tab away from the auction")
        P.check._scripts.OnClick(P.check)
        ns.StartScan = real2
        check(scans == 0, "away from the auction the button only says to open it (no scan)")
        -- the Quest tab: Recalculate on the chapter's head
        P.tab, P.offset = "quest", 0; P.Render()
        local headB
        for _, r in ipairs(P.lastRows) do if r.kind == "head" and r.d.button == "Recalculate" then headB = r end end
        local sv = CraftifyCharDB.route and CraftifyCharDB.route[165]
        if sv then sv.spells = { 1 } end
        if headB then headB.d.onButton() end
        sv = CraftifyCharDB.route and CraftifyCharDB.route[165]
        check(headB and ns.plan and ns.lastError == nil and not (sv and sv.spells and sv.spells[1] == 1 and #sv.spells == 1), "Quest tab: Recalculate on the chapter's head re-plans the route")
        P.tab, P.offset = "writs", 0; P.Render()
    end
    local started; local real = ns.StartScan; ns.StartScan = function(ids) started = #ids end
    AuctionHouseFrame:Show(); P.checkedAt = {}; CraftifyDB.auctionatorAt = nil; P.Render()
    local pulsing = P.check.pulsing
    P.check._scripts.OnClick(P.check); P.Render()
    check(pulsing == true and P.check.pulsing == false, "at the auction Check prices pulses until it is pressed on this visit")
    AuctionHouseFrame:Hide()
    ns.StartScan = real
    check(started and started > 150, "Check prices on the Writs tab looks up " .. tostring(started) .. " items (writs, items, materials, sealed writs, crates)")
end
-- 17. themes: Obsidian -> Leather -> Arcane -> Obsidian, each repaints and renders
do
    local P = ns.Panel
    P:Show(); P.tab = "route"; ns.Select(197)
    local seen = {}
    do local saved = CraftifyDB.theme; CraftifyDB.theme = nil
        check(ns.ThemeKey() == "arcane", "a fresh install starts with the Arcane theme"); CraftifyDB.theme = saved end
    local order = { "leather", "arcane", "obsidian" }
    for i = 1, 3 do
        CraftifyDB.theme = order[i]; ns.ApplyTheme(); P.Render() -- the settings' theme buttons do exactly this
        seen[#seen + 1] = ns.ThemeKey()
        check(ns.lastError == nil and P.th.bg._texture ~= nil or ns.lastError == nil, "theme " .. ns.ThemeKey() .. " renders " .. tostring(ns.lastError))
    end
    check(seen[1] == "leather" and seen[2] == "arcane" and seen[3] == "obsidian", "themes: " .. table.concat(seen, " -> "))
end
-- 18. Writs before the writs are checked: cheap items first inside a state, a dear one (an 18g key) later
if WRITS_ON then
    CraftifyDB.scanned = {}
    ns.PricesChanged()
    local rows = ns.WritBoard(ns.Ctx(), ns.WritMe())
    local cheap, dear
    for _, r in ipairs(rows) do
        if r.state == "buy" and r.item > 0 then
            if not cheap then cheap = r.item; CraftifyDB.scanned[r.item] = { 500, time() }
            elseif not dear then dear = r.item; CraftifyDB.scanned[r.item] = { 181000, time() } end
        end
    end
    ns.PricesChanged()
    rows = ns.WritBoard(ns.Ctx(), ns.WritMe())
    local pc, pd
    for i, r in ipairs(rows) do if r.item == cheap then pc = i end; if r.item == dear then pd = i end end
    check(pc and pd and pc < pd, "unchecked writs: the 5s item ranks above the 18g one (" .. tostring(pc) .. " vs " .. tostring(pd) .. ")")
end
-- 19. (the v2 board has no sort switch: it sorts by state, then cost) - retired
-- 20. rewards: nothing guessed: "rep ?" until a hand-in; the turn-in's reputation message gives the real number
if WRITS_ON then
    local w
    for _, x in pairs(ns.WRITS) do if x[2] > 0 and (not w or x[1] < w[1]) then w = x end end
    local rows = ns.WritBoard(ns.Ctx(), ns.WritMe())
    local hit; for _, r in ipairs(rows) do if r.id == w[1] then hit = r end end
    check(hit and hit.rep == nil, "a writ never handed in: reputation unknown ('rep ?'), no pouch number shipped")
    local names = { [w[1]] = "Craftsman's Writ: Test Item" }
    local saveName, saveQ = C_Item.GetItemNameByID, C_QuestLog
    C_Item.GetItemNameByID = function(id) return names[id] end
    GetQuestID = function() return 95001 end; GetTitleText = function() return "Craftsman's Writ: Test Item" end
    GetQuestText = function() return "The customer waits in Duskwood." end; GetObjectiveText = function() return "Bring the item to Kzixx in Duskwood." end
    C_QuestLog = { GetQuestObjectives = function() return { { numRequired = 2 } } end, GetTitleForQuestID = function() return "Craftsman's Writ: Test Item" end, IsQuestFlaggedCompleted = function() return false end }
    fire("QUEST_DETAIL"); fire("QUEST_ACCEPTED", 95001)
    local rec = CraftifyDB.collect.writs[w[1]]
    check(rec and rec.quest == 95001 and rec.zone == "Duskwood" and rec.n == 2 and ns.WRITS[95001] and ns.WRITS[95001][3] == 2, "opened writ: its quest, the hand-in zone from the quest text, the count asked")
    local saveUnit = UnitName
    UnitName = function(u) if u == "npc" then return "Kzixx" end return saveUnit and saveUnit(u) end
    fire("QUEST_COMPLETE")
    fire("QUEST_TURNED_IN", 95001, 0, 0); fire("CHAT_MSG_COMBAT_FACTION_CHANGE", "Reputation with Durotar Supply and Logistics increased by 192.")
    rows = ns.WritBoard(ns.Ctx(), ns.WritMe())
    for _, r in ipairs(rows) do if r.id == w[1] then hit = r end end
    check(hit.rep == 192 and hit.place and hit.place[1] == "Kzixx", "after the hand-in: +192 rep as received, the customer Kzixx (" .. tostring(hit.rep) .. ")")
    C_Item.GetItemNameByID, C_QuestLog, UnitName = saveName, saveQ, saveUnit
    CraftifyDB.collect.writs[w[1]] = nil; ns.BuildWrits()
end
-- 21. a writ in the bags: "your orders" on top with what's left (item, customer) and Find / Craft / Map
if WRITS_ON then
    local P = ns.Panel
    local w
    for _, x in pairs(ns.WRITS) do if x[2] > 0 and ns.Have(x[2]) == 0 and (not w or x[1] < w[1]) then w = x end end -- (test 3 filled the bags with route items)
    bags[w[1]] = 1
    AuctionHouseFrame:Show(); P.tab, P.offset = "writs", 0; P.Render()
    local todo
    for _, r in ipairs(P.lastRows) do if r.kind == "writtodo" then todo = r.frame end end
    check(ns.lastError == nil and todo and todo.find:IsShown(), "writ in bags: a to-do card with Find at the auction " .. tostring(ns.lastError))
    local searched; AuctionHouseFrame.SearchBar = nil; ns.SearchAuctionReal = ns.SearchAuctionReal or ns.SearchAuction; ns.SearchAuction = function(t) searched = t end
    todo.find._scripts.OnClick(todo.find); check(searched ~= nil, "Find searches the item: " .. tostring(searched))
    bags[w[2]] = 5; P.Render()
    for _, r in ipairs(P.lastRows) do if r.kind == "writtodo" then todo = r.frame end end
    check(todo.step._text:find("Item ready"), "item in bags: 'Item ready, bring it to the customer'")
    bags[w[1]], bags[w[2]] = nil, nil; AuctionHouseFrame:Hide()
end
-- 21b. Craft on a held writ orders it: Purchases > Orders, a small quest in Quest / Leveling / the tracker (learn
--      the recipe first when you don't know it); Craft again = Undo order; the turn-in ends the order. Rank-estimated rep.
if WRITS_ON then
    local P = ns.Panel
    local pick
    for _, r in ipairs(ns.WritBoard(ns.Ctx(), ns.WritMe())) do
        if (r.state == "craft" or r.state == "learn") and r.item > 0 and ns.Have(r.item) == 0 and (not pick or r.id < pick.id) then pick = r end
    end
    check(pick ~= nil, "a writ you can craft or learn: " .. tostring(pick and pick.id))
    bags[pick.id] = 1; CraftifyCharDB.orders = {}
    local function todoOf() P.tab, P.offset = "writs", 0; P.Render(); for _, r in ipairs(P.lastRows) do if r.kind == "writtodo" and r.d.row.id == pick.id then return r.frame end end end
    local todo = todoOf()
    check(ns.lastError == nil and todo and todo.craft:IsShown() and todo.craft._text == "Craft", "held writ: a Craft button " .. tostring(ns.lastError))
    check(todo.where._text:find("Writ in your bags", 1, true) or todo.where._text:find("Writ in your bank", 1, true), "held writ: says where the writ is: " .. tostring(todo.where._text))
    todo.craft._scripts.OnClick(todo.craft)
    check(CraftifyCharDB.orders[pick.id] ~= nil and todoOf().craft._text == "Undo order", "Craft orders it; the button turns to Undo order")
    local oldH, oldListH = P.GetHeight, P.list._h
    P.list._h = 20000; P.GetHeight = function() return 20000 end
    P.overview = false; P.tab, P.offset = "shop", 0; P.Render()
    local head, nO = false, 0
    for _, r in ipairs(P.lastRows) do if r.kind == "head" and r.d.text == "Orders" then head = true end; if r.kind == "shop" and r.d.order and not r.d.recipeFor then nO = nO + 1 end end
    check(ns.lastError == nil and head and nO == #ns.OrderMats(pick.w), "Purchases: the Orders section with its " .. nO .. " materials")
    do -- one group per ordered item (Remove), Clear all on the section
        local other
        for k, x in pairs(ns.WRITS) do if x[1] ~= pick.id and ns.WritMaker(x[2]) and (not other or x[1] < other) then other = x[1] end end
        ns.ToggleOrder(other); P.Render()
        local groups, sec = {}, nil
        for _, r in ipairs(P.lastRows) do
            if r.kind == "head" and r.d.button == "Remove" then groups[#groups + 1] = r.d end
            if r.kind == "head" and r.d.text == "Orders" then sec = r.d end
        end
        check(#groups == 2 and sec and sec.button == "Clear all", "Purchases: a group per ordered item (" .. #groups .. ") and Clear all")
        check(groups[1].item and groups[1].text:find("|T", 1, true), "an order's head carries its item: icon and the game's tooltip")
        do -- "make 50": the count row scales the materials; orders ride into the Auctionator list
            local w1
            for _, w in ipairs(ns.OrderList()) do if w[1] == pick.id then w1 = w end end
            local function need() local t = 0; for _, m in ipairs(ns.OrderMats(w1)) do t = t + m.need end; return t end
            local qty
            for _, r in ipairs(P.lastRows) do if r.kind == "qty" and not qty then qty = r end end
            local base = need()
            bags[pick.item] = 0
            local before = need()
            ns.SetOrderCount(pick.id, 50); P.Render()
            check(qty and ns.OrderCount(w1) == 50 and need() >= before * 50 / math.max(1, w1[3] or 1) - 1 and need() > before, "count 50: the materials grow (" .. before .. " -> " .. need() .. ")")
            local before2 = {}; for id, o in pairs(CraftifyCharDB.orders) do before2[id] = ns.OrderCount({ id }) end
            qty.d.set(qty.d.n + 1); local moved = 0
            for id in pairs(CraftifyCharDB.orders) do if ns.OrderCount({ id }) == before2[id] + 1 then moved = moved + 1 end end
            check(moved == 1, "the count row's + adds one to its order")
            ns.SetOrderCount(pick.id, 0); check(ns.OrderCount(w1) == 1, "the count never goes under 1")
            ns.SetOrderCount(pick.id, 50)
            local terms
            local sA = Auctionator
            Auctionator = { API = { v1 = { CreateShoppingList = function(_, _, t) terms = t end, ConvertToSearchString = function(_, x) return x.searchString .. "#" .. tostring(x.quantity) end } } }
            local n = ns.ToAuctionator()
            local more, hit, dup = ns.OrderMore(), 0, {}
            for _, t in ipairs(terms or {}) do local nm = t:match("^(.-)#"); dup[nm] = (dup[nm] or 0) + 1 end
            local dupOk = true; for _, c in pairs(dup) do if c > 1 then dupOk = false end end
            check(n and n > 0 and dupOk, "To Auctionator: orders' materials in the list, one search per item (" .. tostring(n) .. ")")
            P.tab, P.offset = "shop", 0; P.Render()
            local tg; for _, r in ipairs(P.lastRows) do if r.kind == "toggle" then tg = r end end
            check(tg and tg.d.action and tg.frame.c:IsShown(), "To Auctionator sits on the top row of Purchases, always in sight")
            Auctionator = sA; ns.SetOrderCount(pick.id, 1)
        end
        groups[2].onButton(); P.Render()
        local left = 0; for _ in pairs(CraftifyCharDB.orders) do left = left + 1 end
        check(left == 1, "Remove drops one item's order")
        ns.ToggleOrder(other); sec.onButton()
        check(next(CraftifyCharDB.orders) == nil, "Clear all empties the queue")
        ns.ToggleOrder(pick.id); P.tab = "shop"; P.Render()
    end
    local qrow
    local wq = {}; ns.WritQuestRows(wq)
    for _, d in ipairs(wq) do if d.kind == "hint" and d.text:find(ns.ClientItemName(pick.item), 1, true) then qrow = d end end
    check(qrow and qrow.text:find("craft it: 0/") and qrow.text:find("Materials: ", 1, true) and qrow.text:find("Turn in: ", 1, true)
        and (pick.state ~= "learn" or (qrow.text:find("Learn the recipe", 1, true) and qrow.onClick ~= nil)), "Writs: the writ's small quest (" .. pick.state .. "): " .. tostring(qrow and qrow.text))
    do -- the Quest tab keeps leveling whole: one line for the writs, its click opens the Writs tab with their quests on top
        local link, mixed
        for _, d in ipairs(ns.QuestItems()) do
            if d.kind == "hint" and d.text:find("Writs · ", 1, true) and d.onClick then link = d end
            if d ~= link and d.kind == "hint" and d.text:find("Turn in: ", 1, true) then mixed = d.text end
        end
        check(link and not mixed and link.text:find("1 in progress", 1, true), "Quest: one writ line, no writ steps mixed in: " .. tostring(link and link.text or mixed))
        P.tab = "quest"; link.onClick()
        local top
        for _, r in ipairs(P.lastRows) do if r.kind == "head" then top = top or r.d.text end end
        check(ns.lastError == nil and P.tab == "writs" and top and top:find("to hand in", 1, true), "its click opens Writs, the writ quests first: " .. tostring(top))
    end
    do -- every order row is clickable with the item's info: a known recipe opens (shut window: secure cover first)
        GameTooltip:ClearLines(); local okTip = pcall(qrow.tip); check(okTip and qrow.onClick ~= nil, "Quest: the order row has a click and an item tooltip")
        local saved, picked = ns.SelectRecipe, nil
        ns.SelectRecipe = function(s) picked = s end
        local fake = { state = "craft", spell = pick.spell, item = pick.item, n = 1, w = pick.w, id = pick.id }
        local fn, cs = ns.OrderClick(fake, nil, nil); fn()
        check(picked == pick.spell and cs == pick.spell, "a known recipe: the click opens it, the row carries it for the profession cover")
        ns.SelectRecipe = saved
        GameTooltip:ClearLines(); check(pcall(ns.OrderTip, fake), "the order tooltip draws for a known recipe")
    end
    P.tab = "route"; P.Render(); check(ns.lastError == nil, "Leveling renders with an order " .. tostring(ns.lastError))
    do local mixed; for _, r in ipairs(P.lastRows) do if r.kind == "head" and r.d.text == "Orders: craft" then mixed = true end end
       check(not mixed, "Leveling: no order rows between the route steps") end
    local tl = {}; ns.WritTrackerLines(tl)
    check(tl[1] and tl[1]:find("Writ", 1, true) and (tl[1]:find("buy materials", 1, true) or tl[1]:find("craft it", 1, true) or pick.state == "learn" and tl[1]:find("Learn the recipe", 1, true)), "tracker: the writ's next step: " .. tostring(tl[1]))
    do -- an unknown recipe a vendor sells: the task names the vendor and the place (click: map pin)
        local sp, vend
        for s, r in pairs(ns.RECIPES) do
            if r[8] == "i" and r[2] > 0 then
                local _, npc = ns.Vendor(r[9], ns.Faction())
                local pl = npc and ns.NPC_PLACES[npc]
                if pl and pl[2] and pl[3] and (not sp or s < sp) then sp, vend = s, pl end
            end
        end
        if sp then
            local txt, act = ns.OrderLearnStep({ spell = sp, state = "recipe", item = ns.RECIPES[sp][2], n = 1, id = 1 })
            check(txt and txt:find("Buy ", 1, true) and txt:find(vend[1], 1, true) and act ~= nil, "a vendor recipe: buy it at " .. vend[1] .. ": " .. tostring(txt))
        end
    end
    ns.TrackerUpdate(); check(ns.lastError == nil, "the tracker draws with writ lines " .. tostring(ns.lastError))
    todo = todoOf(); todo.craft._scripts.OnClick(todo.craft)
    check(CraftifyCharDB.orders[pick.id] == nil and todoOf().craft._text == "Craft", "Undo order: back to Craft")
    -- the turn-in ends the order (its writ quest, learned when you opened the writ)
    ns.ToggleOrder(pick.id)
    CraftifyDB.collect.writs = CraftifyDB.collect.writs or {}
    CraftifyDB.collect.writs[pick.id] = { quest = 95777 }; ns.BuildWrits()
    fire("QUEST_TURNED_IN", 95777, 0, 0)
    check(CraftifyCharDB.orders[pick.id] == nil, "turned in: the order is finished (its materials leave Purchases)")
    -- rep: one hand-in teaches the writs of the same rank (~), never other ranks
    local function band(r) local x = r.spell and ns.RECIPES[r.spell]; return x and math.min(4, math.floor((x[4] or 0) / 75) + 1) end
    local rows0, same, other = ns.WritBoard(ns.Ctx(), ns.WritMe()), nil, nil
    for _, r in ipairs(rows0) do
        if r.id ~= pick.id and band(r) and not r.rep then
            if band(r) == band(pick) then same = same or r elseif not other then other = r end
        end
    end
    do -- before any hand-in: the public base by rank (175 / 225 / 300)
        local ok, n = true, 0
        for _, r in ipairs(rows0) do if band(r) and not r.rep then n = n + 1; ok = ok and r.repEst == ({ 175, 175, 225, 300 })[band(r)] and r.repPublic end end
        check(ok and n > 0, "rep before any hand-in: the rank's public base on " .. n .. " writs")
    end
    do -- a level 10 character: Expert writs say level 20, Artisan 35, Journeyman nothing; at 60 nobody is warned
        local oldLevel, ok, n = UnitLevel, true, 0
        UnitLevel = function() return 10 end
        for _, r in ipairs(ns.WritBoard(ns.Ctx(), ns.WritMe())) do
            local want = ({ nil, nil, 20, 35 })[band(r) or 0]
            ok = ok and r.needLevel == want and (not want or ns.WritStateText(r):find(tostring(want), 1, true) ~= nil); n = n + (want and 1 or 0)
        end
        UnitLevel = function() return 60 end
        for _, r in ipairs(ns.WritBoard(ns.Ctx(), ns.WritMe())) do ok = ok and r.needLevel == nil end
        UnitLevel = oldLevel
        check(ok and n > 0, "writ level: Expert needs 20 and Artisan 35 on " .. n .. " writs of a level 10 character, nobody at 60")
    end
    CraftifyDB.collect.writs[pick.id].rep = 125; ns.BuildWrits()
    local est, oth
    for _, r in ipairs(ns.WritBoard(ns.Ctx(), ns.WritMe())) do if same and r.id == same.id then est = r.repEst end; if other and r.id == other.id then oth = r.repEst end end
    check(ns.WritRepNow(82) == 191 and ns.WritRepNow(200) == 300 and ns.WritRepNow(175) == 175 and ns.WritRepNow(330) == 330 and ns.WritRepNow(nil) == nil, "rep: a hand-in recorded at the old reward reads as the same rank's new one; new values stay")
    check(same and est == 225 and (not other or (oth ~= 225 or band(other) == 3)), "rep: a hand-in of 125 (old Expert) gives ~225 to its rank; others keep the public base (" .. tostring(est) .. ", other rank " .. tostring(oth) .. ")")
    CraftifyDB.collect.writs[pick.id] = nil; ns.BuildWrits()
    P.GetHeight, P.list._h = oldH, oldListH
    bags[pick.id] = nil; CraftifyCharDB.orders = {}
    -- the auction button: dragged = kept from the AH's top-right corner, in its own units
    local B, A = CraftifyAHButton, AuctionHouseFrame
    local sv = { B.GetRight, B.GetBottom, B.GetEffectiveScale, A.GetRight, A.GetTop, A.GetEffectiveScale }
    B.GetRight, B.GetBottom, B.GetEffectiveScale = function() return 500 end, function() return 640 end, function() return 1 end
    A.GetRight, A.GetTop, A.GetEffectiveScale = function() return 480 end, function() return 600 end, function() return 1 end
    B._scripts.OnDragStop(B)
    local at = CraftifyDB.dock and CraftifyDB.dock.ahButton
    check(at and at[1] == 20 and at[2] == 40, "auction button dragged: kept at +20, +40 from the AH's corner")
    B.GetRight, B.GetBottom, B.GetEffectiveScale, A.GetRight, A.GetTop, A.GetEffectiveScale = unpack(sv)
    CraftifyDB.dock.ahButton = nil
end
do -- close X marks are textures (a font without "×" lost them)
    local bad = {}
    for _, f in ipairs({ "UI.lua", "Settings.lua", "ReportUI.lua", "AchievementsUI.lua" }) do
        local s = io.open("Craftify/" .. f):read("*a")
        if s:find('SetText%("×"%)') then bad[#bad + 1] = f end
    end
    check(#bad == 0 and ns.CloseButton ~= nil, "close buttons: texture X everywhere (" .. table.concat(bad, ",") .. ")")
end
do -- the game fonts draw Windows-1252 and Cyrillic only, so no other
   -- sign (arrow, approx, minus) may appear in any file the game loads, translations included
    local CP1252 = { [0x152] = 1, [0x153] = 1, [0x160] = 1, [0x161] = 1, [0x178] = 1, [0x17D] = 1, [0x17E] = 1, [0x192] = 1, [0x2C6] = 1, [0x2DC] = 1,
        [0x2013] = 1, [0x2014] = 1, [0x2018] = 1, [0x2019] = 1, [0x201A] = 1, [0x201C] = 1, [0x201D] = 1, [0x201E] = 1, [0x2020] = 1, [0x2021] = 1,
        [0x2022] = 1, [0x2026] = 1, [0x2030] = 1, [0x2039] = 1, [0x203A] = 1, [0x20AC] = 1, [0x2122] = 1 }
    local bad = {}
    for f in io.open("Craftify/Craftify.toc"):read("*a"):gmatch("[^\r\n]+") do
        if f:find("%.lua$") then
            local s = io.open("Craftify/" .. f):read("*a")
            local i = 1
            while i <= #s do
                local b = s:byte(i)
                local cp, len = b, 1
                if b >= 0xF0 then cp, len = -1, 4
                elseif b >= 0xE0 then cp, len = (b % 16) * 4096 + (s:byte(i + 1) % 64) * 64 + s:byte(i + 2) % 64, 3
                elseif b >= 0xC0 then cp, len = (b % 32) * 64 + s:byte(i + 1) % 64, 2 end
                if cp > 0xFF and not (cp >= 0x400 and cp <= 0x4FF) and not CP1252[cp] then bad[#bad + 1] = f .. ":" .. string.format("U+%04X", cp) end
                i = i + len
            end
        end
    end
    check(#bad == 0, "game-font glyphs only (Windows-1252 + Cyrillic) in every loaded file: " .. table.concat(bad, " ", 1, math.min(#bad, 8)))
end
do -- a font without a letter its language needs falls back to PT Sans for that language, and Settings says so
    local saveP, saveL, saveF = ns.fontProbe, CraftifyDB.lang, CraftifyDB.font
    local W = { Hamburg = 50, ["\238\128\128"] = 9 }
    local fake = { SetFont = function() return true end, SetText = function(s, t) s.t = t end,
                   GetUnboundedStringWidth = function(s) return W[s.t] or (s.t == "Ї" and 9 or 7) end }
    ns.fontProbe = fake
    CraftifyDB.font = { ua = "morpheus", ru = "morpheus" }
    ns.SetLang("ua")
    check(ns.fontFallback and ns.fontFallback[3] == "Ї" and ns.FONT.body:find("PTSans") ~= nil, "a font without 'Ї' for Ukrainian: PT Sans instead, noted")
    ns.SetLang("ru")
    check(ns.fontFallback == nil and ns.FONT.body:find("MORPHEUS") ~= nil, "the same font with all Russian letters: kept")
    ns.fontProbe, CraftifyDB.font = saveP, saveF; ns.SetLang(saveL or "en"); CraftifyDB.lang = saveL
end
-- 22. writ prices from Auctionator's full scan (seen today) count without our own check; old ones don't
if WRITS_ON then
    CraftifyDB.scanned = {}
    local w
    for _, x in pairs(ns.WRITS) do if not w or x[1] < w[1] then w = x end end
    local age = 0
    Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) if id == w[1] then return 13851 end end,
                                   GetAuctionAgeByItemID = function(_, id) if id == w[1] then return age end end } } }
    ns.PricesChanged()
    local rows = ns.WritBoard(ns.Ctx(), ns.WritMe())
    local hit; for _, r in ipairs(rows) do if r.w == w then hit = r end end
    check(hit and hit.writ == 13851 and hit.writSrc == "auctionator", "a writ Auctionator saw today: 1g 38s 51c counts")
    age = 5; rows = ns.WritBoard(ns.Ctx(), ns.WritMe())
    for _, r in ipairs(rows) do if r.w == w then hit = r end end
    check(hit.writ == nil, "seen 5 days ago: not trusted")
    Auctionator = nil
end
-- 23. a lot of 19 writs at 1g 38s 51c each: the price is per unit already (it was read as 7s 29c)
do
    local save = { C_AuctionHouse.GetNumCommoditySearchResults, C_AuctionHouse.GetNumItemSearchResults, C_AuctionHouse.GetItemSearchResultInfo, C_AuctionHouse.MakeItemKey }
    C_AuctionHouse.GetNumCommoditySearchResults = function() return 0 end
    C_AuctionHouse.MakeItemKey = function(id) return { itemID = id } end
    C_AuctionHouse.GetNumItemSearchResults = function() return 1 end
    C_AuctionHouse.GetItemSearchResultInfo = function() return { buyoutAmount = 13851, quantity = 19 } end
    CraftifyDB.scanned = {}; AuctionHouseFrame:Show()
    ns.StartScan({ 264061 }, { [264061] = 1 })
    ns.ReadResults(264061)
    check(CraftifyDB.scanned[264061] and CraftifyDB.scanned[264061][1] == 13851, "lot price per unit: " .. tostring(CraftifyDB.scanned[264061] and CraftifyDB.scanned[264061][1]))
    C_AuctionHouse.GetNumCommoditySearchResults, C_AuctionHouse.GetNumItemSearchResults, C_AuctionHouse.GetItemSearchResultInfo, C_AuctionHouse.MakeItemKey = save[1], save[2], save[3], save[4]
    runTimers(); AuctionHouseFrame:Hide()
end
-- 23b. an item you open yourself at the auction (no check running): every price level is kept, the last need reused
do
    local save = { C_AuctionHouse.GetNumCommoditySearchResults, C_AuctionHouse.GetCommoditySearchResultInfo }
    local lv = { { 70, 2 }, { 73, 290 }, { 74, 62 } }
    C_AuctionHouse.GetNumCommoditySearchResults = function() return #lv end
    C_AuctionHouse.GetCommoditySearchResultInfo = function(_, i) return { unitPrice = lv[i][1], quantity = lv[i][2] } end
    CraftifyDB.scanned = { [7974] = { 80, time() - 999, nil, nil, 100, 300 } }
    fire("COMMODITY_SEARCH_RESULTS_UPDATED", 7974)
    local s = CraftifyDB.scanned[7974]
    check(s and type(s[4]) == "table" and #s[4] == 3 and s[4][2][1] == 73 and s[4][2][2] == 290 and s[5] == 354 and s[6] == 300,
        "passive search: 3 price levels kept, 354 on sale, need 300 kept, fill price " .. tostring(s and s[1]))
    C_AuctionHouse.GetNumCommoditySearchResults, C_AuctionHouse.GetCommoditySearchResultInfo = save[1], save[2]
end
-- 23c. the auction search never touches Blizzard's search bar (taint on Buy Now): Auctionator's search, else a chat line
do
    ns.SearchAuction = ns.SearchAuctionReal or ns.SearchAuction
    local touched, got, said = false, nil, nil
    AuctionHouseFrame:Show(); AuctionHouseFrame.SearchBar = { SearchBox = { SetText = function() touched = true end }, StartSearch = function() touched = true end }
    local saveA, savePrint = Auctionator, print
    Auctionator = { API = { v1 = { MultiSearchExact = function(_, t) got = t[1] end } } }
    ns.SearchAuction("Raptor Egg")
    Auctionator = nil; print = function(s) said = s end
    ns.SearchAuction("Raptor Egg")
    Auctionator, print = saveA, savePrint
    check(not touched and got == "Raptor Egg" and said and said:find("Raptor Egg", 1, true), "auction search: Auctionator's window, else a chat line; Blizzard's bar untouched")
    AuctionHouseFrame.SearchBar = nil; AuctionHouseFrame:Hide()
end
-- 24. two icons on an order: the writ (its price, click = search the writ) and the item (buy vs craft, click = search the item)
if WRITS_ON then
    local P = ns.Panel
    CraftifyDB.writsOpen = { [0] = true }
    P.tab, P.offset = "writs", 0; P:Show(); AuctionHouseFrame:Show(); P.Render()
    local row
    for _, r in ipairs(P.lastRows) do if r.kind == "writ" and r.d.row.item > 0 then row = r.frame; break end end
    -- the order card's lines ran into the rep column. Every state, every language: each line fits
    -- its own width (name / state / prices are cut with "..." at that width, so fitting = nothing hidden)
    do
        local bad = {}
        local probe = row.state
        for _, lang in ipairs({ "en", "ru", "ua", "de", "fr", "es", "pt" }) do
            ns.SetLang(lang)
            for _, st in ipairs({ "ready", "craft", "learn", "recipe", "skill", "done", "buy" }) do
                probe:SetText(ns.WritStateText({ state = st, needSkill = 300 }))
                if probe:GetStringWidth() > rawget(probe, "_fw") then bad[#bad + 1] = lang .. ":" .. probe:GetText() end
            end
            row.sub:SetText(ns.Tr("writ ~") .. "99s 99c  ·  " .. ns.Tr("craft ~") .. "19s 55c")
            if row.sub:GetStringWidth() > rawget(row.sub, "_fw") then bad[#bad + 1] = lang .. ":" .. row.sub:GetText() end
            row.name:SetText("Lesser Invisibility Potion ×2")
            if row.name:GetStringWidth() > rawget(row.name, "_fw") then bad[#bad + 1] = lang .. ":" .. row.name:GetText() end
        end
        ns.SetLang("en"); P.Render()
        check(#bad == 0 and rawget(row.rep, "_fw") == 78, "order card: name / state / prices fit their width in 7 languages, rep column fixed: " .. table.concat(bad, " | "))
        for _, r in ipairs(P.lastRows) do if r.kind == "writ" and r.d.row.item > 0 then row = r.frame; break end end
    end
    local saveName = C_Item.GetItemNameByID
    C_Item.GetItemNameByID = function(id) if id >= 264000 and id < 264400 then return "Craftsman's Writ: Test" end end
    local searched; AuctionHouseFrame.SearchBar = nil; ns.SearchAuctionReal = ns.SearchAuctionReal or ns.SearchAuction; ns.SearchAuction = function(t) searched = t end
    row.writB._scripts.OnClick(row.writB); local a = searched
    C_Item.GetItemNameByID = saveName
    row.itemB._scripts.OnClick(row.itemB); local b = searched
    check(ns.lastError == nil and a and a:find("^Craftsman's Writ") and b and not b:find("^Craftsman's Writ"), "writ icon searches the writ (" .. tostring(a) .. "), item icon the item (" .. tostring(b) .. ")")
    local lines = {}; local add = GameTooltip.AddDoubleLine; GameTooltip.AddDoubleLine = function(_, l) lines[#lines + 1] = l end
    row.itemB._scripts.OnEnter(row.itemB); GameTooltip.AddDoubleLine = add
    check(#lines >= 1, "item icon tooltip: " .. table.concat(lines, " / "))
    AuctionHouseFrame:Show(); searched = nil; row._scripts.OnClick(row)
    check(searched and not searched:find("^Craftsman's Writ"), "a click on the row searches the item (its writ shows up too): " .. tostring(searched))
    AuctionHouseFrame:Hide(); CraftifyDB.writsOpen = nil
end
-- 25d. disenchanting for Enchanting skill (Forever: a point each up to 20, rarer to 60)
do
    check(ns.DisenchantChance and ns.DisenchantChance(10) == 1 and ns.DisenchantChance(50) == 0.25, "disenchant skill-up rule loaded")
    local items = { -- bag 0: a cheap green belt, a dearer green sword, a white shirt, a green above your skill
        { itemID = 9001, quality = 2, hyperlink = "item:9001" }, { itemID = 9002, quality = 2, hyperlink = "item:9002" },
        { itemID = 9003, quality = 1, hyperlink = "item:9003" }, { itemID = 9004, quality = 2, hyperlink = "item:9004" } }
    local data = { [9001] = { "Green Belt", 2, 12, 4, 30 }, [9002] = { "Green Sword", 2, 14, 2, 90 }, [9003] = { "White Shirt", 1, 5, 4, 5 }, [9004] = { "High Gloves", 2, 33, 4, 400 } }
    local oldC, oldI, oldII, oldS = C_Container, GetItemInfo, GetItemInfoInstant, ns.Skill
    C_Container = { GetContainerNumSlots = function(b) return b == 0 and #items or 0 end, GetContainerItemInfo = function(b, s) return b == 0 and items[s] or nil end }
    local function id(l) return tonumber(tostring(l):match("(%d+)")) end
    GetItemInfo = function(l) local d = data[id(l)]; if d then return d[1], l, d[2], d[3], 1, "", "", 1, "", 0, d[5] end end
    GetItemInfoInstant = function(l) local d = data[id(l)]; if d then return id(l), "", "", "", 0, d[4] end end
    ns.DECountsReset()
    local list = ns.DisenchantCandidates(5)
    check(#list == 2 and list[1].name == "Green Belt" and list[2].name == "Green Sword", "bags: 2 greens to disenchant at skill 5, cheapest first (white and too-high skipped)")
    ns.Skill = function(line) if line == 333 then return 5 end return oldS(line) end
    -- the item tooltip's disenchant block (lines only: AddLine / AddDoubleLine)
    data[9005] = { "Green Bracers 24", 2, 24, 4, 120 }; data[9006] = { "Blue Axe 30", 3, 30, 2, 900 }
    local function tipOf(id) local t = {}; ns.DisenchantTip({ AddLine = function(_, l) t[#t + 1] = l end, AddDoubleLine = function(_, l, r) t[#t + 1] = l .. " = " .. r end }, id); return t end
    local tl = tipOf(9001)
    local txt = table.concat(tl, " | ")
    check(tl[1] and tl[1]:find("Enchanting 1%) = you can") and txt:find("80%% Strange Dust ×1%-2") and txt:find("%+1 Enchanting %(chance 100%%%)") and txt:find("on average ~") and txt:find("Sell to a vendor = 30"), "green ilvl 12 tooltip: " .. txt)
    tl = tipOf(9005); txt = table.concat(tl, " | ")
    check(tl[1] and tl[1]:find("Enchanting 25%) = you have 5") and txt:find("75%% Strange Dust ×4%-6") and txt:find("15%% Lesser Astral") and txt:find("10%% Small Glimmering") and not txt:find("%+1 Enchanting"), "green ilvl 24 tooltip: " .. txt)
    tl = tipOf(9006); txt = table.concat(tl, " | ")
    check(#tl >= 3 and txt:find("Enchanting 50%)") and txt:find("100%% Large Glimmering Shard ×1"), "blue ilvl 30 tooltip: " .. txt)
    check(#tipOf(9003) == 0, "white shirt: no disenchant lines")
    do -- the best of disenchant / vendor / auction is green, the others white
        local g = {}
        ns.DisenchantTip({ AddLine = function() end, AddDoubleLine = function(_, l, r, _, _, _, rr, rg, rb) g[l] = (rr == 0.4 and rg == 1 and rb == 0.4) end }, 9002)
        local de, ven = g["  Disenchant, on average ~"], g["  Sell to a vendor"]
        check(de ~= nil and ven ~= nil and de ~= ven, "exactly one of disenchant/vendor is green (sword sells for 90c)")
    end
    tl = tipOf(9004)
    check(tl[1] and tl[1]:find("Enchanting 75%) = you have 5"), "too high for you: " .. tostring(tl[1]))
    CraftifyDB.deTips = false -- the old setting is gone: Enchanting always shows it
    check(#tipOf(9001) > 0, "Enchanting known: disenchant lines always, whatever the old setting said")
    CraftifyDB.deTips = nil
    ns.Skill = function(line) if line == 333 then return 0 end return oldS(line) end
    check(#tipOf(9001) == 0, "no Enchanting, setting off (the default): no disenchant lines")
    CraftifyDB.deTipsAll = true
    tl = tipOf(9001)
    check(tl[1] and tl[1]:find("you don't know Enchanting"), "no Enchanting, setting on: shown -> " .. tostring(tl[1]))
    CraftifyDB.deTipsAll = nil
    ns.Skill = function(line) if line == 333 then return 5 end return oldS(line) end
    data[9005], data[9006] = nil, nil
    -- the Enchanting quest shows the card
    local P = ns.Panel
    GetProfessionInfo = function() return "Enchanting", 0, 5, 75, 0, 0, 333 end
    local saveLME, saveSD = CraftifyDB.scanned[10938], CraftifyDB.scanned[10940]
    CraftifyDB.scanned[10938], CraftifyDB.scanned[10940] = { 2500, time() }, { 800, time() } -- vendors hold 2-4 (world data): auction prices like on a realm
    ns.Select(333); ns.state.skill, ns.state.max = 5, 75; ns.questCache = nil; P.tab = "quest"; P.offset = 0; P.overview = false; P:Show(); ns.lastError = nil; P.Render()
    -- disenchanting is part of the route now: the quest buys greens like a material and disenchants them to 20
    local q = ns.BuildQuest()
    local buy, dis
    for _, o in ipairs(q.objectives) do
        if o.kind == "ah" and o.id < 0 then buy = o end
        if o.kind == "craft" and ns.RECIPES[o.spell].de then dis = o end
        io.write("   [quest] " .. ns.QuestText(o) .. "  " .. tostring(o.got) .. "/" .. tostring(o.need) .. string.char(10))
    end
    check(buy and buy.got == 2 and ns.QuestText(buy):find("item level 5%-20"), "Enchanting quest: buy greens to disenchant, the 2 in your bags count -> " .. tostring(buy and ns.QuestText(buy)))
    check(dis and dis.need >= 10 and ns.QuestText(dis):find("Disenchant greens until"), "Enchanting quest: disenchant them until skill " .. tostring(dis and dis.need))
    local comp
    for _, r in ipairs(P.lastRows) do local t = rawget(r.frame, "text") and r.frame.text._text; if t and t:find("Disenchanting on the route") then comp = t end end
    check(ns.lastError == nil and comp and ns.plan.noDE, "route with vs without disenchanting: " .. tostring(comp) .. " " .. tostring(ns.lastError))
    check(ns.plan.money.net <= ns.plan.noDE.net, "disenchanting makes the route cheaper (net " .. ns.plan.money.net .. " vs " .. ns.plan.noDE.net .. ")")
    -- the hover names real cheap greens; the Shopping tab shows the row; Auctionator gets the cheapest with a price cap
    local tl = {}
    local oldAdd, oldDbl = GameTooltip.AddLine, GameTooltip.AddDoubleLine
    GameTooltip.AddLine = function(_, t) tl[#tl + 1] = t end; GameTooltip.AddDoubleLine = function(_, l, r) tl[#tl + 1] = l .. " = " .. r end
    ns.DETooltip(buy.id)
    GameTooltip.AddLine, GameTooltip.AddDoubleLine = oldAdd, oldDbl
    check(#tl >= 5 and tl[2]:find("%(%d+%)"), "hover: the cheapest greens -> " .. tostring(tl[2]))
    P.tab = "shop"; P.offset = 0; ns.lastError = nil; P.Render()
    local shopRow
    for _, r in ipairs(P.lastRows) do local t = rawget(r.frame, "name") and r.frame.name._text; if t and t:find("disenchant") then shopRow = t end end
    check(ns.lastError == nil and shopRow, "Shopping tab: " .. tostring(shopRow) .. " " .. tostring(ns.lastError))
    local terms = {}
    local oldA = Auctionator
    Auctionator = { API = { v1 = { CreateShoppingList = function(_, _, t) terms = t end,
        ConvertToSearchString = function(_, term) return term.searchString .. (term.maxPrice and ("<" .. term.maxPrice) or "") end } } }
    P.tab = "quest"; P.shopScope = "next"
    local n = ns.ToAuctionator()
    Auctionator = oldA
    local deTerms = 0
    for _, t in ipairs(terms) do if t:find("<%d+") then deTerms = deTerms + 1 end end
    check(n and deTerms >= 5, "Auctionator list: " .. tostring(n) .. " searches, " .. deTerms .. " greens with a price cap (" .. tostring(terms[1]) .. ")")
    -- the buy plan from the auction's lots: which greens, how many, at most what
    local rows = ns.DERows(ns.DEBand(buy.id), ns.plan.ctx.live)
    local a1, a2 = rows[1], rows[2]
    CraftifyDB.scanned[a1.id] = { a1.price, time(), nil, { { a1.price, 3 }, { a1.price + 40, 2 } } }
    CraftifyDB.scanned[a2.id] = { a2.price, time(), nil, { { a2.price, 4 } } }
    local bp = ns.DEBuyPlan(buy.id, 6, ns.plan.ctx.live)
    local sum, okCap = 0, true
    for _, x in ipairs(bp.items) do sum = sum + x.count; if x.maxUnit > bp.cap then okCap = false end end
    check(bp.got == 6 and sum == 6 and okCap and bp.items[1].row.id == a1.id, "buy plan: 6 greens from the lots, under the cap " .. bp.cap .. ", " .. #bp.items .. " items, first " .. bp.items[1].row.name .. " x" .. bp.items[1].count)
    local tl2 = {}
    local oA, oD = GameTooltip.AddLine, GameTooltip.AddDoubleLine
    GameTooltip.AddLine = function(_, t) tl2[#tl2 + 1] = t end; GameTooltip.AddDoubleLine = function(_, l, r) tl2[#tl2 + 1] = l .. " = " .. r end
    ns.DETooltip(buy.id)
    GameTooltip.AddLine, GameTooltip.AddDoubleLine = oA, oD
    check(tl2[1] and tl2[1]:find("Buy now") and tl2[2] and tl2[2]:find(" × "), "hover after a check: " .. tostring(tl2[1]) .. " / " .. tostring(tl2[2]))
    CraftifyDB.scanned[a1.id], CraftifyDB.scanned[a2.id] = nil, nil
    -- enchants need something to go on: one cheap item of that slot, enchanted again and again
    local oldName = C_Spell.GetSpellName
    C_Spell.GetSpellName = function(id) if id == 7418 then return "Enchant Bracer - Minor Health" end return oldName(id) end
    ns.EnchantSlotReset(); ns.questCache = nil
    local realSteps = ns.plan.steps -- a route step with an enchant on it (the wand loop pushed Enchant Bracer off this route)
    ns.plan.steps = { { spell = 7418, from = 5, to = 12, crafts = 8, mean = 7, learn = 0, net = 1, unit = 1, cost = 8, spend = 8 } }
    local tgt
    for _, o in ipairs(ns.BuildQuest().objectives) do if o.kind == "target" then tgt = o end end
    check(tgt and tgt.slot == "bracer" and not tgt.done and ns.QuestText(tgt):find("bracers"), "Enchant Bracer on the route: 'something to enchant: bracers' -> " .. tostring(tgt and ns.QuestText(tgt)))
    local oldInst = GetItemInfoInstant
    items[#items + 1] = { itemID = 9010, quality = 1, hyperlink = "item:9010" }
    GetItemInfoInstant = function(l) if tonumber(tostring(l):match("(%d+)")) == 9010 then return 9010, "", "", "INVTYPE_WRIST", 0, 4 end return oldInst(l) end
    ns.questCache = nil
    for _, o in ipairs(ns.BuildQuest().objectives) do if o.kind == "target" then tgt = o end end
    check(tgt and tgt.done, "white bracers in the bags: ticked")
    -- green bracers are kept for enchanting, never counted as disenchant fodder
    items[#items].quality = 2; data[9010] = { "Green Bracers", 2, 12, 4, 30 }
    ns.DECountsReset()
    local withB = ns.DECount(-20)
    check(withB == 2, "green bracers kept for the enchants, not counted to disenchant (" .. withB .. " = the other 2 greens)")
    data[9010] = nil
    -- greens bought at the auction wait in the mail and count
    CraftifyCharDB.mail = { items = { [9001] = 3 } }
    check(ns.InMail(-20) == 3, "3 greens in the mailbox count: " .. ns.InMail(-20))
    CraftifyCharDB.mail = nil
    -- Lesser Magic Essence: Auctionator's 1s89 beats the vendor's 8s (it sells by the thousand)
    local ectx = ns.MakeCtx({ faction = "H", scanned = {}, now = time(), external = function(id) if id == 10938 then return 189 end end })
    local lp, lsrc = ectx.buy(10938)
    check(lp == 189 and lsrc == "external", "Lesser Magic Essence: " .. tostring(lp) .. " from " .. tostring(lsrc))
    -- Forever: the enchanters' wands can't be disenchanted: never a source, never in the list
    local wandRow = false
    for _, band in ipairs(ns.DE_BANDS) do for _, row in ipairs(ns.DERows(band, ectx.live)) do if ns.DE_NEVER[row.id] then wandRow = true end end end
    check(not wandRow, "no wand among the greens to disenchant")
    local src = ns.DEMatSources(10938, ectx.live)
    check(not (src[1] and ns.DE_NEVER[src[1].row.id]), "Lesser Magic Essence from disenchanting: " .. tostring(src[1] and src[1].row.name))
    table.remove(items); GetItemInfoInstant = oldInst; C_Spell.GetSpellName = oldName; ns.EnchantSlotReset(); ns.questCache = nil
    ns.plan.steps = realSteps
    P.tab = "costs"; P.offset = 0; ns.lastError = nil; P.Render()
    local saves
    for _, r in ipairs(P.lastRows) do local t = rawget(r.frame, "text") and r.frame.text._text; if t and t:find("Disenchanting saves") then saves = t end end
    check(ns.lastError == nil and saves, "Costs tab: " .. tostring(saves) .. " " .. tostring(ns.lastError))
    CraftifyDB.scanned[10938], CraftifyDB.scanned[10940] = saveLME, saveSD
    -- once the game shows a point from a disenchant above 20, the route disenchants up to 60 and the quest stops at the next band
    check(ns.Chance(ns.RECIPES[13262], 30) > 0 and ns.Chance(ns.RECIPES[13262], 60) == 0, "disenchanting gives skill up to 60")
    C_Container, GetItemInfo, GetItemInfoInstant, ns.Skill = oldC, oldI, oldII, oldS
    GetProfessionInfo = function() return "Tailoring", 0, 142, 150, 0, 0, 197 end
    ns.Select(197)
end
-- 25e. a crash: Enchanting 75 with crafted Lesser Magic Wands in the bags (the sell check compared a lost value)
do
    local P = ns.Panel
    local gp, gi, gii = GetProfessionInfo, GetItemInfo, GetItemInfoInstant
    GetProfessionInfo = function() return "Enchanting", 0, 75, 150, 0, 0, 333 end
    GetItemInfo = function(l) if tonumber(tostring(l):match("(%d+)")) == 11287 then return "Lesser Magic Wand", l, 2, 15, 1, "", "", 1, "", 0, 50 end return gi and gi(l) end
    GetItemInfoInstant = function(l) if tonumber(tostring(l):match("(%d+)")) == 11287 then return 11287, "", "", "INVTYPE_RANGEDRIGHT", 0, 2 end return gii and gii(l) end
    bags[11287] = 12
    for spell in pairs(ns.RECIPES) do if ns.RECIPES[spell][2] == 11287 then CraftifyCharDB.known[spell] = true end end
    ns.Select(333); ns.state.skill, ns.state.max = 75, 150; ns.questCache = nil; CraftifyCharDB.route = {}; ns.Recalc()
    local ok, q = pcall(ns.BuildQuest)
    check(ok and q, "Enchanting 75 with 12 wands in the bags: the quest builds (" .. tostring(not ok and q or "ok") .. ")")
    local sellWand = false
    for _, o in ipairs(ok and q.objectives or {}) do if o.kind == "sell" and o.id == 11287 then sellWand = true end end
    check(sellWand, "the wands can't be disenchanted on Forever: the quest says sell them")
    P.tab = "quest"; P.offset = 0; ns.lastError = nil; P:Show(); P.Render()
    check(ns.lastError == nil, "quest tab renders " .. tostring(ns.lastError))
    bags[11287] = nil; GetProfessionInfo, GetItemInfo, GetItemInfoInstant = gp, gi, gii
    GetProfessionInfo = function() return "Tailoring", 0, 142, 150, 0, 0, 197 end
    ns.Select(197)
end
-- 25e2. a player at Enchanting 219/225, 14 Vision Dust, Enchant Bracer - Strength known (yellow, 1 dust): finish the 6 points
-- with it, not "learn Greater Defense from Hgarth + buy a Truesilver Rod"
do
    local bracer
    for spell, r in pairs(ns.RECIPES) do
        if r[1] == 333 and r[2] == 0 and r[4] == 180 and r[10][1] == 11137 and r[10][2] == 1 and #r[10] == 2 then bracer = spell end
    end
    check(bracer == 13661, "Enchant Bracer - Strength found in ns.RECIPES: " .. tostring(bracer))
    GetProfessionInfo = function() return "Enchanting", 0, 219, 225, 0, 0, 333 end
    local savedKnown = CraftifyCharDB.known
    CraftifyCharDB.known = { [bracer] = true }
    bags[11137], bags[11130] = 14, 1 -- Vision Dust, the Runed Golden Rod he crafts it with
    ns.Select(333); ns.state.skill, ns.state.max = 219, 225; ns.SetTarget(225); ns.questCache = nil; CraftifyCharDB.route = {}; ns.Recalc()
    local first = ns.plan.steps[1]
    check(first and first.spell == bracer and first.learn == 0 and first.to == 225,
          "Enchanting 219/225 with 14 Vision Dust: finish with the known Bracer - Strength -> " .. tostring(first and first.spell) .. " " .. tostring(first and first.from) .. "-" .. tostring(first and first.to))
    local learn
    for _, o in ipairs(ns.BuildQuest().objectives) do if o.kind == "learn" or o.kind == "getpattern" then learn = o end end
    check(not learn, "no trip to a trainer for Greater Defense: " .. tostring(learn and ns.QuestText(learn)))
    bags[11137], bags[11130] = 6, nil -- a few dust and no rod: not enough for the average 13 crafts -> the normal route
    ns.questCache = nil; CraftifyCharDB.route = {}; ns.Recalc()
    -- (the plain walk may still pick the Bracer now: a new recipe's fee counts over the 6 points it would get)
    check(ns.plan.steps[1] and not ns.plan.total.finish, "too little dust: the finish rule stays out -> " .. tostring(ns.plan.steps[1] and ns.plan.steps[1].spell))
    bags[11137] = nil; CraftifyCharDB.known = savedKnown; CraftifyCharDB.route = {}
    GetProfessionInfo = function() return "Tailoring", 0, 142, 150, 0, 0, 197 end
    ns.Select(197)
end
-- 25f. Cooking / First Aid: Expert is a book, Artisan a quest (not a trainer)
do
    local gp = GetProfessionInfo
    GetProfessionInfo = function() return "Cooking", 0, 140, 150, 0, 0, 185 end
    ns.Select(185); ns.state.skill, ns.state.max = 140, 150; ns.SetTarget(300); ns.questCache = nil
    local book
    for _, o in ipairs(ns.BuildQuest().objectives) do if (o.kind == "rank" or o.kind == "turnin") and o.special then book = o end end
    check(book and book.special.kind == "book" and ns.QuestText(book):find("Expert Cookbook") and ns.QuestText(book):find("Wulan"), "Cooking 140: " .. tostring(book and ns.QuestText(book)))
    local sp, npc = ns.RankSpecial(129, 300, "A")
    check(sp and sp.what:find("Triage", 1, true) and sp.what:find("Trauma", 1, true) and npc.name == "Doctor Gustaf VanHowzen", "First Aid Artisan for the Alliance: Triage at " .. tostring(npc and npc.name))
    local rb
    for sp2, r in pairs(ns.RECIPES) do if r[1] == 129 and r[2] == 14529 then rb = r end end
    check(rb and rb[8] == "t", "Runecloth Bandage: taught by the Triage doctor, not unknown")
    -- Cooking 225/225: buy the Clamlette Surprise hand-in items first, then the quest
    GetProfessionInfo = function() return "Cooking", 0, 225, 225, 0, 0, 185 end
    ns.Select(185); ns.state.skill, ns.state.max = 225, 225; ns.SetTarget(300); ns.questCache = nil
    local objs, rankAt, matAt = ns.BuildQuest().objectives, nil, {}
    for i, o in ipairs(objs) do
        if o.kind == "rank" and o.special and o.special.kind == "quest" then rankAt = i end
        if o.forQuest then matAt[o.id] = i end
    end
    local last = math.max(matAt[12207] or 99, matAt[7974] or 99, matAt[8932] or 99)
    check(rankAt and last < rankAt, "Cooking 225: eggs, clam meat, cheese before Clamlette Surprise (rank at " .. tostring(rankAt) .. ", mats up to " .. last .. ")")
    local egg = objs[matAt[12207]]
    check(ns.ForWhat(egg):find("Clamlette", 1, true) and egg.need >= 12, "the egg line says it's for the quest: " .. ns.ForWhat(egg))
    -- Shopping (this stage) lists them too, not only the quest
    ns.Panel.shopScope = "next"
    local inShop = {}
    for _, r in ipairs(ns.ShopItems()) do if r.id then inShop[r.id] = true end end
    for _, g in ipairs(ns.ShopItems()) do if g.items then for _, it in ipairs(g.items) do inShop[it.id] = true end end end
    check(inShop[12207], "Shopping, this stage: the Giant Eggs for the quest are on the list")
    -- a recipe to learn from the bags glows there; not bought yet, its line says so
    local fakeP = { kind = "pattern", id = 999123, spell = 1 }
    check(ns.QuestText(fakeP):find("buy it first", 1, true) ~= nil, "a recipe not in the bags: \"buy it first\"")
    fakeP.from = { name = "Jabbey", zone = "Tanaris", x = 67, y = 22 }
    check(ns.QuestText(fakeP):find("Jabbey", 1, true) and ns.QuestAct(fakeP) ~= nil, "not bought yet: the line names the seller and a click pins him")
    -- the last stage before 225 already buys them, so the flight to Tanaris hands it in at once
    GetProfessionInfo = function() return "Cooking", 0, 218, 225, 0, 0, 185 end
    ns.Select(185); ns.state.skill, ns.state.max = 218, 225; ns.SetTarget(300); ns.questCache = nil
    local tAt, mAt = nil, nil
    for i, o in ipairs(ns.BuildQuest().objectives) do
        if o.kind == "turnin" and o.special and o.special.kind == "quest" then tAt = i end
        if o.forQuest and o.id == 8932 then mAt = i end
    end
    check(tAt and mAt and mAt < tAt, "Cooking 218: the cheese is bought in the stage that ends at 225 (cheese " .. tostring(mAt) .. ", hand-in " .. tostring(tAt) .. ")")
    GetProfessionInfo = gp; ns.Select(197)
end
-- 25g. the plain plan (our own baseline) at today's prices, next to ours
do
    local P = ns.Panel
    ns.Select(197); ns.SetTarget(300); P.overview = false; P:Show(); P.tab = "costs"; P.offset = 0; ns.lastError = nil; P.Render()
    local cmp
    for _, r in ipairs(P.lastRows) do local t = rawget(r.frame, "text") and r.frame.text._text; if t and t:find("Compared with a plain plan") then cmp = t end end
    check(ns.lastError == nil and cmp and ns.plan.costs.plain and ns.plan.costs.plain.net > 0, "Costs tab: " .. tostring(cmp))
    local ps = ns.PlainSteps(197)
    local ok = #ps > 5 and ps[1][1] == 1
    for i = 2, #ps do ok = ok and ps[i][1] == ps[i - 1][2] and ps[i][2] > ps[i][1] end
    check(ok and ps[#ps][2] >= 250, "plain plan: " .. #ps .. " steps, contiguous from 1 to " .. (ps[#ps] and ps[#ps][2] or 0))
    -- lag fix: a closed Legacy tier plans nothing; opening it lists its cheapest professions
    local calls, saveLP = 0, ns.LevelPlan
    ns.PricesChanged(); P.legacyOpen = {}
    ns.LevelPlan = function(...) calls = calls + 1; return saveLP(...) end
    P.Render(); local closed = calls
    P.legacyOpen[150] = true; calls = 0; P.Render(); local opened = calls
    calls = 0; P.Render(); local again = calls
    ns.LevelPlan = saveLP; P.legacyOpen = {}
    check(ns.lastError == nil and opened >= 6 and again == 0 and closed < opened, "Costs: Legacy tiers plan only when opened (closed " .. closed .. ", open " .. opened .. ", again " .. again .. ")")
end
-- 25j. the arrow / minimap pin text for a rank names the profession
do
    ns.Select(197)
    local t = ns.QuestText({ kind = "rank", cap = 75, npc = {} }, true)
    check(t:find("Tailoring", 1, true) and t:find("Apprentice", 1, true), "rank text for the arrow: " .. t)
end
-- 25k. the quest's "buy at the auction" away from the auction: Shopping, that item first, a hint on refreshing prices
do
    local P = ns.Panel
    ns.Select(197); P.tab = "quest"; P.overview, P.picked = false, true; P:Show(); P.Render()
    local q = ns.BuildQuest()
    local ah
    for _, o in ipairs(q and q.objectives or {}) do if o.kind == "ah" and o.id > 0 then ah = o; break end end
    if ah then
        local act = ns.QuestAct and ns.QuestAct(ah)
        if act then act() end
        local hint, first = false, nil
        for _, r in ipairs(P.lastRows) do
            local t = rawget(r.frame, "text") and r.frame.text._text
            if t and t:find("Check prices", 1, true) then hint = true end
            if r.kind == "shop" and not first then first = r end
        end
        check(P.tab == "shop" and P.shopFocus == ah.id and hint, "quest 'buy at the auction' -> Shopping with a price hint (item " .. ah.id .. ")")
        P.shopFocus = nil; P.tab = "quest"
    else
        check(true, "no auction objective in this quest")
    end
end
-- 25l. later stages open their steps on a click; a trip to another zone also buys what later stages need there (author)
do
    local P = ns.Panel
    local saveZone, saveMap = GetRealZoneText, C_Map.GetBestMapForUnit
    GetRealZoneText = function() return "Orgrimmar" end
    C_Map.GetBestMapForUnit = function() return ns.ZONE_MAP and ns.ZONE_MAP["Orgrimmar"] end
    local oldGPI = GetProfessionInfo
    GetProfessionInfo = function() return "Cooking", 0, 84, 150, 0, 0, 185 end
    CraftifyCharDB.farm = nil; ns.plan = nil; CraftifyCharDB.route = {}; ns.Select(185); ns.SetTarget(150)
    ns.questCache = nil
    local q = ns.BuildQuest()
    local trip, ahead = {}, 0
    for _, o in ipairs(q and q.objectives or {}) do
        if o.kind == "vendor" and o.npc and o.npc.zone and o.npc.zone ~= "Orgrimmar" then trip[o.npc.zone] = true end
        if o.aheadFrom or o.ahead then ahead = ahead + 1 end
    end
    io.write("   [trip] zones " .. (next(trip) or "none") .. ", later-stage goods added " .. ahead .. string.char(10))
    P.tab = "quest"; P.overview, P.picked = false, true; P:Show(); P.openStage = q and q.future and q.future[1] and q.future[1].from or nil; P.offset = 999; P.Render() -- the stages sit at the bottom
    local steps
    for _, r in ipairs(P.lastRows) do
        local t = rawget(r.frame, "text") and r.frame.text._text
        if t and t:find("1. ", 1, true) and t:find("craft", 1, true) then steps = t end
    end
    check(not (q and q.future and q.future[1]) or (steps and steps:find("craft", 1, true)), "a later stage opens its steps: " .. tostring(steps and steps:sub(1, 80)))
    P.openStage, P.offset = nil, 0
    GetRealZoneText, C_Map.GetBestMapForUnit, GetProfessionInfo = saveZone, saveMap, oldGPI
end
-- 25n. a player at a vendor: no hint. Every open buy (also the ones planned at the auction, also later stages) glows, on both
--      pages (merchant index by page), and its tooltip says how many the route needs
do
    local q = ns.BuildQuest()
    local want, later
    for _, o in ipairs(q and q.objectives or {}) do if not o.done and (o.kind == "vendor" or o.kind == "ah") and o.id > 0 then want = want or o end end
    local inQuest = {}
    for _, o in ipairs(q and q.objectives or {}) do if o.id then inQuest[o.id] = true end end
    for _, it in ipairs(ns.plan and ns.plan.shopping or {}) do
        if it.source ~= "craft" and it.id > 0 and not inQuest[it.id] and ns.LeftToBuy(it, ns.Owned(it.id)) > 0 then later = it.id; break end
    end
    if want then
        local oldMF, oldGMI, oldPer = MerchantFrame, GetMerchantItemID, MERCHANT_ITEMS_PER_PAGE
        MERCHANT_ITEMS_PER_PAGE = 2
        MerchantFrame = frame(); MerchantFrame:Show(); MerchantFrame.selectedTab = 1; MerchantFrame.page = 1
        local goods = { 999999, want.id, later or 999998, 999997 } -- 2 pages of 2
        GetMerchantItemID = function(i) return goods[i] end
        local slots = {}
        for i = 1, 2 do
            slots[i] = frame(); slots[i]:Show(); _G["MerchantItem" .. i] = slots[i]
            local b = frame(); b.GetID = function() return 0 end; _G["MerchantItem" .. i .. "ItemButton"] = b -- no id set: from the page
        end
        local function lit(i) local m = ns.MerchantMarkFor(slots[i]); return m and m:IsShown() or false end
        ns.MerchantMarks()
        check(not lit(1) and lit(2), "merchant page 1: the quest's item glows (" .. want.id .. ")")
        local tip = ns.MerchantTip(2)
        check(tip and tip:find(tostring(math.max(1, want.need - (want.got or 0))), 1, true) and tip:find("Craftify", 1, true), "merchant tooltip: " .. tostring(tip))
        check(ns.MerchantTip(1) == nil, "an item the route doesn't need: no tooltip line")
        MerchantFrame.page = 2; ns.MerchantMarks()
        if later then check(lit(1) and not lit(2), "merchant page 2: a later stage's buy glows too (" .. later .. ")") end
        _G.MerchantItem1, _G.MerchantItem2, _G.MerchantItem1ItemButton, _G.MerchantItem2ItemButton = nil, nil, nil, nil
        MerchantFrame, GetMerchantItemID, MERCHANT_ITEMS_PER_PAGE = oldMF, oldGMI, oldPer
    else
        check(true, "no buy objective in this quest")
    end
end-- 25m. the merchant window: the items the quest buys from a vendor glow, like the trainer's rows
do
    local q = ns.BuildQuest()
    local want
    for _, o in ipairs(q and q.objectives or {}) do if not o.done and o.kind == "vendor" and o.id > 0 then want = o.id; break end end
    if want then
        local oldMF, oldGMI = MerchantFrame, GetMerchantItemID
        MerchantFrame = frame(); MerchantFrame:Show(); MerchantFrame.selectedTab = 1
        local slots = {}
        for i = 1, 2 do
            slots[i] = frame(); slots[i]:Show(); _G["MerchantItem" .. i] = slots[i]
            local b = frame(); b.GetID = function() return i end; _G["MerchantItem" .. i .. "ItemButton"] = b
        end
        GetMerchantItemID = function(i) return i == 1 and want or 999999 end
        ns.MerchantMarks()
        local m1, m2 = ns.MerchantMarkFor(slots[1]), ns.MerchantMarkFor(slots[2])
        check(m1 and m1:IsShown() and not (m2 and m2:IsShown()), "merchant: the quest's item glows, the other doesn't (item " .. want .. ")")
        _G.MerchantItem1, _G.MerchantItem2, _G.MerchantItem1ItemButton, _G.MerchantItem2ItemButton = nil, nil, nil, nil
        MerchantFrame, GetMerchantItemID = oldMF, oldGMI
    else
        check(true, "no vendor objective in this quest")
    end
end
-- 25n. a bought material says which recipe it is for
do
    local q, o = ns.BuildQuest(), nil
    for _, x in ipairs(q and q.objectives or {}) do if (x.kind == "ah" or x.kind == "vendor") and not x.recipe and x.id > 0 then o = x; break end end
    check(o and o.uses and o.uses[1] and ns.RECIPES[o.uses[1]], "a bought material knows its recipe")
    check(ns.ForWhat(o):find(ns.RECIPES[o.uses[1]] and "%(for ", 1) ~= nil, "its line says \"(for ...)\"")
    check(ns.ForWhat({ id = 1, recipe = true, uses = o.uses }) == "", "a recipe item itself gets no \"for\"")
end
-- 25o. Cooking in Orgrimmar: Hot Spices from Xen'to by the trainer's fire, not Felika; a few spare vendor reagents
do
    local oldLine = ns.plan.line
    ns.plan.line = 185
    local g = ns.VendorGroups({ { id = 2692, count = 10, min = 9, price = 36, source = "vendor" } }, "H", "Orgrimmar", function() return 0 end)[1]
    check(g and g.npc == 3400, "Cooking: Hot Spices from Xen'to next to the trainer (got " .. tostring(g and g.name) .. ")")
    ns.plan.line = oldLine
    local spare
    for _, it in ipairs(ns.plan.shopping or {}) do
        if it.source == "vendor" and not it.recipe and it.min and it.min >= 5 then spare = it.count >= it.min + 2; break end
    end
    check(spare ~= false, "vendor reagents: a couple spare over the need")
end
-- 25p. skip an optional step: it hides, comes back on restore; buying can't be skipped
do
    local fake = { kind = "sell", id = 4457 }
    check(ns.Skippable(fake) and not ns.Skippable({ kind = "ah", id = 4457 }) and not ns.Skippable({ kind = "craft", spell = 1 }), "only selling/collecting can be skipped")
    ns.SetSkipped(fake, true)
    check(CraftifyCharDB.skip["sell:4457"] == true and ns.questCache == nil, "skipping is remembered and the quest rebuilds")
    local q = ns.BuildQuest()
    local shown = false
    for _, o in ipairs(q.objectives) do if o.kind == "sell" and o.id == 4457 then shown = true end end
    check(not shown, "a skipped sell step is gone from the quest")
    ns.SetSkipped(nil)
    check(next(CraftifyCharDB.skip) == nil, "restore brings every skipped step back")
end
-- 25q. recipes later stages need, sold right here: bought now, learned later
do
    local found, bad = 0, 0
    for _, o in ipairs(ns.BuildQuest().objectives) do
        if o.kind == "vendor" and o.recipe and o.aheadFrom then
            found = found + 1
            if o.need ~= 1 then bad = bad + 1 end
        end
    end
    local here = 0
    local gp, names = GetProfessionInfo, { [185] = "Cooking", [197] = "Tailoring", [165] = "Leatherworking", [171] = "Alchemy" }
    for _, line in ipairs({ 185, 197, 165, 171 }) do
        for _, sk in ipairs({ 1, 60, 130, 180 }) do
            local cap = sk < 75 and 75 or sk < 150 and 150 or 225
            GetProfessionInfo = function() return names[line], 0, sk, cap, 0, 0, line end
            ns.Select(line); ns.state.skill, ns.state.max = sk, cap; ns.SetTarget(300); ns.questCache = nil
            for _, o in ipairs(ns.BuildQuest().objectives) do
                if o.kind == "vendor" and o.recipe and o.aheadFrom then
                    found = found + 1
                    if o.npc and o.npc.zone == ns.HereZone() then here = here + 1 end
                    if o.need ~= 1 then bad = bad + 1 end
                end
            end
        end
    end
    GetProfessionInfo = gp; ns.Select(197)
    check(bad == 0 and here > 0, "buy-ahead recipes: " .. found .. " found (" .. here .. " sold right here), one each")
end
-- 25q2. Cooking from Orgrimmar: recipes from the home capital or the zones the route visits anyway (the book in Desolace,
-- the rank quest in Tanaris), not a trip to Tirisfal for a few copper
do
    local function offWay(trip)
        local save = ns.TRIP_COPPER; ns.TRIP_COPPER = trip
        local c = ns.MakeCtx({ faction = "H", now = 0, home = "Orgrimmar" })
        local n = 0
        for _, st in ipairs((ns.LevelPlan(185, 1, 300, c))) do
            local r = ns.RECIPES[st.spell]
            if st.learn > 0 and r[8] == "i" and select(2, c.buy(r[9])) == "vendor" then
                local ok = false
                for _, npc in ipairs(ns.VENDOR_MATS[r[9]][2]) do
                    local z = ns.NPC_PLACES[npc] and ns.NPC_PLACES[npc][2]
                    if z == "Orgrimmar" or z == "Desolace" or z == "Tanaris" then ok = true end
                end
                if not ok then n = n + 1 end
            end
        end
        ns.TRIP_COPPER = save
        return n
    end
    local without, with = offWay(0), offWay(ns.TRIP_COPPER)
    check(without > 0 and with == 0, "Cooking from Orgrimmar: recipes off the way " .. without .. " -> " .. with)
end
-- 25r. the journey: real spend from the first skill seen, the bill at 300 against the plain plan
do
    CraftifyCharDB.journey = nil
    local line = ns.plan.line
    local j = ns.Journey(line, true)
    check(j and j.from >= 1 and j.ah == 0, "journey starts at the skill Craftify first sees (" .. tostring(j and j.from) .. ")")
    ns.JourneySpend(line, "ah", 12345); ns.JourneySpend(line, "trainer", 500); ns.JourneySpend(line, "vendor", 0)
    check(ns.JourneyTotal(j) == 12845, "auction + trainer spend add up, a zero buy adds nothing")
    check(ns.JourneyText(line):find("12845", 1, true) == nil and ns.JourneyText(line) ~= nil, "in progress: a 'so far' line")
    local g, unknown = ns.PlainSpend(line, j.from, 300)
    check(g and g > 0, "the plain plan's spend for the same range prices without errors: " .. tostring(g))
    ns.JourneyCheck(line, 300)
    check(j.done and j.plain == g and ns.JourneyText(line):find("plain plan", 1, true) ~= nil, "at 300 the journey closes with the bill against the plain plan")
    do -- an older finished journey (measured against an outside figure) gets the plain plan instead; Penny Pincher counts it
        CraftifyCharDB.journey[line] = { from = j.from, t = j.t, done = j.done, ah = 1000, guide = 99999999 }
        ns.JourneyCheck(line, 300)
        local o = CraftifyCharDB.journey[line]
        check(o.guide == nil and o.plain == g, "older journey: the comparison figure dropped, the plain plan's put in")
        if ns.AchRefresh then ns.AchRefresh() end
        local p = CraftifyDB.ach and CraftifyDB.ach.prog
        local c = p and p.chars and next(p.chars) and select(2, next(p.chars))
        check(c and c.saved == math.max(0, g - 1000), "Penny Pincher saving = plain plan - spent: " .. tostring(c and c.saved))
        CraftifyCharDB.journey[line] = j
    end
    ns.JourneySpend(line, "ah", 999)
    check(ns.JourneyTotal(j) == 12845, "after 300 nothing more is counted")
    CraftifyCharDB.journey = nil
end
-- 25r2. an unlearned profession (max 0) forgets its known recipes and a stale journey; no journey just for a look
do
    local saveP, saveI, saveK, saveJ = GetProfessions, GetProfessionInfo, CraftifyCharDB.known, CraftifyCharDB.journey
    GetProfessions = function() return 1 end
    GetProfessionInfo = function() return "Tailoring", 0, 225, 225, 0, 0, 197 end
    CraftifyCharDB.known = { [7418] = true, [7421] = true, [3915] = true } -- two Enchanting recipes left from before, one Tailoring
    CraftifyCharDB.journey = { [333] = { from = 89, t = 1, ah = 64759, vendor = 16290, trainer = 14760 } }
    ns.Select(333)
    check(not CraftifyCharDB.known[7418] and not CraftifyCharDB.known[7421] and CraftifyCharDB.known[3915],
        "dropped Enchanting: its known recipes are forgotten, Tailoring's kept")
    check(CraftifyCharDB.journey[333] == nil, "the stale 'from 89' journey is reset")
    ns.Select(171)
    check(CraftifyCharDB.journey[171] == nil, "looking at Alchemy you don't have creates no journey")
    GetProfessions = function() return nil end -- login: no profession data yet -> touch nothing
    CraftifyCharDB.known[7418] = true
    ns.Select(333)
    check(CraftifyCharDB.known[7418], "no profession data (login): the known list is kept")
    GetProfessions, GetProfessionInfo, CraftifyCharDB.known, CraftifyCharDB.journey = saveP, saveI, saveK, saveJ
    ns.Select(197)
    -- a target click tells the log why the tail moved
    local saveR, why = ns.Recalc, nil
    ns.Recalc = function() why = ns.recalcWhy end
    ns.SetTarget(ns.state.target == 300 and 225 or 300)
    ns.Recalc = saveR; ns.recalcWhy = nil
    check(why == "target changed", "a target change is logged as 'target changed': " .. tostring(why))
end
-- 25s. Enchanting practice: the secure button's macro presses Enchant then Yes, never another popup's button
do
    local saved = {}
    for i = 1, 4 do saved[i] = _G["StaticPopup" .. i] end
    for i = 1, 4 do _G["StaticPopup" .. i] = nil end
    local m = ns.EnchantMacro()
    check(m:find("CreateButton", 1, true) and not m:find("/click", 1, true), "no popup: only Enchant (the popup comes later, from the server)")
    local f = frame(); f:Show(); f.which = "REPLACE_TRADESKILL_ENCHANT"; _G.StaticPopup1 = f
    check(ns.EnchantMacro() == "", "replace question up but its button is missing: nothing clicked")
    _G.StaticPopup1Button1 = frame()
    check(ns.EnchantMacro() == "/click StaticPopup1Button1", "replace question up: the next click is Yes")
    _G.StaticPopup1Button1 = nil
    f.which = "DELETE_ITEM"
    check(ns.EnchantMacro() == "", "another question on screen: does nothing")
    for i = 1, 4 do _G["StaticPopup" .. i] = saved[i] end
end
-- 25j. /craftify dev items: the game's vendor price of every shipped item, a second pass for items that had to load
do
    local oldItems, oldGII, oldDB, loaded = ns.ITEMS, GetItemInfo, CraftifyDB.collect, false
    ns.ITEMS = { [1] = { "A", 100, 0, 0, 1, 0 }, [2] = { "B", 80000, 0, 0, 4, 0 }, [3] = { "C", 5, 0, 0, 1, 0 } }
    GetItemInfo = function(id)
        local d = ({ [1] = { "A", 100 }, [2] = { "B", 5000 }, [3] = loaded and { "C", 5 } or nil })[id]
        if d then return d[1], "", 1, 1, 1, "", "", 1, "", 0, d[2] end
    end
    CraftifyDB.collect, CraftifyDB.devCollect = nil, true
    local got
    ns.SweepItems(function(wrong, missed) got = { wrong, missed } end)
    loaded = true; runTimers()
    local c = CraftifyDB.collect.items
    check(got and got[1] == 1 and got[2] == 0 and c[2][3] == 5000 and c[3][3] == 5, "dev items: real vendor prices saved, the wrong shipped one counted, late-loading items read on the second pass")
    CraftifyDB.devCollect = nil; ns.SweepItems(function() got = "ran" end)
    check(got ~= "ran", "dev items: needs the developer switch")
    ns.ITEMS, GetItemInfo, CraftifyDB.collect = oldItems, oldGII, oldDB
end
-- 25i. the collector: profession, trainer and merchant windows go into CraftifyDB.collect (the developer switch on)
do
    CraftifyDB.devCollect = true
    local save = { C_TradeSkillUI.GetAllRecipeIDs, C_TradeSkillUI.GetRecipeInfo, C_TradeSkillUI.GetRecipeSchematic, C_TradeSkillUI.GetBaseProfessionInfo }
    C_TradeSkillUI.GetAllRecipeIDs = function() return { 2387, 999001 } end
    C_TradeSkillUI.GetRecipeInfo = function(id) return { name = "R" .. id, learned = id == 2387, maxTrivialLevel = 60, relativeDifficulty = 2, categoryID = 7 } end
    C_TradeSkillUI.GetRecipeSchematic = function(id) return { outputItemID = 2570, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = { { reagents = { { itemID = 2996 } }, quantityRequired = 1 }, { reagents = { { itemID = 2320 } }, quantityRequired = 3 } } } end
    C_TradeSkillUI.GetBaseProfessionInfo = function() return { professionID = 197, skillLevel = 50, maxSkillLevel = 75 } end
    CraftifyDB.collect = nil
    local n = ns.CollectProfession()
    local r = CraftifyDB.collect.recipes[2387]
    local sk = (ns.Skill(197) and ns.Skill(197) > 0) and ns.Skill(197) or 50 -- the skill from your profession list wins over the window's
    check(n == 2 and r.line == 197 and r.grey == 60 and r.col[3][1] == sk and r.col[3][2] == sk and r.out == 2570 and r.regs[1] == 2996 and r.regs[4] == 3 and CraftifyDB.collect.recipes[999001].learned == nil,
        "collector: every recipe of the open profession, learned or not, with reagents, grey skill and the colour's skill span")
    local calls = 0
    C_TradeSkillUI.GetRecipeInfo = function(id) calls = calls + 1; return { name = "R" .. id, learned = true, maxTrivialLevel = 60, relativeDifficulty = 1 } end
    ns.CollectProfession()
    check(calls == 0, "collector: the same profession at the same skill is not read twice: " .. calls)
    -- players (no developer switch): only a recipe our data has no source for is asked about, once; nothing else is kept
    CraftifyDB.devCollect = nil
    local src = 0
    C_TradeSkillUI.GetRecipeSourceText = function(id) src = src + 1; return "Drop: Somebody" end
    C_TradeSkillUI.GetBaseProfessionInfo = function() return { professionID = 197, skillLevel = 51, maxSkillLevel = 75 } end
    CraftifyDB.collect = nil
    ns.CollectProfession(); ns.CollectProfession()
    local only = CraftifyDB.collect.recipes[999001]
    check(calls == 0 and src == 1 and only and only.src == "Drop: Somebody" and only.line == nil and CraftifyDB.collect.recipes[2387] == nil and ns.CollectedSource(999001) == "Drop: Somebody",
        "collector (player): no recipe reads, the unknown recipe's source text once, nothing else saved")
    C_TradeSkillUI.GetRecipeSourceText = nil
    -- the saved data of an older version shrinks once: seen lists -> colour spans (developer), or only source texts (player)
    CraftifyDB.collect = { v = 1, recipes = { [2387] = { line = 197, name = "x", seen = { [50] = 0, [51] = 0, [60] = 1, [70] = 3 }, t = 1, cat = 2, ups = 1 },
                                              [999001] = { line = 197, src = "Vendor: Somebody", regs = { 1, 2 } } },
                           items = { [2320] = { "Coarse Thread", 1, 2 } }, trainers = { [5] = { at = { 1, 2, 3 }, services = { { "x" } } } },
                           vendors = { [6] = { goods = { [2320] = { 10, 1, -1 }, [999999] = { 5, 1, -1 } } } }, mapBounds = {}, taxi = {}, catch = {} }
    CraftifyDB.devCollect = true; ns.CompactCollect()
    local c = CraftifyDB.collect
    check(c.recipes[2387].seen == nil and c.recipes[2387].t == nil and c.recipes[2387].col[1][1] == 50 and c.recipes[2387].col[1][2] == 51 and c.recipes[2387].col[2][1] == 60
        and c.recipes[2387].col[4][2] == 70 and c.recipes[2387].col[3] == nil and c.items[2320] and c.trainers[5].services, "old saved data (developer): colours kept as skill spans, the rest as it was")
    CraftifyDB.devCollect = nil; ns.CompactCollect()
    check(c.recipes[2387] == nil and c.recipes[999001].src == "Vendor: Somebody" and c.recipes[999001].regs == nil and next(c.items) == nil and c.trainers[5].at[2] == 2
        and c.trainers[5].services == nil and c.mapBounds == nil and c.taxi == nil and c.catch == nil and c.vendors[6].goods[999999] == nil
        and (c.vendors[6].goods[2320] ~= nil) == (ns.VENDOR_MATS[2320] ~= nil), "old saved data (player): only what the add-on reads back stays")
    CraftifyDB.devCollect = true
    CraftifyDB.collect = nil
    C_TradeSkillUI.GetAllRecipeIDs, C_TradeSkillUI.GetRecipeInfo, C_TradeSkillUI.GetRecipeSchematic, C_TradeSkillUI.GetBaseProfessionInfo = save[1], save[2], save[3], save[4]
    local oldNpc, oldGuid, oldSplit = UnitName, UnitGUID, strsplit
    local oldG = { GetNumTrainerServices, GetMerchantNumItems, GetMerchantItemID, GetMerchantItemInfo, GetItemInfo, GetTrainerServiceInfo, GetTrainerServiceSkillReq, GetTrainerServiceCost, GetTrainerServiceLevelReq }
    strsplit = strsplit or function(sep, str) local out = {}; for part in (str .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do out[#out + 1] = part end; return unpack(out) end
    UnitGUID = function(u) return u == "npc" and "Creature-0-1-2-3-3346-0000" or nil end
    UnitName = function() return "Kithas" end
    GetNumTrainerServices = function() return 2 end
    GetTrainerServiceInfo = function(i) return i == 1 and "Tailoring" or "Bolt of Silk Cloth", i == 1 and "Journeyman" or "", i == 1 and "available" or "unavailable" end
    GetTrainerServiceSkillReq = function(i) return "Tailoring", i == 1 and 50 or 125, true end
    GetTrainerServiceCost = function(i) return i == 1 and 500 or 1000 end
    GetTrainerServiceLevelReq = function() return 10 end
    GetTrainerServiceInfo = function(i) return i == 1 and "Journeyman Tailoring" or "Bolt of Silk Cloth", "", i == 1 and "available" or "unavailable" end
    GetTrainerServiceCost = function(i) return i == 1 and 450 or 1000 end
    check(ns.CollectTrainer() == 2 and CraftifyDB.collect.trainers[3346].services[2][3] == 125 and CraftifyDB.collect.trainers[3346].services[1][4] == 450,
        "collector: a trainer's services with skill and cost")
    check(math.abs(ns.TrainerFactor() - 0.9) < 1e-9 and ns.RankCost(197, 150) == 450, "your trainer price: 0.9x seen at the trainer -> Journeyman costs 450")
    CraftifyCharDB.trainerFactor = nil
    GetMerchantNumItems = function() return 1 end
    GetMerchantItemID = function() return 2320 end
    GetMerchantItemInfo = function() return "Coarse Thread", 0, 10, 1, -1, true, true, false end
    GetItemInfo = function(id) if id == 2320 then return "Coarse Thread", nil, 1, 5, 0, "Trade Goods", "", 20, "", 0, 2 end end
    check(ns.CollectMerchant() == 1 and CraftifyDB.collect.vendors[3346].goods[2320][1] == 10 and CraftifyDB.collect.vendors[3346].goods[2320][3] == -1,
        "collector: a vendor's goods with price and stock")
    local oldGMI, oldCMF = GetMerchantItemInfo, C_MerchantFrame
    GetMerchantItemInfo, C_MerchantFrame = nil, { GetItemInfo = function() return { price = 12, stackCount = 5, numAvailable = -1 } end }
    check(ns.CollectMerchant() == 1 and CraftifyDB.collect.vendors[3346].goods[2320][1] == 12 and CraftifyDB.collect.vendors[3346].goods[2320][2] == 5,
        "collector: the modern merchant API (C_MerchantFrame.GetItemInfo)")
    -- your vendor price: 3 goods at 0.9x of the data's base price -> the factor, and ns.Vendor returns your price
    local ids, k = {}, 0
    for id, v in pairs(ns.VENDOR_MATS) do if v[1] >= 100 and k < 3 then k = k + 1; ids[k] = id end end
    GetMerchantNumItems = function() return 3 end
    GetMerchantItemID = function(i) return ids[i] end
    C_MerchantFrame = { GetItemInfo = function(i) return { price = math.floor(ns.VENDOR_MATS[ids[i]][1] * 0.9 + 0.5), stackCount = 1, numAvailable = -1 } end }
    ns.CollectMerchant()
    local p1 = ns.VENDOR_MATS[ids[1]][1]
    check(math.abs(ns.VendorFactor() - 0.9) < 0.02, "your vendor price factor: " .. tostring(ns.VendorFactor()))
    CraftifyCharDB.vendorFactor = nil
    GetMerchantItemInfo, C_MerchantFrame = oldGMI, oldCMF
    UnitName, UnitGUID, strsplit = oldNpc, oldGuid, oldSplit
    GetNumTrainerServices, GetMerchantNumItems, GetMerchantItemID, GetMerchantItemInfo, GetItemInfo, GetTrainerServiceInfo, GetTrainerServiceSkillReq, GetTrainerServiceCost, GetTrainerServiceLevelReq = unpack(oldG, 1, 9)
    CraftifyDB.collect, CraftifyDB.devCollect = nil, nil
end
-- 25h. the words card hides for good; the zone by map id on any language; an old "Quest done" stays away
do
    local P = ns.Panel
    local function rowsWith(s) local n = 0; for _, r in ipairs(P.lastRows) do local t = rawget(r.frame, "text") and r.frame.text._text; if t and t:find(s, 1, true) then n = n + 1 end end; return n end
    ns.Select(197); P.tab = "quest"; P.overview, P.picked = false, true; P:Show(); CraftifyDB.glossaryHidden = nil; P.Render()
    check(rowsWith("Trainer: the NPC") == 1, "words card on the Quest tab")
    CraftifyDB.glossaryHidden = true; P.Render()
    check(rowsWith("Trainer: the NPC") == 0, "words card hidden")
    local oldMap, oldZone = C_Map.GetBestMapForUnit, GetRealZoneText
    C_Map.GetBestMapForUnit, GetRealZoneText = function() return ns.ZONE_MAP["Orgrimmar"] end, function() return "Оргриммар" end
    check(ns.HereZone() == "Orgrimmar", "zone on a RU client by map id -> " .. tostring(ns.HereZone()))
    C_Map.GetBestMapForUnit, GetRealZoneText = oldMap, oldZone
    local q = ns.BuildQuest()
    CraftifyCharDB.questLast = { from = 1, to = q.from - 20, spent = 1, estimate = 1, t = time(), line = ns.plan.line }
    P.Render(); check(rowsWith("Quest done") == 0, "an old quest's summary isn't shown 20 points later")
    CraftifyCharDB.questLast.to = q.from; P.Render(); check(rowsWith("Quest done") == 1, "the just-finished quest's summary shows")
    CraftifyCharDB.questLast = nil
end
-- 25c. the right trainer for the basics
do
    local first = ns.NearestTrainers(333, 75, 3, nil, 75)[1]
    check(first and first[1] == "Jhag", "start Enchanting in Orgrimmar: the lowest tier first -> " .. tostring(first and first[1]))
    -- a player opened Jhag and Godan while still having Enchanting (the window hides what you know), then dropped it;
    -- a missing entry proves nothing: stay in Orgrimmar, never Mot in Thunder Bluff
    CraftifyDB.trainerSaw = { [11066] = { spells = { 7454, 7457, 7748, 7771 }, ranks = {}, t = time() },
                               [3345] = { spells = { 7867 }, ranks = {}, t = time() } }
    local oldMap = C_Map.GetBestMapForUnit
    C_Map.GetBestMapForUnit = function() return ns.ZONE_MAP["Orgrimmar"] end
    local again = ns.NearestTrainers(333, 75, 3, nil, 75)
    check(again[1] and again[1][3] == "Orgrimmar" and again[1][1] == "Jhag",
        "trainers seen while known still teach the basics: Orgrimmar, Jhag first -> " .. tostring(again[1] and again[1][1]))
    CraftifyDB.trainerSaw = { [11066] = { spells = {}, ranks = { [75] = true }, t = time() } } -- a seen Apprentice rank confirms
    local conf = ns.NearestTrainers(333, 75, 3, nil, 75)
    check(conf[1] and conf[1][1] == "Jhag", "a trainer seen teaching Apprentice stays listed")
    -- a trainer in your zone who teaches it beats "the one who teaches most of the list"
    local saveNT = ns.NearestTrainers
    local magar, meilosh = { "Magar", 150, "Orgrimmar", 63.6, 49.9, "H", 3363 }, { "Meilosh", 300, "Winterspring", 25.6, 31.9, "N", 11557 }
    ns.NearestTrainers = function(_, _, _, spell) if spell == 3813 then return { magar, meilosh } end return { meilosh } end
    local wants = { { spell = 3813, skill = 125 }, { spell = 1, skill = 250 }, { spell = 2, skill = 260 } }
    ns.AssignTrainers(197, wants)
    check(wants[1].npc.name == "Magar" and wants[2].npc.name == "Meilosh", "a recipe the trainer here teaches stays here (3813 -> Magar, not Winterspring)")
    ns.NearestTrainers = saveNT
    -- the professions overview plans again only the profession whose skill moved, and all of them after a scan
    do
        local P, saveLP, saveGPI, calls = ns.Panel, ns.LevelPlan, GetProfessionInfo, 0
        local sk = 140
        GetProfessionInfo = function() return "Tailoring", 0, sk, 150, 0, 0, 197 end
        P:Show(); P.overview = true; P.lastError = nil; P.Render(); runTimers()
        ns.LevelPlan = function(...) calls = calls + 1; return saveLP(...) end
        sk = 141; P.Render()
        local one = calls
        calls = 0; CraftifyDB.scanned[2589] = { 7, NOW + 5 }; P.Render()
        local frame1 = calls -- one plan a frame (the first open froze the game planning all nine)
        runTimers()
        local all = calls
        ns.LevelPlan, GetProfessionInfo = saveLP, saveGPI
        CraftifyDB.scanned[2589] = nil; P.overview = false
        check(one >= 1 and one <= 3 and frame1 <= 2 and all >= 8, "overview: a skill-up re-plans one profession (" .. one .. " plans), a new scan all (" .. all .. "), at most one profession a frame (" .. frame1 .. ")")
    end
    C_Map.GetBestMapForUnit = oldMap
    CraftifyDB.trainerSaw = nil
end
-- 25b. hint cards grow with their text
do
    local P = ns.Panel
    -- (on Costs: the clean build's Writs tab has no hint cards without writ data)
    ns.Select(197); P.overview = false; P:Show(); P.tab = WRITS_ON and "writs" or "costs"; P.offset = 0; P.Render()
    local m = rawget(P, "measure")
    check(m ~= nil, "a measuring line exists")
    m.GetStringHeight = function() return 58 end -- three-four lines of text
    P.Render()
    local grown
    for _, r in ipairs(P.lastRows) do if r.kind == "hint" then grown = r.frame:GetHeight() end end
    check(grown and grown >= 74, "a long hint card is taller: " .. tostring(grown))
    m.GetStringHeight = function() return 14 end; P.Render()
end
-- 25. Writs / Reputation: no skill bar or gold card, the list moves up; Leveling keeps them
do
    local P = ns.Panel
    ns.Select(197); P.overview = false; P:Show()
    P.tab = "writs"; P.Render()
    check(ns.lastError == nil and not P.money:IsShown() and not P.bar:IsShown() and P.listTop == 98, "Writs: compact header, list from 98")
    P.tab = "route"; P.Render()
    check(P.money:IsShown() and P.bar:IsShown() and P.listTop ~= 98, "Leveling: the gold card and the skill bar are back")
    check(P.tabs[1].text._text == "Quest" and P.tabs[2].text._text == "Leveling", "tabs: Quest, then Leveling")
end
-- 26. Rare: rows render; no outside links anywhere (nothing borrowed from other sites)
do
    local P = ns.Panel
    ns.Select(197); P.tab, P.rareFilter, P.offset = "rare", "all", 0; P:Show(); P.Render()
    local row, kinds = nil, {}
    for _, r in ipairs(P.lastRows) do kinds[#kinds + 1] = r.kind; if r.kind == "rare" and not row then row = r.frame end end
    assert(row, "no rare row: " .. table.concat(kinds, ",") .. " " .. tostring(ns.lastError) .. " overview=" .. tostring(rawget(P, "overview")) .. " line=" .. tostring(ns.state.line))
    check(rawget(_G, "CraftifyLink") == nil and ns.ShowLink == nil, "no link box, no outside URLs")
end
-- 28. the Professions book always opens the overview, even when Fishing was the last page
do
    local P = ns.Panel
    ns.Select(ns.FISHING); P:Hide(); P.overview = false
    if ProfessionsFrame then ProfessionsFrame:Hide() end
    ProfessionsBookFrame = ProfessionsBookFrame or frame()
    ProfessionsBookFrame:Hide(); ProfessionsBookFrame:Show()
    check(P:IsShown() and P.overview and P.title._text == "Professions", "book after fishing: overview (" .. tostring(P.title._text) .. ")")
    C_TradeSkillUI.GetBaseProfessionInfo = function() return { professionID = 356, skillLevel = 84, maxSkillLevel = 150 } end
    fire("TRADE_SKILL_LIST_UPDATE"); runTimers(); P.Render()
    check(P.overview and P.title._text == "Professions", "a trade skill event about Fishing doesn't switch the book's overview (" .. tostring(P.title._text) .. ")")
    C_TradeSkillUI.GetBaseProfessionInfo = function() return { professionID = 197, skillLevel = 142, maxSkillLevel = 150 } end
    ProfessionsBookFrame:Hide()
end
-- 29. Fishing is never the remembered page: the auction button and /craftpath don't open it
do
    local P = ns.Panel
    ns.Select(197); ns.Select(ns.FISHING)
    check(CraftifyCharDB.lastLine == 197, "Fishing isn't saved as the last profession")
    P:Hide(); AuctionHouseFrame:Hide(); AuctionHouseFrame:Show(); fire("AUCTION_HOUSE_SHOW")
    check(P:IsShown() and ns.state.line == 197 and P.tab == "writs" and not P.overview, "AH button after fishing: tailoring's Writs")
    AuctionHouseFrame:Hide(); P:Hide()
    ns.Select(ns.FISHING); SlashCmdList.CRAFTIFY("")
    check(P.overview and P.title._text == "Professions", "/craftpath after fishing: Every profession")
    P:Hide(); SlashCmdList.CRAFTIFY("fish"); check(not P.overview and P.title._text == "Fishing", "/craftpath fish still opens Fishing")
    P:Hide()
end
-- 30. Forever may hand us the book through the profession hook: any window but the recipe window = the overview
do
    local P = ns.Panel
    local recipe = ProfessionsFrame
    if recipe then recipe:Hide() end
    TradeSkillFrame = frame(); ProfessionsFrame = nil
    P:Hide(); fire("TRADE_SKILL_SHOW"); TradeSkillFrame:Show(); runTimers()
    check(P:IsShown() and P.overview and P.title._text == "Professions", "a non-recipe window docks the overview (" .. tostring(P.title._text) .. ")")
    TradeSkillFrame:Hide(); TradeSkillFrame = nil; ProfessionsFrame = recipe
end
-- 31. Forever: the book and the recipes are one window, two pages: the list page = the overview, the recipe page = the profession
do
    local P = ns.Panel
    local old = ProfessionsFrame
    if old then old:Hide() end
    ProfessionsFrame = frame(); ProfessionsFrame.CraftingPage = frame() -- the recipe page hidden: the list of professions
    P:Hide(); P.closedNow = false
    fire("ADDON_LOADED", "Blizzard_Professions"); ProfessionsFrame:Show()
    check(P:IsShown() and P.overview and P.title._text == "Professions", "the window on its list page: the overview (" .. tostring(P.title._text) .. ")")
    ns.Select(165); ProfessionsFrame.CraftingPage:Show()
    check(not P.overview and P.title._text == "Leatherworking", "a profession's recipe page: that profession (" .. tostring(P.title._text) .. ")")
    ProfessionsFrame.CraftingPage:Hide()
    check(P.overview, "back to the list page: the overview again")
    ProfessionsFrame:Hide(); ProfessionsFrame = old
end
-- 32. player feedback: how far your gold gets you; quest names from the data when the game hasn't cached them
do
    local P = ns.Panel
    GetMoney = function() return 500 end
    ns.Select(197); P.overview = false; P.picked = true; P.tab, P.offset = "route", 0; P:Show(); P.Render()
    local hint
    for _, r in ipairs(P.lastRows) do if r.kind == "hint" and (r.frame.text._text or ""):find("You carry") then hint = r.frame.text._text end end
    check(hint and hint:find("not enough for the next step"), "5s: not enough for the next step: " .. tostring(hint))
    local purse = math.floor(ns.plan.money.cash * 0.8) -- (was 30g, then 60%; Mageroyal at the auction made the first stage dearer)
    GetMoney = function() return purse end; P.Render(); hint = nil
    for _, r in ipairs(P.lastRows) do if r.kind == "hint" and (r.frame.text._text or ""):find("You carry") then hint = r.frame.text._text end end
    check(hint and hint:find("enough to reach about %d+"), "80% of the plan's gold: how far it gets you: " .. tostring(hint) .. " (plan " .. ns.plan.from .. "-" .. ns.plan.to .. " needs " .. ns.Money(ns.plan.money.cash, true) .. ")")
    GetMoney = nil; P.picked = nil
    -- clean build: Data_Names.lua is gone; quest, area and NPC names come from the client (fallback "quest N" / "zone N")
    check(ns.QUEST_NAMES == nil and ns.AREA_NAMES == nil and ns.NPC_NAMES2 == nil, "no bundled quest/area/NPC names: the client names them")
end
-- 33. the gear: settings with theme, language, selling, fishing map; the overview's list starts under the title
do
    local P = ns.Panel
    P:Show(); P.gear._scripts.OnClick(P.gear)
    check(P.settings:IsShown(), "the gear opens the settings")
    local S = P.settings
    S.Refresh(); P.overview = true; P.Render(); runTimers()
    -- 350: +1 row for "Disenchant info in tooltips"; 385: +1 row "Font" and its 16 px preview line, both
    -- columns were full and the preview must sit under the picker it previews
    check(S._h < 420 and CraftifyDB.enchantBtn == nil, "compact settings (" .. S._h .. " px, was ~990); enchant button off by default") -- 2.1.3: +1 section, "Opens by itself"
    check(ns.lastError == nil and P.listTop == 72, "overview list from 72 (no empty space)")
    P.gear._scripts.OnClick(P.gear); check(not P.settings:IsShown(), "and closes them"); P.overview = false
end
-- 34. sounds: the player's open/close plays the profession window's sound once; with a game window, none from us
do
    local P = ns.Panel
    local played = {}
    SOUNDKIT = { UI_PROFESSIONS_WINDOW_OPEN = 1, UI_PROFESSIONS_WINDOW_CLOSE = 2 }
    PlaySound = function(id) played[#played + 1] = id end
    P:Hide(); SlashCmdList.CRAFTIFY("")
    check(played[1] == 1 and #played == 1, "/craftpath: one open sound")
    SlashCmdList.CRAFTIFY(""); check(played[2] == 2 and #played == 2, "/craftpath again (closes): one close sound")
    played = {}; P:Hide(); AuctionHouseFrame:Hide(); AuctionHouseFrame:Show()
    check(P:IsShown() and #played == 0, "opened together with the auction: no sound from us")
    CraftifyAHButton._scripts.OnClick(CraftifyAHButton); check(played[1] == 2, "closing it with the button: the close sound")
    AuctionHouseFrame:Hide(); PlaySound, SOUNDKIT = nil, nil
end
-- 35. NOW card, recipe not learned: the card's tooltip says where (nearest trainers of your side who teach that skill), a click pins one
do
    local P = ns.Panel
    GetProfessions = function() return 1 end
    GetProfessionInfo = function() return "Leatherworking", 0, 113, 150, 0, 0, 165 end
    ns.Select(165); P.overview = false; P.picked = true; P.tab, P.offset = "route", 0; P:Show()
    local spell
    for spellId, rr in pairs(ns.RECIPES) do if rr[1] == 165 and rr[8] == "t" and rr[4] >= 100 and rr[4] <= 140 then spell = spellId; break end end
    CraftifyCharDB.known[spell] = nil
    local lines, act = ns.RecipeWhere(spell)
    local r = ns.RECIPES[spell]
    if r[8] == "t" then
        check(#lines >= 2 and lines[2]:find("%(") and act ~= nil, "trainer recipe: nearest trainers listed: " .. tostring(lines[2]))
        for _, t in ipairs(ns.TRAINERS[165]) do
            for i = 2, #lines do if lines[i]:find(t[1], 1, true) then assert(ns.VendorSide({ t[1], t[3], t[4], t[5], t[6] }) ~= (ns.Faction() == "H" and "A" or "H"), "a trainer of the other side: " .. t[1]); assert(t[2] >= r[4]) end end
        end
        check(true, "only your side's (or neutral) trainers who teach skill " .. r[4])
    else check(#lines >= 1, "recipe source: " .. tostring(lines[1])) end
    P.picked = nil
end
-- 36. Check prices: what Auctionator's full scan saw today comes from there; we search only the rest (fast)
do
    CraftifyDB.scanned = {}
    Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) if id ~= 2318 then return 1234 end end,
                                   GetAuctionAgeByItemID = function(_, id) if id ~= 2318 then return 0 end end } } }
    AuctionHouseFrame:Show(); local real = C_AuctionHouse.SendSearchQuery
    ns.StartScan({ 2589, 2592, 2318 }, { [2589] = 1, [2592] = 1, [2318] = 1 })
    check(CraftifyDB.scanned[2589][1] == 1234 and ns.scan.total == 1, "2 of 3 from Auctionator, only 1 searched (" .. ns.scan.total .. ")")
    for _ = 1, 20 do if not ns.scan.running then break end; fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2318); runTimers() end
    CraftifyDB.scanned = {}; ns.StartScan({ 2589, 2592 }, { [2589] = 1, [2592] = 1 })
    check(not ns.scan.running and CraftifyDB.scanned[2592], "all known to Auctionator: no search at all")
    Auctionator = nil; AuctionHouseFrame:Hide()
end
-- 37. Auctionator's full scan: noticed (green dot, "scanning"), prices picked up by themselves when it's done
do
    local P = ns.Panel
    ns.Select(197); P.overview = false; P.picked = true; P.tab = "route"; P:Show()
    CraftifyDB.scanned = {}; CraftifyDB.auctionatorAt = nil
    ns.ScanStarted(); P.Render()
    check(P.scanDot:IsShown() and P.price._text:find("Auctionator is scanning"), "scan noticed: " .. tostring(P.price._text))
    Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function() return 777 end, GetAuctionAgeByItemID = function() return 0 end } } }
    ns.ScanArrived(); runTimers(); P.Render()
    check(not ns.auctionatorScanning and next(CraftifyDB.scanned) and P.price._text:find("Auctionator's scan"), "picked up by itself: " .. tostring(P.price._text))
    Auctionator = nil; P.picked = nil
end
-- 38. route shopping list -> Auctionator's Shopping list (exact names, quantity still to buy, no vendor items);
--     trainer helper: route recipes found by their names (curly apostrophe), learnable by your skill, later ones listed
do
    local P = ns.Panel
    GetProfessionInfo = function() return "Leatherworking", 0, 113, 150, 0, 0, 165 end
    ns.Select(165); ns.SetTarget(150)
    local made, list
    Auctionator = { API = { v1 = {
        ConvertToSearchString = function(_, t) assert(t.isExact and t.quantity > 0, "exact + quantity"); return '"' .. t.searchString .. '";;;;;;;;;;;;;' .. t.quantity end,
        CreateShoppingList = function(caller, name, terms) assert(caller == "Craftify"); made, list = name, terms end } } }
    local vendorNames = {}
    for _, it in ipairs(ns.plan.shopping) do if it.source == "vendor" then vendorNames[ns.ITEMS[it.id] and ns.ITEMS[it.id][1] or "?"] = true end end
    local n, name = ns.ToAuctionator()
    check(n and n > 0 and made == name and #list == n, "Auctionator list made: " .. tostring(name) .. ", " .. tostring(n) .. " items")
    for _, s in ipairs(list) do assert(not vendorNames[s:match('^"(.-)"')], "a vendor item sent to the auction list: " .. s) end
    AuctionHouseFrame:Show(); P.tab = "route"; P.overview = false; P.picked = true; P:Show(); P.Render()
    made = nil
    for _, b in ipairs(rawget(P, "rows") or {}) do if rawget(b, "kind") == "now" and b:GetScript("OnClick") then b:GetScript("OnClick")(b) end end
    check(ns.lastError == nil, "NOW card renders with Auctionator at the auction")
    AuctionHouseFrame:Hide(); Auctionator = nil
    -- trainer
    ClassTrainerFrame:Show()
    P:Hide(); P.mode = nil
    names = { "Journeyman Leatherworking" }
    local cats, at = { "used" }, {}
    for _, st in ipairs(ns.plan.steps) do
        local r = ns.RECIPES[st.spell]
        if r[8] == "t" and ns.ITEMS[r[2]] then -- trainer names may carry a curly apostrophe
            names[#names + 1] = ns.ITEMS[r[2]][1]:gsub("'", "\226\128\153"); cats[#cats + 1] = "available"; at[st.spell] = #names
        end
    end
    GetTrainerServiceInfo = function(i) return names[i], "", cats[i] end
    local picked
    SelectTrainerService = function(i) picked = i end
    fire("TRAINER_SHOW"); runTimers()
    check(P:IsShown() and P.mode == "trainer" and P.tab == "quest" and ns.state.line == 165, "trainer: Leatherworking quest docked to the trainer")
    local spell = next(at)
    if spell then
        check(P.trainerIdx[spell] == at[spell] and P.TrainerSelect(spell) and picked == at[spell], "trainer: a route recipe click selects it in the trainer's list")
    end
    -- the trainer's rows: the quest's "learn" recipes glow green with our "?", others don't
    local learnSpell = spell
    local realBQ = ns.BuildQuest
    ns.BuildQuest = function() return { objectives = { { kind = "learn", spell = learnSpell, done = false } } } end
    if learnSpell then
        local function rowWith(text)
            local b = frame(); b._shown = true
            local fs = frame("fs"); fs.GetObjectType = function() return "FontString" end; fs._text = text
            b.GetObjectType = function() return "Button" end; b.GetRegions = function() return fs end; b.GetChildren = function() end
            b.GetFrameLevel = function() return 5 end
            return b
        end
        local good, other = rowWith(ns.ITEMS[ns.RECIPES[learnSpell][2]][1]), rowWith("Some Other Recipe")
        local list = frame(); list._shown = true; list.GetObjectType = function() return "Frame" end
        list.GetChildren = function() return good, other end
        ClassTrainerFrame.GetChildren = function() return list end
        ns.TrainerMarks()
        local m1, m2 = ns.TrainerMarkFor(good), ns.TrainerMarkFor(other)
        check(m1 and m1:IsShown() and not (m2 and m2:IsShown()), "trainer list: the quest's recipe glows, another row doesn't")
        good:GetRegions()._text = "Some Third Recipe"; ns.TrainerMarks() -- the row is reused for another recipe while scrolling
        check(not ns.TrainerMarkFor(good):IsShown(), "trainer list: a reused row loses the glow")
        ClassTrainerFrame.GetChildren = nil
    end
    ns.BuildQuest = realBQ
    check(learnSpell ~= nil, "trainer list glow was tested")
    fire("TRAINER_CLOSED"); ClassTrainerFrame:Hide(); P.picked = nil
    check(not P:IsShown(), "trainer closed: panel closed")
end
-- 39. what's in your bags is paid for (gold needed now = what's left to buy); re-planning keeps the route you're on
do
    GetProfessionInfo = function() return "Leatherworking", 0, 131, 150, 0, 0, 165 end
    for k in pairs(bags) do bags[k] = nil end
    ns.plan = nil; ns.Select(165); ns.SetTarget(150)
    local before, steps1 = ns.plan.money.cash, {}
    for _, s in ipairs(ns.plan.steps) do steps1[#steps1 + 1] = s.spell end
    local it = nil
    for _, x in ipairs(ns.plan.shopping) do if x.source ~= "craft" and x.price and x.price > 0 then it = x; break end end
    bags[it.id] = it.count
    ns.Recalc()
    check(ns.plan.money.bags == it.price * it.count and ns.plan.money.cash == math.max(0, before - it.price * it.count),
        string.format("bags counted: %s before, %s now, %s in bags", before, ns.plan.money.cash, tostring(ns.plan.money.bags)))
    check(ns.plan.ctx.prefer and ns.plan.ctx.prefer[steps1[1]] and ns.plan.steps[1].spell == steps1[1], "re-plan keeps the route's recipe")
    bags[it.id] = nil
end
-- 40. your other characters: their materials are remembered and shown (mail them over); yourself never counted twice
do
    local it
    for _, x in ipairs(ns.plan.shopping) do if x.source ~= "craft" then it = x; break end end
    bags[it.id] = 3
    ns.Snapshot()
    local me = CraftifyDB.alts and next(CraftifyDB.alts)
    check(me and CraftifyDB.alts[me].items[it.id] == 3, "this character's materials remembered")
    check(#ns.AltsHave(it.id) == 0, "yourself is not an 'other character'")
    local mine = CraftifyDB.alts[me]
    CraftifyDB.alts["Altie-X"] = { name = "Altie", realm = mine.realm, side = mine.side, t = 0, items = { [it.id] = 30 } }
    CraftifyDB.alts["Enemy-X"] = { name = "Enemy", realm = mine.realm, side = mine.side == "H" and "A" or "H", t = 0, items = { [it.id] = 99 } }
    local a = ns.AltsHave(it.id)
    check(#a == 1 and a[1][1] == "Altie" and a[1][2] == 30, "an alt of your side holds 30 (the other side can't get mail)")
    local P = ns.Panel
    P.tab = "shop"; P.shopScope = "all"; P.overview = false; P.picked = true; P:Show(); P.Render()
    check(ns.lastError == nil, "Shopping renders with alts")
    CraftifyDB.alts["Altie-X"], CraftifyDB.alts["Enemy-X"], bags[it.id] = nil, nil, nil
    P.picked = nil
end
-- 41. mailbox: open only the letters the next step needs, oldest first, as far as the bags go; never a COD letter
do
    local A, B = 111, 222
    local L = { { index = 1, days = 20, items = { { A, 20 } } }, { index = 2, days = 5, items = { { A, 20 } } },
                { index = 3, days = 10, items = { { B, 20 } } }, { index = 4, days = 1, cod = 100, items = { { A, 20 } } } }
    local st20 = function() return 20 end
    local picks, rows, used = ns.MailPicks(L, { [A] = 25 }, 10, st20)
    check(picks[2] and picks[1] and not picks[3] and not picks[4] and used == 2 and #rows == 2, "mail: the 2 letters of A that cover 25, expiring first; no COD, nothing unneeded")
    local p2, _, u2, short = ns.MailPicks(L, { [A] = 25 }, 1, st20)
    check(p2[2] and not p2[1] and u2 == 1 and short[A] == 5, "mail: bags fit 1 stack -> 1 letter, 5 wait")
    -- the window with a fake inbox: the next step's material in 3 letters, plenty of it
    local plan = ns.plan
    local step
    for _, s in ipairs(plan.steps) do if s.to > ns.state.skill then step = s; break end end
    local mat
    for _, it in ipairs(ns.Shopping({ step }, plan.ctx)) do if it.source ~= "craft" then mat = it; break end end
    local inbox = { { mat.id, 200 }, { mat.id, 200 }, { mat.id, 200 } }
    function GetInboxNumItems() return #inbox end
    function GetInboxHeaderInfo(i) return nil, nil, "Auction House", "won", 0, 0, 30 - i, 1 end
    function GetInboxItem(i, a) if a == 1 and inbox[i] then return "x", inbox[i][1], nil, inbox[i][2] end end
    C_Container = C_Container or {}
    C_Container.GetContainerNumFreeSlots = function() return 4 end
    MailFrame = frame(); MailFrame:Show()
    ns.MailUpdate()
    local M = _G.CraftifyMail
    check(M:IsShown() and M.body._text:find("letter") and ns.lastError == nil, "mail window: " .. tostring(M.body._text):gsub("\n", " / "))
    MailFrame:Hide(); fire("MAIL_CLOSED")
end
-- 42. before crafting the NOW step: what's missing, and the intermediate to craft first (bolts before the cape)
do
    GetProfessionInfo = function() return "Tailoring", 0, 67, 75, 0, 0, 197 end
    for k in pairs(bags) do bags[k] = nil end
    ns.plan = nil; ns.Select(197); ns.SetTarget(75)
    local st
    for _, s in ipairs(ns.plan.steps) do if s.to > 67 then st = s; break end end
    local lines, sub, _, row = ns.PrepFor(st)
    check(#lines > 0, "nothing in bags: the NOW step lists what to get: " .. table.concat(lines, " | "))
    local r = ns.RECIPES[st.spell]
    local crafted
    for _, it in ipairs(ns.Shopping({ st }, ns.plan.ctx)) do if it.source == "craft" then crafted = it end end
    if crafted then check(sub == crafted.spell and table.concat(lines, " "):find("Craft first") and row and row.id == crafted.id and row.n == crafted.count,
        "an intermediate is missing: craft it first (its own card row, the whole step), click opens it") end
    for i = 1, #r[10], 2 do bags[r[10][i]] = r[10][i + 1] * st.crafts end
    check(#ns.PrepFor(st) == 0, "all reagents in bags: nothing before crafting")
    for k in pairs(bags) do bags[k] = nil end
    -- the mailbox counts as yours for buying (not for crafting): money drops, prep still says get it
    ns.Recalc()
    local before, it = ns.plan.money.cash, nil
    for _, x in ipairs(ns.plan.shopping) do if x.source ~= "craft" and x.price > 0 then it = x; break end end
    CraftifyCharDB.mail = { t = 0, items = { [it.id] = it.count } }
    ns.Recalc()
    check(ns.Owned(it.id) == it.count and ns.plan.money.cash < before, "mail counted as owned: gold needed drops " .. before .. " -> " .. ns.plan.money.cash)
    ns.Panel.tab = "shop"; ns.Panel:Show(); ns.Panel.Render()
    check(ns.lastError == nil, "Shopping renders with mail counts")
    CraftifyCharDB.mail = nil; ns.Recalc()
end
-- 43. a step never crosses a rank cap: at 69/75 the NOW step stops at 75 (crafts past it give no skill)
do
    GetProfessionInfo = function() return "Tailoring", 0, 69, 75, 0, 0, 197 end
    ns.plan = nil; ns.Select(197); ns.SetTarget(225)
    local crosses
    for _, s in ipairs(ns.plan.steps) do
        for _, cap in ipairs(ns.RANK_CAPS) do if s.from < cap and s.to > cap then crosses = s.from .. "-" .. s.to end end
    end
    check(not crosses and ns.plan.steps[1].to <= 75, "no step crosses 75/150/225; NOW ends at " .. ns.plan.steps[1].to .. (crosses and (", crossing: " .. crosses) or ""))
    local total = 0
    for _, s in ipairs(ns.plan.steps) do total = total + s.crafts end
    check(total == ns.plan.total.crafts, "crafts still add up")
end
-- 44. a map pin at an NPC also puts a star over their head once the game shows them (mouse-over here)
do
    local spell
    for s, r in pairs(ns.RECIPES) do if r[1] == 197 and r[8] == "t" and r[4] > 69 and not CraftifyCharDB.known[s] then spell = s; break end end
    local _, act = ns.RecipeWhere(spell)
    check(act ~= nil, "a trainer recipe has a pin action")
    act()
    local who = ns.LookingFor()
    check(type(who) == "string", "looking for the trainer: " .. tostring(who))
    check(ns.mapTarget and ns.mapTarget.name == who and ns.mapTarget.map and ns.mapTarget.x > 0, "our own map pin for the trainer")
    if WorldMapFrame then
        WorldMapFrame:Show(); WorldMapFrame.GetMapID = function() return ns.mapTarget.map end
        ns.lastError = nil; ns.FishMapRender(); check(ns.lastError == nil, "map draws the NPC pin " .. tostring(ns.lastError))
        local mp = ns.MapTargetPin()
        local shown = mp and mp:IsShown()
        mp._scripts.OnMouseUp(mp, "LeftButton")
        local afterLeft = mp:IsShown() and not ns.mapTarget.dismissed
        mp._scripts.OnMouseUp(mp, "RightButton")
        check(shown and afterLeft and ns.mapTarget.dismissed and not mp:IsShown(), "right-click on the map's ? hides it until the next place (a left click doesn't)")
        ns.mapTarget.dismissed = nil
        WorldMapFrame:Hide()
    end
    local marked
    UnitExists = function() return true end; UnitIsPlayer = function() return false end
    UnitName = function(u) return u == "mouseover" and who or "Someone" end
    GetRaidTargetIndex = function() return nil end; SetRaidTarget = function(u, i) marked = { u, i } end
    fire("PLAYER_TARGET_CHANGED") -- someone else: nothing
    check(marked == nil, "another NPC isn't marked")
    fire("UPDATE_MOUSEOVER_UNIT")
    check(marked == nil and ns.LookingFor() == nil, "the trainer is found but never skull-marked (SetRaidTarget blocked on this client)")
end
-- 45. the same for the Alliance: trainers, rank teachers, vendors, recipe items, alts; every tab renders
do
    local saveFaction, saveZone = UnitFactionGroup, GetRealZoneText
    UnitFactionGroup = function() return "Alliance" end
    GetRealZoneText = function() return "Stormwind City" end
    local function sideOf(t) return ns.VendorSide({ t[1], t[3], t[4], t[5], t[6] }) end
    for _, line in ipairs({ 197, 165, 171, 164, 202, 333, 185, 129 }) do
        local ts = ns.NearestTrainers(line, 150, 3)
        check(#ts > 0, "Alliance: someone teaches " .. (ns.LINE_NAMES[line] or line) .. " past 75: " .. (ts[1] and (ts[1][1] .. ", " .. ts[1][3]) or "nobody"))
        for _, t in ipairs(ts) do assert(sideOf(t) ~= "H", "a Horde trainer for the Alliance: " .. t[1]) end
    end
    GetProfessionInfo = function() return "Tailoring", 0, 75, 150, 0, 0, 197 end
    ns.plan = nil; CraftifyCharDB.route = {}; ns.Select(197); ns.SetTarget(225)
    for _, st in ipairs(ns.plan.steps) do
        local r = ns.RECIPES[st.spell]
        assert(not (r[8] == "i" and ns.FACTION_RECIPES and ns.FACTION_RECIPES[r[9]] == "H"), "a Horde-only pattern on the Alliance route: " .. st.spell)
    end
    check(true, "Alliance route: no Horde-only patterns")
    for _, g in ipairs(ns.VendorGroups(ns.plan.shopping, "A", "Stormwind City", function() return 0 end)) do
        if g.npc ~= 0 then assert(ns.VendorSide(ns.NPC_PLACES[g.npc]) ~= "H", "a Horde vendor for the Alliance: " .. g.name) end
    end
    check(true, "Alliance vendors: none from the Horde")
    local P = ns.Panel
    P.overview, P.picked, P.mode = false, true, "alone"; P:Show()
    for _, tab in ipairs({ "route", "shop", "writs", "rep", "rare", "costs" }) do
        P.tab = tab; P.offset = 0; P.Render()
        check(ns.lastError == nil, "Alliance: tab " .. tab .. " renders " .. tostring(ns.lastError))
    end
    P.overview = true; P.Render(); runTimers(); check(ns.lastError == nil, "Alliance: overview renders")
    UnitFactionGroup, GetRealZoneText = saveFaction, saveZone
    ns.plan = nil; CraftifyCharDB.route = {}; P.picked = nil; P.overview = false
end
-- 46. test log: a craft with its skill-up, an auction purchase counted in the mail at once, plan changes; buy with a margin
do
    CraftifyDB.log = {}
    local skill = 84
    GetProfessionInfo = function() return "Tailoring", 0, skill, 150, 0, 0, 197 end
    ns.plan = nil; ns.Select(197); ns.SetTarget(150)
    local st = ns.plan.steps[1]
    ns.lastSkill[197] = 84
    ns.OnCraft(st.spell, "g1"); skill = 85; runTimers()
    local last = CraftifyDB.log[#CraftifyDB.log]
    check(last and last.k == "craft" and last.before == 84 and last.after == 85 and last.chance > 0, "craft logged with its skill-up: " .. tostring(last and last.k))
    local it
    for _, x in ipairs(ns.plan.shopping) do if x.source ~= "craft" and x.source ~= "vendor" then it = x; break end end
    if it then
        local left0 = ns.LeftToBuy(it, ns.Owned(it.id))
        ns.PendingBuy(it.id, it.count); ns.OnBought()
        local buyLog
        for _, e in ipairs(CraftifyDB.log) do if e.k == "buy" and e.id == it.id then buyLog = e end end
        check(buyLog and ns.InMail(it.id) >= it.count and left0 > 0 and ns.LeftToBuy(it, ns.Owned(it.id)) == 0, "auction purchase counted in the mail at once, nothing left to buy")
    end
    local plans = 0
    for _, e in ipairs(CraftifyDB.log) do if e.k == "plan" then plans = plans + 1 end end
    check(plans > 0, "plan changes logged: " .. plans)
    ns.LogSummary(); check(ns.lastError == nil, "/craftpath log summary")
    -- margin: count >= average need, and a failed craft (owned between min and count) asks for nothing
    local x = { count = 12, min = 9 }
    check(ns.LeftToBuy(x, 0) == 12 and ns.LeftToBuy(x, 10) == 0 and ns.LeftToBuy(x, 8) == 4, "buy up to count, top up only below the average")
    CraftifyCharDB.mail = nil; CraftifyDB.log = {}
end
-- 47. "why this recipe": the alternatives at a skill point, cheapest gold per point first; the route's pick is among them
do
    GetProfessionInfo = function() return "Tailoring", 0, 86, 150, 0, 0, 197 end
    ns.plan = nil; CraftifyCharDB.route = {}; ns.Select(197); ns.SetTarget(225)
    local at, pick = 95, nil
    for _, s in ipairs(ns.plan.steps) do if s.from <= at and s.to > at then pick = s.spell end end
    local alts = ns.Alternatives(197, at, ns.plan.ctx, 6)
    local found, txt = false, {}
    for _, a in ipairs(alts) do
        found = found or a.spell == pick
        txt[#txt + 1] = string.format("%s %d%% %dc/pt%s", ns.ITEMS[ns.RECIPES[a.spell][2]] and ns.ITEMS[ns.RECIPES[a.spell][2]][1] or a.spell, a.chance * 100, a.perPoint, a.learn > 0 and " learn" or "")
    end
    check(#alts > 0 and found, "alternatives at 95: " .. table.concat(txt, " | "))
    ns.Panel.tab = "route"; ns.Panel:Show(); ns.Panel.Render(); check(ns.lastError == nil, "route renders with the why tooltip")
end
-- 49. the exact trainer of a recipe: Bolt of Mageweave is not Tepa's (Thunder Bluff), it's an Undercity/Hillsbrad one
do
    local saveZone = GetRealZoneText
    GetRealZoneText = function() return "Thunder Bluff" end
    local ts = ns.NearestTrainers(197, 140, 5, 3865)
    local names = {}
    for _, t in ipairs(ts) do names[#names + 1] = t[1] .. " (" .. t[3] .. ")"; assert(t[1] ~= "Tepa", "Tepa doesn't teach Bolt of Mageweave") end
    check(#ts > 0, "Bolt of Mageweave, Horde: " .. table.concat(names, ", "))
    local rank = ns.NearestTrainers(197, 225, 5)
    for _, t in ipairs(rank) do assert(t[1] ~= "Tepa" and t[1] ~= "Magar", "Expert rank isn't taught by " .. t[1] .. " in Forever") end
    check(true, "Expert tailoring rank: not Tepa or Magar (Forever ranks)")
    GetRealZoneText = saveZone
end
-- 50. the quest: learn ahead only route recipes your skill allows, buy for the stretch, craft; ticks from live state;
--     a finished quest reports the gold spent against the plan
do
    for k in pairs(bags) do bags[k] = nil end
    CraftifyCharDB.mail, CraftifyCharDB.quest, CraftifyCharDB.questLast = nil, nil, nil
    local skill = 86
    GetProfessionInfo = function() return "Tailoring", 0, skill, 150, 0, 0, 197 end
    UnitLevel = function() return 35 end
    local purse = 500000
    GetMoney = function() return purse end
    ns.plan = nil; CraftifyCharDB.route = {}; ns.Select(197); ns.SetTarget(225)
    local q = ns.BuildQuest()
    check(q and #q.objectives > 0 and q.to > q.from, "quest built: " .. (q and (q.from .. "-" .. q.to .. ", " .. #q.objectives .. " objectives") or "none"))
    local kinds, routeSpell = {}, {}
    local reagent = {}
    for _, s in ipairs(ns.plan.steps) do
        routeSpell[s.spell] = true
        local regs = ns.RECIPES[s.spell][10]
        for i = 1, #regs, 2 do reagent[regs[i]] = true end
    end
    for spell, r in pairs(ns.RECIPES) do if r[1] == 197 and reagent[r[2]] then routeSpell[spell] = true end end -- bolts made for the route
    for _, o in ipairs(q.objectives) do
        kinds[o.kind] = (kinds[o.kind] or 0) + 1
        if o.kind == "learn" then
            assert(routeSpell[o.spell], "learns a recipe that isn't on the route: " .. o.spell)
            assert(ns.RECIPES[o.spell][4] <= skill, "learns a recipe the skill doesn't allow yet")
            assert(o.npc and o.npc.name, "a learn objective without a trainer")
        end
        assert(ns.QuestText(o) ~= "", "an objective without text")
    end
    local seen = {}
    for k, n in pairs(kinds) do seen[#seen + 1] = k .. "=" .. n end
    check(kinds.craft and (kinds.ah or kinds.vendor), "objectives: " .. table.concat(seen, " "))
    -- errands before crafting
    local firstCraft, lastErrand, lastHere, firstAway = 999, 0, 0, 999 -- the whole stage's errands, then crafting
    for i, o in ipairs(q.objectives) do
        if o.kind == "craft" or o.kind == "make" then firstCraft = math.min(firstCraft, i)
        elseif o.kind ~= "sell" and o.kind ~= "turnin" and o.kind ~= "collect" and not o.topUp then -- selling and handing in come last
            lastErrand = i
            if o.grp == 1 then lastHere = i else firstAway = math.min(firstAway, i) end
        end
    end
    check(lastErrand < firstCraft and lastHere < firstAway, "errands first (this town's before the trip), crafting last")
    -- buying ticks the objective
    local buy
    for _, o in ipairs(q.objectives) do if (o.kind == "ah" or o.kind == "vendor") and not o.done then buy = o; break end end
    bags[buy.id] = buy.need
    local again
    for _, o in ipairs(ns.BuildQuest().objectives) do if o.id == buy.id and (o.kind == "ah" or o.kind == "vendor") then again = o end end
    check(again and again.done, "bought it: the objective ticks by itself")
    ns.SetLang("ru")
    local ru = {}
    for k, o in ipairs(q.objectives) do if k <= 3 or o.kind == "craft" then ru[#ru + 1] = ns.QuestText(o) end end
    ns.SetLang("en")
    check(table.concat(ru, " "):find("Купите") or table.concat(ru, " "):find("Крафтите"), "RU objectives: " .. table.concat(ru, " | "))
    -- the quest tab renders; finishing the stretch reports the money
    ns.Panel.tab = "quest"; ns.Panel.overview, ns.Panel.picked = false, true; ns.Panel:Show(); ns.Panel.Render()
    check(ns.lastError == nil, "Quest tab renders " .. tostring(ns.lastError))
    ns.QuestTrack(ns.BuildQuest())
    local to = CraftifyCharDB.quest[197].to
    purse = purse - 20000; skill = to -- the purse also paid for another profession's mats
    ns.JourneySpend(197, "ah", 12345, buy.id); ns.JourneySpend(185, "vendor", 7655, buy.id) -- an item of this stage
    ns.Select(197); ns.QuestTrack(ns.BuildQuest())
    local last = CraftifyCharDB.questLast
    check(last and last.spent == 12345 and last.to == to, "stage spend counts only this profession's buys, not Cooking's: " .. tostring(last and last.spent))
    check(last and last.spent == 12345 and last.to == to, "quest done: spent " .. tostring(last and last.spent) .. ", plan " .. tostring(last and last.estimate))
    CraftifyCharDB.track = true; ns.TrackerUpdate(); check(ns.lastError == nil, "tracker updates")
    CraftifyCharDB.track = nil; ns.TrackerUpdate()
    for k in pairs(bags) do bags[k] = nil end
end
-- 51. learn ahead: at 113 the quest learns every route recipe up to 113 at once, and stops where the next one needs skill
do
    local saveKnown = CraftifyCharDB.known
    CraftifyCharDB.known = {}
    GetProfessionInfo = function() return "Leatherworking", 0, 113, 150, 0, 0, 165 end
    ns.plan = nil; CraftifyCharDB.route = {}; ns.Select(165); ns.SetTarget(150)
    local q = ns.BuildQuest()
    local learns, names = 0, {}
    for _, o in ipairs(q.objectives) do if o.kind == "learn" then learns = learns + 1; names[#names + 1] = ns.QuestText(o) end end
    local expect = 0
    local seen = {}
    for _, s in ipairs(ns.plan.steps) do local r = ns.RECIPES[s.spell]; if r[8] == "t" and r[4] <= 113 and not seen[s.spell] then seen[s.spell] = true; expect = expect + 1 end end
    check(learns >= expect, "at 113: learn the " .. expect .. " route recipes the skill allows (quest: " .. learns .. " " .. table.concat(names, " | ") .. ")")
    check(q.next and q.next.at > 113, "next trainer visit: " .. (q.next and (q.next.kind .. " at " .. q.next.at) or "none"))
    -- at that visit: every route recipe up to that skill at once (Heavy Leather and Cured Heavy Hide both need 125)
    local at = q.next.at
    GetProfessionInfo = function() return "Leatherworking", 0, at, 150, 0, 0, 165 end
    ns.Select(165)
    q = ns.BuildQuest()
    learns, names, expect, seen = 0, {}, 0, {}
    for _, o in ipairs(q.objectives) do if o.kind == "learn" then learns = learns + 1; names[#names + 1] = ns.QuestText(o) end end
    for _, s in ipairs(ns.plan.steps) do local r = ns.RECIPES[s.spell]; if r[8] == "t" and r[4] <= at and not seen[s.spell] then seen[s.spell] = true; expect = expect + 1 end end
    -- >=: a step's in-between recipe (Cured Medium Hide for Hillman's Shoulders) is learned on the same visit too
    check(learns >= expect and learns >= 1, "at " .. at .. ", learn ahead in one visit: " .. table.concat(names, " | "))
    CraftifyCharDB.known = saveKnown
end
-- 52. own farm: materials you can farm at your level become "farm" (no gold), vendor goods stay bought; the quest says
--     who to farm where, monsters get marked, the map draws their areas; the chain order follows the mode
do
    for k in pairs(bags) do bags[k] = nil end
    local saveZone = GetRealZoneText
    GetRealZoneText = function() return "Thunder Bluff" end
    UnitLevel = function() return 35 end
    GetProfessionInfo = function() return "Tailoring", 0, 86, 150, 0, 0, 197 end
    CraftifyCharDB.farm = nil; CraftifyCharDB.route = {}
    ns.plan = nil; ns.Select(197); ns.SetTarget(150)
    local buyCash = ns.plan.money.cash
    CraftifyCharDB.farm = true; CraftifyCharDB.route = {}; ns.PricesChanged(); ns.Recalc()
    local farms, vendors, names = 0, 0, {}
    for _, it in ipairs(ns.plan.shopping) do
        if it.source == "farm" then farms = farms + 1; names[#names + 1] = ns.ITEMS[it.id] and ns.ITEMS[it.id][1] or it.id end
        if it.source == "vendor" then vendors = vendors + 1 end
        if ns.Vendor(it.id, "H") and it.source ~= "craft" and not it.recipe then assert(it.source == "vendor", "a vendor good not bought: " .. it.id .. " " .. tostring(it.source)) end -- a pattern may come cheaper from the auction than a trip
    end
    check(farms > 0 and ns.plan.money.farm > 0, "own farm: " .. farms .. " materials to farm (" .. table.concat(names, ", ") .. "), vendor goods " .. vendors)
    check(ns.plan.money.cash < buyCash, "own farm needs less gold: " .. buyCash .. " -> " .. ns.plan.money.cash)
    local q = ns.BuildQuest()
    local farmObj, txt
    for _, o in ipairs(q.objectives) do if o.kind == "farm" then farmObj = farmObj or o; txt = txt or ns.QuestText(o) end end
    check(farmObj and farmObj.best and farmObj.best.spot, "quest says where: " .. tostring(txt))
    do -- one trip at a time: the farming fits a trip, or the stage is a single point
        local kills = 0
        for _, o in ipairs(q.objectives) do
            if o.kind == "farm" and o.best and o.best.chance > 0 then kills = kills + math.max(0, o.need - o.got) * 100 / o.best.chance end
        end
        local full = ns.plan.steps[1].to
        check(kills <= ns.FARM_SESSION * 1.05 or q.to - q.from <= 1, string.format("own farm: one trip %d kills, stage %d-%d (step ends %d)", kills, q.from, q.to, full))
        local big = { spell = ns.plan.steps[1].spell, from = 100, to = 110, crafts = 400, mean = 380, learn = 0 }
        local cut = ns.FarmSession({ big }, ns.plan.ctx, function() return 0 end)
        check(#cut == 1 and cut[1].to <= 110 and cut[1].from == 100 and cut[1].crafts <= 400, "a long step is cut to one trip: 100-" .. cut[1].to .. ", " .. cut[1].crafts .. " crafts")
    end
    -- order: vendor first, farming before crafting
    local pos = {}
    for i, o in ipairs(q.objectives) do pos[o.kind] = pos[o.kind] or i end
    check((not pos.vendor or pos.vendor < pos.farm) and pos.farm < (pos.craft or 999), "own-farm chain: vendor, then farm, then craft")
    ns.FarmNeedUpdate(q)
    local marked = next(ns.farmNeed)
    local collect = 0
    for _, o in ipairs(q.objectives) do if o.kind == "collect" then collect = collect + 1; assert(not (o.best and o.best.lo > 37), "collect source above your level") end end
    check(q.total <= #q.objectives, "collect on the way: " .. collect .. " materials for later stages (not counted as this stage's work)")
    check(marked ~= nil, "monsters to mark for the quest: e.g. #" .. tostring(marked) .. " " .. tostring(ns.FARM_NAMES[marked]))
    if WorldMapFrame then
        ns.farmMapSrc, ns.farmMapItem = farmObj.best.src, farmObj.id
        CraftifyDB.gatherMap = true -- the box on the map, ticked
        WorldMapFrame:Show(); WorldMapFrame.GetMapID = function() return farmObj.best.spot.map or ns.ZONE_MAP[farmObj.best.spot[1]] or 1414 end -- world points: the zone the (mock) client places them in
        ns.lastError = nil; ns.FishMapRender(); check(ns.lastError == nil, "map draws the farm areas " .. tostring(ns.lastError))
        local onZone = ns.FarmMapShown()
        check(onZone > 0, "farm areas on their zone map: " .. onZone)
        WorldMapFrame.GetMapID = function() return 9999 end -- another map: the old areas must go
        ns.FishMapRender(); check(ns.lastError == nil and ns.FarmMapShown() == 0, "another map: no stale orange areas (" .. ns.FarmMapShown() .. ")")
        local srcs = ns.FarmMapSources()
        check(#srcs >= 1 and srcs[1].src == farmObj.best.src, "map follows the quest: the clicked source first, " .. #srcs .. " sources")
        ns.farmMapSrc = nil
        check(#ns.FarmMapSources() >= 1, "no click: the quest's own materials still show")
        check(#ns.FarmMapSources(true) <= #ns.FarmMapSources(), "continent: fewer pins (" .. #ns.FarmMapSources(true) .. " vs " .. #ns.FarmMapSources() .. ")")
        WorldMapFrame.GetMapID = function() return 1414 end
        ns.FishMapRender(); check(ns.lastError == nil, "continent map with farm pins draws " .. tostring(ns.lastError))
        -- gathering: an icon per spawn with the chance and the kills, the box on the map turns it all off
        WorldMapFrame.GetMapID = function() return farmObj.best.spot.map or ns.ZONE_MAP[farmObj.best.spot[1]] or ns.FarmPlace(farmObj.best.src)[1].map end
        ns.FishMapRender()
        local dotsOn = ns.FarmDotsShown()
        check(dotsOn > 0 and dotsOn <= ns.FarmMapShown(), "an icon per spawn, thinned: " .. dotsOn .. " icons for " .. ns.FarmMapShown() .. " points")
        local f = ns.FarmMapSources()[1]
        local tl = ns.FarmTipLines(f)
        local all = {}
        for _, l in ipairs(tl) do all[#all + 1] = l[1] end
        all = table.concat(all, " | ")
        check(all:find("Gathering for crafting") and all:find("%d+%% per kill") and all:find("need %d+ more %(kill about %d+ times%)"), "icon hover: " .. all)
        check(CraftifyGatherToggle and CraftifyGatherToggle:IsShown(), "the 'Gathering for crafting' box shows on the map")
        CraftifyGatherToggle.SetChecked = function(self, v) self.on = v end; CraftifyGatherToggle.GetChecked = function(self) return self.on end -- the fake has no state
        CraftifyGatherToggle:SetChecked(false); CraftifyGatherToggle:GetScript("OnClick")(CraftifyGatherToggle)
        check(CraftifyDB.gatherMap == false and ns.FarmMapShown() == 0 and ns.FarmDotsShown() == 0, "box off: no farm areas, no icons")
        CraftifyGatherToggle:SetChecked(true); CraftifyGatherToggle:GetScript("OnClick")(CraftifyGatherToggle)
        check(CraftifyDB.gatherMap == true and ns.FarmDotsShown() > 0, "box on again: icons back")
        -- the client puts each spawn in its real zone (Jadefire Hellcallers: Felwood, not the data's Darkshore)
        local saveM = {}
        for _, k in ipairs({ "GetWorldPosFromMapPos", "GetMapPosFromWorldPos", "GetMapInfoAtPosition", "GetMapInfo" }) do saveM[k] = C_Map[k] end
        C_Map.GetWorldPosFromMapPos = function() return 1, { x = 6580, y = -846 } end
        C_Map.GetMapPosFromWorldPos = function(_, _, ui) return ui, { x = ui == 1448 and 0.6 or 0.3, y = 0.4 } end
        C_Map.GetMapInfoAtPosition = function() return { mapID = 1448 } end
        C_Map.GetMapInfo = function(id) return { name = id == 1448 and "Felwood" or "Other", mapType = 3 } end
        ns.FarmPlaceReset()
        local g = ns.FarmPlace(7111)
        check(g and #g == 1 and g[1].map == 1448 and g[1][1] == "Felwood" and math.abs(g[1][2] - 60) < 0.01 and g[1][4] >= 1, "Jadefire Hellcaller placed in " .. tostring(g and g[1] and g[1][1]) .. " (data: " .. ns.FARM_SPOTS[7111][1][1] .. ")")
        for _, k in ipairs({ "GetWorldPosFromMapPos", "GetMapPosFromWorldPos", "GetMapInfoAtPosition", "GetMapInfo" }) do C_Map[k] = saveM[k] end -- (pairs skipped the nil ones)
        ns.FarmPlaceReset()
        WorldMapFrame:Hide(); ns.farmMapSrc = nil
    end
    -- farming it all ticks the objective (whatever source)
    ns.QuestTrack(ns.BuildQuest()) -- the quest tab tracks it, like in game
    bags[farmObj.id] = farmObj.need
    local again
    for _, o in ipairs(ns.BuildQuest().objectives) do if o.kind == "farm" and o.id == farmObj.id then again = o end end
    check(again and again.done, "farmed it: ticked " .. tostring(again and again.got) .. "/" .. tostring(again and again.need) .. " was " .. farmObj.need .. " id " .. farmObj.id)
    -- one material switched to buying (the rest still farmed), then one farmed with the global switch off
    bags[farmObj.id] = nil
    CraftifyCharDB.matMode = { [farmObj.id] = "buy" }; CraftifyCharDB.route = {}; ns.PricesChanged(); ns.Recalc()
    local srcOf = function(id) for _, it in ipairs(ns.plan.shopping) do if it.id == id then return it.source end end end
    check(srcOf(farmObj.id) ~= "farm", "switched to buying: " .. tostring(srcOf(farmObj.id)))
    CraftifyCharDB.farm = nil; CraftifyCharDB.matMode = { [farmObj.id] = "farm" }; CraftifyCharDB.route = {}; ns.PricesChanged(); ns.Recalc()
    check(srcOf(farmObj.id) == "farm" or srcOf(farmObj.id) == nil, "farm just this one with buying on: " .. tostring(srcOf(farmObj.id)))
    CraftifyCharDB.matMode = nil; CraftifyCharDB.farm = true; CraftifyCharDB.route = {}; ns.PricesChanged(); ns.Recalc()
    -- "Cheapest": the auction wins when its price is below the farming time's worth, farming wins otherwise
    local savedPrice = CraftifyDB.scanned[farmObj.id]
    CraftifyDB.farmTest = true
    CraftifyCharDB.farm = "auto"
    CraftifyDB.scanned[farmObj.id] = { 1, time() }; CraftifyCharDB.route = {}; ns.PricesChanged(); ns.Recalc()
    local cheapBuy = srcOf(farmObj.id)
    CraftifyDB.scanned[farmObj.id] = { 1000000, time() }; CraftifyCharDB.route = {}; ns.PricesChanged(); ns.Recalc()
    local dearFarm = srcOf(farmObj.id)
    check(cheapBuy ~= "farm" and (dearFarm == "farm" or dearFarm == nil), "Cheapest: 1c at the auction -> " .. tostring(cheapBuy) .. ", 100g -> " .. tostring(dearFarm))
    CraftifyDB.scanned[farmObj.id] = savedPrice; CraftifyDB.farmTest = nil
    CraftifyCharDB.farm = true; CraftifyCharDB.route = {}; ns.PricesChanged(); ns.Recalc()
    ns.Panel.tab = "quest"; ns.Panel:Show(); ns.Panel.Render(); check(ns.lastError == nil, "Quest tab in own-farm mode renders")
    CraftifyCharDB.farm = nil; CraftifyCharDB.route = {}; ns.PricesChanged(); ns.Recalc()
    do -- buying mode: mobs that drop a material you'd buy still get the bag and the tooltip line
        local bq = ns.BuildQuest(); ns.FarmNeedUpdate(bq)
        local ahDrop
        for _, o in ipairs(bq and bq.objectives or {}) do if o.kind == "ah" and not o.done and ns.FarmSources(o.id)[1] then ahDrop = o end end
        if ahDrop then
            check(next(ns.farmNeed) ~= nil, "buying mode: monsters that drop " .. tostring(ahDrop.id) .. " are marked")
        else print("  (buying mode: this route has no droppable auction material to check)") end
    end
    GetRealZoneText = saveZone
    for k in pairs(bags) do bags[k] = nil end
end
-- 53. in-between items you already hold aren't turned into raw material again (108 bolts in bags -> no Silk Cloth)
do
    for k in pairs(bags) do bags[k] = nil end
    GetProfessionInfo = function() return "Tailoring", 0, 154, 225, 0, 0, 197 end
    CraftifyCharDB.farm = nil; CraftifyCharDB.route = {}
    ns.plan = nil; ns.Select(197); ns.SetTarget(225)
    local made
    for _, it in ipairs(ns.Shopping({ ns.plan.steps[1] }, ns.plan.ctx)) do if it.source == "craft" then made = it end end
    if made then
        local r = ns.RECIPES[made.spell]
        local rawBefore = 0
        for _, it in ipairs(ns.Shopping({ ns.plan.steps[1] }, ns.plan.ctx)) do if it.id == r[10][1] then rawBefore = it.count end end
        bags[made.id] = made.count; ns.Recalc()
        local rawAfter = 0
        for _, it in ipairs(ns.Shopping({ ns.plan.steps[1] }, ns.plan.ctx)) do if it.id == r[10][1] then rawAfter = it.count end end
        check(rawBefore > 0 and rawAfter == 0, string.format("holding %d %s: raw %s needed %d -> %d", made.count, ns.ITEMS[made.id] and ns.ITEMS[made.id][1] or made.id, ns.ITEMS[r[10][1]] and ns.ITEMS[r[10][1]][1] or "", rawBefore, rawAfter))
    else
        check(true, "no in-between item at 154 in this data")
    end
    for k in pairs(bags) do bags[k] = nil end
end
-- 54. crafting time: the cast table's time, your own measured cast preferred; shown on the card and the quest
do
    check(ns.CastTime(3865) == 8 and ns.Duration(ns.CraftSeconds(3865, 27)) == "~4 min", "Bolt of Mageweave: 8 s, 27 crafts " .. ns.Duration(ns.CraftSeconds(3865, 27)))
    CraftifyDB.cast = { [3865] = 4 }
    check(ns.CastTime(3865) == 4, "your measured cast wins")
    CraftifyDB.cast = nil
    check(ns.Duration(30) == "~30 sec" and ns.Duration(3 * 3600 + 600) == "~3 h 10 min", "durations read well")
    ns.Panel.tab = "route"; ns.Panel:Show(); ns.Panel.Render(); check(ns.lastError == nil, "route renders with times")
end
-- 55c. a pattern only one vendor sells (Pattern: Raptor Hide Harness, Tunkk in Arathi Highlands) names him, never
--      "any trade supplies vendor" in your capital; thread still goes to the capital's trade supplies
do
    local g = ns.VendorGroups({ { id = 13287, source = "vendor", count = 1, price = 2500 } }, "H", "Orgrimmar", function() return 0 end)
    check(g[1] and g[1].npc == 2819 and g[1].zone == "Arathi Highlands", "a one-vendor pattern: that vendor (" .. tostring(g[1] and g[1].name) .. ", " .. tostring(g[1] and g[1].zone) .. ")")
    local t = ns.VendorGroups({ { id = 2321, source = "vendor", count = 5, price = 100 } }, "H", "Orgrimmar", function() return 0 end)
    check(t[1] and (t[1].npc == 0 or t[1].zone == "Orgrimmar"), "Fine Thread: a trade supplies vendor in your city")
end
-- 55d. a far recipe vendor costs the real way there and back; the same pattern on the auction for less than
--      vendor + trip is bought there (no trip), and a dearer one still sends you to the vendor
do
    local rt, far = ns.RoundTrip("Arathi Highlands", "H", "Orgrimmar"), ns.TRIP_FAR
    local function src(ah)
        local ctx = ns.MakeCtx({ faction = "H", here = "Orgrimmar", home = "Orgrimmar", now = time(), scanned = { [13287] = { ah, time() } } })
        return select(2, ctx.buy(13287))
    end
    check(rt > far and src(math.floor((2500 + rt) * 0.8)) == "ah" and src(5000) == "ah" and src(2500 + rt + 5000) == "vendor",
        "Pattern: Raptor Hide Harness: trip " .. rt .. " > flat " .. far .. "; auction under vendor + trip wins, far over it the vendor")
end
-- 55b. an English client's tooltip font has no Cyrillic: our RU lines get Craftify's font, the game's lines
--      keep theirs, and the font comes back when the tooltip clears
do
    local fonts, lines = {}, {}
    for i = 1, 3 do
        lines[i] = { GetFont = function(s) return fonts[s] or "tip_en.ttf", 12, "" end, SetFont = function(s, f, size) assert(type(size) == "number", "SetFont needs a size"); fonts[s] = f; return true end }
        _G["CraftifyTipTestTextLeft" .. i] = lines[i]
    end
    local tt = { GetName = function() return "CraftifyTipTest" end, NumLines = function() return 3 end }
    local saveLang, saveMiss = CraftifyDB.lang, ns.FontMissing
    CraftifyDB.lang = "ru"; ns.FontMissing = function(file) return file == "tip_en.ttf" and "Ж" or nil end
    ns.TipFont(tt, 2)
    local fixed = fonts[lines[2]] == ns.FONT.body and fonts[lines[3]] == ns.FONT.body and fonts[lines[1]] == nil
    ns.TipFontReset()
    check(fixed and fonts[lines[2]] == "tip_en.ttf", "RU lines in an English tooltip font: ours switch to a Cyrillic font, then back")
    do -- a monster's tooltip too (Farm.lua): its drop lines were boxes on an English client
        local n, saveNeed, saveNpc = 1, ns.farmNeed, ns.NpcID
        tt.NumLines = function() return n end
        tt.AddLine = function() n = n + 1 end
        ns.farmNeed, ns.NpcID = { [3] = { { item = 2589, chance = 38, left = 35, buy = true } } }, function() return 3 end
        ns.MonsterTipLines(tt, "mouseover")
        local mon = n == 3 and fonts[lines[2]] == ns.FONT.body and fonts[lines[3]] == ns.FONT.body
        ns.TipFontReset(); ns.farmNeed, ns.NpcID = saveNeed, saveNpc
        check(mon, "RU drop lines in a monster's tooltip get the Cyrillic font (" .. n .. " " .. tostring(fonts[lines[2]]) .. ")")
    end
    CraftifyDB.lang, ns.FontMissing = saveLang, saveMiss
    for i = 1, 3 do _G["CraftifyTipTestTextLeft" .. i] = nil end
end
-- 55. bag space: crafting a step that makes more than fits warns (card and quest); enough room = no warning
do
    C_Container = C_Container or {}
    local saveFree = C_Container.GetContainerNumFreeSlots
    C_Container.GetContainerNumFreeSlots = function() return 1, 0 end -- 5 bags x 1 = 5 free
    local st = ns.plan.steps[1]
    local need, free = ns.SpaceFor(st)
    local q = ns.BuildQuest()
    local sp
    for _, o in ipairs(q.objectives) do if o.kind == "space" then sp = o end end
    check(st.crafts > 5 and need and free == 5 and sp and ns.QuestText(sp):find("slots"), "no room: " .. tostring(sp and ns.QuestText(sp)))
    C_Container.GetContainerNumFreeSlots = function() return 30, 0 end
    check(ns.SpaceFor(st) == nil, "enough room: no warning")
    ns.Panel.tab = "route"; ns.Panel:Show(); ns.Panel.Render(); check(ns.lastError == nil, "card renders")
    C_Container.GetContainerNumFreeSlots = saveFree
    -- elixirs stack; an item the client hasn't cached yet still counts by its real stack (by-ID call), not 1 a slot
    local gi, gm = C_Item.GetItemInfo, C_Item.GetItemMaxStackSizeByID
    C_Item.GetItemInfo = function() return nil end
    C_Item.GetItemMaxStackSizeByID = function(id) return id == 8951 and 20 or nil end
    check(ns.SlotsFor(8951, 40) == 2 and ns.SlotsFor(990777, 3) == 3, "uncached elixir: 40 take 2 slots (stack 20); unknown item 1 a slot")
    C_Item.GetItemInfo, C_Item.GetItemMaxStackSizeByID = gi, gm
end
-- 56. Workshop: off by default; on = answers "who makes X" from your realm and side only, with your price; offers
--     from others are listed; anything from another realm/side or malformed is ignored
do
    local sent = {}
    C_ChatInfo = C_ChatInfo or {}
    C_ChatInfo.SendAddonMessage = function(prefix, msg, kind, target) sent[#sent + 1] = { prefix, msg, kind, target } end
    C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
    GetChannelName = function() return 5 end
    JoinTemporaryChannel = function() end
    GetNormalizedRealmName = function() return "TestRealm" end
    UnitName = function() return "Me" end
    UnitFactionGroup = function() return "Horde" end
    local spell, item
    for s, r in pairs(ns.RECIPES) do if r[1] == 197 and r[2] > 0 and ns.ITEMS[r[2]] then spell, item = s, r[2]; break end end
    CraftifyCharDB.known[spell] = true
    CraftifyCharDB.market = nil
    ns.MarketOnMessage("Q|" .. item .. "|TestRealm|H", "Buyer-TestRealm")
    check(#sent == 0, "off by default: nothing sent")
    ns.MarketSetEnabled(true)
    ns.MarketOnMessage("Q|" .. item .. "|TestRealm|H", "Buyer-TestRealm")
    local reply = sent[#sent]
    check(reply and reply[3] == "WHISPER" and reply[4] == "Buyer-TestRealm" and reply[2]:match("^O|" .. item .. "|%d+|%d+|%d+|TestRealm|H$"), "answers with your price: " .. tostring(reply and reply[2]))
    local n = #sent
    ns.MarketOnMessage("Q|" .. item .. "|OtherRealm|H", "Far-OtherRealm")
    ns.MarketOnMessage("Q|" .. item .. "|TestRealm|A", "Enemy-TestRealm")
    ns.MarketOnMessage("Q|notanumber|TestRealm|H", "Bad-TestRealm")
    check(#sent == n, "other realm, other side, malformed: ignored")
    ns.marketLastAsk = 0; ns.MarketAsk(item)
    ns.MarketOnMessage("O|" .. item .. "|25000|3000|165|TestRealm|H", "Crafter-TestRealm", "WHISPER")
    ns.MarketOnMessage("O|" .. item .. "|1|1|1|TestRealm|H", "Spoof-TestRealm", "CHANNEL")
    ns.MarketOnMessage("O|" .. (item + 7) .. "|1|1|1|TestRealm|H", "Unasked-TestRealm", "WHISPER")
    ns.MarketOnMessage("O|" .. item .. "|1|1|1|OtherRealm|H", "Far-OtherRealm")
    local offers = ns.marketOffers[item] or {}
    check(offers["Crafter-TestRealm"] and offers["Crafter-TestRealm"].own == 25000 and not offers["Far-OtherRealm"] and not offers["Spoof-TestRealm"] and not ns.marketOffers[item + 7], "offers: only whispered answers to what you asked, your realm")
    ns.marketLastAsk = 0
    check(ns.MarketAsk(item) and sent[#sent][3] == "CHANNEL" and sent[#sent][2]:find("^Q|"), "asking goes to the hidden channel")
    -- the server refuses the channel: pause it for an hour and ask the guild instead
    C_ChatInfo.SendAddonMessage = function(prefix, msg, kind, target) sent[#sent + 1] = { prefix, msg, kind, target }; return kind ~= "CHANNEL" end
    IsInGuild = function() return true end
    CraftifyDB.marketPause = nil
    ns.marketLastAsk = 0; ns.MarketAsk(item + 1)
    local viaGuild = sent[#sent]
    check(viaGuild[3] == "GUILD" and (CraftifyDB.marketPause or 0) > time(), "channel refused: guild instead, channel paused an hour")
    CraftifyDB.marketPause = nil
    _G.CraftifyWorkshopSearch:SetText("")
    local rel
    local oldSP = CraftifyWorkshop.SetPoint; CraftifyWorkshop.SetPoint = function(self, a, r, ...) rel = r; return oldSP(self, a, r, ...) end
    ns.Panel:Show(); ns.ShowWorkshop(); ns.MarketRender()
    CraftifyWorkshop.SetPoint = oldSP
    check(rel == ns.Panel, "workshop opens beside the panel, not on top of it")
    check(CraftifyWorkshop.help:IsShown() and CraftifyWorkshop.help:GetText():find("How it works"), "empty workshop explains how it works")
    _G.CraftifyWorkshopSearch:SetText(ns.ITEMS[item][1]:sub(1, 5)); ns.MarketRender()
    check(ns.lastError == nil, "workshop window renders")
    ns.ShowWorkshop(); ns.MarketSetEnabled(false); CraftifyCharDB.known[spell] = nil
end
-- 57. crafts of a finished step still in your bags: the quest says sell them, first when the bags are short
do
    for k in pairs(bags) do bags[k] = nil end
    GetProfessionInfo = function() return "Tailoring", 0, 178, 225, 0, 0, 197 end
    ns.plan = nil; CraftifyCharDB.route = {}; ns.Select(197); ns.SetTarget(225)
    local onRoute = {}
    for _, s in ipairs(ns.plan.steps) do onRoute[s.spell] = true end
    local old -- a known tailoring recipe that is no longer on the route
    for s, r in pairs(ns.RECIPES) do if r[1] == 197 and r[2] > 0 and not onRoute[s] and r[7] <= 178 and ns.ITEMS[r[2]] then old = s; break end end
    CraftifyCharDB.known[old] = true
    local product = ns.RECIPES[old][2]
    bags[product] = 12
    C_Container.GetContainerNumFreeSlots = function() return 0, 0 end -- full bags
    local q = ns.BuildQuest()
    -- sells are an optional section at
    -- the very bottom, never the current row; with full bags the section opens by itself
    local lastWork, firstSell, sell = 0, nil, nil
    for i, o in ipairs(q.objectives) do
        if o.kind == "sell" then firstSell = firstSell or i; if o.id == product then sell = o end
        elseif o.kind ~= "collect" and o.kind ~= "turnin" then lastWork = i end
    end
    check(sell and sell.need == 12 and firstSell and firstSell > lastWork and not sell.isNext and q.bagsShort,
        "full bags: the old crafts go to the sales section at the bottom, never the current row (" .. tostring(firstSell) .. " > " .. lastWork .. ")")
    ns.Panel.tab = "quest"; ns.Panel.sellOpen = nil; ns.Panel:Show(); ns.Panel.Render()
    local head, row
    for _, it in ipairs(ns.Panel.lastItems or {}) do
        if it.kind == "head" and tostring(it.text):find("sell leftovers", 1, true) then head = it end
        if it.kind == "qobj" and it.o.kind == "sell" then row = true end
    end
    check(head and head.onButton and row, "sales section: a folding head, open while the bags are full")
    -- the auction pays clearly more (after the cut): it says the auction, with what a vendor would give
    local savedP = CraftifyDB.scanned[product]
    CraftifyDB.scanned[product] = { 100000, time() }; ns.PricesChanged(); ns.Recalc()
    local s2
    for _, o in ipairs(ns.BuildQuest().objectives) do if o.kind == "sell" and o.id == product then s2 = o end end
    check(s2 and s2.where == "ah", "leftovers worth more at the auction: " .. tostring(s2 and ns.QuestText(s2)))
    CraftifyDB.scanned[product] = savedP; ns.PricesChanged()
    C_Container.GetContainerNumFreeSlots = function() return 30, 0 end
    bags[product] = nil; CraftifyCharDB.known[old] = nil
end
-- 58b. a player at Engineering 178: the current step's in-between craft: the quest's make row asks for the whole step with its
--      margin, and the Leveling card shows it as its own row with the same number (EN/RU/UA fit the row)
do
    for k in pairs(bags) do bags[k] = nil end
    GetProfessionInfo = function() return "Engineering", 0, 182, 225, 0, 0, 202 end
    CraftifyCharDB.farm = nil; ns.plan = nil; CraftifyCharDB.route = {}; ns.Select(202); ns.SetTarget(225)
    ns.questCache = nil
    local q = ns.BuildQuest()
    local m, cur
    for _, o in ipairs(q.objectives) do if o.kind == "make" and o.cur then m = o end end
    for _, s in ipairs(q.steps) do if s.to > 182 then cur = s; break end end
    local _, _, _, row = ns.PrepFor(cur)
    check(m and row and row.id == m.id and row.n == m.need and m.need > 5,
        string.format("make row %s and the card's row %s: the same full number", m and (ns.QuestText(m) .. " " .. m.need) or "-", row and ns.SubRowText(row) or "-"))
    local probe = CreateFrame("Frame"):CreateFontString()
    for _, lang in ipairs({ "en", "ru", "ua", "de", "fr", "es", "pt" }) do
        ns.SetLang(lang); probe:SetText(ns.Tr(ns.SubRowText({ id = row.id, n = row.n, pts = 12 })))
        check(probe:GetText():find(tostring(row.n), 1, true) and probe:GetStringWidth() <= 576 - 150, lang .. " card row fits: " .. probe:GetText())
    end
    ns.SetLang("en")
    local saveKnown = CraftifyCharDB.known -- the player knows the stage's recipes: one stage 182-225 (Solid Dynamite ... Large Seaforium)
    CraftifyCharDB.known = { [m.spell] = true, [3972] = true, [12586] = true, [3967] = true } -- the stage below; Large Seaforium too (its schematic's far vendor is a real trip now)
    for _, s in ipairs(ns.plan.steps) do CraftifyCharDB.known[s.spell] = true end
    ns.Recalc()
    -- the stage as recorded (the planner may now pick Goblin Land Mine over Seaforium at 216: a fee tie, far-trip pricing)
    local function st(spell, a, b) local n = 0; for x = a, b - 1 do n = n + 1 / ns.Chance(ns.RECIPES[spell], x) end
        return { spell = spell, from = a, to = b, crafts = n, mean = n, net = 0, unit = 0, learn = 0 } end
    ns.plan.steps = { st(12586, 182, 193), st(3967, 193, 200), st(3972, 200, 225) }
    ns.questCache = nil; q = ns.BuildQuest()
    for _, o in ipairs(q.objectives) do if o.kind == "make" and o.cur then m = o end end
    -- the stone (7912): the buy covers the whole stage once (both powder consumers), the make row only this step's powder;
    -- the powder row names every consumer; the 190 stone held is no surplus, ~156 beyond the route is
    local stageN, powderN, stone, uses = 0, 0, nil, nil
    for _, it in ipairs(ns.Shopping(q.steps, ns.plan.ctx)) do
        if it.id == 7912 then stageN = it.count end
        if it.id == m.id then powderN, uses = it.count, it.uses end
    end
    for _, o in ipairs(q.objectives) do if (o.kind == "ah" or o.kind == "vendor") and o.id == 7912 then stone = o end end
    check(stone and stone.need == stageN and powderN > m.need and #(uses or {}) >= 2 and #m.uses == #uses,
        string.format("stone buy %s = the whole stage %d; powder: make %d of the stage's %d, for %d consumers", stone and stone.need or "-", stageN, m.need, powderN, #(uses or {})))
    local txt = ns.QuestText(m)
    check(txt:find(ns.ITEMS[3972] and ns.ITEMS[3972][1] or "Large Seaforium", 1, true) or txt:find("Large Seaforium", 1, true), "the powder row names every consumer: " .. txt)
    check(m.useN and next(m.useN) ~= nil, "its tooltip lists the consumers with counts")
    local function surplusOf()
        ns.questCache = nil
        for _, o in ipairs(ns.BuildQuest().objectives) do if o.surplus and o.id == 7912 then return o end end
    end
    bags[7912] = 190
    local s1 = surplusOf()
    check(not s1, "a player's 190 stone: the stage's powder uses it, no surplus note")
    local routeN = 0
    for _, it in ipairs(ns.Shopping(ns.TrimSteps(ns.plan.steps, 182, ns.plan.ctx), ns.plan.ctx)) do if it.id == 7912 then routeN = math.max(routeN, it.count) end end
    routeN = math.max(routeN, stageN)
    bags[7912] = routeN + math.max(5, math.ceil(0.5 * routeN)) + routeN + 156 -- the route, its drift reserve, then clearly more
    local s2 = surplusOf()
    local buyAgain
    for _, o in ipairs(ns.BuildQuest().objectives) do if (o.kind == "ah" or o.kind == "vendor") and o.id == 7912 and not o.done then buyAgain = o end end
    local want = routeN + 156
    check(s2 and s2.need == want and ns.QuestText(s2):find("~" .. want, 1, true) and not buyAgain, "far beyond the route: one note in the sales section, no buy: " .. (s2 and ns.QuestText(s2) or "-"))
    -- a material nothing on the route uses any more: sell, with both prices
    bags[7912] = nil
    local unusedId
    local rids = {}
    for id in pairs(ns.reagentsOf[202] or {}) do rids[#rids + 1] = id end
    table.sort(rids) -- the same pick on every interpreter
    for _, id in ipairs(rids) do
        local onRoute = false
        for _, it in ipairs(ns.plan.shopping) do if it.id == id then onRoute = true end end
        for _, s in ipairs(ns.plan.steps) do local r = ns.RECIPES[s.spell]; for k = 1, #r[10], 2 do if r[10][k] == id then onRoute = true end end end
        if not onRoute and not unusedId and ns.ITEMS[id] and (ns.ITEMS[id][2] or 0) > 0 then unusedId = id end
    end
    bags[unusedId] = 7
    ns.questCache = nil
    local un
    for _, o in ipairs(ns.BuildQuest().objectives) do if o.unused and o.id == unusedId then un = o end end
    check(un and un.need == 7 and ns.QuestText(un):find("unused", 1, true) and ns.QuestText(un):find("(vendor)", 1, true), "unused leftover: optional sale with its price: " .. (un and ns.QuestText(un) or tostring(unusedId)))
    bags[unusedId] = nil
    for _, lang in ipairs({ "en", "ru", "ua", "de", "fr", "es", "pt" }) do
        ns.SetLang(lang); probe:SetText(ns.Tr(ns.QuestText(s2)))
        check(probe:GetStringWidth() <= 2 * (576 - 236), lang .. " surplus note fits 2 lines: " .. probe:GetText())
    end
    ns.SetLang("en")
    CraftifyCharDB.known = saveKnown; CraftifyCharDB.route = {}; ns.plan = nil
    for k in pairs(bags) do bags[k] = nil end
end
-- 58c. a player at Engineering 207: the luck margin is capped at max(2 crafts, 15%); a short step tops up instead
check(ns.WithMargin(20, 100) == 23 and ns.WithMargin(5, 4) == 7 and ns.WithMargin(4, 0) == 4 and ns.WithMargin(40, 400) == 46,
    "luck margin: 20 -> 23 (15%), 5 -> 7 (sd 1.3 < 2), no variance -> none, 40 -> 46")
-- 58. in-between items for later stages are made now too, from materials you already have (not bought for it)
do
    for k in pairs(bags) do bags[k] = nil end
    CraftifyCharDB.farm = nil
    local pick, stageCnt
    for _, line in ipairs({ 197, 165, 164, 202, 171, 333 }) do
        for _, sk in ipairs({ 30, 60, 100, 130, 160, 178, 200, 230, 260 }) do
            if not pick then
                local cap = sk < 75 and 75 or sk < 150 and 150 or sk < 225 and 225 or 300
                GetProfessionInfo = function() return "P", 0, sk, cap, 0, 0, line end
                ns.plan = nil; CraftifyCharDB.route = {}; ns.Select(line); ns.SetTarget(math.min(300, cap + 75))
                local q0 = ns.BuildQuest()
                stageCnt = {}
                for _, it in ipairs(q0 and ns.Shopping(q0.steps, ns.plan.ctx) or {}) do stageCnt[it.id] = it.count end
                for _, it in ipairs(ns.plan.shopping) do if it.source == "craft" and it.count > (stageCnt[it.id] or 0) and (stageCnt[it.id] or 0) > 0 then pick = it end end
            end
        end
    end
    if pick then
        local sr = ns.RECIPES[pick.spell]
        bags[sr[10][1]] = 5000 -- plenty of the raw material
        ns.Recalc()
        local m
        for _, o in ipairs(ns.BuildQuest().objectives) do if o.kind == "make" and o.id == pick.id then m = o end end
        -- the re-plan with the material in the bags is the reference (its luck margin moves the total a little)
        local q1, stage, tot = ns.BuildQuest(), 0, 0
        for _, it in ipairs(ns.Shopping(q1.steps, ns.plan.ctx)) do if it.id == pick.id then stage = it.count end end
        for _, it in ipairs(ns.plan.shopping) do if it.id == pick.id then tot = it.count end end
        if m and m.cur then -- the current step's makes ask for the whole step + luck margin at once, nothing ahead
            local cur
            for _, s in ipairs(q1.steps) do if s.to > ns.state.skill then cur = s; break end end
            local full = 0
            for _, it in ipairs(cur and ns.Shopping({ cur }, ns.plan.ctx) or {}) do if it.id == pick.id then full = it.count end end
            check(m.ahead == nil and full > 0 and m.need == full, string.format("current step's make: %s %d = the whole step with its margin (%d), nothing ahead", ns.ITEMS[pick.id] and ns.ITEMS[pick.id][1] or pick.id, m.need, full))
            local soon, n, uses, early = {}, 0, {}, nil -- a later step's in-between items wait for their step
            for _, s in ipairs(q1.steps) do if s.to > ns.state.skill and n < 2 then soon[s.spell], n = true, n + 1 end end
            local stageList = ns.Shopping(q1.steps, ns.plan.ctx)
            for _, it in ipairs(stageList) do uses[it.id] = it.uses end
            for _ = 1, 3 do for _, it in ipairs(stageList) do -- an in-between item of an in-between item comes with it
                for _, sp in ipairs(type(it.uses) == "table" and it.spell and it.uses or {}) do if soon[sp] then soon[it.spell] = true end end
            end end
            for _, o in ipairs(q1.objectives) do
                if o.kind == "make" and type(uses[o.id]) == "table" then
                    local any = false
                    for _, sp in ipairs(uses[o.id]) do if soon[sp] then any = true end end
                    if not any then early = o.id end
                end
            end
            check(not early, "no make row for a later step's in-between item: " .. tostring(early))
        else
            check(m and m.ahead == tot - stage, string.format("make ahead: %s, %s for later stages (%d - %d)", ns.ITEMS[pick.id] and ns.ITEMS[pick.id][1] or pick.id, tostring(m and m.ahead), tot, stage))
        end
        bags[sr[10][1]] = 0; ns.Recalc()
        m = nil
        for _, o in ipairs(ns.BuildQuest().objectives) do if o.kind == "make" and o.id == pick.id then m = o end end
        check(not (m and m.ahead), "no spare material: nothing made ahead")
    else
        check(true, "no in-between item shared by stages at 178 in this data")
    end
    for k in pairs(bags) do bags[k] = nil end
end
-- 64. Profit: fresh auction prices rank, old ones stay grey; vendor-safe ideas; the tab renders in EN and RU
do
    for k in pairs(bags) do bags[k] = nil end
    GetProfessionInfo = function() return "Tailoring", 0, 150, 225, 0, 0, 197 end
    CraftifyCharDB.farm = nil; ns.plan = nil; CraftifyCharDB.route = {}; ns.Select(197); ns.SetTarget(225)
    local ideas = ns.ProfitIdeas(197, 150)
    check(type(ideas) == "table", "profit ideas build: " .. #ideas)
    for _, p in ipairs(ideas) do
        assert(p.each > 0 and p.perHour > 0 and (p.mode == "ah" or p.mode == "vendor"), "an idea that doesn't pay: " .. tostring(p.spell))
        assert(not (p.mode == "ah" and p.stale and p.risk ~= "risky"), "an old auction price must be risky")
    end
    check(true, "every idea pays, old auction prices are risky")
    -- a known recipe whose product sells: a fresh check of a high price makes it an auction idea, an old check doesn't rank
    local spell, r
    for s, rr in pairs(ns.RECIPES) do
        local it = ns.ITEMS[rr[2]]
        if rr[1] == 197 and rr[4] <= 150 and (CraftifyCharDB.known[s] or rr[8] == "s") and it and (it[4] or 0) >= 10 and not select(3, ns.RecipeCost(rr, ns.Ctx())) then spell, r = s, rr; break end
    end
    if spell then
        local cost = ns.RecipeCost(r, ns.Ctx())
        local old = CraftifyDB.scanned[r[2]]
        CraftifyDB.scanned[r[2]] = { math.floor(cost * 3 / math.max(1, r[3] or 1)) + 100, time() - 60 }
        ns.PricesChanged()
        local found
        for _, p in ipairs(ns.ProfitIdeas(197, 150)) do if p.spell == spell then found = p end end
        check(found and found.mode == "ah" and not found.stale and found.perDay >= 1, "a fresh high price: an auction idea " .. tostring(found and found.mode))
        CraftifyDB.scanned[r[2]] = { CraftifyDB.scanned[r[2]][1], time() - 3 * 86400 }
        ns.PricesChanged()
        found = nil
        for _, p in ipairs(ns.ProfitIdeas(197, 150)) do if p.spell == spell then found = p end end
        check(not found or found.stale or found.mode == "vendor", "the same price 3 days old: not ranked as fresh")
        CraftifyDB.scanned[r[2]] = old
    else check(true, "no known tailoring product with sales in this data") end
    -- sorted: fresh before stale, known before learnable
    local seenStale, seenLearn = false, false
    for _, p in ipairs(ns.ProfitIdeas(197, 150)) do
        if p.stale then seenStale = true else assert(not seenStale, "a fresh idea after a stale one") end
        if not p.stale then if p.learn then seenLearn = true else assert(not seenLearn, "a known recipe after a learnable one") end end
    end
    check(true, "ideas sorted: fresh first, known before learnable")
    local P = ns.Panel
    P.overview, P.picked = false, true; P:Show()
    P.profitBtn:GetScript("OnClick")(P.profitBtn)
    check(P.tab == "profit" and ns.lastError == nil, "the coin button opens Profit " .. tostring(ns.lastError))
    ns.SetLang("ru"); P.Render(); check(ns.lastError == nil, "Profit renders in Russian " .. tostring(ns.lastError)); ns.SetLang("en")
    P.profitBtn:GetScript("OnClick")(P.profitBtn); check(P.tab == "quest", "the coin button again: back to the quest")
end
-- 63. quest guide: the "?" on the map, over the NPC's name plate, and the arrow with the distance
do
    local A = CraftifyArrow
    local rot
    A.arrow.SetRotation = function(_, r) rot = r end
    local pmap, px, py, pcont = 1424, 0.5, 0.5, 0
    C_Map.GetBestMapForUnit = function() return pmap end
    C_Map.GetPlayerMapPosition = function() return { x = px, y = py } end
    C_Map.GetWorldPosFromMapPos = function(map, v) return (map == 1424 and 0 or pcont), { x = -v.y * 3000, y = -v.x * 4500 } end -- north up, west +y
    GetPlayerFacing = function() return 0 end
    IsInInstance = function() return false end
    ns.mapTarget = { name = "Daryl Stack", map = 1424, x = 0.637, y = 0.208, zone = "Hillsbrad Foothills", why = "Learn Bolt of Runecloth", auto = true }
    ns.NavUpdate()
    local yards, turn = ns.NavTo(ns.mapTarget)
    check(A:IsShown() and math.abs(yards - 1071) < 2 and A.dist._text:find("1071"), "arrow: " .. tostring(A.dist._text))
    check(rot and rot < 0 and rot > -math.pi / 2, "the target is north-east: the arrow turns right " .. tostring(rot))
    GetPlayerFacing = function() return -math.pi / 2 end -- facing east: the target is ahead-left
    ns.NavUpdate(); check(rot > 0, "facing east: the arrow turns left " .. tostring(rot))
    check(A.name._text == "Daryl Stack" and A.why._text == "Learn Bolt of Runecloth", "arrow shows who and why")
    px, py = 0.637, 0.208; ns.NavUpdate(); check(A.dist._text:find("Here") and not A.arrow._shown, "next to them: 'talk to them'")
    pmap, pcont = 1416, 1; ns.NavUpdate(); check(A.dist._text:find("Hillsbrad") and not A.arrow._shown, "another continent: where to travel")
    pmap, pcont = 1424, 0; px, py = 0.5, 0.5
    IsInInstance = function() return true end; ns.NavUpdate(); check(not A:IsShown(), "no arrow in instances")
    IsInInstance = function() return false end
    CraftifyDB.nav = false; ns.NavUpdate(); check(not A:IsShown(), "the arrow can be switched off")
    CraftifyDB.nav = nil; ns.NavUpdate(); check(A:IsShown(), "and on")
    A:GetScript("OnClick")(A, "RightButton"); ns.NavUpdate(); check(not A:IsShown(), "right-click hides it")
    ns.AutoTarget({ name = "Daryl Stack", zone = "Hillsbrad Foothills", x = 63.7, y = 20.8 }, "Learn Bolt of Runecloth")
    ns.NavUpdate(); check(not A:IsShown(), "same NPC again: stays hidden")
    C_Map.GetBestMapForUnit = function() return nil end; ns.NavUpdate(); check(not A:IsShown(), "position unknown: no arrow")
    C_Map.GetBestMapForUnit = function() return pmap end
    -- the "?" over the name plate: only for that NPC
    local made, plate = {}, frame()
    plate.IsForbidden = function() return false end
    local saveCF = CreateFrame
    CreateFrame = function(...) local f = saveCF(...); made[#made + 1] = f; return f end
    C_NamePlate = { GetNamePlateForUnit = function() return plate end, GetNamePlates = function() return { plate } end }
    UnitIsPlayer = function() return false end
    UnitName = function() return "Daryl Stack" end
    ns.PlateMark("nameplate1"); check(made[1] == nil, "plate marks off (temporary): nothing made")
    ns.PLATE_MARKS = true
    ns.PlateMark("nameplate1")
    local mark = made[1]
    check(mark and mark._shown, "a ? over the NPC's name plate")
    UnitName = function() return "Someone" end; ns.PlateMark("nameplate1"); check(not mark._shown, "not over anyone else")
    CreateFrame = saveCF; ns.PLATE_MARKS = false
    -- the quest needs no NPC now: its own target goes, a target you clicked yourself stays
    ns.AutoTarget(nil); check(ns.mapTarget == nil, "crafting next: the quest's target goes away")
    ns.mapTarget = { name = "X", map = 1, x = 0.1, y = 0.1 }; ns.AutoTarget(nil); check(ns.mapTarget ~= nil, "your own map pin stays")
    -- map pin with the quest "?" and the why line
    if WorldMapFrame then
        ns.mapTarget.why = "Learn Bolt of Runecloth"
        WorldMapFrame:Show(); WorldMapFrame.GetMapID = function() return 1 end
        ns.lastError = nil; ns.FishMapRender(); check(ns.lastError == nil, "map draws the quest ? " .. tostring(ns.lastError))
        WorldMapFrame:Hide()
    end
    ns.mapTarget = nil
    -- friendly NPC name plates: the game's setting, only from the Settings switch
    ns.FriendlyPlates(true); check(cvars.nameplateShowFriendlyNPCs == "1" and ns.FriendlyPlates(), "Settings: friendly name plates on")
    ns.FriendlyPlates(false); check(cvars.nameplateShowFriendlyNPCs == "0" and not ns.FriendlyPlates(), "and off")
    -- the player's own switch (Shift+V) survives a fight; only a click combat blocked is applied after it
    CraftifyDB.npcPlates = true; cvars.nameplateShowFriendlyNPCs = "0"
    fire("PLAYER_REGEN_ENABLED")
    check(cvars.nameplateShowFriendlyNPCs == "0", "after combat the player's own plate setting is left alone")
    ns.platesPending = true; fire("PLAYER_REGEN_ENABLED")
    check(cvars.nameplateShowFriendlyNPCs == "1" and not ns.platesPending, "a click blocked by combat is applied once after it")
    ns.FriendlyPlates(false); CraftifyDB.npcPlates = nil
    for _, k in ipairs({ "Quest guide", "Travel to %s", "Here: talk to them", "%d yd", "Quest arrow", "? over the NPC (friendly name plates)" }) do
        ns.SetLang("ru"); local ru = ns.Tr(k); ns.SetLang("en"); assert(ru ~= k, "not translated: " .. k)
    end
    check(true, "quest guide texts translated")
    -- a pin you clicked yourself wins over the quest until the quest moves on
    ns.AutoTarget({ name = "Daryl Stack", zone = "Hillsbrad Foothills", x = 63.7, y = 20.8 }, "Learn")
    ns.mapTarget = { name = "My Vendor", map = 1, x = 0.2, y = 0.2 }
    ns.AutoTarget({ name = "Daryl Stack", zone = "Hillsbrad Foothills", x = 63.7, y = 20.8 }, "Learn")
    check(ns.mapTarget.name == "My Vendor", "your own pin isn't overwritten by a re-plan")
    ns.AutoTarget({ name = "Someone Else", zone = "Hillsbrad Foothills", x = 50, y = 50 }, "Buy")
    check(ns.mapTarget.name == "Someone Else", "the quest moves on: the new place is pinned")
    ns.mapTarget = nil; ns.AutoTarget(nil)
    -- the arrow comes back where you dragged it
    A.GetCenter = function() return 700, 500 end; UIParent.GetCenter = function() return 600, 400 end
    A:GetScript("OnDragStop")(A)
    check(CraftifyDB.navPos[1] == 100 and CraftifyDB.navPos[2] == 100, "arrow position saved from its centre")
    CraftifyDB.navPos = nil
    -- learning at one NPC: one tracker line, short rows under a header, coordinates in the text, "done" when learned
    local npc = { name = "Daryl Stack", zone = "Hillsbrad Foothills", x = 63.7, y = 20.8 }
    local q = { line = 197, objectives = {
        { kind = "rank", cap = 225, npc = npc, done = false }, { kind = "learn", spell = 3861, npc = npc, done = false },
        { kind = "craft", spell = 3861, need = 215, got = 205, done = false } } }
    local g = ns.LearnGroups(q)
    check(g[q.objectives[1]] and g[q.objectives[1]] == g[q.objectives[2]] and g[q.objectives[1]].list:find("Expert"), "two learns at one NPC are one group")
    check(ns.QuestText(q.objectives[2]):find("Hillsbrad Foothills 64, 21"), "where to find them, with coordinates: " .. ns.QuestText(q.objectives[2]))
    check(not ns.QuestText(q.objectives[2], true):find("Daryl"), "short row under the NPC header")
    runTimers() -- earlier re-plans' messages go to the old frame
    local msgs = {}
    UIErrorsFrame = { AddMessage = function(_, t) msgs[#msgs + 1] = t end }
    q.nextObj = q.objectives[1]
    ns.QuestFeedback(q)
    check(ns.mapTarget and ns.mapTarget.why:find("Expert"), "arrow 'why': what to learn there: " .. tostring(ns.mapTarget and ns.mapTarget.why))
    check(#msgs == 0, "a re-plan that drops other objectives isn't 'done': " .. tostring(msgs[1]))
    local removed = table.remove(q.objectives, 2); q.nextObj = q.objectives[1] -- dropped, not learned
    ns.QuestFeedback(q); check(#msgs == 0, "dropped but not learned: no 'done'")
    table.insert(q.objectives, 2, removed); ns.QuestFeedback(q)
    CraftifyCharDB.known[3861] = true; table.remove(q.objectives, 2) -- learned: it leaves the list
    ns.QuestFeedback(q); runTimers()
    check(msgs[1] and msgs[1]:find("done") and msgs[1]:find("Long Silken Cloak"), "a learned recipe shows 'done' on screen: " .. tostring(msgs[1]))
    CraftifyCharDB.known[3861] = nil
    ns.mapTarget = nil
end
-- 62. quest feel: one "next" objective; the next place gets the map pin by itself; a done objective shows on screen
do
    for k in pairs(bags) do bags[k] = nil end
    GetProfessionInfo = function() return "Tailoring", 0, 86, 150, 0, 0, 197 end
    CraftifyCharDB.farm = nil; ns.plan = nil; CraftifyCharDB.route = {}; ns.Select(197); ns.SetTarget(150)
    local q = ns.BuildQuest()
    local nexts = 0
    for _, o in ipairs(q.objectives) do if o.isNext then nexts = nexts + 1 end end
    check(nexts == 1 and q.nextObj and q.nextObj.isNext, "one next objective: " .. tostring(q.nextObj and ns.QuestText(q.nextObj)))
    runTimers() -- earlier re-plans' messages go to the old frame
    local msgs = {}
    UIErrorsFrame = { AddMessage = function(_, t) msgs[#msgs + 1] = t end }
    ns.mapTarget = nil
    ns.QuestFeedback(q)
    if q.nextObj.npc and q.nextObj.npc.x then check(ns.mapTarget and ns.mapTarget.name == q.nextObj.npc.name, "next place pinned by itself: " .. tostring(ns.mapTarget and ns.mapTarget.name)) end
    local buy
    for _, o in ipairs(q.objectives) do if (o.kind == "ah" or o.kind == "vendor") and not o.done then buy = o; break end end
    if buy then
        bags[buy.id] = buy.need; ns.questCache = nil
        ns.QuestFeedback(ns.BuildQuest()); runTimers()
        local hit = false
        for _, m in ipairs(msgs) do hit = hit or m:find("done") ~= nil end
        check(hit, "done objective shown on screen: " .. tostring(msgs[1]))
    end
    for k in pairs(bags) do bags[k] = nil end
end
-- 62b. quest progress like the game's: "Craft X: 57/62", "item: 3/5" in yellow, only when a counter goes up
do
    runTimers() -- earlier re-plans' messages go to the old frame
    local msgs = {}
    UIErrorsFrame = { AddMessage = function(_, t, r, g, b) msgs[#msgs + 1] = t; check(r == 1 and g == 0.82 and b == 0, "quest yellow") end }
    local function quest(skill, have)
        return { line = 202, objectives = { { kind = "vendor", id = 2589, need = 5, got = have, done = have >= 5 },
                                            { kind = "craft", spell = 3923, need = 62, got = skill, done = skill >= 62 } } }
    end
    ns.lastCast = 3923 -- he crafts the bomb
    ns.QuestFeedback({ line = 999, objectives = {} }) -- another quest before: the first compute of this one is silent
    ns.QuestFeedback(quest(56, 2)); runTimers()
    check(#msgs == 0, "no message on the first compute: " .. tostring(msgs[1]))
    ns.QuestFeedback(quest(57, 2)); ns.QuestFeedback(quest(57, 3)); runTimers()
    local craftMsg = string.format(ns.Tr("Craft %s: %d/%d"), "Rough Copper Bomb", 57, 62)
    check(#msgs == 2 and msgs[1] == craftMsg and msgs[2] == "Linen Cloth: 3/5", "skill 56->57 and buy 2->3: " .. table.concat(msgs, " | "))
    msgs = {}
    ns.QuestFeedback(quest(57, 1)); runTimers()
    check(#msgs == 0, "a counter going down is silent: " .. tostring(msgs[1]))
    ns.QuestFeedback(quest(57, 2)); ns.QuestFeedback(quest(57, 3)); ns.QuestFeedback(quest(57, 4)); runTimers()
    check(#msgs == 1 and msgs[1] == "Linen Cloth: 4/5", "a burst is one message, the last value: " .. table.concat(msgs, " | "))
    msgs = {}
    CraftifyDB.questMsgs = false
    ns.QuestFeedback(quest(58, 5)); runTimers()
    check(#msgs == 0, "toggle off: nothing on screen")
    CraftifyDB.questMsgs = nil
    ns.QuestFeedback(quest(62, 5)); runTimers()
    check(#msgs == 2 and msgs[1] == string.format(ns.Tr("Craft %s: %d/%d"), "Rough Copper Bomb", 62, 62) and msgs[2]:find(ns.Tr(" - done"), 1, true),
        "62/62 then done: " .. table.concat(msgs, " | "))
    ns.QuestFeedback({ line = 999, objectives = {} })
    -- crafting Silver Contact (to 112) with Shadow Goggles (to 125) and Flying Tiger Goggles (to 120) later on the list:
    -- the three craft rows share the skill counter, yet a skill-up speaks only for the recipe just cast
    local function three(skill)
        return { line = 202, objectives = { { kind = "craft", spell = 3973, need = 112, got = skill, done = false },
                                            { kind = "craft", spell = 3940, need = 125, got = skill, done = false },
                                            { kind = "craft", spell = 3934, need = 120, got = skill, done = false } } }
    end
    msgs = {}; ns.lastCast = 3973
    ns.QuestFeedback(three(101)); ns.QuestFeedback(three(102)); runTimers()
    check(#msgs == 1 and msgs[1]:find(ns.ITEMS[4404][1], 1, true), "three craft rows, one skill-up: one message for the cast recipe: " .. table.concat(msgs, " | "))
    ns.QuestFeedback({ line = 999, objectives = {} }); ns.lastCast = nil
end
-- 48c. a player, Engineering 62/150 in Orgrimmar: a committed Crude Scope step, bags full of bomb materials. Own stock first:
--      the bombs he can make take the points, the scope buys shrink, nothing they use is listed to sell; the commitment
--      runs out ~30 min after the last purchase
do
    for k in pairs(bags) do bags[k] = nil end
    GetProfessionInfo = function() return "Engineering", 0, 62, 150, 0, 0, 202 end
    local saveKnown = CraftifyCharDB.known
    CraftifyCharDB.known = { [3918] = true, [3919] = true, [3922] = true, [3923] = true, [3977] = true, [3924] = true }
    CraftifyCharDB.farm = nil; ns.plan = nil; CraftifyCharDB.route = {}; ns.Select(202); ns.SetTarget(150)
    local function commit() CraftifyCharDB.route[202].committed = { spells = { 3977 }, from = { 62 }, to = { 75 }, ["until"] = 75, t = time(), v = ns.COMMIT_V } end
    local function buys(q)
        local n = 0
        for _, o in ipairs(q.objectives) do if (o.id == 4361 or o.id == 774) and o.kind ~= "sell" then n = n + math.max(0, o.need - (o.got or 0)) end end
        return n
    end
    for _, tid in ipairs(ns.ToolItems(3923)) do bags[tid] = 1 end -- his Blacksmith Hammer
    commit(); ns.Recalc(); ns.questCache = nil -- his committed Crude Scope list without the stock: what it buys
    local emptyBuys = buys(ns.BuildQuest())
    CraftifyCharDB.route[202].committed = nil
    bags[4357], bags[2589], bags[4360], bags[2840], bags[4359] = 68, 128, 12, 60, 60 -- more bars and bolts than the later stages keep
    ns.Recalc(); ns.CommitRoute(); ns.Recalc(); ns.questCache = nil -- the plan with his stock, then a purchase commits it
    local q = ns.BuildQuest()
    check(ns.plan.steps[1].from == 62 and ns.plan.steps[1].spell == 3923, "own stock first: " .. ns.plan.steps[1].spell .. "@" .. ns.plan.steps[1].from)
    local firstOwn, firstBuy, sellPowder, lastErr, firstMake = nil, nil, false, 0, 999
    for i, o in ipairs(q.objectives) do
        if o.kind == "craft" and o.spell == 3923 and not firstOwn then firstOwn = i end
        if (o.id == 4361 or o.id == 774) and not firstBuy then firstBuy = i end
        if o.kind == "sell" and o.id == 4357 then sellPowder = true end
        if o.kind == "ah" or o.kind == "vendor" then lastErr = i elseif o.kind == "craft" then firstMake = math.min(firstMake, i) end
    end
    check(firstOwn and (not firstBuy or firstOwn < firstBuy or lastErr < firstMake), "the bomb craft from stock comes before the scope buys, or every buy is an errand before crafting: "
        .. tostring(firstOwn) .. " < " .. tostring(firstBuy) .. " (errands to " .. lastErr .. ", crafts from " .. firstMake .. ")")
    check(buys(q) < emptyBuys, "scope buys shrink with the stock: " .. buys(q) .. " < " .. emptyBuys)
    check(not sellPowder, "no 'sell Rough Blasting Powder' while the bombs use it")
    check(CraftifyCharDB.route[202].committed and (ns.CommitLeft() or 0) >= 75, "committed at least to the chapter's end: " .. tostring(ns.CommitLeft()))
    local P = ns.Panel
    P.tab = "quest"; P.overview = false; P.picked = true; P:Show(); P.Render()
    local line = false
    for _, r in ipairs(P.lastRows or {}) do local t = r.frame.text and r.frame.text:GetText(); if type(t) == "string" and t:find("Route fixed for this stage", 1, true) then line = true end end
    check(line, "the quest panel says the route is fixed for this stage")
    local saveNow = NOW
    NOW = NOW + 2 * 86400; ns.Recalc()
    check(CraftifyCharDB.route[202].committed and ns.CommitLeft(), "two days later: still committed")
    NOW = saveNow
    -- a real Recalculate button on that card; its click drops the commitment and plans again from the bags
    P.Render()
    local btn
    for _, r in ipairs(P.lastRows or {}) do local t = r.frame.text and r.frame.text:GetText(); if type(t) == "string" and t:find("Route fixed for this stage", 1, true) then btn = r.frame.right end end
    check(btn and btn:IsShown() and btn:GetText() == "Recalculate", "the fixed-route card has a Recalculate button")
    CraftifyCharDB.route[202].committed.mark = true
    if btn then btn._scripts.OnClick(btn) end
    check(not (CraftifyCharDB.route[202] and CraftifyCharDB.route[202].committed and CraftifyCharDB.route[202].committed.mark), "the button recalculates")
    CraftifyCharDB.known = saveKnown; CraftifyCharDB.route = {}; ns.plan = nil
    for k in pairs(bags) do bags[k] = nil end
end-- 48d. order like a quest log: the bomb step's rows stay on top, the Crude Scope step that unlocks
--      next is added below it (learn, buy, craft), not sorted over it by kind
do
    for k in pairs(bags) do bags[k] = nil end
    GetProfessionInfo = function() return "Engineering", 0, 60, 150, 0, 0, 202 end
    local saveKnown = CraftifyCharDB.known
    CraftifyCharDB.known = { [3918] = true, [3922] = true, [3923] = true }
    CraftifyCharDB.farm = nil; ns.plan = nil; CraftifyCharDB.route = {}; ns.Select(202); ns.SetTarget(150)
    CraftifyCharDB.route[202].committed = { spells = { 3923, 3977 }, from = { 56, 62 }, to = { 62, 75 }, ["until"] = 75, t = time(), v = ns.COMMIT_V }
    ns.Recalc(); ns.questCache = nil
    local q = ns.BuildQuest()
    local bomb, scope, firstCraft, lastErrand, list = 0, 0, 999, 0, {}
    for i, o in ipairs(q.objectives) do
        list[#list + 1] = o.kind .. ":" .. tostring(o.id or o.spell)
        if o.kind == "craft" and o.spell == 3923 then bomb = i end
        if o.kind == "craft" and o.spell == 3977 then scope = i end
        if o.kind == "craft" or o.kind == "make" then firstCraft = math.min(firstCraft, i)
        elseif o.kind ~= "sell" and o.kind ~= "turnin" and o.kind ~= "collect" and not o.topUp then lastErrand = i end
    end
    -- the whole stage's errands (the scope step's learn and buys too) come first, then crafting in route order
    check(ns.plan.steps[1].spell == 3923 and bomb > 0 and scope > bomb and lastErrand > 0 and lastErrand < firstCraft,
        "errands of every step before the first craft, bomb craft before scope craft: " .. table.concat(list, " "))
    -- 48d2. a player at Engineering 178: a later step's buy sits above the first craft on a fresh list; on a committed list
    --       a row that turns up mid-stage goes below the rows already shown
    local saveQ = CraftifyCharDB.quest
    CraftifyCharDB.quest = {}
    ns.questCache = nil
    local q1 = ns.BuildQuest(); ns.QuestTrack(q1)
    local laterBuy, firstC
    for i, o in ipairs(q1.objectives) do
        if (o.kind == "craft" or o.kind == "make") and not firstC then firstC = i end
        if (o.kind == "vendor" or o.kind == "ah") and o.st > 1 and not laterBuy then laterBuy = o end
    end
    check(laterBuy and firstC and laterBuy.norm < firstC, "fresh list: a later step's buy above the first craft row")
    ns.questCache = nil; ns.BuildQuest() -- the stage's record exists now: this list is the one remembered
    local rec = CraftifyCharDB.quest[202]
    local k = laterBuy and laterBuy.kind .. ":" .. tostring(laterBuy.id)
    for i = #(rec and rec.rows or {}), 1, -1 do local w = rec.rows[i]; if w[1] .. ":" .. tostring(w[2] or w[3]) == k then table.remove(rec.rows, i) end end -- as if it unlocked just now
    ns.questCache = nil
    local q2, pos, lastCraft = ns.BuildQuest(), nil, 0
    for i, o in ipairs(q2.objectives) do
        if o.kind .. ":" .. tostring(o.id or o.spell) == k then pos = i end
        if o.kind == "craft" then lastCraft = i end
    end
    check(rec and #rec.rows > 0 and pos and pos > lastCraft, "committed list: the row that turned up mid-stage goes below the crafts: " .. tostring(pos) .. " > " .. lastCraft)
    CraftifyCharDB.quest = saveQ
    CraftifyCharDB.known = saveKnown; CraftifyCharDB.route = {}; ns.plan = nil
end-- 48f. a player crafting bombs from stock 62 -> 66 -> 69: the rows keep their order, the bomb row stays (ticked at the end)
do
    for k in pairs(bags) do bags[k] = nil end
    local skill = 62
    GetProfessionInfo = function() return "Engineering", 0, skill, 150, 0, 0, 202 end
    local saveKnown, saveQ = CraftifyCharDB.known, CraftifyCharDB.quest
    CraftifyCharDB.known = { [3918] = true, [3919] = true, [3922] = true, [3923] = true, [3977] = true, [3924] = true }
    CraftifyCharDB.quest = {}
    for _, tid in ipairs(ns.ToolItems(3923)) do bags[tid] = 1 end
    bags[4357], bags[2589], bags[4360], bags[2840], bags[4359] = 68, 128, 12, 60, 60
    CraftifyCharDB.farm = nil; ns.plan = nil; CraftifyCharDB.route = {}; ns.Select(202); ns.SetTarget(150)
    local function rows()
        ns.state.skill = skill; ns.questCache = nil; ns.Recalc()
        local q = ns.BuildQuest(); ns.QuestTrack(q)
        local keys, bomb = {}, nil
        for _, o in ipairs(q.objectives) do
            if o.kind ~= "sell" then keys[#keys + 1] = o.kind .. ":" .. tostring(o.id or o.spell) end
            if o.kind == "craft" and o.spell == 3923 then bomb = o end
        end
        return keys, bomb
    end
    local function inOrder(a, b) -- every row of a is still in b, in the same order
        local pos = {}
        for i, k in ipairs(b) do pos[k] = pos[k] or i end
        local last = 0
        for _, k in ipairs(a) do if not pos[k] or pos[k] < last then return false, k end; last = pos[k] end
        return true
    end
    -- plans are frozen proposals now; "Recalculate" re-plans with the route on screen preferred (as the old
    -- second recompute did), then he bought something: the route is committed
    ns.state.skill = 62; ns.recalcWhy = "you asked"; ns.Recalc(); ns.CommitRoute()
    local k62, b62 = rows()
    check(b62 and not b62.done, "62: the bomb row from stock is there: " .. table.concat(k62, " "))
    skill = 66; bags[4357], bags[2589], bags[2840], bags[4359] = 58, 123, 55, 55
    local k66, b66 = rows()
    local ok1, miss1 = inOrder(k62, k66)
    check(ok1 and b66, "66: same rows, same order: " .. tostring(miss1) .. " | " .. table.concat(k66, " "))
    skill = 69; bags[4357], bags[2589], bags[2840], bags[4359] = 0, 118, 50, 50 -- the powder is gone: no more bombs
    local k69, b69 = rows()
    local ok2, miss2 = inOrder(k62, k69)
    -- the stock ran out mid-step: the committed bomb step goes on with a top-up, it isn't swapped away
    check(ok2 and b69 and not b69.done, "69: the bomb row stays, topped up; nothing jumped: " .. tostring(miss2) .. " | " .. table.concat(k69, " "))
    CraftifyCharDB.known, CraftifyCharDB.quest = saveKnown, saveQ; CraftifyCharDB.route = {}; ns.plan = nil
    for k in pairs(bags) do bags[k] = nil end
end-- 48g. Sovik sells Coarse Blasting Powder 3 at a time (limited supply): not planned from a vendor; crafted or bought at the
--      auction, and the merchant still points at his few
do
    for k in pairs(bags) do bags[k] = nil end
    GetProfessionInfo = function() return "Engineering", 0, 75, 150, 0, 0, 202 end
    CraftifyCharDB.farm = nil; ns.plan = nil; CraftifyCharDB.route = {}; ns.Select(202); ns.SetTarget(150)
    local src
    for _, it in ipairs(ns.plan.shopping) do if it.id == 4364 then src = it.source .. " x" .. it.count end end
    check(select(2, ns.plan.ctx.buy(4364)) ~= "vendor" and not (src and src:find("^vendor")), "Coarse Blasting Powder: not from a limited vendor: " .. tostring(src))
    CraftifyDB.collect = CraftifyDB.collect or {}; CraftifyDB.collect.vendors = CraftifyDB.collect.vendors or {}
    CraftifyDB.collect.vendors[999001] = { goods = { [990777] = { 50, 1, 3 } } }
    check(ns.LimitedVendor(990777) and not ns.LimitedVendor(2320), "a merchant's '(3)' marks the item as limited")
    CraftifyDB.collect.vendors[999001] = nil
    ns.plan = nil; CraftifyCharDB.route = {}
end-- 48h. a 0-75 summary said 16g: the stage counts its own items and fees only; an unrelated buy, a later stage's material
--      and a stale purse reading after a failed buy don't count; a small gap to the plan reads "about as planned"
do
    for k in pairs(bags) do bags[k] = nil end
    GetProfessionInfo = function() return "Engineering", 0, 1, 75, 0, 0, 202 end
    CraftifyCharDB.farm = nil; ns.plan = nil; CraftifyCharDB.route = {}; ns.Select(202); ns.SetTarget(150); ns.questCache = nil
    local saveQ, saveJ = CraftifyCharDB.quest, CraftifyCharDB.journey
    CraftifyCharDB.quest, CraftifyCharDB.journey = {}, {}
    local q = ns.BuildQuest(); ns.QuestTrack(q)
    local mine, later
    for _, o in ipairs(q.objectives) do if (o.kind == "ah" or o.kind == "vendor") and o.id > 0 then mine = mine or o.id end end
    for _, it in ipairs(ns.plan.shopping) do if it.id > 0 and not ns.InStage(it.id) then later = later or it.id end end
    ns.JourneySpend(202, "ah", 500, mine)
    ns.JourneySpend(202, "ah", 900000, 999999) -- a mount, a repair, another profession
    if later then ns.JourneySpend(202, "ah", 70000, later) end
    ns.JourneySpend(202, "trainer", 100)
    check(CraftifyCharDB.quest[202].spent == 600, "stage spend: its items and fees only: " .. tostring(CraftifyCharDB.quest[202].spent) .. " (later item " .. tostring(later) .. ")")
    local saveMoney = GetMoney
    GetMoney = function() return 100000 end
    ns.PendingBuy(mine, 5, 1700000, 202, time() - 3600) -- confirmed an hour ago, then failed
    ns.OnBought(); runTimers()
    check(CraftifyCharDB.quest[202].spent == 600, "a stale purse reading isn't a purchase: " .. tostring(CraftifyCharDB.quest[202].spent))
    -- a vendor buy is booked only when the gold left; a stack far over the stage's need counts its share only
    local need = ns.StageNeed(mine)
    ns.SpendConfirm(202, "vendor", 400, mine, need) ; runTimers() -- the purse didn't move: a failed buy
    check(CraftifyCharDB.quest[202].spent == 600, "a failed vendor buy books nothing")
    local purse = 100000
    GetMoney = function() return purse end
    ns.SpendConfirm(202, "vendor", 1000, mine, need * 10); ns.SpendConfirm(202, "trainer", 300); purse = purse - 1300; runTimers()
    check(CraftifyCharDB.quest[202].spent == 600 + 100 + 300, "10x the stage's need: 1/10 of it; two buys in one burst share the purse drop: " .. tostring(CraftifyCharDB.quest[202].spent))
    GetMoney = saveMoney
    local s = { from = 1, to = 75, spent = 3489 + 2000, estimate = 3489 }
    check(ns.Tr("About as planned.") and ns.QuestSummaryText and ns.QuestSummaryText(s):find(ns.Tr("About as planned."), 1, true) or not ns.QuestSummaryText, "20s over a 35s plan: about as planned")
    CraftifyCharDB.quest, CraftifyCharDB.journey = saveQ, saveJ; ns.plan = nil; CraftifyCharDB.route = {}
end-- 48i. "To Auctionator": with the auction open it goes straight to Auctionator's Shopping tab and searches our list;
--      otherwise a hint says where the list is, the first 3 times
do
    local saveA, saveAH, saveHints = Auctionator, AuctionHouseFrame, CraftifyDB.aucHints
    local clicked, fired = false, nil
    local bus = { RegisterSource = function(self) return self end, UnregisterSource = function(self) return self end,
                  Fire = function(self, _, ev, list) fired = { ev, list }; return self end }
    Auctionator = { Shopping = { ListManager = { GetByName = function(_, n) return { name = n } end }, Tab = { Events = { ListSearchRequested = "LSR" } } }, EventBus = bus }
    AuctionatorTabs_Shopping = { Click = function() clicked = true end }
    AuctionHouseFrame = frame(); AuctionHouseFrame:Show()
    check(ns.OpenAuctionatorList("Craftify Engineering") and clicked and fired and fired[1] == "LSR" and fired[2].name == "Craftify Engineering", "AH open: Auctionator's Shopping tab, our list searching")
    AuctionHouseFrame:Hide()
    check(not ns.OpenAuctionatorList("Craftify Engineering"), "AH closed: no tab switch")
    CraftifyDB.aucHints = 0
    local shown = 0
    for _ = 1, 4 do if ns.AuctionatorHint("Craftify Engineering") then shown = shown + 1 end end
    check(shown == 3, "the where-to-find-it hint: the first 3 times only (" .. shown .. ")")
    Auctionator, AuctionHouseFrame, AuctionatorTabs_Shopping, CraftifyDB.aucHints = saveA, saveAH, nil, saveHints
end-- 48j. a player in Orgrimmar, Engineering 75: "Copper Modulator x29 from Ruppo Zipcoil, The Hinterlands" - a far vendor carries
--      its trip: craft it (or the auction) instead; a vendor in your own city costs nothing extra
do
    for k in pairs(bags) do bags[k] = nil end
    GetProfessionInfo = function() return "Engineering", 0, 75, 150, 0, 0, 202 end
    local saveZone = GetRealZoneText
    GetRealZoneText = function() return "Orgrimmar" end
    CraftifyCharDB.farm = nil; ns.plan = nil; CraftifyCharDB.route = {}; ns.Select(202); ns.SetTarget(150)
    check(ns.VendorTrip(4363, "H", "Orgrimmar") >= ns.TRIP_COPPER, "Copper Modulator: no vendor in Orgrimmar, a trip: " .. ns.VendorTrip(4363, "H", "Orgrimmar"))
    check(ns.VendorTrip(2320, "H", "Orgrimmar") == 0, "Coarse Thread: a vendor right here, no trip")
    local user -- a recipe that takes Copper Modulators
    for s, r in pairs(ns.RECIPES) do for k = 1, #(r[10] or {}), 2 do if r[10][k] == 4363 then user = user or r end end end
    local function partSrc(ctx) local _, parts = ns.RecipeCost(user, ctx); for _, pt in ipairs(parts or {}) do if pt.id == 4363 or pt[1] == 4363 then return pt.source or pt[4] end end end
    local function mk(here) return ns.MakeCtx({ faction = "H", now = time(), here = here, known = { [3926] = true } }) end
    local far = ns.TRIP_FAR; ns.TRIP_FAR = 0
    local before = partSrc(mk("Orgrimmar")) -- without the trip: the Hinterlands line
    ns.TRIP_FAR = far
    local after = partSrc(mk("Orgrimmar"))
    check(before ~= "vendor" and after ~= "vendor", "Copper Modulator (vendors hold 1-2): crafted or from the auction, even with no trip cost: " .. tostring(before) .. " -> " .. tostring(after))
    GetRealZoneText = saveZone; ns.plan = nil; CraftifyCharDB.route = {}
end-- 48k. first run, no saved language: the client's locale if we have it, else English (esMX/deDE/ptBR now have their own)
do
    local saveLang, saveGL = CraftifyDB.lang, GetLocale
    CraftifyDB.lang = nil
    local got = {}
    for _, loc in ipairs({ "esMX", "deDE", "ptBR", "ruRU", "ukUA", "enUS" }) do GetLocale = function() return loc end; got[#got + 1] = loc .. "=" .. ns.Lang() end
    check(table.concat(got, " ") == "esMX=es deDE=de ptBR=pt ruRU=ru ukUA=ua enUS=en", "UI language by client: " .. table.concat(got, " "))
    CraftifyDB.lang, GetLocale = saveLang, saveGL
end-- 48e. travel: the capital you stand in is the base; a recipe taught only in another city costs a round trip
--      (TRIP_COPPER); a pricier one taught here wins while the gap is under a trip; with no alternative the route goes there
do
    local saveR, saveTe = ns.RECIPES, ns.TEACHES
    local saveTr = ns.TRAINERS[9999]
    local function plan(feeA, onlyB)
        local R = { [990002] = { 9999, 990012, 1, 1, 50, 75, 100, "t", 1000, { 2320, 1 } } }
        if not onlyB then R[990001] = { 9999, 990011, 1, 1, 50, 75, 100, "t", feeA, { 2320, 1 } } end
        ns.RECIPES = R
        ns.TEACHES = setmetatable({ [990001] = { 990101 }, [990002] = { 990102 } }, { __index = saveTe })
        ns.TRAINERS[9999] = { { "Here Trainer", 300, "Undercity", 50, 50, "H", 990101 }, { "Far Trainer", 300, "Thunder Bluff", 50, 50, "H", 990102 } }
        local ok, steps = pcall(ns.LevelPlan, 9999, 1, 20, ns.MakeCtx({ faction = "H", now = time(), here = "Undercity" }))
        ns.RECIPES, ns.TEACHES, ns.TRAINERS[9999] = saveR, saveTe, saveTr
        assert(ok, tostring(steps))
        return steps[1] and steps[1].spell
    end
    check(plan(1000 + 6000) == 990001, "in Undercity: the recipe taught here wins at +60s (a trip costs more)")
    check(plan(1000 + 15000) == 990002, "+1g 50s here: the trip to Thunder Bluff is cheaper")
    check(plan(nil, true) == 990002, "no recipe here at all: the route still goes to the other city")
end-- 61. "use what you have": a known recipe your spare stock can craft now is crafted first, or shows as a hint
do
    for k in pairs(bags) do bags[k] = nil end
    GetProfessionInfo = function() return "Tailoring", 0, 60, 75, 0, 0, 197 end
    CraftifyCharDB.farm = nil; ns.plan = nil; CraftifyCharDB.route = {}; ns.Select(197); ns.SetTarget(75)
    local onRoute = {}
    for _, s in ipairs(ns.plan.steps) do onRoute[s.spell] = true end
    local pick
    for s, r in pairs(ns.RECIPES) do
        if r[1] == 197 and not onRoute[s] and ns.Chance(r, 60) > 0.5 and r[10] and #r[10] > 0 then pick = s; break end
    end
    local saveKnown = CraftifyCharDB.known[pick]
    CraftifyCharDB.known[pick] = true
    local r = ns.RECIPES[pick]
    for k = 1, #r[10], 2 do bags[r[10][k]] = r[10][k + 1] * 10 end
    local function sig() local o = {}; for _, s in ipairs(ns.plan.steps) do o[#o + 1] = s.spell .. "@" .. s.to end; return table.concat(o, " ") end
    local before = sig()
    ns.Recalc()
    check(sig() == before, "a learned recipe and new bags don't reshape the frozen plan")
    ns.recalcWhy = "you asked"; ns.Recalc(); ns.questCache = nil -- Recalculate: a breakpoint, own stock first
    local q = ns.BuildQuest()
    local hit = false
    for _, u in ipairs(q.useStock) do if u.spell == pick and u.crafts >= 10 then hit = true end end
    hit = hit or (ns.plan.steps[1].spell == pick and ns.plan.steps[1].from == 60) -- or the route crafts it first
    check(hit, "use what you have: " .. (q.useStock[1] and (q.useStock[1].spell .. " x" .. q.useStock[1].crafts .. " ~" .. q.useStock[1].points) or "none"))
    CraftifyCharDB.known[pick] = saveKnown
    for k in pairs(bags) do bags[k] = nil end
end
-- 59b. a player at Enchanting 76: no "craft a Runed Silver Rod" while its recipe is learnable only at 100 (the stage ends first)
do
    for k in pairs(bags) do bags[k] = nil end
    UnitLevel = function() return 60 end
    local saveKnown = CraftifyCharDB.known
    for _, sk in ipairs({ 60, 76, 90 }) do
        CraftifyCharDB.known = {}
        GetProfessionInfo = function() return "Enchanting", 0, sk, 150, 0, 0, 333 end
        CraftifyCharDB.farm = nil; ns.plan = nil; CraftifyCharDB.route = {}; ns.Select(333); ns.SetTarget(150)
        local q = ns.BuildQuest()
        for _, o in ipairs(q and q.objectives or {}) do
            assert(not (o.kind == "getpattern" and o.at and #q.steps > 1), "at " .. sk .. ": asks for " .. tostring(o.spell) .. " learnable only at " .. tostring(o.at) .. " (stage " .. q.from .. "-" .. q.to .. ")")
        end
        io.write("   [76] skill " .. sk .. ": stage " .. (q and (q.from .. "-" .. q.to .. " stop " .. tostring(q.stopWhy) .. " " .. tostring(q.stopSpell)) or "none") .. string.char(10))
    end
    -- the route: a Lesser Protection step (needs the Silver Rod, learned at 100) inside the stage from 76
    CraftifyCharDB.known = { [13464] = true }
    GetProfessionInfo = function() return "Enchanting", 0, 76, 150, 0, 0, 333 end
    ns.plan = nil; CraftifyCharDB.route = {}; ns.Select(333); ns.SetTarget(150)
    local first = ns.plan.steps[1]
    ns.plan.steps = { first, { spell = 13464, from = first.to, to = first.to + 15, crafts = 20, mean = 18, unit = 1000, net = 1000, learn = 0, cost = 20000, spend = 20000, toolCost = 5000, tools = { { id = 6339, price = 5000, make = 7795 } } } }
    ns.questCache = nil
    local q = ns.BuildQuest()
    check(q and q.to == first.to and q.stopWhy == "learn" and q.stopSpell == 7795 and ns.plan.ctx.buy(6339) == nil,
        "Silver Rod step: the stage ends at " .. tostring(q and q.to) .. ", next: learn " .. tostring(q and q.stopSpell) .. " (Runed Silver Rod)")
    CraftifyCharDB.known = saveKnown
    check(true, "no tool asked for before its recipe can be learned")
end
-- 60. "hand in the chapter" only on the chapter's last stage (not while a stage ends below the cap)
do
    for k in pairs(bags) do bags[k] = nil end
    UnitLevel = function() return 60 end
    local found = { early = nil, last = nil }
    for _, sk in ipairs({ 155, 165, 175, 185, 195, 205, 215, 220 }) do
        GetProfessionInfo = function() return "Tailoring", 0, sk, 225, 0, 0, 197 end
        CraftifyCharDB.farm = nil; ns.plan = nil; CraftifyCharDB.route = {}; ns.Select(197); ns.SetTarget(300)
        local q = ns.BuildQuest()
        local turn = false
        local ahead = false -- the next rank learned inside the quest: no hand-in at the cap, the quest goes on
        for _, o in ipairs(q and q.objectives or {}) do if o.kind == "turnin" then turn = true end; if o.kind == "rank" and o.cap > 225 then ahead = true end end
        if q and q.to < 225 then assert(not turn, "hand-in shown at " .. sk .. " though the stage ends at " .. q.to); found.early = found.early or sk end
        if q and q.to >= 225 then found.last = found.last or ((turn or ahead) and sk) end
    end
    do -- one chapter at a time: with Artisan learnable at 215, the quest still stops at 225
        GetProfessionInfo = function() return "Tailoring", 0, 215, 225, 0, 0, 197 end
        CraftifyCharDB.farm = nil; ns.plan = nil; CraftifyCharDB.route = {}; ns.Select(197); ns.SetTarget(300)
        local q = ns.BuildQuest()
        check(q and q.to == 225 and q.stopWhy == "chapter", "shopping stops at the chapter's end: quest 215-" .. tostring(q and q.to) .. " (" .. tostring(q and q.stopWhy) .. ")")
    end
    check(found.early and found.last, "hand-in only on the last stage (early stage at " .. tostring(found.early) .. ", last at " .. tostring(found.last) .. ")")
end
-- 59. the stages after this one: in order, each with what it teaches (rank at the cap) and what it needs
do
    for k in pairs(bags) do bags[k] = nil end
    UnitLevel = function() return 60 end
    GetProfessionInfo = function() return "Tailoring", 0, 86, 150, 0, 0, 197 end
    CraftifyCharDB.farm = nil; ns.plan = nil; CraftifyCharDB.route = {}; ns.Select(197); ns.SetTarget(300)
    local q = ns.BuildQuest()
    local f = q.future
    local ok, prev, rankSeen, txt = #f > 0, q.to, false, {}
    for _, st in ipairs(f) do
        if st.from < prev then ok = false end
        prev = st.to
        if st.rankCap then rankSeen = true end
        txt[#txt + 1] = st.from .. "-" .. st.to .. (st.rankCap and (" rank " .. st.rankCap) or "") .. " learn " .. #st.learn .. " mats " .. #st.mats
    end
    check(ok and #f <= 4 and #f[1].mats > 0, "next stages: " .. table.concat(txt, " | "))
    ns.Panel.tab = "quest"; ns.Panel:Show(); ns.Panel.Render(); check(ns.lastError == nil, "quest tab with the next stages renders " .. tostring(ns.lastError))
end
-- 48. same prices: the whole route is kept; new prices: only the recipe you craft (and ones you hold materials for)
do
    for k in pairs(bags) do bags[k] = nil end
    ns.Recalc()
    local spells = {}
    for _, s in ipairs(ns.plan.steps) do spells[#spells + 1] = s.spell end
    if #spells >= 2 then
        ns.Recalc()
        check(ns.plan.ctx.prefer and ns.plan.ctx.prefer[spells[2]], "same prices: later steps are kept")
        local mat = ns.RECIPES[spells[2]][10][1] -- a new price for a material of the route
        local old = CraftifyDB.scanned[mat]
        CraftifyDB.scanned[mat] = { old and old[1] or 100, time() + 100 }
        ns.Recalc()
        check(ns.plan.ctx.prefer[spells[2]], "a single search is no new price version: later steps still kept")
        ns.PricesChanged(); ns.Recalc() -- a finished price check: priceV moves
        check(ns.plan.ctx.prefer[spells[1]] and not ns.plan.ctx.prefer[spells[2]], "new prices: later steps re-planned, the current one kept")
        CraftifyDB.scanned[mat] = old
    end
end
-- 48b. committed route: sent to Auctionator, then the purchase moves the prices - the recipes stay
--      up to the stage end; the commitment ends there
do
    for k in pairs(bags) do bags[k] = nil end
    local P = ns.Panel
    GetProfessionInfo = function() return "Engineering", 0, 1, 75, 0, 0, 202 end
    CraftifyCharDB.farm = nil; ns.plan = nil; CraftifyCharDB.route = {}; ns.Select(202); ns.SetTarget(150)
    P.shopScope = "next"; ns.questCache = nil
    Auctionator = { API = { v1 = { ConvertToSearchString = function(_, t) return t.searchString end, CreateShoppingList = function() end } } }
    SlashCmdList.CRAFTIFY("auctionator")
    Auctionator = nil
    local saved = CraftifyCharDB.route[202]
    local c = saved and saved.committed
    check(c and c["until"] > 1 and c["until"] <= 150 and #c.spells > 0, "Auctionator send commits the route up to " .. tostring(c and c["until"]))
    local function stageSpells()
        local out = {}
        for _, st in ipairs(ns.plan.steps) do if st.from < c["until"] then out[#out + 1] = st.spell .. "@" .. st.from end end
        return table.concat(out, " ")
    end
    local before = stageSpells()
    -- the purchase took the cheap lots: the committed recipes' materials get dear, one at a time, until the free planner moves
    local olds, flipped, mats = {}, false, {}
    for _, spell in ipairs(c.spells) do local r = ns.RECIPES[spell]; for k = 1, #r[10], 2 do mats[#mats + 1] = r[10][k] end end
    local function copy(t) local o = {}; for k, v in pairs(t) do o[k] = type(v) == "table" and copy(v) or v end; return o end
    local keep = copy(saved)
    for _, id in ipairs(mats) do
        if olds[id] == nil then olds[id] = CraftifyDB.scanned[id] or false end
        CraftifyDB.scanned[id] = { 5000000, time() + 100 }
        ns.PricesChanged()
        CraftifyCharDB.route[202] = copy(keep); CraftifyCharDB.route[202].committed = nil -- the free planner, for comparison
        CraftifyCharDB.route[202].proposal = nil -- (no frozen proposal either: the hysteresis would hold it until a second price check)
        ns.Recalc()
        if stageSpells() ~= before then flipped = stageSpells(); break end
    end
    check(flipped, "without the commitment the new prices change this stage: " .. before .. " -> " .. tostring(flipped))
    CraftifyCharDB.route[202] = copy(keep); ns.Recalc()
    check(stageSpells() == before and CraftifyCharDB.route[202].committed, "committed: same recipes at the new prices: " .. stageSpells())
    bags[mats[1]] = 1; ns.Recalc() -- owned items tick off, the recipes stay
    check(stageSpells() == before, "committed: a bought material changes counts, not recipes")
    bags[mats[1]] = nil
    ns.state.skill = c["until"]; ns.questCache = nil; ns.Recalc()
    check(not CraftifyCharDB.route[202].committed, "skill reached " .. c["until"] .. ": the commitment ends")
    for id, v in pairs(olds) do CraftifyDB.scanned[id] = v or nil end
    ns.PricesChanged(); CraftifyCharDB.route = {}; ns.plan = nil
    -- whole route with this stage bought: rows split this stage from later stages, a hint says the stage is done
    ns.state.skill = 1; ns.Select(202); ns.SetTarget(150); ns.questCache = nil
    local q = ns.BuildQuest()
    for _, it in ipairs(ns.Shopping(q.steps, ns.plan.ctx)) do if it.source ~= "craft" then bags[it.id] = it.count end end
    ns.Recalc(); ns.questCache = nil
    P.tab = "shop"; P.shopScope = "all"; P.overview = false; P.picked = true; P:Show(); P.Render()
    local hint, split = false, nil
    for _, r in ipairs(P.lastRows or {}) do
        for _, v in pairs(r.frame) do
            if type(v) == "table" and v._kind == "fs" and type(v._text) == "string" then
                if v._text:find("Everything for this stage is bought") then hint = true end
                if r.kind == "shop" and v._text:find("stage: done  · later: %d") then split = split or v._text end
            end
        end
    end
    -- clean data: stage 1-57 is Rough Stone only and the bought stage covers the route's stone, so no row mixes "stage: done"
    -- with "later"; the later stages' rows still say "later: N"
    local laterRow
    for _, r in ipairs(P.lastRows or {}) do
        for _, v in pairs(r.frame) do if r.kind == "shop" and type(v) == "table" and v._kind == "fs" and type(v._text) == "string" and v._text:find("· later: %d") then laterRow = laterRow or v._text end end
    end
    check(hint and (split or laterRow) and ns.lastError == nil, "whole route, stage bought: hint + rows split stage / later: " .. tostring(split or laterRow))
    for k in pairs(bags) do bags[k] = nil end
    P.shopScope = "next"; P.picked = nil
end
-- text fit in every language: dump what each tab shows, fit_cp.py
-- measures it with the addon's own fonts
CP_FIT_OUT = CP_FIT_OUT or (os and os.getenv and os.getenv("CP_FIT_OUT"))
if CP_FIT_OUT then
    local out, seen = io.open(CP_FIT_OUT, "w"), {}
    local function dump(lang, where)
        for _, f in ipairs(FITS) do
            local t = rawget(f, "_text")
            if type(t) == "string" and t ~= "" and rawget(f, "_fw") and rawget(f, "_font") then
                local key = lang .. t .. f._fw
                if not seen[key] then
                    seen[key] = true
                    out:write(table.concat({ lang, where, f._font:match("([^\\]+)$") or f._font, rawget(f, "_size") or 13, f._fw, rawget(f, "_wrap") == false and 1 or 0, rawget(f, "_maxl") or 0,
                        (t:gsub("\n", "\\n")) }, "\t"), "\n")
                end
            end
        end
    end
    for _, lang in ipairs({ "en", "ru", "ua", "de", "fr", "es", "pt" }) do
        ns.SetLang(lang)
        local P = ns.Panel; P:Show(); ns.Select(197)
        for _, tab in ipairs({ "quest", "route", "shop", "writs", "rep", "rare", "costs", "profit" }) do
            P.tab = tab; P.offset = 0; P.overview = false; pcall(P.Render); dump(lang, tab)
        end
        P.overview = true; pcall(P.Render); runTimers(); dump(lang, "all"); P.overview = false
        do -- whole route with this stage bought: the stage / later split and its hint
            for _ = 1, 2 do -- twice: holding the stage's materials can move the stage itself
                ns.questCache = nil
                local q = ns.BuildQuest()
                for _, it in ipairs(q and q.steps and q.steps[1] and ns.Shopping(q.steps, ns.plan.ctx) or {}) do if it.source ~= "craft" then bags[it.id] = math.max(bags[it.id] or 0, it.count) end end
                ns.Recalc()
            end
            ns.questCache = nil; P.shopScope = "all"; P.tab = "shop"; P.offset = 0; P.picked = true; pcall(P.Render); dump(lang, "shop-all"); P.picked = nil
            for k in pairs(bags) do bags[k] = nil end
            P.shopScope = "next"; ns.Recalc()
        end
        do -- Enchanting with disenchanting on the route (skill 5)
            local gp = GetProfessionInfo
            GetProfessionInfo = function() return "Enchanting", 0, 5, 75, 0, 0, 333 end
            ns.Select(333); ns.state.skill, ns.state.max = 5, 75; ns.questCache = nil
            for _, tab in ipairs({ "quest", "route", "shop" }) do P.tab = tab; P.offset = 0; pcall(P.Render); dump(lang, "ench-" .. tab) end
            GetProfessionInfo = gp; ns.Select(197)
        end
        do -- Alchemy 300/300: the mastered Quest tab, Leveling's pointer, the tracker with a transmute timer
            local gp, kn, cd, tr = GetProfessionInfo, CraftifyCharDB.known, CraftifyDB.cooldowns, CraftifyCharDB.track
            GetProfessionInfo = function() return "Alchemy", 0, 300, 300, 0, 0, 171 end
            ns.Select(171); ns.SetTarget(300); ns.state.skill, ns.state.max = 300, 300; ns.questCache = nil
            CraftifyCharDB.known = {}
            for _, tab in ipairs({ "quest", "route" }) do P.tab = tab; P.offset = 0; pcall(P.Render); dump(lang, "mast-" .. tab) end
            CraftifyCharDB.known = { [17187] = true }; CraftifyCharDB.track = true
            CraftifyDB.cooldowns = { [(UnitName and UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")] = { name = "Main", [17187] = { t = time() + 100000 } } }
            P.tab = "quest"; pcall(P.Render); dump(lang, "mast-quest"); pcall(ns.TrackerUpdate); dump(lang, "mast-tracker")
            GetProfessionInfo, CraftifyCharDB.known, CraftifyDB.cooldowns, CraftifyCharDB.track = gp, kn, cd, tr; ns.Select(197); ns.questCache = nil
        end
        do -- Cooking 300/300 with Master Chef 5/5: Profit's arbitrage section, the mastered mini-quest, the tracker, settings
            local gp, leg, tr = GetProfessionInfo, CraftifyDB.legacy, CraftifyCharDB.track
            GetProfessionInfo = function() return "Cooking", 0, 300, 300, 0, 0, 185 end
            CraftifyDB.legacy = { [185] = 5 }; CraftifyCharDB.track = true; ns.PricesChanged()
            ns.Select(185); ns.SetTarget(300); ns.state.skill, ns.state.max = 300, 300; ns.questCache = nil
            for _, tab in ipairs({ "profit", "quest" }) do P.tab = tab; P.offset = 0; pcall(P.Render); dump(lang, "cook-" .. tab) end
            pcall(ns.TrackerUpdate); dump(lang, "cook-tracker")
            P.settings:Show(); P.settings.Refresh(); dump(lang, "settings"); P.settings:Hide()
            GetProfessionInfo, CraftifyDB.legacy, CraftifyCharDB.track = gp, leg, tr; ns.PricesChanged(); ns.Select(197); ns.questCache = nil
        end
        if not CraftifyWorkshop:IsShown() then ns.ShowWorkshop() end
        ns.MarketRender(); dump(lang, "workshop")
        if ns.TrackerUpdate then pcall(ns.TrackerUpdate); dump(lang, "tracker") end
        P.settings:Show(); P.settings.Refresh(); dump(lang, "settings"); P.settings:Hide()
        do -- achievements: the window locked, then every badge unlocked (secret names too), the toast with every name
            local keepA, T = CraftifyDB.ach, ns.AchToastFrame
            CraftifyDB.ach = nil; ns.AchShow(); dump(lang, "ach")
            CraftifyDB.ach = {}
            for _, d in ipairs(ns.ACH) do CraftifyDB.ach[d.id] = { t = time(), char = "Name-Realm" } end
            ns.AchRender(); dump(lang, "ach")
            T.head:SetText(ns.Tr("Achievement unlocked"))
            for _, d in ipairs(ns.ACH) do T.name:SetText(ns.AchName(d)); dump(lang, "toast") end
            T.name:SetText(string.format(ns.Tr("%d achievements unlocked from your saved progress"), 33)); dump(lang, "toast")
            CraftifyAchievements:Hide(); CraftifyDB.ach = keepA
        end
        do -- the profession report with every section filled (long names, big numbers)
            local keepCT, keepL, keepLed = CraftifyCharDB.craftTime, CraftifyDB.log, CraftifyDB.ledger
            CraftifyCharDB.craftTime = { [197] = { sec = 45296, n = 1234, ups = 299, stages = {
                { from = 1, to = 75, sec = 3600, n = 120, ups = 74, spend0 = 0 }, { from = 225, to = 300, sec = 40000, n = 900, ups = 75, spend0 = 1234567 } } } }
            local sp = ns.plan.steps[1].spell
            CraftifyDB.log = { { k = "quest", line = 197, from = 150, to = 225, estimate = 987654, spent = 1234567 },
                                { k = "step", ph = "end", line = 197, spell = sp, from = 288, to = 300, x = 120, done = 118 } }
            CraftifyDB.ledger = { ["Longcharactername-Realm"] = { [197] = { spent = 99999999, sold = 1234567, sec = 45296, n = 1234 } },
                                   ["Alt-Realm"] = { [197] = { spent = 5000, sold = 0, sec = 60, n = 2 } } }
            ns.ReportShow(); dump(lang, "report"); CraftifyReport:Hide()
            CraftifyCharDB.craftTime, CraftifyDB.log, CraftifyDB.ledger = keepCT, keepL, keepLed
        end
    end
    ns.SetLang("en")
    out:close()
end
-- 70. a player, Engineering 79/150: Coarse Blasting Powder is a skill step (79-94) AND the reagent of Coarse Dynamite (94-97).
--     One row per recipe per stage: the powder craft row says how many it makes and how many go into the dynamite; no
--     separate "make 15" row, and no Coarse Stone bought twice for the same powder.
do
    for k in pairs(bags) do bags[k] = nil end
    GetProfessionInfo = function() return "Engineering", 0, 79, 150, 0, 0, 202 end
    -- the auction prices of that case (stone 1s02, powder 1s18): the clean build's cold-start estimates would buy the powder instead
    local saveScan = CraftifyDB.scanned
    CraftifyDB.scanned = { [2836] = { 102, time() }, [4364] = { 118, time() }, [2589] = { 27, time() } }; ns.PricesChanged()
    CraftifyCharDB.farm = nil; ns.plan = nil; CraftifyCharDB.route = {}; ns.Select(202); ns.SetTarget(150)
    CraftifyCharDB.known[3929], CraftifyCharDB.known[3931] = true, true
    ns.state.skill, ns.state.max = 79, 150
    local steps = { { spell = 3929, from = 79, to = 94, crafts = 20, mean = 18, net = 0, unit = 0, learn = 0 },
                    { spell = 3931, from = 94, to = 97, crafts = 5, mean = 4, net = 0, unit = 0, learn = 0 } }
    ns.plan.steps = steps; ns.questCache = nil
    local q = ns.BuildQuest({ skill = 79, max = 150, level = 60, zone = "Orgrimmar", faction = "H", known = CraftifyCharDB.known,
                              have = function(id) return bags[id] or 0 end, owned = function(id) return bags[id] or 0 end, inMail = function() return 0 end,
                              inBags = function(id) return bags[id] or 0 end })
    local rows, powder = {}, nil
    for _, o in ipairs(q.objectives) do
        if (o.kind == "craft" or o.kind == "make") and o.spell then rows[o.spell] = (rows[o.spell] or 0) + 1 end
        if o.kind == "craft" and o.spell == 3929 then powder = o end
    end
    check(rows[3929] == 1 and rows[3931] == 1, "powder + dynamite stage: one row per recipe (" .. tostring(rows[3929]) .. ", " .. tostring(rows[3931]) .. ")")
    check(powder and powder.feeds == 15 and powder.makes == 20 and powder.makes >= powder.feeds, "powder row: makes 20, 15 go into Coarse Dynamite (" .. tostring(powder and powder.makes) .. ", " .. tostring(powder and powder.feeds) .. ")")
    check(ns.QuestText(powder):find("makes 20; 15 go into", 1, true) ~= nil, "powder row text: " .. ns.QuestText(powder))
    local stone = 0
    for _, it in ipairs(ns.Shopping(q.steps, ns.plan.ctx)) do if it.id == 2836 then stone = it.count end end
    check(stone >= 20 and stone <= 24, "Coarse Stone for the powder step only (20 crafts + spare), not 5 more for the dynamite's powder: " .. stone)
    ns.plan = nil; CraftifyCharDB.route = {}; CraftifyCharDB.known[3929], CraftifyCharDB.known[3931] = nil, nil
    CraftifyDB.scanned = saveScan; ns.PricesChanged()
end
-- 70b. mining 140/225, next smelt is Gold Bar at 155: no empty "140-140, 0 of 0" stage; the page says mine up to 155
do
    CraftifyCharDB.farm = nil; ns.plan = nil; CraftifyCharDB.route = {}; ns.Select(186); ns.SetTarget(225)
    ns.state.skill, ns.state.max = 140, 225
    ns.plan.steps = { { spell = 3308, from = 155, to = 170, crafts = 15, mean = 15, net = 0, unit = 0, learn = 0 } }
    ns.plan.total.gaps = {}; ns.questCache = nil
    local q = ns.BuildQuest({ skill = 140, max = 225, level = 60, zone = "Orgrimmar", faction = "H", known = {},
                              have = function() return 0 end, owned = function() return 0 end, inMail = function() return 0 end,
                              inBags = function() return 0 end })
    check(q == nil, "mining gap 140-155: no empty stage (" .. tostring(q and (q.from .. "-" .. tostring(q.to))) .. ")")
    ns.plan = nil; CraftifyCharDB.route = {}
end
-- 71. route mode: Budget / Balanced / Fast price your time. One case, three answers: a cheap recipe taught in another
--     city (Budget: the trip is cheap), the one taught here (Balanced), a dearer orange one with fewer crafts (Fast)
do
    local saveR, saveTe, saveTr = ns.RECIPES, ns.TEACHES, ns.TRAINERS[9999]
    local function pick(mode)
        ns.ApplyRouteMode(mode)
        ns.RECIPES = { [990001] = { 9999, 990011, 1, 1, 1, 40, 41, "t", 7000, { 2320, 1 } },  -- here, yellow
                       [990002] = { 9999, 990012, 1, 1, 1, 40, 41, "t", 1000, { 2320, 1 } },  -- Thunder Bluff, yellow, cheap fee
                       [990003] = { 9999, 990013, 1, 1, 41, 45, 50, "t", 7000, { 2320, 5 } } } -- here, orange, more thread
        ns.TEACHES = setmetatable({ [990001] = { 990101 }, [990002] = { 990102 }, [990003] = { 990101 } }, { __index = saveTe })
        ns.TRAINERS[9999] = { { "Here Trainer", 300, "Undercity", 50, 50, "H", 990101 }, { "Far Trainer", 300, "Thunder Bluff", 50, 50, "H", 990102 } }
        local ok, steps = pcall(ns.LevelPlan, 9999, 10, 20, ns.MakeCtx({ faction = "H", now = time(), here = "Undercity" }))
        ns.RECIPES, ns.TEACHES, ns.TRAINERS[9999] = saveR, saveTe, saveTr
        assert(ok, tostring(steps))
        return steps[1] and steps[1].spell
    end
    local got = { pick("budget"), pick("balanced"), pick("fast") }
    ns.ApplyRouteMode(CraftifyDB.routeMode)
    check(got[1] == 990002 and got[2] == 990001 and got[3] == 990003, "route modes choose differently: " .. table.concat(got, " "))
    check(ns.EFFORT == 100 and ns.TRIP_COPPER == 10000 and ns.TRIP_FAR == 25000, "Balanced = the tuned values")
end
-- 72. one trip per far vendor zone: two materials from the same far vendor carry ONE trip, not one each; prices stay
--     real gold (the trip share only steers vendor / auction / craft)
do
    local saveR, saveVM, saveNP = ns.RECIPES, ns.VENDOR_MATS, ns.NPC_PLACES
    ns.NPC_PLACES = setmetatable({ [990201] = { "Far Vendor", "Tanaris", 50, 50, "N" } }, { __index = saveNP })
    ns.VENDOR_MATS = setmetatable({ [990301] = { 100, { 990201 } }, [990302] = { 100, { 990201 } } }, { __index = saveVM })
    local c = ns.MakeCtx({ faction = "H", now = time(), here = "Orgrimmar", level = 60 })
    local p, src, share = c.buy(990301)
    check(p == 100 * (ns.VendorFactor and ns.VendorFactor() or 1) and src == "vendor" and share == math.floor(ns.TRIP_FAR / 20), "far vendor: real price, the trip only as a share: " .. tostring(p) .. " " .. tostring(share))
    -- the far recipe (both its materials at the Tanaris vendor) beats one with a 15s material here only if the trip counts once
    ns.NPC_PLACES[990202] = { "Here Vendor", "Orgrimmar", 50, 50, "H" }
    ns.VENDOR_MATS[990303] = { 1500, { 990202 } }
    ns.RECIPES = { [990003] = { 9999, 990013, 1, 1, 41, 45, 50, "s", 0, { 990301, 1, 990302, 1 } },
                   [990004] = { 9999, 990014, 1, 1, 41, 45, 50, "s", 0, { 990303, 1 } } }
    local ok, steps = pcall(ns.LevelPlan, 9999, 10, 35, c) -- 25 points: the trip spreads over them
    ns.RECIPES = saveR
    assert(ok, tostring(steps))
    check(steps[1] and steps[1].spell == 990003, "two materials at one far vendor: one trip (" .. tostring(steps[1] and steps[1].spell) .. ")")
    local danger = ns.TripCost("Tanaris", "H", "Orgrimmar", { level = 20 })
    check(danger == ns.TRIP_FAR * ns.DANGER and ns.TripCost("Tanaris", "H", "Orgrimmar", { level = 60 }) == ns.TRIP_FAR, "Tanaris at level 20: a dangerous trip")
    check(ns.TripCost("Tanaris", "H", "Orgrimmar", { level = 60, hearth = "Orgrimmar" }) == math.floor(ns.TRIP_FAR * ns.HEARTH_BACK), "hearthstone set home and ready: the way back is cheaper")
    ns.VENDOR_MATS, ns.NPC_PLACES = saveVM, saveNP
end
-- 74. one auction visit per stage: the next stage of the chapter needs cheap Linen Cloth too: it goes on this stage's
--     auction row ("+N for later stages, same trip"), not on a second visit
do
    for k in pairs(bags) do bags[k] = nil end
    GetProfessionInfo = function() return "Tailoring", 0, 1, 75, 0, 0, 197 end
    CraftifyCharDB.farm = nil; ns.plan = nil; CraftifyCharDB.route = {}; ns.Select(197); ns.SetTarget(75)
    local later = 990005 -- a stand-in recipe at 20 that takes Linen Cloth itself (not via bolts)
    ns.RECIPES[later] = { 197, 990015, 1, 20, 25, 30, 35, "t", 100, { 2589, 3 } }
    local saveKnown = CraftifyCharDB.known
    CraftifyCharDB.known = { [2963] = true }
    ns.plan.steps = { { spell = 2963, from = 1, to = 10, crafts = 12, mean = 11, net = 0, unit = 0, learn = 0 },
                      { spell = later, from = ns.RECIPES[later][4], to = ns.RECIPES[later][4] + 5, crafts = 6, mean = 5, net = 0, unit = 0, learn = 100 } }
    ns.questCache = nil
    local q = ns.BuildQuest({ skill = 1, max = 75, level = 60, zone = "Orgrimmar", faction = "H", known = CraftifyCharDB.known,
                              have = function() return 0 end, owned = function() return 0 end, inMail = function() return 0 end, inBags = function() return 0 end })
    local row, n = nil, 0
    for _, o in ipairs(q.objectives) do if o.kind == "ah" and o.id == 2589 then row = o; n = n + 1 end end
    check(n == 1 and (row.ahead or 0) > 0, "Linen Cloth: one auction row with the next stage's on it (" .. tostring(row and row.ahead) .. ", recipe " .. later .. ")")
    check(ns.QuestText(row):find("same trip", 1, true) ~= nil, "the row says so: " .. ns.QuestText(row))
    CraftifyCharDB.known = saveKnown; ns.plan = nil; CraftifyCharDB.route = {}; ns.RECIPES[later] = nil
end
-- 75. a player, Engineering 118/119: Silver Contact known, Flying Tiger Goggles not. No step that needs
--     learning for under 5 points: the known recipe tops up those points instead of "learn + 5 Tigerseye for 1 point"
do
    for k in pairs(bags) do bags[k] = nil end
    for _, sk in ipairs({ 118, 119 }) do
        GetProfessionInfo = function() return "Engineering", 0, sk, 150, 0, 0, 202 end
        local saveKnown = CraftifyCharDB.known
        CraftifyCharDB.known = { [3973] = true, [3918] = true, [3922] = true, [3923] = true }
        for _, tid in ipairs(ns.ToolItems(3973)) do bags[tid] = 1 end
        CraftifyCharDB.farm = nil; ns.plan = nil; CraftifyCharDB.route = {}; ns.Select(202); ns.SetTarget(150)
        ns.state.skill = sk; ns.Recalc()
        local short
        for _, st in ipairs(ns.plan.steps) do if st.learn > 0 and st.to - st.from < 5 and st.to < 150 then short = st end end
        local s1 = ns.plan.steps[1]
        check(not short, sk .. ": no learn for under 5 points (" .. (short and (short.spell .. "@" .. short.from .. "-" .. short.to) or "-") .. "), first " .. s1.spell .. "@" .. s1.from .. "-" .. s1.to)
        CraftifyCharDB.known = saveKnown; ns.plan = nil; CraftifyCharDB.route = {}
    end
    for k in pairs(bags) do bags[k] = nil end
end
-- 76. decision log: a route change leaves a "route" entry with the trigger, old/new, the deciding rule and the top 3
do
    GetProfessionInfo = function() return "Tailoring", 0, 60, 75, 0, 0, 197 end
    CraftifyCharDB.farm = nil; ns.plan = nil; CraftifyCharDB.route = {}; ns.Select(197); ns.SetTarget(75)
    local n0 = #CraftifyDB.log
    ns.recalcWhy = "test target"; ns.SetTarget(150)
    local e
    for i = #CraftifyDB.log, n0 + 1, -1 do if CraftifyDB.log[i].k == "route" then e = CraftifyDB.log[i]; break end end
    check(e and e.old and e.new and e.old ~= e.new and e.rule and e.alts and e.alts:find("ch="), "route log entry: " .. tostring(e and (e.rule .. " | " .. e.alts)))
    ns.plan = nil; CraftifyCharDB.route = {}
end
-- 77. fee true-up: known recipe K (2s mats) vs a new recipe N (5s fee, 1s mats) for 119-122, before a cheap recipe G
--     opens at 122. K still orange: extend K (N's fee over its 3 real points loses). K nearly grey: learn N.
do
    local saveR, saveVM, saveNP = ns.RECIPES, ns.VENDOR_MATS, ns.NPC_PLACES
    ns.NPC_PLACES = setmetatable({ [990203] = { "Here Vendor", "Orgrimmar", 50, 50, "H" } }, { __index = saveNP })
    ns.VENDOR_MATS = setmetatable({ [990401] = { 200, { 990203 } }, [990402] = { 100, { 990203 } }, [990403] = { 10, { 990203 } } }, { __index = saveVM })
    local function first(kGrey, kYellow)
        ns.RECIPES = { [990501] = { 9999, 990511, 1, 100, kYellow, kGrey - 1, kGrey, "s", 0, { 990401, 1 } },   -- K, known
                       [990502] = { 9999, 990512, 1, 119, 140, 150, 160, "t", 500, { 990402, 1 } },        -- N, 5s
                       [990503] = { 9999, 990513, 1, 122, 160, 170, 180, "s", 0, { 990403, 1 } } }         -- G
        local ok, steps = pcall(ns.LevelPlan, 9999, 119, 125, ns.MakeCtx({ faction = "H", now = time() }))
        ns.RECIPES = saveR
        assert(ok, tostring(steps))
        return steps[1] and steps[1].spell, steps[1] and steps[1].to
    end
    local a = first(200, 130) -- K orange to 130
    local b = first(124, 110) -- K grey at 124: 20-40% a craft
    ns.VENDOR_MATS, ns.NPC_PLACES = saveVM, saveNP
    check(a == 990501, "K still orange: extend the known recipe, skip learning N (" .. tostring(a) .. ")")
    check(b == 990502, "K nearly grey: learning N is cheaper (" .. tostring(b) .. ")")
end
-- 78. client-language names: a Russian client's item, recipe and zone names show; our English names only as a fallback;
--     the Auctionator search term is the client's exact name
do
    local saveName, saveMap = C_Item.GetItemNameByID, C_Map.GetMapInfo
    C_Item.GetItemNameByID = function(id) if id == 2589 then return "Льняная ткань" end if id == 4404 then return "Серебряный контакт" end end
    C_Map.GetMapInfo = function(id) if id == 1424 then return { name = "Предгорья Хилсбрада" } end end
    check(ns.QuestText({ kind = "ah", id = 2589, need = 5, got = 0 }):find("Льняная ткань", 1, true) ~= nil, "auction row with the client's item name")
    check(ns.QuestText({ kind = "craft", spell = 3973, need = 112, got = 104 }):find("Серебряный контакт", 1, true) ~= nil, "craft row with the client's item name")
    check(ns.QuestText({ kind = "ah", id = 2592, need = 5, got = 0 }):find("Wool Cloth", 1, true) ~= nil, "not cached: our English name")
    check(ns.ZoneName("Hillsbrad Foothills") == "Предгорья Хилсбрада" and ns.ZoneName("Orgrimmar") == "Orgrimmar", "zones: the client's map name, else ours")
    local terms, saveA = {}, Auctionator
    Auctionator = { API = { v1 = { CreateShoppingList = function(_, _, t) terms = t end, ConvertToSearchString = function(_, s) return s.searchString .. (s.isExact and "!" or "") end } } }
    GetProfessionInfo = function() return "Tailoring", 0, 1, 75, 0, 0, 197 end
    for k in pairs(bags) do bags[k] = nil end
    CraftifyCharDB.farm = nil; ns.plan = nil; CraftifyCharDB.route = {}; ns.Select(197); ns.SetTarget(75)
    -- (an earlier test leaves 5 Linen Cloth in the mail; the clean data's first stage needs only 7, so it'd be "bought")
    local saveMail = CraftifyCharDB.mail; CraftifyCharDB.mail = nil
    ns.ToAuctionator()
    CraftifyCharDB.mail = saveMail
    check(table.concat(terms, ","):find("Льняная ткань!", 1, true) ~= nil, "Auctionator searches the client's exact name: " .. table.concat(terms, ","))
    Auctionator, C_Item.GetItemNameByID, C_Map.GetMapInfo = saveA, saveName, saveMap
    ns.plan = nil; CraftifyCharDB.route = {}
end
-- 79b. recipes that need a special station (Fermenter, Spinning Wheel, Loom, Tanning Rack...) are avoided; Forever
-- left Tailoring 280+ with nothing else, so there they are the last resort and the quest says where to craft
do
    local bad, last = {}, nil
    -- Pattern: Mooncloth Robe is a drop (Dire Maul), never a vendor good: here one is listed at the auction for 4g, the
    -- only way the 280+ station recipe is reached
    local savePat = CraftifyDB.scanned[18487]; CraftifyDB.scanned[18487] = { 40000, time() }
    for _, line in ipairs({ 171, 197, 165, 202, 164, 185, 333 }) do
        for _, st in ipairs((ns.LevelPlan(line, 1, 300, ns.Memo(ns.Ctx())))) do
            if ns.STATION[st.spell] then if line == 197 and st.from >= 275 then last = st.spell else bad[#bad + 1] = line .. ":" .. st.spell .. "@" .. st.from end end
        end
    end
    check(ns.STATION[3449] == 2248 and ns.STATION_NAMES[2248] == "Fermenter" and not ns.STATION[2538] and #bad == 0,
        "special-station recipes only where nothing else gives points (Shadow Oil needs a Fermenter; campfire cooking stays): " .. table.concat(bad, ","))
    local txt = last and ns.QuestText({ kind = "craft", spell = last, need = 300, got = 280 }) or ""
    check(txt:find("nearby", 1, true) ~= nil, "a last-resort station recipe says where to craft it: " .. txt)
    -- stations sell at the auction. A cheap ready station makes its recipes a normal choice, bought once as a tool
    local wheel = ns.STATION_ITEM[2250]
    local save = CraftifyDB.scanned[wheel]
    CraftifyDB.scanned[wheel] = { 5000, time() }
    local ctx = ns.Memo(ns.Ctx())
    local bought, n = 0, 0
    for _, st in ipairs((ns.LevelPlan(197, 1, 300, ctx))) do
        for _, t in ipairs(st.tools or {}) do if t.id == wheel then bought = bought + 1 end end
        if ns.STATION[st.spell] == 2250 then n = n + 1 end
    end
    check(wheel == 279943 and ns.ToolItems(22902)[1] == wheel and ns.StationWeight(22902, ctx) == 250 and n > 0 and bought == 1,
        "a Spinning Wheel on the auction for 50s: its recipes are planned, the wheel bought once (" .. n .. " steps, " .. bought .. " buys)")
    CraftifyDB.scanned[wheel] = save
    CraftifyDB.scanned[18487] = savePat
end
-- 79. limited vendor: limited only when every seen vendor sells it limited
do
    CraftifyDB.collect = CraftifyDB.collect or {}
    local save = CraftifyDB.collect.vendors
    CraftifyDB.collect.vendors = { [1] = { goods = { [990601] = { 10, 1, 3 }, [990602] = { 10, 1, 3 } } }, [2] = { goods = { [990601] = { 10, 1, -1 } } } }
    ns.LimitedReset()
    check(ns.LimitedVendor(990601) == false and ns.LimitedVendor(990602) == true, "limited only when no seen vendor has it unlimited")
    CraftifyDB.collect.vendors = {}; ns.LimitedReset()
    check(ns.VENDOR_LIMITED[2447] and ns.Vendor(2447, "H") == nil and ns.Vendor(2447, "A") == nil and ns.Vendor(3371, "H") ~= nil,
        "herbs a vendor holds 1-4 of (world data) are no vendor source; vials still are")
    CraftifyDB.collect.vendors = { [3490] = { goods = { [2447] = { 4, 1, -1 } } } }; ns.LimitedReset()
    check(ns.Vendor(2447, "H") ~= nil, "a merchant window that sold it unlimited wins over the world data")
    CraftifyDB.collect.vendors = save; ns.LimitedReset()
end
-- 81. stability rules (RouteChange.lua): hysteresis with switching cost + 2 recomputes, the offer banner, forced + Undo
do
    local saveSG, saveLP = ns.SwitchGain, ns.LevelPlan
    local gain = 100
    ns.SwitchGain = function() return gain, 3000, { old = 10000, new = 10000 - gain, waste = 0, changed = 1 } end
    local A = { { spell = 2385, from = 10, to = 40, crafts = 40, unit = 10, learn = 0, net = 0 } }
    local B = { { spell = 2386, from = 10, to = 40, crafts = 40, unit = 10, learn = 0, net = 0 } }
    local prev = { line = 197, from = 10, to = 75, steps = A }
    local ctx = ns.MakeCtx({ faction = "H", now = 0 })
    local held = ns.HoldRoute(prev, B, 10, ctx)
    check(held and held[1].spell == 2385, "hysteresis: a small saving keeps the route on screen")
    gain = 5000
    -- back-to-back recomputes carry no new evidence; the saving must hold at a later, distinct priceV,
    -- and the waiting challenger is saved (survives /reload)
    CraftifyCharDB.route = CraftifyCharDB.route or {}; CraftifyCharDB.route[197] = nil
    local first, again = ns.HoldRoute(prev, B, 10, ctx), ns.HoldRoute(prev, B, 10, ctx)
    local pend = CraftifyCharDB.route[197] and CraftifyCharDB.route[197].pending
    check(first ~= nil and again ~= nil and pend and pend.shape == "2386-40" and pend.priceV == ns.PlanV()[1],
        "a real saving waits for a newer price check, 2 recomputes are not enough (pending saved: " .. tostring(pend and pend.shape) .. ")")
    local sv197 = CraftifyCharDB.route[197]; CraftifyCharDB.route[197] = nil
    local function deep(t) local o = {}; for k, v in pairs(t) do o[k] = type(v) == "table" and deep(v) or v end; return o end
    CraftifyCharDB.route[197] = deep(sv197) -- a /reload: the saved record comes back as a copy
    ns.PricesChanged()
    check(ns.HoldRoute(prev, B, 10, ctx) == nil and CraftifyCharDB.route[197].pending == nil, "confirmed at a newer priceV after /reload: switch")
    check(ns.HoldRoute({ line = 197, from = 70, to = 150, steps = A }, B, 75, ctx) == nil, "a new chapter is a breakpoint: no hold")
    -- the offer inside a commitment: a route 2x cheaper -> [Show changes] [Keep my plan]; kept -> back only at 2x the saving
    ns.LevelPlan = function() return B, {} end
    ns.SwitchGain = function() return gain, 3000, { old = 10000, new = 4000, waste = 0, changed = 1 } end
    ns.routeBanner = nil
    ns.OfferCheck(197, A, 10, ctx, 111, { spells = { 2385 }, from = { 10 }, to = { 40 }, prices = {} })
    check(ns.routeBanner and ns.routeBanner.kind == "offer", "big shock: an offer, not a silent change")
    local P = ns.Panel; ns.Select(197)
    local items = {}; ns.RouteBanner(items)
    check(#items >= 3 and items[2].onClick == ns.OfferAccept and items[3].onClick == ns.OfferKeep, "offer banner: [Show changes] [Keep my plan]")
    ns.OfferKeep(); check(ns.routeBanner == nil, "Keep my plan: the banner goes")
    NOW = NOW + 601
    ns.OfferCheck(197, A, 10, ctx, 222, { spells = { 2385 }, from = { 10 }, to = { 40 }, prices = {} })
    check(ns.routeBanner == nil, "a rejected offer stays away unless it saves twice as much")
    -- the rejection is saved (survives a /reload); twice the saving at the same priceV still stays away
    local rej = CraftifyCharDB.route[197] and CraftifyCharDB.route[197].offer
    check(rej and rej.rejected and rej.rejected["2386-40"] and rej.rejected["2386-40"].gain == 5000, "the rejected shape is saved with its gain and priceV")
    local svR = CraftifyCharDB.route[197]; CraftifyCharDB.route[197] = deep(svR) -- a /reload
    gain = 10000; NOW = NOW + 601
    ns.OfferCheck(197, A, 10, ctx, 333, { spells = { 2385 }, from = { 10 }, to = { 40 }, prices = {} })
    check(ns.routeBanner == nil, "after /reload, 2x the saving at the same priceV: still kept away")
    ns.PricesChanged(); NOW = NOW + 601
    ns.OfferCheck(197, A, 10, ctx, 444, { spells = { 2385 }, from = { 10 }, to = { 40 }, prices = {} })
    check(ns.routeBanner and ns.routeBanner.kind == "offer", "twice the saving at a newer priceV: offered again")
    -- back hours later with a newer price check: a saving that pays for the switch is offered, no 2x shock needed
    CraftifyCharDB.route[197].offer = nil; ns.routeBanner = nil
    ns.SwitchGain = function() return 5000, 3000, { old = 10000, new = 8000, waste = 0, changed = 1 } end
    local pvNow = ns.PlanV()[1]
    local function commitment(t, pv) return { spells = { 2385 }, from = { 10 }, to = { 40 }, prices = {}, t = t, planV = { pv } } end
    ns.OfferCheck(197, A, 10, ctx, 555, commitment(NOW, pvNow - 1))
    check(ns.routeBanner == nil, "the same visit: a small saving inside a commitment is not offered")
    ns.OfferCheck(197, A, 10, ctx, 666, commitment(NOW - 86400, pvNow))
    check(ns.routeBanner == nil, "a day later with the same prices: not offered")
    ns.OfferCheck(197, A, 10, ctx, 777, commitment(NOW - 86400, pvNow - 1))
    check(ns.routeBanner and ns.routeBanner.kind == "offer", "a day later with a newer price check: the cheaper route is offered")
    -- no banner and prices over a day old: one reminder row on top; fresh prices: none
    ns.routeBanner = nil
    local saveAge, saveAA = ns.plan.priceAge, CraftifyDB.auctionatorAt
    ns.plan.priceAge, CraftifyDB.auctionatorAt = NOW - 2 * 86400, nil
    local old = {}; ns.RouteBanner(old)
    ns.plan.priceAge = NOW - 3600
    local fresh = {}; ns.RouteBanner(fresh)
    check(#old == 1 and old[1].text:find("may have changed", 1, true) and #fresh == 0, "old prices: a reminder to check them; fresh prices: none")
    ns.plan.priceAge, CraftifyDB.auctionatorAt = saveAge, saveAA
    ns.SwitchGain, ns.LevelPlan = saveSG, saveLP
    -- forced: a committed recipe vanished -> [OK] [Undo 60 s] with diff marks; Undo pins the old steps
    ns.routeBanner = nil
    ns.NoteChange(prev, B, 10, { spells = { 2385 }, from = { 10 }, to = { 40 } }, "skill 10", ctx)
    items = {}; ns.RouteBanner(items)
    local undo, marks
    for _, it in ipairs(items) do if it.onClick == ns.RouteUndo then undo = it end; if it.text:find("+ ", 1, true) then marks = it end end
    check(ns.routeBanner.kind == "forced" and undo and marks, "forced change: Undo + diff marks: " .. tostring(marks and marks.text))
    ns.state.target = 75; ns.RouteUndo()
    local pinned = ns.PinnedSteps(197, 12, ctx)
    check(pinned and pinned[1].spell == 2385, "Undo: the old route holds")
    ns.recalcWhy = "you asked"; check(ns.PinnedSteps(197, 12, ctx) == nil, "Recalculate clears the Undo pin"); ns.recalcWhy = nil
    NOW = NOW + 61; items = {}; ns.RouteBanner(items); check(#items == 0, "the banner is gone after 60 s")
    ns.routeBanner = nil; ns.Select(197)
end
-- 84. Settings: every checkbox flips its setting and its mark on a click, twice back;
--     every control stays inside the window's 16 px margin
do
    local S = ns.Panel.settings
    S:Show(); S.Refresh()
    local saveCombat = InCombatLockdown
    InCombatLockdown = function() return false end
    local n, bad, maxRight = 0, {}, 0
    for i, c in ipairs(S.controls) do
        maxRight = math.max(maxRight, c.right or 0)
        if rawget(c, "isCheck") then -- the harness frame answers any key: only real checkboxes
            n = n + 1
            local was = c.GetChecked()
            c._scripts.OnClick(c)
            local now = c.GetChecked()
            c._scripts.OnClick(c)
            if now == was or c.GetChecked() ~= was then bad[#bad + 1] = i end
        end
    end
    InCombatLockdown = saveCombat
    check(n >= 10 and #bad == 0, "all " .. n .. " checkboxes toggle and toggle back (stuck: " .. table.concat(bad, ",") .. ")")
    check(maxRight <= S._w - 16, "every control inside the window: right edge " .. maxRight .. " of " .. tostring(S._w))
    S:Hide(); CraftifyDB.npcPlates = nil
    -- the About line names the clean-room sources, in every language
    local about = "The cheapest way to level a profession, today's best orders and fishing. Information only: it never buys, crafts or posts for you. Data: the game, VMaNGOS (GPL-2.0), LibCrafts (MIT) and your auction checks."
    local okL = true
    for _, lang in ipairs({ "ru", "ua" }) do ns.SetLang(lang); local t = ns.Tr(about); okL = okL and t ~= about and t:find("VMaNGOS (GPL-2.0), LibCrafts (MIT)", 1, true) ~= nil and not t:find("Tracker", 1, true) end
    ns.SetLang("en")
    local src = io.open("Craftify/Settings.lua"):read("*a")
    check(okL and src:find(about, 1, true) and not src:find("Tracker", 1, true), "About: the game + VMaNGOS (GPL-2.0), LibCrafts (MIT), EN/RU/UA")
end
-- a font per language, the panel re-skinned live, RU keeps a Cyrillic-capable file, the choice saved per language
do
    local S, keepF = ns.Panel.settings, CraftifyDB.font
    CraftifyDB.font = nil
    local okD = true
    for _, lang in ipairs({ "en", "ru", "ua", "de", "fr", "es", "pt" }) do ns.SetLang(lang); okD = okD and ns.FontKey() == "craftify" and ns.FONT.body:find("PTSans%-Regular") ~= nil end
    check(okD and S.title._font == ns.FONTS.craftify.bold, "default font in EN/RU/UA: Craftify (PT Sans), today's look")
    local fontDD
    for _, c in ipairs(S.controls) do if rawget(c, "list") and c.list[1][1] == "craftify" then fontDD = c end end
    ns.SetLang("ru"); fontDD.pick("friz"); fontDD.refresh()
    check(S.title._font == "Fonts\\FRIZQT___CYR.TTF" and S.title._size == 13
        and ns.Panel.title._font == "Fonts\\FRIZQT___CYR.TTF", "picking Friz Quadrata re-skins the open panel live, same sizes")
    check(rawget(S, "preview") == nil and fontDD.text._text == "Friz Quadrata", "no preview line, the picker shows the font")
    local cyrOk = true
    for _, k in ipairs(ns.FONT_ORDER) do fontDD.pick(k); cyrOk = cyrOk and (k == "craftify" or ns.FONT.body:find("_CYR") or ns.FONT.body:find("ARIALN")) end
    check(cyrOk, "RU: every font offered is a Cyrillic-capable file (_CYR, Arial Narrow or our PT Sans)")
    fontDD.pick("morpheus")
    ns.SetLang("en")
    check(CraftifyDB.font.ru == "morpheus" and CraftifyDB.font.en == nil and ns.FONT.body:find("PTSans") and S.title._font == ns.FONTS.craftify.bold, "saved per language: RU Morpheus, EN still Craftify")
    fontDD.pick("friz"); check(ns.FONT.body == "Fonts\\FRIZQT__.TTF" and CraftifyDB.font.en == "friz", "EN gets the Latin-1 Friz file")
    fontDD.pick("craftify"); check(CraftifyDB.font.en == nil, "back to the default stores nothing")
    CraftifyDB.font = keepF; ns.ApplyFont()
end
-- 85. money summary: spent / sold / net per profession; vendor and auction sales of its products counted once the purse rose
do
    ns.Select(197)
    local saveJ = CraftifyCharDB.journey
    CraftifyCharDB.journey = {}
    local j = ns.Journey(197, true)
    j.ah, j.trainer = 10000, 2000
    local prod
    for _, r in pairs(ns.RECIPES) do if r[1] == 197 and r[2] > 0 and ns.ProductLine(r[2]) == 197 and ns.ITEMS[r[2]] and (ns.ITEMS[r[2]][2] or 0) > 0 then prod = r[2]; break end end
    local purse = 50000
    local saved = { GetMoney, MerchantFrame, C_Container.GetContainerItemInfo, GetInboxHeaderInfo, GetInboxInvoiceInfo }
    GetMoney = function() return purse end
    MerchantFrame = frame(); MerchantFrame:Show()
    C_Container.GetContainerItemInfo = function() return { itemID = prod, stackCount = 2 } end
    ns.LedgerOnUse(0, 1); purse = purse + ns.ITEMS[prod][2] * 2; runTimers()
    check(j.soldVendor == ns.ITEMS[prod][2] * 2, "vendor sale of a Tailoring product counted: " .. tostring(j.soldVendor))
    ns.LedgerOnUse(0, 1); runTimers()
    check(j.soldVendor == ns.ITEMS[prod][2] * 2, "no purse rise: nothing counted")
    -- the client empties the slot before the post-hook reads it: the bags read at MERCHANT_SHOW decide
    local saveN = C_Container.GetContainerNumSlots
    C_Container.GetContainerNumSlots = function(b) return b == 0 and 3 or 0 end
    C_Container.GetContainerItemInfo = function(b, s) return b == 0 and s == 2 and { itemID = prod, stackCount = 3 } or nil end
    fire("MERCHANT_SHOW")
    C_Container.GetContainerItemInfo = function() return nil end -- sold: the slot is empty when the hook runs
    ns.LedgerOnUse(0, 2); purse = purse + ns.ITEMS[prod][2] * 3; runTimers()
    check(j.soldVendor == ns.ITEMS[prod][2] * 5, "vendor sale read from the bags before the slot emptied: " .. tostring(j.soldVendor))
    ns.LedgerOnUse(0, 2); purse = purse + 1; runTimers()
    check(j.soldVendor == ns.ITEMS[prod][2] * 5, "a second click on the emptied slot books nothing")
    -- selling crafts and buying thread in one visit: both booked, neither cancels the other
    C_Container.GetContainerItemInfo = function() return { itemID = prod, stackCount = 1 } end
    local ven0 = j.vendor or 0
    ns.LedgerOnUse(0, 1); ns.SpendConfirm(197, "vendor", 40, 2320, 4); purse = purse + ns.ITEMS[prod][2] - 40; runTimers()
    check(j.soldVendor == ns.ITEMS[prod][2] * 6 and (j.vendor or 0) == ven0 + 40, "sale + buy in one burst: both booked")
    -- the account mirror follows spend too
    CraftifyDB.ledger = nil
    ns.JourneySpend(197, "ah", 700, 4306, 1)
    local mine; for _, chars in pairs(CraftifyDB.ledger or {}) do mine = chars[197] end
    check(mine and mine.spent == ns.JourneyTotal(j), "account mirror updated on spend: " .. tostring(mine and mine.spent))
    C_Container.GetContainerNumSlots = saveN
    MerchantFrame:Hide()
    GetInboxHeaderInfo = function() return nil, nil, nil, nil, 3000 end
    GetInboxInvoiceInfo = function() return "seller", ns.ITEMS[prod][1] end
    ns.LedgerOnTakeMoney(1); purse = purse + 3000; runTimers()
    check(j.soldAH == 3000, "auction sale from the mail invoice: " .. tostring(j.soldAH))
    -- an invoice for an item the client hadn't cached (our English name stored): a later miss rebuilds the names
    local saveGN, saveGT, gt = C_Item.GetItemNameByID, GetTime, (GetTime and GetTime() or 0)
    GetTime = function() return gt end
    C_Item.GetItemNameByID = function(id) return id == prod and "Изделие" or nil end
    gt = gt + 100
    GetInboxInvoiceInfo = function() return "seller", "Изделие" end
    ns.LedgerOnTakeMoney(1); purse = purse + 1000; runTimers()
    check(j.soldAH == 4000, "auction sale under the client's name after the names were rebuilt: " .. tostring(j.soldAH))
    C_Item.GetItemNameByID, GetTime = saveGN, saveGT
    local spentNow = ns.JourneyTotal(j)
    local t = ns.LedgerText(197)
    check(t and t:find("Spent " .. ns.Money(spentNow, true), 1, true) and t:find("net", 1, true)
        and t:find("(vendor " .. ns.Money(j.soldVendor, true) .. " + auction " .. ns.Money(j.soldAH, true) .. ")", 1, true), "header line: " .. tostring(t))
    -- one line in EN/RU/UA: the split when it fits, else the short form (the split stays in the tooltip)
    for _, lang in ipairs({ "en", "ru", "ua", "de", "fr", "es", "pt" }) do
        ns.SetLang(lang); ns.LedgerUpdate()
        local h = ns.Panel.ledger:GetText() or ""
        check(ns.Panel.ledger:GetStringWidth() <= 460 and h:find(ns.Money(spentNow, true), 1, true), lang .. " header fits one line: " .. h)
    end
    ns.SetLang("en")
    -- (1) backfill: sell rows that shrank before the first booked sale, at the vendor price, once, marked as an estimate
    local saveLog, each = CraftifyDB.log, ns.ITEMS[prod][2]
    local sv0 = j.soldVendor
    local t0 = j.t or 0
    CraftifyDB.log = {
        { k = "quest", line = 197, skill = j.from, t = t0 + 10, add = "sell:" .. prod .. "=10" },
        { k = "quest", line = 197, skill = j.from, t = t0 + 20, chg = "sell:" .. prod .. ":10>4" },
        { k = "income", line = 197, t = t0 + 25 }, -- the Ledger's own first record: nothing after it is estimated
        { k = "quest", line = 197, skill = j.from, t = t0 + 30, gone = "sell:" .. prod },
        { k = "quest", line = 164, skill = j.from, t = t0 + 12, chg = "sell:" .. prod .. ":9>1" }, -- another profession
    }
    j.backfilled = nil
    ns.LedgerBackfill(197)
    check(j.soldVendor == sv0 + 6 * each and j.soldEst == 6 * each, "backfill: 6 sold before the Ledger's first record, at the vendor price: " .. tostring(j.soldEst))
    ns.LedgerBackfill(197)
    check(j.soldVendor == sv0 + 6 * each, "backfill runs once")
    ns.SetLang("ru"); check(ns.Tr("(includes estimate from the log)") ~= "(includes estimate from the log)", "the estimate note is translated"); ns.SetLang("en")
    CraftifyDB.log = saveLog
    -- (2) deposits are spend, (3) listings wait on the auction until sold / back by mail
    local dep0, spent0 = j.deposit or 0, ns.JourneyTotal(j)
    ns.LedgerOnPost(prod, 5, 2500, 300); purse = purse - 300; runTimers()
    local saveCI, saveAH = C_Item.GetItemID, C_AuctionHouse
    C_Item.GetItemID = function() return prod end
    C_AuctionHouse = { CalculateCommodityDeposit = function() return 120 end }
    ns.LedgerOnPostCA(true, {}, 1, 4, 100); purse = purse - 120; runTimers()
    C_Item.GetItemID, C_AuctionHouse = saveCI, saveAH
    local pn, pc = ns.LedgerPending(197)
    check(j.deposit == dep0 + 420 and ns.JourneyTotal(j) == spent0 + 420 and pn == 9 and pc == 2900, "deposits booked as spend, 9 items listed: " .. tostring(j.deposit) .. " / " .. pn .. " ~" .. pc)
    local nm = ns.ProductByName(ns.ITEMS[prod][1]) == prod and ns.ITEMS[prod][1] or "Изделие" -- the client's name, as cached above
    GetInboxHeaderInfo = function() return nil, nil, nil, "Auction successful: " .. nm, 2000 end
    GetInboxInvoiceInfo = function() return "seller", nm end
    ns.LedgerOnTakeMoney(1); purse = purse + 2000; runTimers()
    pn = ns.LedgerPending(197)
    check(pn == 4, "a sale invoice ends the first listing: " .. pn)
    GetInboxHeaderInfo = function() return nil, nil, nil, string.format(AUCTION_EXPIRED_MAIL_SUBJECT or "Auction expired: %s", nm), 0 end
    ns.LedgerOnMailBack(1)
    pn = ns.LedgerPending(197)
    check(pn == 0 and j.deposit == dep0 + 420, "expired: the listing is over, its deposit stays spent")
    ns.SetLang("ua"); check(ns.Tr("On the auction now: %d items (~%s)"):find("аукціоні", 1, true), "pending line translated"); ns.SetLang("en")
    check(ns.QuestSummaryText({ from = 1, to = 75, estimate = 5000 }):find(ns.Tr("Spend estimate unavailable"), 1, true)
        and ns.QuestSummaryText({ from = 1, to = 75, spent = -300, estimate = 5000 }):find(ns.Tr("Spend estimate unavailable"), 1, true),
        "old stage without a ledger start: 'spend unknown', never a negative number")
    check(ns.QuestSummaryText({ from = 1, to = 75, spent = 5000, estimate = 5000, sold = 2000 }):find("sold", 1, true), "stage summary says spent / sold / net")
    GetMoney, MerchantFrame, C_Container.GetContainerItemInfo, GetInboxHeaderInfo, GetInboxInvoiceInfo = saved[1], saved[2], saved[3], saved[4], saved[5]
    CraftifyCharDB.journey = saveJ
end
-- 87. honest Profit: auction ideas earn per day at a share of demand, sorted by it
do
    local ideas = ns.ProfitIdeasNow(202, 200)
    local ok, ahs = true, 0
    for i, p in ipairs(ideas) do
        if p.mode == "ah" then ahs = ahs + 1; if math.abs(p.daily - p.each * p.perDay / p.yield) > 1e-6 then ok = false end
        elseif p.daily ~= nil then ok = false end
        local q = ideas[i + 1]
        if q and not p.stale == not q.stale and not p.learn == not q.learn and q.value > p.value then ok = false end
    end
    check(ok, "Profit: auction = per day at the demand share, vendor = per hour, sorted by that (" .. #ideas .. " ideas, " .. ahs .. " auction)")
end
-- 86. a craft row opens a shut profession: the secure button covers the row, casts the profession, then the recipe is selected
do
    local spell
    for s, r in pairs(ns.RECIPES) do if r[1] == 197 and r[8] == "t" then spell = s; break end end
    local row = frame()
    row.GetLeft = function() return 100 end; row.GetTop = function() return 500 end
    row.GetWidth = function() return 400 end; row.GetHeight = function() return 22 end
    row.GetEffectiveScale = function() return 1 end
    local saveUS, saveSN, saveSel = UIParent.GetEffectiveScale, ns.SpellName, ns.SelectRecipe
    UIParent.GetEffectiveScale = function() return 1 end
    ns.SpellName = function(id) return id == 3908 and "Портняжное дело" or saveSN(id) end
    local O = ns.ProfOverlay
    O:Hide(); ns.ProfHover(row, { kind = "craft", spell = spell })
    check(O:IsShown() and rawget(O, "recipe") == spell, "craft row of a shut profession: the secure opener covers it")
    local picked, savePrint, said = nil, print, nil
    ns.SelectRecipe = function(s) picked = s end
    print = function(s) said = s end
    O._scripts.PreClick(O); ns.ProfOpenEvent("TRADE_SKILL_SHOW"); runTimers()
    print = savePrint
    check(picked == nil and ns.pendingRecipe == nil and said and said:find("click the row again", 1, true), "after the window opens: never selected from a timer (blocked action), one hint line")
    check(not O:IsShown(), "the window opened: the cover is gone (a 2nd click would close it again)")
    -- the cover never outlives its row: panel hidden, scrolled or re-laid out
    local P = ns.Panel
    ns.ProfHover(row, { kind = "craft", spell = spell }); P:Show(); P:Hide()
    check(not O:IsShown(), "panel closed: the cover hides")
    P:Show(); P.lastItems, P.listTop = P.lastItems or {}, P.listTop or 40 -- the wheel: the same rows laid out again
    ns.ProfHover(row, { kind = "craft", spell = spell }); P.Scroll(); runTimers()
    check(not O:IsShown(), "scroll / relayout: the cover hides")
    -- right-click goes to the row (skip this step) when the client can't pass it through
    local rc; row._scripts.OnClick = function(_, b) rc = b end
    ns.ProfHover(row, { kind = "craft", spell = spell }); O.passRight = false
    O._scripts.OnMouseUp(O, "RightButton")
    check(rc == "RightButton", "right-click on the cover reaches the row")
    -- clicks register on the edge ActionButtonUseKeyDown says, like the enchant button
    local reg; O.RegisterForClicks = function(_, a) reg = a end
    local saveCV = C_CVar; C_CVar = { GetCVarBool = function(k) return k == "ActionButtonUseKeyDown" end }
    O:Hide(); ns.ProfHover(row, { kind = "craft", spell = spell })
    check(reg == "LeftButtonDown", "ActionButtonUseKeyDown 1: clicks on the down edge")
    C_CVar = { GetCVarBool = function() return false end }
    O:Hide(); ns.ProfHover(row, { kind = "craft", spell = spell })
    check(reg == "LeftButtonUp", "ActionButtonUseKeyDown 0: clicks on the up edge")
    C_CVar = saveCV; O.RegisterForClicks = nil
    O:Hide()
    local saveC = InCombatLockdown; InCombatLockdown = function() return true end
    ns.ProfHover(row, { kind = "craft", spell = spell }); check(not O:IsShown(), "in combat: no secure button moves")
    InCombatLockdown = saveC
    UIParent.GetEffectiveScale, ns.SpellName, ns.SelectRecipe = saveUS, saveSN, saveSel
end
-- 83. the minimap button: left = window, right = Settings, drag saves the angle, a Settings switch hides it
do
    local b, P = ns.MinimapButton, ns.Panel
    check(b ~= nil, "minimap button exists")
    CraftifyDB.minimap = nil; ns.MinimapRefresh(); check(b:IsShown(), "minimap button on by default")
    P:Hide(); b._scripts.OnClick(b, "LeftButton"); check(P:IsShown(), "left-click opens the window")
    b._scripts.OnClick(b, "LeftButton"); check(not P:IsShown(), "and closes it")
    b._scripts.OnClick(b, "RightButton"); check(P:IsShown() and P.settings:IsShown(), "right-click: window + Settings")
    P.settings:Hide(); P:Hide()
    local saveC, saveCur = Minimap.GetCenter, GetCursorPosition
    Minimap.GetCenter = function() return 100, 100 end
    check(math.abs(ns.MinimapAngleAt(100, 150) - 90) < 1e-6 and math.abs(ns.MinimapAngleAt(50, 100) - 180) < 1e-6, "angle around the minimap")
    GetCursorPosition = function() return 100, 40 end
    b._scripts.OnDragStart(b); b._scripts.OnUpdate(b, 0.1); b._scripts.OnDragStop(b)
    check(math.abs((CraftifyDB.minimapAngle or 0) - 270) < 1e-6, "drag saves the angle: " .. tostring(CraftifyDB.minimapAngle))
    Minimap.GetCenter, GetCursorPosition = saveC, saveCur
    CraftifyDB.minimap = false; ns.MinimapRefresh(); check(not b:IsShown(), "Settings switch hides it")
    CraftifyDB.minimap, CraftifyDB.minimapAngle = nil, nil
end
-- 82. the NPC by creature ID (a Russian client names them in Russian), trainer ranks by requirement
do
    local id, p = next(ns.NPC_PLACES)
    local saveG, saveN, saveP, saveS, saveL = UnitGUID, UnitName, UnitIsPlayer, GetTrainerServiceSkillReq, GetTrainerServiceLevelReq
    local saveSplit = strsplit
    strsplit = strsplit or function(sep, str) local out = {}; for part in (str .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do out[#out + 1] = part end; return unpack(out) end
    UnitIsPlayer = function() return false end
    UnitName = function() return "Имя по-русски" end
    UnitGUID = function() return "Creature-0-1-2-3-" .. id .. "-0000" end
    check(ns.IsNpc("target", p[1]), "the quest's NPC found by ID under a localized name (" .. p[1] .. ")")
    UnitGUID = function() return "Creature-0-1-2-3-1-0000" end
    check(not ns.IsNpc("target", p[1]), "another creature with that name is not them")
    GetTrainerServiceSkillReq = function(i) return "Портняжное дело", ({ 50, 125, 0, 75, 0 })[i] end
    GetTrainerServiceLevelReq = function(i) return ({ 10, 20, 35, 5, 5 })[i] end
    check(ns.TrainerRankCap(1) == 150 and ns.TrainerRankCap(2) == 225 and ns.TrainerRankCap(3) == 300 and ns.TrainerRankCap(4) == nil
        and ns.TrainerRankCap(1, true) == nil, "trainer ranks by required skill / level, not by the word")
    check(ns.TrainerRankCap(5) == 75, "Apprentice (skill 0, level 5) is rank 75")
    UnitGUID, UnitName, UnitIsPlayer, GetTrainerServiceSkillReq, GetTrainerServiceLevelReq = saveG, saveN, saveP, saveS, saveL
    strsplit = saveSplit
end
-- 80. announcements: guild by default, one message a minute (merged), milestone + rank, an epic recipe with real links
do
    runTimers()
    local sent, saveSend, saveGI, saveGuild, saveSL = {}, SendChatMessage, GetItemInfo, IsInGuild, GetSpellLink
    SendChatMessage = function(msg, ch) sent[#sent + 1] = ch .. "|" .. msg end
    IsInGuild = function() return true end
    GetSpellLink = function(id) return "|cff71d5ff|Hspell:" .. id .. "|h[Spell " .. id .. "]|h|r" end
    CraftifyDB.announce = nil
    local a = ns.AnnounceSettings()
    check(a.guild and not a.party and not a.raid and a.minQ == 4, "defaults: guild on, party/raid off, epic only")
    ns.AnnounceSkill(202, 149, 150, 150, 225) -- skill 150 reached and Expert learned in one go
    runTimers()
    local nStale = #sent; ns.AnnounceSkill(202, 120, 152, 150, 150); runTimers()
    check(#sent == nStale, "a stale jump past 150 (no skill events, then 152) does not brag late")
    check(#sent == 1 and sent[1]:find("^GUILD|%[Craftify%]") and sent[1]:find("Engineering 150!", 1, true) and sent[1]:find("Expert rank: Engineering, up to 225", 1, true),
        "one merged guild message: " .. tostring(sent[1]))
    local epicSpell, greenSpell
    for s, r in pairs(ns.RECIPES) do
        if r[1] == 202 and r[2] > 0 then local q = ns.ITEMS[r[2]] and ns.ITEMS[r[2]][5]; if q == 4 then epicSpell = epicSpell or s elseif q == 2 then greenSpell = greenSpell or s end end
    end
    GetItemInfo = function(id) local it = ns.ITEMS[id]; if it then return it[1], "|cffa335ee|Hitem:" .. id .. "|h[" .. it[1] .. "]|h|r", it[5] end end
    ns.AnnounceRecipe(greenSpell); ns.AnnounceRecipe(epicSpell)
    local saveNow = NOW
    runTimers() -- the 1 s merge timer: still inside the minute -> re-armed
    check(#sent == 1, "inside the minute: nothing more yet (" .. #sent .. ")")
    NOW = NOW + 61; runTimers()
    check(#sent == 2 and sent[2]:find("|Hspell:" .. epicSpell, 1, true) and sent[2]:find("|Hitem:" .. ns.RECIPES[epicSpell][2], 1, true)
        and not sent[2]:find("|Hitem:" .. ns.RECIPES[greenSpell][2] .. "|", 1, true), "epic recipe with real links, the green one silent: " .. tostring(sent[2]))
    a.guild = false; ns.Announce("x"); NOW = NOW + 61; runTimers()
    check(#sent == 2, "all off: nothing posted")
    ns.SetLang("ru"); local ru = ns.Tr("learned %s — can now craft %s!"); ns.SetLang("ua"); local ua = ns.Tr("learned %s — can now craft %s!"); ns.SetLang("en")
    check(ru:find("изучает", 1, true) and ua:find("вивчає", 1, true), "recipe line in RU/UA: " .. ru .. " / " .. ua)
    -- no NEW_RECIPE_LEARNED on this client: the system line (ERR_LEARN_RECIPE_S) brags instead; both firing = one brag
    a.guild = true; NOW = NOW + 61; runTimers()
    ERR_LEARN_RECIPE_S = "You have learned how to create a new item: %s."
    check(ns.LearnedFromSystem("You have learned how to create a new item: |cff71d5ff|Hspell:" .. epicSpell .. "|h[X]|h|r.") == epicSpell
        and ns.LearnedFromSystem("You have learned a new spell: X.") == nil, "system line -> spell id (link)")
    local n0 = #sent
    fire("CHAT_MSG_SYSTEM", "You have learned how to create a new item: |cff71d5ff|Hspell:" .. epicSpell .. "|h[X]|h|r.")
    fire("NEW_RECIPE_LEARNED", epicSpell); NOW = NOW + 1; runTimers()
    check(#sent == n0 + 1 and sent[#sent]:find("|Hspell:" .. epicSpell, 1, true) and not sent[#sent]:find(";", 1, true), "system line brags once (deduped): " .. tostring(sent[#sent]))
    a.english = true; ns.SetLang("ru"); NOW = NOW + 61; ns.AnnounceSkill(202, 224, 225, 225, 300); runTimers(); ns.SetLang("en"); a.english = false
    check(sent[#sent]:find("Engineering 225!", 1, true), "always English: " .. tostring(sent[#sent]))
    ERR_LEARN_RECIPE_S = nil
    NOW = saveNow
    SendChatMessage, GetItemInfo, IsInGuild, GetSpellLink = saveSend, saveGI, saveGuild, saveSL
    CraftifyDB.announce = nil
end
-- 73. AH depth: 10 on sale at 50c, 30 needed: the other 20 come from the vendor (1s) -> about 83c each
do
    local saveVM = ns.VENDOR_MATS
    ns.VENDOR_MATS = setmetatable({ [990302] = { 100, { 990201 } } }, { __index = saveVM })
    local saveNP = ns.NPC_PLACES
    ns.NPC_PLACES = setmetatable({ [990201] = { "Here Vendor", "Orgrimmar", 50, 50, "H" } }, { __index = saveNP })
    local deep = ns.MakeCtx({ faction = "H", now = 1000, here = "Orgrimmar", scanned = { [990302] = { 50, 1000, nil, nil, 10, 30 } } })
    local full = ns.MakeCtx({ faction = "H", now = 1000, here = "Orgrimmar", scanned = { [990302] = { 50, 1000, nil, nil, 40, 30 } } })
    local vf = ns.VendorFactor and ns.VendorFactor() or 1
    local pd, sd = deep.buy(990302)
    local pf, sf = full.buy(990302)
    check(sf == "ah" and pf == 50, "enough on sale: the auction at 50c")
    check(sd == "vendor" or math.abs(pd - (10 * 50 + 20 * 100 * vf) / 30) < 1, "10 on sale for 30: the rest from the vendor (" .. tostring(pd) .. " " .. tostring(sd) .. ")")
    check(math.abs(deep.deep(990302, 50, 100) - (10 * 50 + 20 * 100) / 30) < 0.01, "depth blend: 10 x 50c + 20 x 1s")
    ns.VENDOR_MATS, ns.NPC_PLACES = saveVM, saveNP
end
-- 83. achievements: retroactive = silent, no double unlock, alts add up, share line per language, toasts off
do
    runTimers()
    local saveNow, saveSend, saveGuild, saveUN, saveRealm, saveGP, saveGPI = NOW, SendChatMessage, IsInGuild, UnitName, GetRealmName, GetProfessions, GetProfessionInfo
    local saveQuest, saveTrips, saveZone, savePlan = CraftifyCharDB.quest, CraftifyCharDB.achTrips, CraftifyCharDB.achZone, CraftifyCharDB.achPlan
    local sent = {}
    NOW = NOW + 100000 -- clear of the announce test's minute
    SendChatMessage = function(msg, ch, _, target) sent[#sent + 1] = ch .. "|" .. msg .. (target and ("|" .. target) or "") end
    IsInGuild = function() return true end
    UnitName = function() return "Player" end; GetRealmName = function() return "Forever" end
    GetProfessions = function() return 1 end
    GetProfessionInfo = function() return "Tailoring", 0, 300, 300, 0, 0, 197 end
    CraftifyDB.ach, CraftifyDB.announce, CraftifyDB.achToasts, CraftifyDB.achChan, CraftifyDB.achWhisper = nil, nil, nil, nil, nil
    local T = ns.AchToastFrame; T:Hide()
    -- retroactive: Tailoring already 300 on the first load -> unlocked silently, one summary toast, nothing in the guild
    local new = ns.AchRefresh()
    check(CraftifyDB.ach.master197 and CraftifyDB.ach.journeyman and #new >= 2, "retroactive: Master Tailor + Journeyman unlocked (" .. #new .. ")")
    check(T:IsShown() and T.head:GetText() == "Achievements" and T.name:GetText():find(tostring(#new), 1, true), "one summary toast: " .. tostring(T.name:GetText()))
    NOW = NOW + 61; runTimers()
    check(#sent == 0 and not T:IsShown(), "retroactive unlocks: no guild message (" .. #sent .. ")")
    local t0 = CraftifyDB.ach.master197.t
    NOW = NOW + 100
    check(#ns.AchRefresh() == 0 and CraftifyDB.ach.master197.t == t0 and #ns.AchEvaluate() == 0, "no double unlock")
    -- alts: two more characters with Tailoring 300 -> Family Business I and II (not III), a fresh unlock goes to the guild
    local p = CraftifyDB.ach.prog
    p.chars["Alt1-Forever"] = { sk = { [197] = 300, [171] = 120 } }
    p.chars["Alt2-Forever"] = { sk = { [197] = 300 } }
    ns.AchEvaluate()
    check(T:IsShown() and T.head:GetText() == "Achievement unlocked", "fresh unlock: a toast")
    check(T._scripts.OnMouseUp == nil and T.hit and T.hit._scripts.OnClick, "the toast lets clicks through; only its badge icon is clickable")
    NOW = NOW + 61; runTimers()
    check(CraftifyDB.ach.family1 and CraftifyDB.ach.family2 and not CraftifyDB.ach.family3, "alt aggregation: Tailoring on 3 characters -> Family Business I and II")
    check(sent[1] and sent[1]:find("^GUILD|%[Craftify%] ") and sent[1]:find("achievement unlocked: Family Business I!", 1, true), "fresh unlock in the guild: " .. tostring(sent[1]))
    check(ns.AchShareLine("master197") == "[Craftify] Achievement: Master Tailor — 3 characters", "share line EN: " .. ns.AchShareLine("master197"))
    ns.SetLang("ru"); local ru = ns.AchShareLine("master197"); ns.SetLang("ua"); local ua = ns.AchShareLine("master197"); ns.SetLang("en")
    check(ru == "[Craftify] Достижение: Мастер-портной — персонажей: 3" and ua == "[Craftify] Досягнення: Майстер-кравець — персонажів: 3", "share line RU/UA: " .. ru .. " / " .. ua)
    -- Share: one line to the chosen chat, a whisper needs a name, locked badges can't be shared
    local n0 = #sent
    CraftifyDB.achChan = "PARTY"; ns.AchShare("master197")
    check(sent[#sent] == "PARTY|[Craftify] Achievement: Master Tailor — 3 characters", "Share posts one line to the chosen chat")
    CraftifyDB.achChan, CraftifyDB.achWhisper = "WHISPER", ""; ns.AchShare("master197")
    check(#sent == n0 + 1, "whisper without a name: nothing sent")
    CraftifyDB.achWhisper = "Friend"; ns.AchShare("master197")
    check(sent[#sent]:find("^WHISPER|.*|Friend$") ~= nil and not ns.AchShare("dynasty"), "whisper to the typed name; a locked badge is not shared")
    -- per type: skill on an alt, money across characters, crafts + green streak + midnight, writ orders, stages
    p.chars["Alt1-Forever"].sk[171] = 300; p.chars["Alt2-Forever"].spent = 1000 * 10000
    ns.AchEvaluate()
    check(CraftifyDB.ach.master171 and CraftifyDB.ach.wholesale1 and not CraftifyDB.ach.wholesale2, "skill on an alt: Master Alchemist; 1000g of route buys: Wholesaler I")
    p.crafts = 995
    GetGameTime = function() return 0, 30 end
    for i = 1, 5 do ns.Log({ k = "craft", spell = 2387, line = 197, before = 100 + i, after = 101 + i, colour = "green" }) end
    GetGameTime = nil
    check(CraftifyDB.ach.hammer1 and CraftifyDB.ach.lucky and CraftifyDB.ach.midnight and p.crafts == 1000, "1000 crafts, 5 green skill-ups in a row, a craft after midnight")
    local writ, savedWrits = next(ns.WRITS), ns.WRITS
    if not writ then writ = 99999; ns.WRITS = { [writ] = { 0, 0, 1 } } end -- clean build: no writ data bundled; a stand-in order for the rule
    for _ = 1, 10 do fire("QUEST_TURNED_IN", writ) end
    ns.WRITS = savedWrits
    check(CraftifyDB.ach.contractor and p.orders >= 10, "10 writ orders: Contractor") -- (the fake frame list holds a frame once per event it registered)
    CraftifyCharDB.achPlan = nil
    CraftifyCharDB.quest = { [197] = { t = NOW - 100, from = 200, to = 225 } }
    CraftifyDB.log[#CraftifyDB.log + 1] = { k = "route", line = 197, t = NOW - 50, why = "bags changed", old = "3915-210 8762-225", new = "3914-225" }
    CraftifyCharDB.achTrips = { { t = NOW - 40, z = 1446, spent = true } }
    ns.OnQuestDone({ line = 197, from = 200, to = 225, spent = 100, estimate = 200 })
    check(CraftifyDB.ach.onetrip and not CraftifyDB.ach.nodetour and not CraftifyDB.ach.bythebook, "stage with one Tanaris trip (bought there) and a replan: One Trip only")
    -- an old purse-delta record (negative spend) at 300 proves nothing about the money
    CraftifyCharDB.quest[185] = { t = NOW - 100, from = 225, to = 300 }
    ns.OnQuestDone({ line = 185, from = 225, to = 300, spent = -201191, estimate = 5000 })
    ns.OnQuestDone({ line = 185, from = 290, to = 300, estimate = 5000 }) -- spend unknown
    check(not CraftifyDB.ach.nocopper, "negative / unknown stage spend never unlocks Not a Copper Wasted")
    NOW = NOW + 1000
    -- a step finishing at a skill-up, a "kept" hysteresis note, a target click and a refused offer are not replans
    CraftifyDB.log[#CraftifyDB.log + 1] = { k = "route", line = 197, t = NOW - 60, why = "skill 280", old = "8782-280 8804-300", new = "8804-300" }
    CraftifyDB.log[#CraftifyDB.log + 1] = { k = "route", line = 197, t = NOW - 55, why = "hysteresis", rule = "hysteresis: kept (gain under switching cost)", new = "x" }
    CraftifyDB.log[#CraftifyDB.log + 1] = { k = "route", line = 197, t = NOW - 52, why = "target changed", old = "8804-300", new = "8804-290" }
    CraftifyDB.log[#CraftifyDB.log + 1] = { k = "route", line = 197, t = NOW - 51, why = "you asked", rule = "offer kept my plan" }
    CraftifyCharDB.quest = { [197] = { t = NOW - 100, from = 275, to = 300 } }
    ns.OnQuestDone({ line = 197, from = 275, to = 300, spent = 150, estimate = 100 })
    check(CraftifyDB.ach.nodetour and CraftifyDB.ach.bythebook and CraftifyDB.ach.nocopper, "stage without trips or replans: No Detours, By the Book; 300 under the plan: Not a Copper Wasted")
    -- a new character seen for the first time: its old 300 is history (silent); toasts off: no toast at all
    for _ = 1, 3 do NOW = NOW + 61; runTimers() end -- the stage unlocks' guild line waits for its minute
    local n1 = #sent
    UnitName = function() return "Newbie" end
    GetProfessionInfo = function() return "Engineering", 0, 300, 300, 0, 0, 202 end
    CraftifyDB.achToasts = false; T:Hide()
    ns.AchRefresh(); NOW = NOW + 61; runTimers()
    check(CraftifyDB.ach.master202 and #sent == n1 and not T:IsShown(), "an alt's first login: its 300 unlocks silently, no toast with toasts off ("
        .. tostring(CraftifyDB.ach.master202 ~= nil) .. " " .. #sent .. "/" .. n1 .. " " .. tostring(T:IsShown()) .. " " .. tostring(sent[#sent]) .. ")")
    p.chars["Alt2-Forever"].sk[356] = 300; ns.AchEvaluate()
    check(CraftifyDB.ach.angler and not T:IsShown(), "toasts off: a fresh unlock shows no toast")
    -- the window: every badge, unlocked ones with Share, the medal in the header
    ns.lastError = nil; ns.AchShow()
    local tile = CraftifyAchievements.tiles[1]
    check(CraftifyAchievements:IsShown() and #CraftifyAchievements.tiles == #ns.ACH and tile.share:IsShown() and ns.Panel.achBtn and ns.lastError == nil, "badge window renders " .. #ns.ACH .. " badges " .. tostring(ns.lastError))
    CraftifyAchievements:Hide()
    -- the medal: an 18 px silver icon 10 px after the title; the longest title in EN/RU/UA still
    -- leaves it clear of the "All" button (its left edge: 576 - 138 - 66)
    local asrc = io.open("Craftify/AchievementsUI.lua"):read("*a")
    check(asrc:find('medal:SetPoint("LEFT", P.title, "RIGHT", 10, 0)', 1, true) and asrc:find("media\\\\medal", 1, true) and not asrc:find("PvPRank09\")\nmedal", 1, true),
        "medal: own icon right after the title, no frame")
    local titleW = 0
    local saveT = ns.Panel.title:GetText()
    for _, lang in ipairs({ "en", "ru", "ua", "de", "fr", "es", "pt" }) do
        ns.SetLang(lang)
        for _, n in pairs(ns.LINE_NAMES) do ns.Panel.title:SetText(ns.Tr(n)); titleW = math.max(titleW, ns.Panel.title:GetStringWidth() or 0) end
        ns.Panel.title:SetText(ns.Tr("Professions")); titleW = math.max(titleW, ns.Panel.title:GetStringWidth() or 0)
    end
    ns.SetLang("en"); ns.Panel.title:SetText(saveT)
    check(16 + 40 + 10 + titleW + 10 + 18 + 8 <= 576 - 138 - 66, "medal clear of the header buttons after the longest title: " .. math.floor(titleW))
    NOW, SendChatMessage, IsInGuild, UnitName, GetRealmName, GetProfessions, GetProfessionInfo = saveNow, saveSend, saveGuild, saveUN, saveRealm, saveGP, saveGPI
    CraftifyCharDB.quest, CraftifyCharDB.achTrips, CraftifyCharDB.achZone, CraftifyCharDB.achPlan = saveQuest, saveTrips, saveZone, savePlan
    CraftifyDB.ach, CraftifyDB.achToasts, CraftifyDB.achChan, CraftifyDB.achWhisper, CraftifyDB.announce = nil, nil, nil, nil, nil
end
-- 88. cases ported from the simulation: a damaged commitment, skill below the commitment, other professions keep theirs,
--     each profession's own last plan, keep making while you hold the raw, paced makes
do
    ns.Select(197)
    local saveRoute, st = CraftifyCharDB.route, ns.state
    CraftifyCharDB.route = { [197] = { committed = { v = ns.COMMIT_V, at = 1, ["until"] = 300, spells = { 2385, 2386 }, from = { 1 }, to = {} } } }
    check(ns.CommitLeft() == nil and CraftifyCharDB.route[197].committed == nil, "a damaged commitment is dropped, not crashed on")
    CraftifyCharDB.route = { [197] = { committed = { v = ns.COMMIT_V, at = st.skill + 50, ["until"] = 300, spells = { 2385 }, from = { 1 }, to = { 300 } } } }
    check(ns.CommitLeft() == nil and CraftifyCharDB.route[197].committed == nil, "skill below where the commitment began (unlearned and back): dropped")
    local keep = { v = ns.COMMIT_V, at = 120, ["until"] = 150, spells = { 3946 }, from = { 120 }, to = { 150 } }
    CraftifyCharDB.route = { [197] = { committed = {} }, [202] = { committed = keep, spells = { 3946 }, first = { 3946, 140 } } }
    ns.ResetRoutes(197)
    check(CraftifyCharDB.route[197] == nil and CraftifyCharDB.route[202].committed == keep and CraftifyCharDB.route[202].spells == nil,
        "a new rule re-plans this profession; another keeps its commitment, loses only its free picks")
    CraftifyCharDB.route = saveRoute
    ns.Recalc()
    check(ns.planOf and ns.planOf[197] == ns.plan, "each profession keeps its own last plan")
    -- bolts memorised as "make" and the cloth in your bags: still made when a scan makes bolts cheaper to buy
    local recipe, bolt, raw
    for _, r in pairs(ns.RECIPES) do
        if r[1] == 197 and not bolt then
            for k = 1, #r[10], 2 do if r[10][k] == 2996 then recipe, bolt = r, 2996 end end
        end
    end
    for _, r in pairs(ns.RECIPES) do if r[1] == 197 and r[2] == 2996 then raw = r[10][1] end end
    if recipe and raw then
        local function src(haveRaw)
            local c = ns.MakeCtx({ faction = "H", now = 0, scanned = { [2996] = { 1, 0 } }, have = function(id) return haveRaw and id == raw and 999 or 0 end })
            c.makeMemo = { [2996] = "make" }
            local _, parts = ns.RecipeCost(recipe, c)
            for _, p in ipairs(parts) do if p.id == 2996 then return p.source end end
        end
        check(src(true) == "craft" and src(false) ~= "craft", "holding the cloth keeps making bolts; without it the cheaper buy wins (" .. tostring(src(true)) .. "/" .. tostring(src(false)) .. ")")
    end
end
-- 89. logbook: step start/end entries, off-plan crafts and buys, price paid vs the plan's, skill counts learned, cap
do
    CraftifyDB.log, CraftifyDB.chanceObs, ns.chanceAdj, ns.stepNow = {}, {}, nil, {}
    local skill = 84
    GetProfessionInfo = function() return "Tailoring", 0, skill, 150, 0, 0, 197 end
    ns.plan = nil; CraftifyCharDB.route = {}; ns.Select(197); ns.SetTarget(150)
    local L = CraftifyDB.log
    local function last(k) for i = #L, 1, -1 do if L[i].k == k then return L[i] end end end
    local st = ns.plan.steps[1]
    ns.lastSkill[197] = 84
    ns.OnCraft(st.spell, "g1"); skill = 85; runTimers()
    local s0, c0 = last("step"), last("craft")
    check(s0 and s0.ph == "start" and s0.spell == st.spell and s0.x == st.crafts and type(s0.c) == "number" and c0 and c0.off == nil and ns.stepNow[197].done == 1,
        "logbook: a step starts with the plan's crafts and gold, its craft counts and is on-plan")
    local onRoute = {}
    for _, s in ipairs(ns.plan.steps) do onRoute[s.spell] = true end
    for _, it in ipairs(ns.plan.shopping) do if it.spell then onRoute[it.spell] = true end end
    local stray
    for _, spell in ipairs(ns.LineSpells(197)) do if not onRoute[spell] then stray = spell; break end end
    ns.OnCraft(stray, "g2"); runTimers()
    check(last("craft").off == 1 and ns.stepNow[197].done == 1, "logbook: a recipe outside the step is an off-plan craft")
    -- the plan moves on: the next craft closes the step with its crafts and the reagents still owned
    local save = ns.plan.steps[1]
    ns.plan.steps[1] = { spell = stray, from = 85, to = 90, crafts = 7, unit = 100, learn = 0 }
    ns.OnCraft(save.spell, "g3"); runTimers()
    local e, s1
    for _, x in ipairs(L) do if x.k == "step" and x.ph == "end" then e = x end; if x.k == "step" and x.ph == "start" and x.spell == stray then s1 = x end end
    local reg = ns.RECIPES[save.spell][10][1]
    check(e and e.spell == save.spell and e.done == 2 and e.mats and e.mats[reg] == ns.Have(reg) and s1 and s1.x == 7 and s1.c == 700,
        "logbook: the step ends with crafts done (the finishing craft included) and mats left; the next starts with its plan")
    ns.plan.steps[1] = save
    -- purchases: the spend entry has units + the plan's unit price; an auction buy of an item off the list is marked
    local it
    for _, x in ipairs(ns.plan.shopping) do if x.source ~= "craft" then it = x; break end end
    local j = ns.Journey(197, true)
    local done = j.done
    j.done = nil -- an earlier test finished this journey
    ns.JourneySpend(197, "ah", 1234, it.id, 5)
    j.done = done
    local sp = last("spend")
    check(sp and sp.n == 5 and sp.e == it.price and sp.c == 1234, "logbook: a purchase logs units, paid total and the plan's expected unit price")
    ns.PendingBuy(it.id, 2); ns.OnBought()
    check(last("buy").src == "ah" and last("buy").off == nil, "logbook: an auction buy from the list is on-plan")
    ns.PendingBuy(159, 3); ns.OnBought() -- Refreshing Spring Water: not a tailoring material on this list
    check(last("buy").id == 159 and last("buy").off == 1, "logbook: an auction buy not on the list is off-plan")
    check(ns.IsLineMat(2589, 197) and not ns.IsLineMat(159, 197), "logbook: off-plan vendor buys only for the profession's materials")
    -- the crafts above taught the skill-up counts (the first one was yellow/green or orange: only yellow/green counts)
    local n = 0
    for _, b in pairs(CraftifyDB.chanceObs[197] or {}) do n = n + b[1] end
    local expect = 0
    for _, x in ipairs(L) do if x.k == "craft" and x.chance > 0 and x.chance < 100 and x.after >= x.before then expect = expect + 1 end end
    check(n == expect, "logbook: yellow/green crafts counted for chance learning (" .. n .. ")")
    -- the cap: the 1500 newest, trimmed in one pass every 200; older sales stay 30 days (the sell-through reads 14)
    ns.Log({ k = "sold", id = 1, n = 1 }); local sale = CraftifyDB.log[#CraftifyDB.log]
    ns.Log({ k = "sold", id = 2, n = 1 }); CraftifyDB.log[#CraftifyDB.log].t = time() - 31 * 86400
    for i = 1, 1701 do ns.Log({ k = "x" }) end
    local LG, keptSale, oldSale, xs = CraftifyDB.log, false, false, 0
    for _, e in ipairs(LG) do if e == sale then keptSale = true elseif e.k == "sold" and e.id == 2 then oldSale = true elseif e.k == "x" then xs = xs + 1 end end
    check(#LG <= 1700 and xs >= 1500 and LG[#LG].k == "x" and keptSale and not oldSale, "logbook: 1500 newest + recent sales kept, older entries go (" .. #LG .. ")")
    CraftifyDB.log, CraftifyDB.chanceObs, ns.chanceAdj, ns.stepNow = {}, nil, nil, {}
    CraftifyCharDB.mail = nil
end
-- 90. crafting time: only cast time of the profession's recipes, batch casts without the gaps, failed and
--     interrupted casts not counted, split by stage; crafts + points from the craft log; the report window renders
do
    local saveGT, saveQ, gt = GetTime, CraftifyCharDB.quest, 100
    GetTime = function() return gt end
    GetProfessionInfo = function() return "Tailoring", 0, 84, 150, 0, 0, 197 end
    ns.Select(197)
    CraftifyCharDB.craftTime = nil
    CraftifyCharDB.quest = { [197] = { from = 84, to = 100, spent = 0, t = time() } }
    local sp = ns.plan.steps[1].spell
    local function cast(e, at, guid, spell) gt = at; ns.CraftCastEvent(e, "player", guid, spell or sp) end
    fire("UNIT_SPELLCAST_START", "player", "c1", sp); gt = 103; fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c1", sp) -- 3 s, through the event frame
    cast("UNIT_SPELLCAST_START", 103.2, "c2"); cast("UNIT_SPELLCAST_SUCCEEDED", 106.2, "c2") -- a Create All batch: 3 + 3, the gaps don't count
    cast("UNIT_SPELLCAST_START", 106.4, "c3"); cast("UNIT_SPELLCAST_SUCCEEDED", 109.4, "c3")
    cast("UNIT_SPELLCAST_START", 110, "c4"); cast("UNIT_SPELLCAST_INTERRUPTED", 111, "c4"); cast("UNIT_SPELLCAST_SUCCEEDED", 112, "c4")
    cast("UNIT_SPELLCAST_START", 120, "c5"); cast("UNIT_SPELLCAST_FAILED", 121, "c5")
    cast("UNIT_SPELLCAST_START", 130, "c6", 133); cast("UNIT_SPELLCAST_SUCCEEDED", 132, "c6", 133) -- not a recipe
    ns.CraftCastEvent("UNIT_SPELLCAST_START", "party1", "c7", sp); gt = 140; ns.CraftCastEvent("UNIT_SPELLCAST_SUCCEEDED", "party1", "c7", sp)
    local ct = ns.CraftTimeOf(197)
    check(ct and math.abs(ct.sec - 9) < 1e-6, "craft time: 3 casts = 9 s; batch gaps, interrupted, failed, other spells and units not counted (" .. tostring(ct and ct.sec) .. ")")
    ns.Log({ k = "craft", line = 197, spell = sp, before = 84, after = 85 }); ns.Log({ k = "craft", line = 197, spell = sp, before = 85, after = 85 })
    CraftifyCharDB.quest[197] = { from = 100, to = 125, spent = 0, t = time() } -- the next stage
    cast("UNIT_SPELLCAST_START", 200, "c8"); cast("UNIT_SPELLCAST_SUCCEEDED", 202, "c8")
    ns.Log({ k = "craft", line = 197, spell = sp, before = 100, after = 101 })
    local s1, s2 = ct.stages[1], ct.stages[2]
    check(#ct.stages == 2 and s1.from == 84 and math.abs(s1.sec - 9) < 1e-6 and s1.n == 2 and s1.ups == 1 and s2.from == 100 and math.abs(s2.sec - 2) < 1e-6 and s2.n == 1
        and ct.n == 3 and ct.ups == 2 and math.abs(ct.sec - 11) < 1e-6, "craft time: split by stage (84-100: 9 s, 2 crafts, 1 point; 100-125: 2 s)")
    local me
    for _, per in pairs(CraftifyDB.ledger or {}) do if per[197] and per[197].sec and per[197].sec > 10 then me = per[197] end end -- (other test characters too)
    check(me and math.abs(me.sec - 11) < 1e-6 and me.n == 3, "craft time: mirrored account-wide for the all-characters total")
    ns.lastError = nil
    ns.ReportShow()
    check(ns.lastError == nil and CraftifyReport:IsShown() and ns.Panel.reportBtn ~= nil, "profession report: opens from the header icon and renders " .. tostring(ns.lastError))
    CraftifyReport:Hide()
    GetTime, CraftifyCharDB.quest = saveGT, saveQ
end
-- 91. cooldown crafts (Cooldowns.lua): the unlock group appears at the recipe's skill, once, under the work, route unchanged;
--     timers per character (account-wide) stored from the client and expiring; the ready line said once; value math
do
    local saveGP, saveUN, saveRN, saveTime, savePrint, saveSpellCD = GetProfessionInfo, UnitName, GetRealmName, time, print, C_Spell.GetSpellCooldown
    local saveKnown, saveScan, savePlanOf, saveCD, saveRemind = CraftifyCharDB.known, CraftifyDB.scanned, ns.planOf, CraftifyDB.cooldowns, CraftifyDB.cdRemind
    local now, said = NOW, {}
    time = function() return now end
    UnitName, GetRealmName = function() return "Main" end, function() return "Realm" end
    print = function(s) if tostring(s):find("cooldown ready", 1, true) then said[#said + 1] = s end end -- (other modules print too)
    CraftifyCharDB.known = {}; CraftifyCharDB.route = {}
    GetProfessionInfo = function() return "Tailoring", 0, 229, 300, 0, 0, 197 end
    ns.Select(197); ns.SetTarget(300)
    local function unlocks(skill, known)
        ns.questCache = nil
        local q = ns.BuildQuest({ skill = skill, max = 300, level = 60, zone = "Orgrimmar", faction = "H", known = known or {},
            have = function() return 0 end, owned = function() return 0 end, inMail = function() return 0 end, inBags = function() return 0 end })
        local n = 0
        for _, o in ipairs(q and q.cooldowns or {}) do if o.spell == 18560 then n = n + 1 end end
        for _, o in ipairs(q and q.objectives or {}) do assert(o.kind ~= "cooldown", "never among the route's objectives") end
        return n, q
    end
    local n229, n230, nKnown = unlocks(229), unlocks(230), unlocks(240, { [18560] = true })
    check(n229 == 0 and n230 == 1 and nKnown == 0, "cooldown unlock: Mooncloth from skill 230, once, gone when known (" .. n229 .. ", " .. n230 .. ", " .. nKnown .. ")")
    local onRoute = false
    for _, s in ipairs(ns.plan.steps) do onRoute = onRoute or ns.RECIPES[s.spell].cooldown == true end
    check(not onRoute, "cooldown unlock: the route itself never crafts a cooldown recipe")
    -- the quest page: the group under the objectives, its text with the moonwell and Felcloth
    ns.state.skill, ns.state.max = 230, 300; ns.questCache = nil
    local P = ns.Panel; P:Show(); P.overview, P.picked, P.tab, P.offset = false, true, "quest", 0; ns.lastError = nil; P.Render()
    local lastObj, head, text = 0, nil, nil
    for i, d in ipairs(P.lastItems or {}) do
        if d.kind == "qobj" then lastObj = i end
        if d.kind == "head" and d.text == "Optional: unlock a cooldown" then head = i end
        if head and i == head + 1 then text = d.text end
    end
    check(ns.lastError == nil and head and head > lastObj and text and text:find("Unlock a cooldown: learn", 1, true) and text:find("moonwell", 1, true) and text:find("Felcloth", 1, true),
        "cooldown unlock: an optional group under the objectives: " .. tostring(text) .. " " .. tostring(ns.lastError))
    -- timers: the client's cooldown after a cast, an alt's from the account file, expiry, one ready line
    CraftifyDB.cooldowns = { ["Alt-Realm"] = { name = "Alt", [17187] = { t = now + 86400 + 4 * 3600 } } }
    C_Spell.GetSpellCooldown = function(id) return id == 18560 and { startTime = NOW - 10, duration = 4 * 86400 } or { startTime = 0, duration = 0 } end
    ns.CooldownScan(18560)
    local mine = CraftifyDB.cooldowns["Main-Realm"]
    check(mine and mine[18560] and mine[18560].t == now + 4 * 86400 - 10 and mine.name == "Main", "cooldown timer: stored from the client as an expiry time, per character")
    local line = ns.CooldownLine()
    check(line == "Arcanite Bar in 1d 4h (Alt)  ·  Mooncloth in 3d 23h (Main)", "cooldown line: soonest first, every character: " .. tostring(line))
    do -- a dropped profession loses its timer, but not while the game has no profession data yet (login)
        local saveGPc, saveSkill, saveKnownC = GetProfessions, ns.Skill, CraftifyCharDB.known
        ns.Skill, CraftifyCharDB.known = function() return 0 end, {}
        GetProfessions = function() return nil end
        ns.CooldownScan()
        local kept = CraftifyDB.cooldowns["Main-Realm"][18560] ~= nil
        GetProfessions = function() return 1, 2 end
        ns.CooldownScan()
        local gone = CraftifyDB.cooldowns["Main-Realm"][18560] == nil
        GetProfessions, ns.Skill, CraftifyCharDB.known = saveGPc, saveSkill, saveKnownC
        ns.CooldownScan(18560) -- back for the checks below
        check(kept and gone, "cooldown timers: kept while no profession data is in, dropped with the profession")
    end
    now = now + 86400 + 4 * 3600
    ns.CooldownTick(); ns.CooldownTick()
    check(#said == 1 and said[1]:find("Arcanite Bar (Alt)", 1, true) and ns.CooldownLine():find("Arcanite Bar ready (Alt)", 1, true), "cooldown ready: one chat line, said once: " .. tostring(said[1]))
    -- at login on Main, the Alt's ready Arcanite shows again (on screen too); Main's own running one doesn't
    local alerts, saveAlert = {}, ns.CooldownAlert
    ns.CooldownAlert = function(t) alerts[#alerts + 1] = t end
    local ll = ns.CooldownLoginLine()
    ns.CooldownAlert = saveAlert
    check(ll and ll:find("Arcanite Bar (Alt)", 1, true) and not ll:find("Mooncloth", 1, true) and alerts[1] == ll, "login: ready on other characters, on screen: " .. tostring(ll))
    -- the reminder card: shown out of combat, waits for the fight to end, 10-minute repeat, "Don't remind" until the next use
    local saveIC = InCombatLockdown
    InCombatLockdown = function() return true end
    check(ns.CooldownRemind(true) == nil, "reminder card: not in combat")
    InCombatLockdown = function() return false end
    local C = ns.CooldownAfterCombat() or _G.CraftifyCDToast
    local l1 = C and C.lines[1]._text or ""
    check(C and C:IsShown() and l1:find("On Alt: Arcanite Bar", 1, true) and l1:find("Log in", 1, true) and C.head._text:find("Craftify", 1, true),
        "reminder card: after the fight, names the alt and says log in: " .. l1)
    check(ns.CooldownCardLine({ char = "Main-Realm", name = "Main", spell = 17187 }):find("On this character", 1, true), "reminder card: your own character's line")
    C:Hide(); check(ns.CooldownRemind() == nil, "reminder card: OK hides it until 10 minutes pass")
    now = now + 601; check(ns.CooldownRemind() ~= nil, "reminder card: back after 10 minutes")
    C.stop._scripts.OnClick(C.stop); now = now + 601
    check(ns.CooldownRemind() == nil and not C:IsShown(), "reminder card: Don't remind silences it")
    ns.CooldownStore(17187, 0, CraftifyDB.cooldowns["Alt-Realm"])
    check(CraftifyDB.cooldowns["Alt-Realm"][17187].quiet == true, "reminder card: re-reading a ready cooldown keeps Don't remind")
    InCombatLockdown = saveIC
    -- choose which cooldowns remind; hourly Iron to Gold is off by default, Arcanite on
    check(ns.CooldownRemindOn(17187) and not ns.CooldownRemindOn(11479), "remind choice: day-long Arcanite on, hourly Gold off by default")
    ns.CooldownSetRemind(17187, false)
    check(not ns.CooldownRemindOn(17187) and ns.CooldownLoginLine() == nil, "remind choice: Arcanite off -> no login line for it")
    local pk = ns.CooldownPicker(UIParent)
    check(pk and pk.rows[1] and pk.rows[1]:IsShown(), "remind choice: the picker lists the known cooldowns")
    pk.rows[1]._scripts.OnClick(pk.rows[1]); check(ns.CooldownRemindOn(17187) or ns.CooldownRemindOn(18560) ~= true, "remind choice: a click toggles")
    ns.CooldownPicker(UIParent) -- closes
    CraftifyDB.cdPick = nil
    ns.CooldownAlert = function() end
    CraftifyDB.cdRemind = false; now = now + 4 * 86400
    local quiet = ns.CooldownTick()
    check(#said == 1 and quiet[1] and quiet[1]:find("Mooncloth", 1, true), "cooldown reminders off: no chat line")
    CraftifyDB.cdRemind = nil
    ns.CooldownStore(18560, 0); check(#ns.CooldownTick() == 0 and #said == 1, "a cooldown seen ready isn't announced")
    ns.CooldownAlert = saveAlert
    -- value: the product at the auction minus the reagents, per use and per week (Mooncloth: one use in 7 days)
    CraftifyDB.scanned = { [14342] = { 50000, now }, [14256] = { 10000, now } }; ns.PricesChanged()
    -- (the clean data's Tailoring route on screen buys Mooncloth itself -> "keep"; this check is about selling it)
    local savePlan, saveP2 = ns.plan, ns.planOf; ns.plan, ns.planOf = nil, nil
    local v = ns.CooldownValue(18560, ns.Ctx())
    ns.plan, ns.planOf = savePlan, saveP2
    local sells = (ns.ITEMS[14342] and ns.ITEMS[14342][4] or 0) >= 1
    local fel = ns.Ctx().buy(14256) -- 1g from the check, or a vendor's 80s (clean data: the classic Felwood vendor, limited)
    check(v.ah == 50000 and v.cost == 2 * fel and v.profit == 47500 - 2 * fel and v.week == v.profit and v.advice == (sells and "sell" or "guild"),
        string.format("cooldown value: 5g x 0.95 - 2 Felcloth (%s each) a use, the same a week (%s, %s)", tostring(fel), tostring(v.profit), tostring(v.advice)))
    ns.planOf = { [165] = { shopping = { { id = 14342 } } } }
    check(ns.CooldownValue(18560, ns.Ctx()).advice == "keep", "cooldown value: another profession on the account uses it: keep")
    ns.planOf = savePlanOf
    local a = ns.CooldownValue(17187, ns.Ctx())
    check(a and (a.week == nil or a.week == a.profit * 3), "arcanite: a 2-day cooldown counts 3 uses a week")
    P.overview = true; ns.lastError = nil; P.Render(); runTimers()
    local ov
    for _, d in ipairs(P.lastItems or {}) do if d.kind == "head" and d.text == "Cooldowns" then ov = d end end
    check(ns.lastError == nil and ov and ov.tipText:find("Mooncloth: AH", 1, true), "overview: a Cooldowns line with the values in its tooltip " .. tostring(ns.lastError))
    P.overview = false
    GetProfessionInfo, UnitName, GetRealmName, time, print, C_Spell.GetSpellCooldown = saveGP, saveUN, saveRN, saveTime, savePrint, saveSpellCD
    CraftifyCharDB.known, CraftifyDB.scanned, CraftifyDB.cooldowns, CraftifyDB.cdRemind = saveKnown, saveScan, saveCD, saveRemind
    ns.PricesChanged(); ns.questCache = nil
end
-- 91b. a player at Alchemy 300/300: the route is done, the Quest tab shows "Profession mastered" with the transmute unlocks
--      (Recipe: Transmute Arcanite from Alchemist Pestlezugg), the Philosopher's Stone recipe and reagents, then the timer
--      once Arcanite is known and on cooldown; the tracker carries it; Leveling points to it
do
    local saveGP, saveUN, saveRN, saveKnown, saveCD, saveHave, saveTrack = GetProfessionInfo, UnitName, GetRealmName, CraftifyCharDB.known, CraftifyDB.cooldowns, ns.Have, CraftifyCharDB.track
    UnitName, GetRealmName = function() return "Main" end, function() return "Realm" end
    CraftifyCharDB.known = {}; CraftifyCharDB.route = {}; CraftifyDB.cooldowns = {}
    ns.Have = function() return 0 end
    GetProfessionInfo = function() return "Alchemy", 0, 300, 300, 0, 0, 171 end
    ns.Select(171); ns.SetTarget(300)
    ns.state.skill, ns.state.max = 300, 300; ns.questCache = nil
    local P = ns.Panel
    local function page(tab)
        P:Show(); P.overview, P.picked, P.tab, P.offset = false, true, tab, 0; ns.lastError = nil; P.Render()
        local all = {}
        for _, d in ipairs(P.lastItems or {}) do all[#all + 1] = (d.kind or "") .. ":" .. tostring(d.text) end
        return table.concat(all, "\n")
    end
    check(ns.BuildQuest() == nil and ns.Mastered() ~= nil, "mastered: 300/300 has no quest but a mastered state")
    local s = page("quest")
    check(ns.lastError == nil and s:find("head:Profession mastered", 1, true) and s:find("17187 from Alchemist Pestlezugg, Tanaris (5g)", 1, true) and s:find("Arcane Crystal", 1, true)
        and s:find("Recipe: Philosopher's Stone from Alchemist Pestlezugg", 1, true)
        and s:find("Philosopher's Stone", 1, true) and s:find("Purple Lotus", 1, true) and s:find("Black Vitriol", 1, true),
        "mastered: the Quest tab lists the transmute unlocks and how to make the Philosopher's Stone " .. tostring(ns.lastError) .. "\n" .. s)
    s = page("route")
    check(ns.lastError == nil and s:find("Mastered — see cooldowns in the Quest tab.", 1, true), "mastered: Leveling points to the Quest tab " .. s)
    -- Arcanite known, the stone in the bags, the transmute on cooldown: a timer row, no unlock or stone row for it
    CraftifyCharDB.known = { [11459] = true, [17187] = true }
    ns.Have = function(id) return id == 9149 and 1 or 0 end
    CraftifyDB.cooldowns = { ["Main-Realm"] = { name = "Main", [17187] = { t = NOW + 86400 + 4 * 3600 } } }
    ns.questCache = nil
    s = page("quest")
    check(ns.lastError == nil and s:find("head:Cooldown timers", 1, true) and s:find("ready in 1d 4h", 1, true) and not s:find("these crafts need it", 1, true)
        and not s:find("Arcane Crystal", 1, true), "mastered: Arcanite known and on cooldown shows its timer " .. s)
    CraftifyCharDB.track = true; ns.lastError = nil; ns.TrackerUpdate()
    local body = CraftifyTracker.body:GetText() or ""
    check(ns.lastError == nil and CraftifyTracker:IsShown() and body:find("1d 4h", 1, true) and (CraftifyTracker.title:GetText() or ""):find("mastered", 1, true),
        "mastered: the tracker shows the cooldowns when tracked: " .. body)
    CraftifyCharDB.track = nil; ns.TrackerUpdate()
    check(not CraftifyTracker:IsShown(), "mastered: untracked, the tracker stays hidden")
    GetProfessionInfo, UnitName, GetRealmName, CraftifyCharDB.known, CraftifyDB.cooldowns, ns.Have, CraftifyCharDB.track = saveGP, saveUN, saveRN, saveKnown, saveCD, saveHave, saveTrack
    ns.questCache = nil
end
-- 92. a player at Alchemy 75: (a) a trainer whose complete list lacks a recipe isn't sent to for it (ranks keep the old rule);
--     (b) a learn row above your skill sits by its craft row, "from skill N", never the current row; (c) a step passed with
--     other recipes shows as skipped, its learn row "not needed"; (d) kept-for-later rows have their own folded section
do
    local saveSaw, saveGP, saveKnown, saveRoute, saveQuest = CraftifyDB.trainerSaw, GetProfessionInfo, CraftifyCharDB.known, CraftifyCharDB.route, CraftifyCharDB.quest
    CraftifyDB.trainerSaw = nil
    local saveHZ = ns.HereZone; ns.HereZone = function() return "Orgrimmar" end
    local function who() local t = ns.NearestTrainers(171, 55, 1, 1244645)[1]; return t and t[7] end
    local before = who()
    CraftifyDB.trainerSaw = { [11046] = { spells = {}, ranks = {}, line = 171, skill = 75, avail = true, unavail = true } }
    local w1 = who()
    CraftifyDB.trainerSaw[3347] = { spells = { [1244645] = true }, ranks = {}, line = 171, skill = 90, avail = true, unavail = false }
    local w2 = who()
    CraftifyDB.trainerSaw[11046] = { spells = {}, ranks = {}, line = 171, skill = 50, avail = true, unavail = false } -- seen below its skill: no proof
    CraftifyDB.trainerSaw[3347] = nil
    local w3 = who()
    check(before == 11046 and w1 == 3347 and w2 == 3347 and w3 == 11046, "trainer per recipe: Whuut's complete list (another character's) lacks it -> Yelmak first; seen teaching it -> Yelmak; seen below its skill -> no proof ("
        .. tostring(before) .. ", " .. tostring(w1) .. ", " .. tostring(w2) .. ", " .. tostring(w3) .. ")")
    -- every Horde trainer of Troll's Blood Elixir "lacks" it (an alt who knew it saw their lists): still one to send you to
    CraftifyDB.trainerSaw = { [4611] = { spells = {}, ranks = {}, line = 171, skill = 225, avail = true, unavail = true },
                              [1386] = { spells = {}, ranks = {}, line = 171, skill = 300, avail = true, unavail = true } }
    local all = ns.NearestTrainers(171, 180, 3, 3451)
    check(#all > 0, "all trainers 'lack' a recipe (account-wide lists from an alt who knew it): they stay listed, never a dead click")
    -- the same lists seen by YOU: proof, no fallback; a recipe with a recipe item moves to it (Elixir of Lesser Fortitude 3450)
    local saveGuid = UnitGUID; UnitGUID = function(u) return u == "player" and "Player-1-ME" or nil end
    local fort = ns.RECIPES[3450]; local fortHow = { fort[8], fort[9] }
    CraftifyDB.trainerSaw = {}
    for _, t in ipairs(ns.TRAINERS[171]) do
        CraftifyDB.trainerSaw[t[7]] = { spells = {}, ranks = {}, line = 171, skill = 225, avail = true, unavail = true, who = "Player-1-ME" }
    end
    local mine = ns.NearestTrainers(171, fort[4], 3, 3450)
    local gone = ns.TrainerGone(3450, fort, "H")
    ns.ApplyTrainerGone()
    check(#mine == 0 and gone and fort[8] == "i" and fort[9] == 3830, "every trainer seen by you without it: no trainer, and it's learned from Recipe: Elixir of Lesser Fortitude (" .. tostring(#mine) .. ", " .. tostring(fort[8]) .. ")")
    fort[8], fort[9] = fortHow[1], fortHow[2]
    local tb = ns.RECIPES[3451]
    check(tb[8] == "i" and tb[9] == 3831, "Troll's Blood Elixir is a recipe item on Forever, not a trainer recipe")
    UnitGUID = saveGuid
    CraftifyDB.trainerSaw = nil; ns.HereZone = saveHZ
    -- (b) Alchemy 75: Elixir of Minor Fortitude 75-85, then Lesser Discolored Healing Potion 85-90 (orange 55, the trainer wants 85)
    GetProfessionInfo = function() return "Alchemy", 0, 75, 150, 0, 0, 171 end
    -- clean data: the potion's source isn't collected yet ("?"); the case as seen in game: a trainer recipe, orange 55,
    -- the trainer asks 85 (the requirement a source row carries), 90c
    local potR = ns.RECIPES[1244645]; local saveHow, saveSrc = { potR[4], potR[8], potR[9] }, ns.Sources[1244645]
    potR[4], potR[8], potR[9] = 55, "t", 90; ns.Sources[1244645] = { r = 85 }
    CraftifyCharDB.route = {}; ns.Select(171); ns.SetTarget(150)
    CraftifyCharDB.known = { [2334] = true }
    ns.plan.steps = { { spell = 2334, from = 75, to = 85, crafts = 14, mean = 12, net = 0, unit = 0, learn = 0 },
                      { spell = 1244645, from = 85, to = 90, crafts = 7, mean = 6, net = 0, unit = 0, learn = 90 } }
    ns.questCache = nil
    local me = { skill = 75, max = 150, level = 60, zone = "Orgrimmar", faction = "H", known = CraftifyCharDB.known,
                 have = function() return 0 end, owned = function() return 0 end, inMail = function() return 0 end, inBags = function() return 0 end }
    local q = ns.BuildQuest(me)
    local iLearn, iCraft, iErr, learn = nil, nil, 0, nil
    for i, o in ipairs(q.objectives) do
        if o.kind == "learn" and o.spell == 1244645 then iLearn, learn = i, o end
        if o.kind == "craft" and o.spell == 1244645 then iCraft = i end
        if o.kind == "vendor" or o.kind == "ah" or o.kind == "rank" then iErr = math.max(iErr, i) end
    end
    check(learn and learn.at == 85 and not learn.isNext and iLearn > iErr and (not iCraft or iLearn < iCraft) and ns.QuestText(learn):find("(from skill 85)", 1, true),
        "learn above your skill: by its craft row, \"from skill 85\", not the current row: " .. (learn and ns.QuestText(learn) or "none") .. " @" .. tostring(iLearn) .. "/" .. tostring(iCraft))
    local pot, early = nil, false
    for _, o in ipairs(q.objectives) do
        if o.kind == "craft" and o.spell == 1244645 then pot = o end
        if (o.kind == "vendor" or o.kind == "ah") and (o.id == 730 or o.id == 2450) then early = true end
    end
    check(pot and pot.buyAt == 85 and not early and ns.QuestText(pot):find("buy its materials when you reach 85", 1, true),
        "a later short step's mats are bought when it starts, not up front: " .. (pot and ns.QuestText(pot) or "none"))
    -- (c) at 90 with the potion never learned: the remembered rows end as skipped / not needed
    ns.state.skill, ns.state.max = 90, 150
    CraftifyCharDB.route[171] = { committed = { spells = { 2334 }, from = { 90 }, to = { 100 }, ["until"] = 100, t = time(), v = ns.COMMIT_V, at = 75 } }
    ns.plan.steps = { { spell = 2334, from = 90, to = 100, crafts = 20, mean = 18, net = 0, unit = 0, learn = 0 } }
    ns.plan.shopping = ns.Shopping(ns.plan.steps, ns.plan.ctx) -- the shopping of these steps (the clean data's real route uses Briarthorn later)
    CraftifyCharDB.quest = { [171] = { from = 75, to = 100, t = time(), rows = { { "learn", nil, 1244645 }, { "craft", nil, 1244645, 90 } } } }
    ns.questCache = nil
    local q2 = ns.BuildQuest()
    local sc, sl
    for _, o in ipairs(q2 and q2.objectives or {}) do
        if o.spell == 1244645 and o.kind == "craft" then sc = o end
        if o.spell == 1244645 and o.kind == "learn" then sl = o end
    end
    check(sc and sc.skipped and sl and sl.skipped and ns.QuestText(sc):find("skipped, 90 reached with other recipes", 1, true) and ns.QuestText(sl):find("not needed", 1, true),
        "a step passed with other recipes: skipped, its learn row not needed: " .. (sc and ns.QuestText(sc) or "none"))
    -- its leftovers sorted at once: Murloc Eye planned by another profession -> kept; Briarthorn used by nothing -> sell
    local savePO = ns.planOf
    ns.planOf = { [202] = { shopping = { { id = 730 } } } }
    bags[730], bags[2450] = 3, 4
    ns.questCache = nil
    local q3, eye, thorn = ns.BuildQuest(), nil, nil
    for _, o in ipairs(q3 and q3.objectives or {}) do
        if o.kind == "sell" and o.id == 730 then eye = o end
        if o.kind == "sell" and o.id == 2450 then thorn = o end
    end
    check(eye and eye.keep and thorn and thorn.unused, "skipped step's mats: used elsewhere on the account -> kept, unused -> sell (" .. tostring(eye and eye.keep) .. ", " .. tostring(thorn and thorn.unused) .. ", thorn " .. (thorn and ns.QuestText(thorn) or "none") .. ")")
    bags[730], bags[2450] = nil, nil; ns.planOf = savePO; ns.questCache = nil
    potR[4], potR[8], potR[9] = saveHow[1], saveHow[2], saveHow[3]; ns.Sources[1244645] = saveSrc
    -- (d) two kept-for-later rows: their own folded section, no "sell" header for them
    local P = ns.Panel
    local keepBQ = ns.BuildQuest
    ns.BuildQuest = function() local qq = keepBQ(); qq.objectives[#qq.objectives + 1] = { kind = "sell", keep = 130, id = 2450, need = 12, got = 0, done = false }; qq.bagsShort = true; return qq end
    P:Show(); P.overview, P.picked, P.tab, P.offset, P.keepOpen = false, true, "quest", 0, nil; ns.lastError = nil; P.Render()
    ns.BuildQuest = keepBQ
    local keptHead, sellHead
    for _, d in ipairs(P.lastItems or {}) do
        if d.kind == "head" and d.text:find("Kept for later steps (1)", 1, true) then keptHead = d.text end
        if d.kind == "head" and d.text:find("sell leftovers", 1, true) then sellHead = d.text end
    end
    check(ns.lastError == nil and keptHead and keptHead:find("bags almost full: %d+ slots hold mats for 130%+") and not sellHead,
        "kept rows: their own section, no sell header: " .. tostring(keptHead) .. " / " .. tostring(sellHead) .. " " .. tostring(ns.lastError))
    GetProfessionInfo, CraftifyCharDB.known, CraftifyCharDB.route, CraftifyCharDB.quest, CraftifyDB.trainerSaw = saveGP, saveKnown, saveRoute, saveQuest, saveSaw
    ns.questCache = nil
end
-- 93. a player at Doctor Herbert Halsey (Undercity, Alchemy 131/225): his open list has Fire Oil -> the learn row's teacher is
--     him at once ("Learn Fire Oil here"), the next plan prefers him (trainerSaw); a collected trainer position wins over data
do
    local saveSaw, saveGP, saveKnown, saveRoute, saveQuest, saveHZ, saveF = CraftifyDB.trainerSaw, GetProfessionInfo, CraftifyCharDB.known, CraftifyCharDB.route, CraftifyCharDB.quest, ns.HereZone, ns.Faction
    local saveG, saveNames, saveCol = UnitGUID, names, CraftifyDB.collect
    CraftifyDB.trainerSaw, CraftifyDB.collect = nil, nil
    ns.HereZone, ns.Faction = function() return "Undercity" end, function() return "H" end
    GetProfessionInfo = function() return "Alchemy", 0, 131, 225, 0, 0, 171 end
    CraftifyCharDB.route, CraftifyCharDB.quest, CraftifyCharDB.known = {}, nil, {}
    ns.Select(171); ns.SetTarget(225)
    local steps = { { spell = 7837, from = 131, to = 150, crafts = 20, mean = 19, net = 0, unit = 0, learn = 900 } }
    local function fireOil()
        ns.plan.steps = steps; ns.questCache = nil
        local q = ns.BuildQuest()
        for _, o in ipairs(q and q.objectives or {}) do if o.kind == "learn" and o.spell == 7837 then return o end end
    end
    local o0 = fireOil()
    check(o0 and o0.npc and o0.npc.name == "Doctor Marsh", "Fire Oil before any trainer was opened: the planned Doctor Marsh (" .. tostring(o0 and o0.npc and o0.npc.name) .. ")")
    -- Halsey's window opens: his list has Fire Oil
    UnitGUID = function(u) return u == "npc" and "Creature-0-1-2-3-4611-0000" or nil end
    local saveSS = strsplit
    strsplit = function(sep, s) local t = {}; for p in (s .. sep):gmatch("(.-)" .. sep) do t[#t + 1] = p end; return unpack(t) end
    names = { "Spell 7837", "Spell 3171" }
    local saveAT, navTo = ns.AutoTarget, nil
    ns.AutoTarget = function(npc) navTo = npc and npc.name end
    local halsey; for _, t in ipairs(ns.TRAINERS[171]) do if t[7] == 4611 then halsey = { t[4], t[5] } end end
    ns.plan.steps = steps
    ClassTrainerFrame:Show(); fire("TRAINER_SHOW"); runTimers()
    ns.AutoTarget = saveAT
    check(navTo == "Doctor Herbert Halsey", "trainer open: the arrow / minimap target moves to him without a re-plan (" .. tostring(navTo) .. ")")
    local o1 = fireOil()
    check(o1 and o1.npc and o1.npc.name == "Doctor Herbert Halsey" and o1.here and ns.QuestText(o1):find("^Learn .+ here %(Doctor Herbert Halsey%)$"),
        "trainer open with Fire Oil in its list: the teacher is this trainer, row says 'here': " .. (o1 and ns.QuestText(o1) or "none"))
    fire("TRAINER_CLOSED"); ClassTrainerFrame:Hide()
    local o2 = fireOil()
    check(o2 and o2.npc and o2.npc.name == "Doctor Herbert Halsey" and not o2.here, "window closed: the next plan still prefers the trainer seen teaching it (" .. tostring(o2 and o2.npc and o2.npc.name) .. ")")
    -- a collected position (where you stood when his window opened) wins over the shipped coordinates
    CraftifyDB.collect = { trainers = { [4611] = { name = "Doctor Herbert Halsey", at = { 1458, 47.7, 72.7 } } } }
    ns.ApplyCollectedPlaces()
    local o3 = fireOil()
    for _, t in ipairs(ns.TRAINERS[171]) do if t[7] == 4611 then t[4], t[5] = halsey[1], halsey[2] end end
    check(o3 and o3.npc and o3.npc.x == 47.7 and o3.npc.y == 72.7, "collected trainer position overrides the data: " .. tostring(o3 and o3.npc and o3.npc.x) .. ", " .. tostring(o3 and o3.npc and o3.npc.y))
    -- 94. the next chapter on this trip: Fire Oil 131-165 is cut at 150; its
    --     vials for 150-165 come on this trip's vendor row; Elixir of Fire Power (not learnable at 131) stays for later
    ns.plan.steps = { { spell = 7837, from = 131, to = 165, crafts = 40, mean = 36, net = 0, unit = 0, learn = 0 },
                      { spell = 7845, from = 165, to = 180, crafts = 20, mean = 18, net = 0, unit = 0, learn = 0 } }
    local me = { skill = 131, max = 225, level = 60, zone = "Undercity", faction = "H", known = { [7837] = true },
                 have = function() return 0 end, owned = function() return 0 end, inMail = function() return 0 end, inBags = function() return 0 end }
    local qc = ns.BuildQuest(me)
    local vial, craft
    for _, o in ipairs(qc and qc.objectives or {}) do
        if (o.kind == "vendor" or o.kind == "ah") and o.id == 3371 then vial = o end
        if o.kind == "craft" and o.spell == 7837 then craft = o end
    end
    check(qc and qc.stopWhy == "chapter" and craft and craft.need == 150 and vial and vial.ahead and vial.ahead > 0 and vial.aheadFrom == 150 and vial.aheadTo == 165
        and ns.QuestText(vial):find("+" .. vial.ahead .. " for skill 150-165, same trip", 1, true),
        "next chapter on this trip: Fire Oil's vials for 150-165 on this vendor row: " .. (vial and ns.QuestText(vial) or "none") .. " / stop " .. tostring(qc and qc.stopWhy))
    UnitGUID, names, strsplit = saveG, saveNames, saveSS
    CraftifyDB.trainerSaw, CraftifyDB.collect, GetProfessionInfo, CraftifyCharDB.known, CraftifyCharDB.route, CraftifyCharDB.quest, ns.HereZone, ns.Faction = saveSaw, saveCol, saveGP, saveKnown, saveRoute, saveQuest, saveHZ, saveF
    ns.questCache = nil
end
-- 95. the rank at the cap: it blocks every point. Its trainer elsewhere (Artisan:
--     Rogvar, Swamp of Sorrows; Halsey teaches up to Expert): buy here -> the rank row -> crafts, with a header hint.
--     Its trainer here (150/150: Expert in Undercity): after this town's errands, before the crafts. Before the cap: an errand here.
do
    local saveGP, saveKnown, saveRoute, saveQuest, saveHZ, saveF = GetProfessionInfo, CraftifyCharDB.known, CraftifyCharDB.route, CraftifyCharDB.quest, ns.HereZone, ns.Faction
    ns.HereZone, ns.Faction = function() return "Undercity" end, function() return "H" end
    local function rankCase(sk, mx)
        GetProfessionInfo = function() return "Alchemy", 0, sk, mx, 0, 0, 171 end
        CraftifyCharDB.route, CraftifyCharDB.quest, CraftifyCharDB.known = {}, nil, {}
        ns.plan = nil; ns.Select(171); ns.SetTarget(300); ns.questCache = nil
        for _, s in ipairs(ns.plan.steps) do CraftifyCharDB.known[s.spell] = true end
        local me = { skill = sk, max = mx, level = 60, zone = "Undercity", faction = "H", known = CraftifyCharDB.known,
                     have = function() return 0 end, owned = function() return 0 end, inMail = function() return 0 end, inBags = function() return 0 end }
        local q = ns.BuildQuest(me)
        local rank, lastHere, firstCraft = nil, 0, nil
        for i, o in ipairs(q.objectives) do
            if o.kind == "rank" then rank = i end
            if o.grp == 1 and o.kind ~= "rank" then lastHere = i end
            if o.kind == "craft" and not firstCraft then firstCraft = i end
        end
        return q, rank, lastHere, firstCraft
    end
    local q, rank, lastHere, firstCraft = rankCase(225, 225)
    local ro = rank and q.objectives[rank]
    check(ro and ro.npc and ro.npc.zone ~= "Undercity" and rank > lastHere and lastHere > 0 and firstCraft and rank < firstCraft
        and q.rankTrip and q.rankTrip.npc.name == ro.npc.name and q.rankTrip.cap == 300,
        string.format("225/225, Artisan elsewhere (%s): buys here 1-%d, rank row %s, crafts from %s", ro and ro.npc and ro.npc.name or "-", lastHere, tostring(rank), tostring(firstCraft)))
    ns.Panel.tab = "quest"; ns.Panel:Show(); ns.lastError = nil; ns.Panel.Render()
    local hint
    for _, it in ipairs(ns.Panel.lastItems or {}) do if it.kind == "hint" and tostring(it.text):find("First buy everything here", 1, true) then hint = it.text end end
    check(ns.lastError == nil and hint and hint:find(ro.npc.name, 1, true) and hint:find("Artisan", 1, true), "header hint: buy here, then the trip to the rank: " .. tostring(hint) .. " " .. tostring(ns.lastError))
    local probe = CreateFrame("Frame"):CreateFontString()
    for _, lang in ipairs({ "en", "ru", "ua", "de", "fr", "es", "pt" }) do
        ns.SetLang(lang)
        probe:SetText(string.format(ns.Tr("First buy everything here, then travel to %s (%s) to learn %s and craft there"), "Rogvar", "Swamp of Sorrows 49, 56", ns.Tr("Artisan")))
        check(not probe:GetText():find("First buy", 1, true) == (lang ~= "en") and probe:GetStringWidth() <= 2 * (576 - 40), lang .. " rank trip hint fits 2 lines: " .. probe:GetText())
    end
    ns.SetLang("en")
    q, rank, lastHere, firstCraft = rankCase(150, 150)
    ro = rank and q.objectives[rank]
    check(ro and ro.npc and ro.npc.zone == "Undercity" and ro.isNext and rank < lastHere and firstCraft and rank < firstCraft and not q.rankTrip,
        string.format("150/150, Expert here (%s): the rank leads (row %s, this town's errands to %d), crafts from %s", ro and ro.npc and ro.npc.name or "-", tostring(rank), lastHere, tostring(firstCraft)))
    q, rank, lastHere, firstCraft = rankCase(145, 150)
    ro = rank and q.objectives[rank]
    check(ro and ro.grp == 1 and ro.npc.zone == "Undercity" and firstCraft and rank < firstCraft and not q.rankTrip,
        "145/150: the rank is an errand on this trip, before the crafts (" .. tostring(rank) .. " < " .. tostring(firstCraft) .. ")")
    GetProfessionInfo, CraftifyCharDB.known, CraftifyCharDB.route, CraftifyCharDB.quest, ns.HereZone, ns.Faction = saveGP, saveKnown, saveRoute, saveQuest, saveHZ, saveF
    ns.questCache = nil
end
-- 95b. the next rank is never hidden (a player: "levelled me to 225, then it doesn't send me on to learn the next rank"):
--      (1) at the cap, its trainer in this town: the rank is the Now row; (2) its trainer far away: the tracker names it
--      from the first purchase on; (3) the stage before the cap (target = the cap) ends with the hand-in at the next
--      rank's trainer; (4) Artisan Enchanting has a trainer (Annora, Uldaman)
do
    local saveGP, saveKnown, saveRoute, saveQuest, saveHZ, saveF, saveTrack = GetProfessionInfo, CraftifyCharDB.known, CraftifyCharDB.route, CraftifyCharDB.quest, ns.HereZone, ns.Faction, CraftifyCharDB.track
    ns.HereZone, ns.Faction = function() return "Undercity" end, function() return "H" end
    local function quest(line, sk, mx, target, live)
        GetProfessionInfo = function() return "Prof", 0, sk, mx, 0, 0, line end
        CraftifyCharDB.route, CraftifyCharDB.quest, CraftifyCharDB.known = {}, nil, {}
        ns.plan = nil; ns.Select(line); ns.SetTarget(target); ns.questCache = nil
        for _, s in ipairs(ns.plan.steps) do CraftifyCharDB.known[s.spell] = true end
        if live then return ns.BuildQuest() end
        return ns.BuildQuest({ skill = sk, max = mx, level = 60, zone = "Undercity", faction = "H", known = CraftifyCharDB.known,
                               have = function() return 0 end, owned = function() return 0 end, inMail = function() return 0 end, inBags = function() return 0 end })
    end
    local function row(q, kind) for _, o in ipairs(q.objectives) do if o.kind == kind then return o end end end
    local q = quest(171, 150, 150, 300) -- Expert from Doctor Herbert Halsey, Undercity
    check(q.nextObj and q.nextObj.kind == "rank" and q.nextObj.npc and q.nextObj.npc.zone == "Undercity",
        "150/150, Expert here: Now = " .. (q.nextObj and ns.QuestText(q.nextObj) or "nothing"))
    CraftifyCharDB.track = true
    q = quest(171, 225, 225, 300, true); ns.TrackerUpdate() -- Artisan only at Rogvar: buy here first, the rank on the tracker
    local body = CraftifyTracker.body:GetText() or ""
    check(q.rankTrip and body:find("Artisan", 1, true) and body:find("Rogvar", 1, true), "225/225, Artisan far: the tracker names the rank: " .. body:gsub("\n", " | "))
    q = quest(171, 224, 225, 225) -- the default target is the cap: the last stage still says where the next rank is
    local t = row(q, "turnin")
    check(q.to == 225 and t and t.cap == 300 and t.npc and t.npc.name == "Rogvar", "224/225 (target 225): hand-in at " .. tostring(t and t.npc and t.npc.name))
    q = quest(333, 225, 225, 300)
    local r = row(q, "rank")
    check(r and r.npc and r.npc.name == "Annora" and r.npc.zone == "Badlands", "Enchanting 225/225: Artisan from " .. tostring(r and r.npc and r.npc.name))
    GetProfessionInfo, CraftifyCharDB.known, CraftifyCharDB.route, CraftifyCharDB.quest, ns.HereZone, ns.Faction, CraftifyCharDB.track = saveGP, saveKnown, saveRoute, saveQuest, saveHZ, saveF, saveTrack
    ns.questCache = nil
end
-- 96. auction sell advice for leftovers
do
    -- the math: net = (lowest - 1c) x 0.95 - deposit; "auction" only at >= max(2x vendor, vendor + 50c); demand caps the count
    local vctx = ns.MakeCtx({ faction = "H", now = time(), sellMode = "vendor", scanned = { [6662] = { 699, time() } } })
    local a = ns.SellAdvice(6662, 10, vctx)
    local dep = ns.AHDeposit(ns.ITEMS[6662][2])
    check(vctx.vendorOnly and select(2, vctx.sellWhere(6662)) == "vendor" and a and a.each == math.floor(698 * 0.95) - dep and dep > 0 and a.post >= 1 and a.post + a.rest == 10, -- (clean data: no sales count, demand = the stand-in ns.UNKNOWN_SOLD)
        "vendor-only mode still recommends the auction: " .. (a and ns.SellAdviceText("Elixir of Giant Growth", a) or "none"))
    local s = ns.AHSellCalc(699, 50, 5, 20, 0)
    check(s and s.post == 2 and s.rest == 18 and s.gain == (s.each - 50) * 2 and ns.SellAdviceText("X", s):find("the rest to a vendor", 1, true), "small demand caps the count: post " .. tostring(s and s.post) .. " of 20")
    check(ns.AHSellCalc(699, 50, 5, 20, 2) == nil, "two already posted (Ledger) eat that demand: nothing more to post")
    check(ns.AHSellCalc(120, 50, 100, 10) == nil, "no recommendation when the gap is small (113c - deposit vs vendor 50c)")
    check(math.floor(116 * 0.95) >= 100 and ns.AHSellCalc(117, 50, 100, 10) == nil and ns.AHDeposit(50) == 15 and ns.AHDeposit(0) == 0 and ns.AHDeposit(nil) == 0,
        "the deposit is included: 110c net before it passes, after it doesn't")
    check(ns.AHSellCalc(699, 50, 1, 20) == nil and ns.AHSellCalc(nil, 50, 100, 5) == nil, "no market or no price: no advice")
    -- the quest: a leftover product with "vendor only" gets an auction row, the section head the gain; the tooltip line too
    local saveGP, saveKnown, saveRoute, saveQuest, saveMode = GetProfessionInfo, CraftifyCharDB.known, CraftifyCharDB.route, CraftifyCharDB.quest, CraftifyDB.sellMode
    GetProfessionInfo = function() return "Tailoring", 0, 178, 225, 0, 0, 197 end
    CraftifyCharDB.route, CraftifyCharDB.quest, CraftifyCharDB.known = {}, nil, {}
    CraftifyDB.sellMode = "vendor"
    ns.plan = nil; ns.Select(197); ns.SetTarget(225)
    local onRoute, old = {}, nil
    for _, st in ipairs(ns.plan.steps) do onRoute[st.spell] = true end
    for _, it in ipairs(ns.plan.shopping) do onRoute[it.id] = true end
    for sp, r in pairs(ns.RECIPES) do
        local it = r[1] == 197 and r[2] > 0 and not onRoute[sp] and not onRoute[r[2]] and r[7] <= 178 and ns.ITEMS[r[2]]
        if it and it[2] > 0 and (it[4] >= 20 or it[4] == 0) and (not old or sp < old) then old = sp end -- 0: clean data, no sales count
    end
    local product = ns.RECIPES[old][2]
    CraftifyCharDB.known[old] = true
    bags[product] = 12
    local savedP = CraftifyDB.scanned[product]
    CraftifyDB.scanned[product] = { ns.ITEMS[product][2] * 20 + 100, time() }; ns.PricesChanged(); ns.Recalc(); ns.questCache = nil
    local q, row = ns.BuildQuest(), nil
    for _, o in ipairs(q.objectives) do if o.kind == "sell" and o.id == product then row = o end end
    check(row and row.adv and row.where == "ah" and row.adv.post >= 1 and q.ahGain == row.adv.gain and ns.QuestText(row):find("at the auction", 1, true),
        "vendor only: the leftover row says the auction: " .. (row and ns.QuestText(row) or "none"))
    ns.Panel.tab = "quest"; ns.Panel.sellOpen = true; ns.Panel:Show(); ns.lastError = nil; ns.Panel.Render()
    local head
    for _, it in ipairs(ns.Panel.lastItems or {}) do if it.kind == "head" and tostring(it.text):find("auction is worth +", 1, true) then head = it.text end end
    check(ns.lastError == nil and head, "sales head shows the gain: " .. tostring(head) .. " " .. tostring(ns.lastError))
    local lines = {}
    local tt = { AddLine = function(_, t) lines[#lines + 1] = t end }
    ns.SellTip(tt, product)
    check(lines[1] and lines[1]:find("post " .. row.adv.post, 1, true), "item tooltip: the auction line: " .. tostring(lines[1]))
    -- what you already posted (Ledger's listing) is counted in the demand, never twice
    CraftifyCharDB.posted = { { id = product, n = 3, price = 0, t = time(), line = 197 } }
    local a2 = ns.SellAdvice(product, 12)
    check(a2 == nil or a2.post == math.min(12, 2 * a2.mine - 3), "posted units are subtracted from the post count")
    CraftifyCharDB.posted = nil
    -- the click: Auctionator's Selling tab with the AH open (a tab switch, never a post); closed: false (the hint)
    local clicked = false
    AuctionatorTabs_Selling = { Click = function() clicked = true end }
    AuctionHouseFrame:Show()
    check(ns.OpenAuctionatorSelling() and clicked, "click: opens Auctionator's Selling tab at the auction")
    AuctionHouseFrame:Hide(); clicked = false
    check(not ns.OpenAuctionatorSelling() and not clicked, "AH closed: no switch, the hint instead")
    AuctionatorTabs_Selling = nil
    for _, lang in ipairs({ "en", "ru", "ua", "de", "fr", "es", "pt" }) do
        ns.SetLang(lang)
        local p = CreateFrame("Frame"):CreateFontString()
        p:SetText(ns.Tr(ns.QuestText(row)))
        check((lang == "en") == (p:GetText():find("Sell ", 1, true) ~= nil) and p:GetStringWidth() <= 2 * (576 - 90), lang .. " sell advice fits 2 lines: " .. p:GetText())
    end
    ns.SetLang("en")
    CraftifyDB.scanned[product] = savedP; bags[product] = nil
    GetProfessionInfo, CraftifyCharDB.known, CraftifyCharDB.route, CraftifyCharDB.quest, CraftifyDB.sellMode = saveGP, saveKnown, saveRoute, saveQuest, saveMode
    ns.PricesChanged(); ns.questCache = nil
end
-- 97. Create All:
--     (a) the auction's Solid Stone is bought for the current step only; (b) with more stone in the bags, the craft row
--     says "Create N — not Create All (the rest is for Solid Grinding Stone)"
do
    local saveGP, saveKnown, saveRoute, saveQuest = GetProfessionInfo, CraftifyCharDB.known, CraftifyCharDB.route, CraftifyCharDB.quest
    GetProfessionInfo = function() return "Blacksmithing", 0, 175, 225, 0, 0, 164 end
    CraftifyCharDB.route, CraftifyCharDB.quest, CraftifyCharDB.known = {}, nil, { [9918] = true, [9920] = true }
    ns.plan = nil; ns.Select(164); ns.SetTarget(185)
    ns.plan.steps = { { spell = 9918, from = 175, to = 180, crafts = 8, mean = 7, net = 0, unit = 0, learn = 0 },
                      { spell = 9920, from = 180, to = 185, crafts = 8, mean = 7, net = 0, unit = 0, learn = 0 } }
    local stone = 0
    local function me(n) return { skill = 175, max = 225, level = 60, zone = "Orgrimmar", faction = "H", known = CraftifyCharDB.known,
        have = function(id) return id == 7912 and n or 0 end, owned = function(id) return id == 7912 and n or 0 end,
        inMail = function() return 0 end, inBags = function(id) return id == 7912 and n or 0 end } end
    local step1, whole
    for _, it in ipairs(ns.Shopping({ ns.plan.steps[1] }, ns.plan.ctx)) do if it.id == 7912 then step1 = it.count end end
    for _, it in ipairs(ns.Shopping(ns.plan.steps, ns.plan.ctx)) do if it.id == 7912 then whole = it.count end end
    local function stoneRow(mode)
        CraftifyDB.routeMode = mode; ns.questCache = nil
        for _, o in ipairs(ns.BuildQuest(me(0)).objectives) do if (o.kind == "ah" or o.kind == "vendor") and o.id == 7912 then return o end end
    end
    local saveMode = CraftifyDB.routeMode
    local row = stoneRow("budget")
    check(row and row.kind == "ah" and row.need == step1 and step1 < whole,
        string.format("Solid Stone (%s) bought for the current step only: %s (step %s, stage %s)", row and row.kind or "-", row and row.need or "-", tostring(step1), tostring(whole)))
    row = stoneRow(nil)
    check(row and row.need == whole, "Balanced (default): one trip, the whole stage: " .. tostring(row and row.need) .. " = " .. tostring(whole))
    row = stoneRow("fast")
    local qf = ns.BuildQuest(me(0))
    check(row and row.need == whole and type(qf.fastExtra) == "number" and ns.TIME_VALUE == ns.ROUTE_MODES.fast[1] and ns.ROUTE_MODES.fast[1] ~= ns.ROUTE_MODES.budget[1],
        "Fast: whole stage, the extra vs Budget worked out (" .. tostring(qf.fastExtra) .. "c), the mode restored")
    ns.ApplyRouteMode("fast")
    rawset(ns.plan, "fastX", { key = "175:" .. qf.to, extra = 12345 }); ns.questCache = nil
    ns.Panel.tab = "quest"; ns.Panel:Show(); ns.lastError = nil
    local saveBQ = ns.BuildQuest
    ns.BuildQuest = function() return saveBQ(me(0)) end
    ns.Panel.Render(); ns.BuildQuest = saveBQ
    local fh
    for _, it in ipairs(ns.Panel.lastItems or {}) do if it.kind == "hint" and tostring(it.text):find("vs Budget for this stage", 1, true) then fh = it.text end end
    check(ns.lastError == nil and fh and fh:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):find("~+1g 23s", 1, true), "Fast: the quest header says what speed costs: " .. tostring(fh) .. " " .. tostring(ns.lastError))
    CraftifyDB.routeMode = saveMode; ns.ApplyRouteMode(saveMode); ns.questCache = nil
    q = ns.BuildQuest(me(300))
    local craft
    for _, o in ipairs(q.objectives) do if o.kind == "craft" and o.spell == 9918 then craft = o end end
    local txt = craft and ns.QuestText(craft) or ""
    check(craft and craft.createN and craft.createN < 300 and not craft.createAll and craft.restFor == 9920 and txt:find("Create " .. craft.createN .. " — not Create All (the rest is for", 1, true),
        "300 stone in the bags -> " .. txt)
    q = ns.BuildQuest(me(craft.createN))
    for _, o in ipairs(q.objectives) do if o.kind == "craft" and o.spell == 9918 then craft = o end end
    check(craft.createAll and not ns.QuestText(craft):find("Create All", 1, true), "just enough in the bags -> no hint")
    -- Create All crafts from the bags only; 300 more in the bank don't make it unsafe, 300 in the bags do
    local nOk = craft.createN
    local function meBank(inB, bank) local m = me(inB); m.have = function(id) return id == 7912 and inB + bank or 0 end; m.owned = m.have; return m end
    for _, o in ipairs(ns.BuildQuest(meBank(nOk, 300)).objectives) do if o.kind == "craft" and o.spell == 9918 then craft = o end end
    check(craft.createAll, "just enough in the bags + 300 in the bank -> Create All is safe (the bank isn't crafted from)")
    for _, o in ipairs(ns.BuildQuest(meBank(300, 0)).objectives) do if o.kind == "craft" and o.spell == 9918 then craft = o end end
    check(not craft.createAll and craft.restFor == 9920, "300 in the bags, shared with a later step -> Create N")
    for _, lang in ipairs({ "en", "ru", "ua", "de", "fr", "es", "pt" }) do
        ns.SetLang(lang)
        local p = CreateFrame("Frame"):CreateFontString()
        p:SetText(ns.Tr(ns.QuestText({ kind = "craft", spell = 9918, need = 180, got = 175, createN = 17, restFor = 9920 })))
        check((lang == "en") == (p:GetText():find("not Create All", 1, true) ~= nil), lang .. " create hint: " .. p:GetText())
    end
    ns.SetLang("en")
    GetProfessionInfo, CraftifyCharDB.known, CraftifyCharDB.route, CraftifyCharDB.quest = saveGP, saveKnown, saveRoute, saveQuest
    ns.questCache = nil
end
-- 98. trip bundles: Artisan only at Rogvar (Swamp of Sorrows). (1) at Rogvar the list
-- names the route recipes he teaches (Elixir of Greater Agility, skill 240) - found in the trainer window
--     himself; (2) leaving town, the list buys everything the trip's steps need - Kor'geld's Recipe: Elixir of Superior
--     Defense was asked for at 256 in Swamp of Sorrows, a flight back; (3) in Swamp of Sorrows the planner counts that
--     flight and keeps to what's taught or sold there
do
    local saveGP, saveKnown, saveRoute, saveQuest, saveHZ, saveF, saveRZ = GetProfessionInfo, CraftifyCharDB.known, CraftifyCharDB.route, CraftifyCharDB.quest, ns.HereZone, ns.Faction, GetRealZoneText
    local function tripCase(sk, mx, zone)
        ns.HereZone, ns.Faction, GetRealZoneText = function() return zone end, function() return "H" end, function() return zone end
        GetProfessionInfo = function() return "Alchemy", 0, sk, mx, 0, 0, 171 end
        CraftifyCharDB.route, CraftifyCharDB.quest, CraftifyCharDB.known = {}, nil, { [4942] = true }
        ns.plan = nil; ns.Select(171); ns.SetTarget(300); ns.questCache = nil
        ns.plan.steps = { { spell = 4942, from = 225, to = 250, crafts = 30, mean = 27, net = 0, unit = 0, learn = 0 },
                          { spell = 11467, from = 250, to = 265, crafts = 18, mean = 16, net = 0, unit = 0, learn = 12000 },
                          { spell = 17554, from = 265, to = 281, crafts = 18, mean = 16, net = 0, unit = 0, learn = 13000 },
                          { spell = 17570, from = 281, to = 300, crafts = 22, mean = 20, net = 0, unit = 0, learn = 34567 } }
        local me = { skill = sk, max = mx, level = 60, zone = zone, faction = "H", known = CraftifyCharDB.known,
                     have = function() return 0 end, owned = function() return 0 end, inMail = function() return 0 end, inBags = function() return 0 end }
        local q = ns.BuildQuest(me)
        local rows = {}
        for i, o in ipairs(q.objectives) do
            if o.kind == "rank" then rows.rank = i end
            if o.kind == "learn" and o.spell == 11467 then rows.agi, rows.agiO = i, o end
            if o.kind == "vendor" and o.id == 13478 then rows.rec, rows.recO = i, o end
            if o.kind == "craft" and o.spell == 17554 then rows.def = o end
        end
        return q, rows
    end
    -- (1) at Rogvar, 225/300 (Artisan just learned): Greater Agility (240) is learnable within this stage -> his group
    local q, r = tripCase(225, 300, "Swamp of Sorrows")
    check(r.agiO and r.agiO.npc and r.agiO.npc.name == "Rogvar" and r.agiO.at == 240 and r.agiO.grp == 1 and r.agiO.trip,
        "at Rogvar 225: his route recipe is listed in his group: " .. (r.agiO and ns.QuestText(r.agiO) or "none") .. " (stage to " .. tostring(q.to) .. ")")
    -- (2) leaving Orgrimmar at 225/225 for Rogvar: one stage to 300, the recipe for 265-281 bought here, labelled
    q, r = tripCase(225, 225, "Orgrimmar")
    local txt = r.recO and ns.QuestText(r.recO) or "none"
    check(q.to == 300 and r.rank and r.recO and r.recO.npc and r.recO.npc.name == "Kor'geld" and r.recO.leaveFrom == 265 and r.recO.leaveTo == 281
        and txt:find("buy before you leave: needed at 265-281", 1, true) and r.rec < r.rank and r.def and not r.def.buyAt
        and r.agiO and r.agiO.npc.name == "Rogvar" and r.agiO.grp == 2 and r.agiO.at == 240,
        "leaving Orgrimmar: " .. txt .. " | rank row " .. tostring(r.rank) .. " | stage to " .. tostring(q.to))
    -- from Undercity: Kor'geld is another town on the way - before the far trip's rank row
    q, r = tripCase(225, 225, "Undercity")
    check(r.recO and r.recO.grp == 2 and r.rank and r.rec < r.rank, "leaving Undercity: Orgrimmar's recipe before the trip: " .. (r.recO and ns.QuestText(r.recO) or "none"))
    local probe = CreateFrame("Frame"):CreateFontString()
    for _, lang in ipairs({ "ru", "ua" }) do
        ns.SetLang(lang); probe:SetText(string.format(ns.Tr("(buy before you leave: needed at %d-%d)"), 265, 281))
        check(not probe:GetText():find("leave", 1, true), lang .. " trip bundle label: " .. probe:GetText())
    end
    ns.SetLang("en")
    -- (3) planner at 256 with Superior Defense's materials cheap: in Orgrimmar it takes Kor'geld's recipe; in Swamp of
    --     Sorrows that recipe is a far trip back, the route stays with what's taught or sold there
    local saveSc = {}
    for _, id in ipairs({ 8838, 13423, 13422 }) do saveSc[id] = CraftifyDB.scanned[id]; CraftifyDB.scanned[id] = { 200, time() } end
    -- the auction's recipes, checked (clean data: an unchecked rare recipe with no sales count isn't planned)
    for id, p in pairs({ [13490] = 20000, [9298] = 5000, [10620] = 300 }) do saveSc[id] = CraftifyDB.scanned[id] or false; CraftifyDB.scanned[id] = { p, time() } end
    local function route(zone)
        ns.HereZone, GetRealZoneText = function() return zone end, function() return zone end
        local t = {}
        for _, s in ipairs((ns.LevelPlan(171, 256, 300, ns.Memo(ns.Ctx())))) do t[#t + 1] = s.spell end
        return "," .. table.concat(t, ",") .. ","
    end
    local org, swamp = route("Orgrimmar"), route("Swamp of Sorrows")    check(org:find(",17554,", 1, true) and not swamp:find(",17554,", 1, true), "256: Orgrimmar route " .. org .. " / Swamp of Sorrows route " .. swamp)
    for id, v in pairs(saveSc) do CraftifyDB.scanned[id] = v or nil end
    for _, id in ipairs({ 8838, 13423, 13422 }) do if not saveSc[id] then CraftifyDB.scanned[id] = nil end end
    GetProfessionInfo, CraftifyCharDB.known, CraftifyCharDB.route, CraftifyCharDB.quest, ns.HereZone, ns.Faction, GetRealZoneText = saveGP, saveKnown, saveRoute, saveQuest, saveHZ, saveF, saveRZ
    ns.questCache = nil
end
-- 88. Legacy Master Chef: expected output, buy on the AH -> craft -> sell to a vendor with AH depth, 0/5 vs 5/5,
--     and the mastered mini-quest (recipe row first when unknown, "too expensive now", counts follow the bags)
do
    local saveLeg, saveKnown, saveEarn, saveTraits = CraftifyDB.legacy, CraftifyCharDB.known, CraftifyCharDB.earn, C_Traits
    for k in pairs(bags) do bags[k] = nil end
    C_Traits = { GetConfigIDByTreeID = function(t) return t == 1187 and 7 or nil end, GetTreeNodes = function() return { 1, 2 } end,
        GetNodeInfo = function(_, n) return { currentRank = n == 2 and 3 or 1, activeEntry = { entryID = n } } end,
        GetEntryInfo = function(_, e) return { definitionID = e } end,
        GetDefinitionInfo = function(d) return { overrideName = d == 2 and "Master Chef" or "Working Overtime" } end }
    CraftifyDB.legacy = nil; ns.LegacyForget()
    local rank, how = ns.LegacyRank(185)
    check(rank == 3 and how == "auto" and math.abs(ns.ExtraChance(185) - 0.3) < 1e-9, "Master Chef read from the Legacy tree: 3/5 -> +30% expected output")
    C_Traits = nil; ns.LegacyForget()
    check(ns.LegacyRank(185) == 0 and ns.ExtraChance(197) == 0, "no Legacy API: assumed 0/5; Tailoring has no extra-result talent")
    CraftifyDB.legacy = { [185] = 5 }
    check(math.abs(ns.ExtraChance(185) - 0.5) < 1e-9 and select(2, ns.LegacyRank(185)) == "setting", "setting 5/5: +50% expected output")
    -- a trainer cooking recipe with one material only the auction sells and a dish a vendor buys for 1s+
    local spell, r
    for _, s in ipairs(ns.LineSpells(185)) do
        local rr = ns.RECIPES[s]; local it = ns.ITEMS[rr[2]]
        if it and (it[2] or 0) * math.max(1, rr[3] or 1) >= 100 and rr[10] and #rr[10] == 2 and rr[8] == "t" and not ns.Vendor(rr[10][1], ns.Faction()) then spell, r = s, rr; break end
    end
    assert(spell, "a cooking recipe for the arbitrage test")
    local mat, q, vend, base = r[10][1], r[10][2], ns.ITEMS[r[2]][2], math.max(1, r[3] or 1)
    local saveScan = CraftifyDB.scanned[mat]
    local function lots(cheap, n) CraftifyDB.scanned[mat] = { cheap, time(), nil, { { cheap, n }, { 10000000, 1000 } }, n + 1000, n }; ns.PricesChanged() end
    local function find(list) for _, a in ipairs(list) do if a.spell == spell then return a end end end
    CraftifyCharDB.known = { [spell] = true }; CraftifyCharDB.earn = nil
    lots(1, 30)
    local list = ns.VendorArbitrage(185, 300)
    local a5, a0 = find(list), find(ns.VendorArbitrage(185, 300, 0))
    check(a5 and a5.yield == base * 1.5 and a5.batch == math.min(200, math.floor(30 / q)) and math.abs(a5.each - (vend * base * 1.5 - q)) < 1e-6,
        "arbitrage at 5/5: x1.5 output, batch limited to the cheap lots (" .. tostring(a5 and a5.batch) .. "), the 10g lots ignored")
    check(a0 and math.abs(a0.each - (vend * base - q)) < 1e-6 and a5.perHour > a0.perHour and math.abs((a5.perHour - a5.perHour0) - (a5.perHour - a0.perHour)) < 1e-6,
        "talent 0/5 vs 5/5: +" .. math.floor(a5.perHour - a0.perHour) .. "c an hour")
    local sorted = true
    for i = 2, #list do if list[i - 1].fresh == list[i].fresh and list[i - 1].perHour < list[i].perHour then sorted = false end end
    check(sorted and list[1].spell == spell, "arbitrage ranked by gold an hour, fresh first (" .. #list .. " recipes)")
    lots(1, 3000); check(find(ns.VendorArbitrage(185, 300)).batch == 200, "deep AH: the batch stops at a sensible 200")
    check(ns.ProfitArbHeader(185, 300, nil) and not ns.ProfitArbHeader(185, 300, { daily = 1e9, perHour = 1 }), "Best now: arbitrage only when it beats the auction sale")
    lots(1, 30)
    -- the mini-quest
    local function rowWith(e, s) for _, st in ipairs(e and e.stages or {}) do for _, row in ipairs(st.rows) do if row.text:find(s, 1, true) then return row, st end end end end
    CraftifyCharDB.known = {}
    local e = ns.EarnRoute(185, 300)
    local row = rowWith(e, ns.ClientItemName(r[2]) ~= "" and "Learn " or "?")
    check(e and e.stages[1].name == "Get the recipes" and row and e.title:find("Master Chef 5/5", 1, true), "recipe unknown: stage 1 gets it first: " .. (row and row.text or "none"))
    CraftifyCharDB.known = { [spell] = true }; CraftifyCharDB.earn = nil
    bags[mat] = q * 2
    e = ns.EarnRoute(185, 300)
    local crafts = math.min(math.ceil(ns.EARN_VENDOR_GOAL / (vend * base * 1.5 - q)), math.floor(30 / q))
    local buy = rowWith(e, ns.ClientItemName(mat) .. " ×")
    check(not rowWith(e, "Learn ") and buy and buy.text:find(string.format("(%d/%d)", q * 2, q * crafts), 1, true) and rowWith(e, "Create All: 2 crafts")
        and rowWith(e, "B: vendor batch") == nil and select(2, rowWith(e, "Create All: 2 crafts")).name:find("B: vendor batch", 1, true),
        "known: no recipe stage; vendor batch of " .. crafts .. " crafts, counts follow the bags: " .. (buy and buy.text or "none"))
    local au = rowWith(e, "Plan: ")
    check(au and au.info and au.tip and au.text:find("Fact: ", 1, true), "each pick shows plan vs fact (the log), details in its tooltip: " .. (au and au.text or "none"))
    lots(10000000, 30) -- the price jumps above the break-even while you hold the materials: the plan stays, it says so
    e = ns.EarnRoute(185, 300)
    buy = rowWith(e, ns.ClientItemName(mat) .. " ×")
    check(buy and buy.text:find("too expensive now", 1, true), "price above the max: " .. (buy and buy.text or "none"))
    bags[mat] = nil; lots(1, 30)
    -- sales are booked with the trade skill window shut and Cooking mastered (no open journey): vendor and auction
    do
        local sJ, sGM, sMF, sGI, sGP, sGPI, sHI, sII = CraftifyCharDB.journey[185], GetMoney, MerchantFrame, C_Container.GetContainerItemInfo, GetProfessions, GetProfessionInfo, GetInboxHeaderInfo, GetInboxInvoiceInfo
        CraftifyCharDB.journey[185], CraftifyCharDB.earned = nil, nil
        GetProfessions = function() return 1 end
        GetProfessionInfo = function() return "Cooking", 0, 300, 300, 0, 0, 185 end
        local purse = 100000
        GetMoney = function() return purse end
        MerchantFrame = frame(); MerchantFrame:Show()
        C_Container.GetContainerItemInfo = function() return { itemID = r[2], stackCount = 3 } end
        ns.LedgerOnUse(0, 7); purse = purse + vend * 3; runTimers()
        local got = CraftifyCharDB.earned and CraftifyCharDB.earned[185]
        local logged = false
        for _, x in ipairs(CraftifyDB.log or {}) do if x.k == "income" and x.id == r[2] and x.line == 185 then logged = true end end
        check(got and got.soldVendor == vend * 3 and logged, "vendor sale of food, window shut, Cooking mastered: booked to Cooking (" .. tostring(got and got.soldVendor) .. ")")
        MerchantFrame:Hide()
        GetInboxHeaderInfo = function() return nil, nil, nil, nil, 5000 end
        GetInboxInvoiceInfo = function() return "seller", ns.ClientItemName(r[2]) end
        ns.LedgerOnTakeMoney(1); purse = purse + 5000; runTimers()
        check(got.soldAH == 5000, "auction invoice for food booked to Cooking: " .. tostring(got.soldAH))
        CraftifyCharDB.journey[185], GetMoney, MerchantFrame, C_Container.GetContainerItemInfo, GetProfessions, GetProfessionInfo, GetInboxHeaderInfo, GetInboxInvoiceInfo = sJ, sGM, sMF, sGI, sGP, sGPI, sHI, sII
    end
    local gp = GetProfessionInfo
    GetProfessionInfo = function() return "Cooking", 0, 300, 300, 0, 0, 185 end
    ns.Select(185); ns.SetTarget(300); ns.state.skill, ns.state.max = 300, 300; ns.questCache = nil
    local m, out, tl = ns.Mastered(), {}, nil
    if m then ns.MasteredRows(out, m); tl = ns.MasteredTrackerLines(m) end
    local head = false
    for _, o in ipairs(out) do if o.kind == "head" and tostring(o.text):find("Earn with", 1, true) then head = true end end
    check(m and head and tl[1] and tl[1]:find("Earn with", 1, true), "Cooking mastered: the mini-quest in the Quest tab and the tracker")
    local P = ns.Panel
    for _, lang in ipairs({ "en", "ru", "ua", "de", "fr", "es", "pt" }) do
        ns.SetLang(lang)
        for _, tab in ipairs({ "profit", "quest" }) do P.tab = tab; P.offset = 0; P.Render() end
        check(ns.lastError == nil, "Cooking Profit + mastered quest render in " .. lang .. " " .. tostring(ns.lastError))
    end
    ns.SetLang("en"); P.tab = "quest"
    GetProfessionInfo = gp; ns.Select(197); ns.questCache = nil
    CraftifyDB.scanned[mat], CraftifyDB.legacy, CraftifyCharDB.known, CraftifyCharDB.earn, C_Traits = saveScan, saveLeg, saveKnown, saveEarn, saveTraits
    ns.LegacyForget(); ns.PricesChanged()
end
-- 89. Your own tasks: right-click a Profit idea -> a task led like a quest chain (learn, buy at a cap, craft, sell);
--     the Purchases tab and Auctionator carry the caps; the profession window's menu; the plan / fact audit
do
    local saveLeg, saveKnown, saveEarn, saveTasks, saveLog = CraftifyDB.legacy, CraftifyCharDB.known, CraftifyCharDB.earn, CraftifyCharDB.tasks, CraftifyDB.log
    local saveMU, saveMenu, saveA, saveFoci, saveGP = MenuUtil, Menu, Auctionator, GetMouseFoci, GetProfessionInfo
    local pfWas = ProfessionsFrame:IsShown()
    for k in pairs(bags) do bags[k] = nil end
    CraftifyDB.legacy = { [185] = 5 }; ns.LegacyForget()
    local spell, r
    for _, s in ipairs(ns.LineSpells(185)) do
        local rr = ns.RECIPES[s]; local it = ns.ITEMS[rr[2]]
        if it and (it[2] or 0) * math.max(1, rr[3] or 1) >= 100 and rr[10] and #rr[10] == 2 and rr[8] == "t" and not ns.Vendor(rr[10][1], ns.Faction()) then spell, r = s, rr; break end
    end
    local mat, q, base = r[10][1], r[10][2], math.max(1, r[3] or 1)
    local saveScan = CraftifyDB.scanned[mat]
    CraftifyDB.scanned[mat] = { 1, time(), nil, { { 1, 30 }, { 10000000, 1000 } }, 1030, 30 }; ns.PricesChanged()
    CraftifyCharDB.known, CraftifyCharDB.earn, CraftifyCharDB.tasks, CraftifyDB.log = {}, nil, nil, {}
    GetProfessionInfo = function() return "Cooking", 0, 300, 300, 0, 0, 185 end
    ns.Select(185); ns.SetTarget(300); ns.state.skill, ns.state.max = 300, 300; ns.questCache = nil
    local menu, title = nil, nil
    MenuUtil = { CreateContextMenu = function(owner, gen)
        menu = {}
        gen(owner, { CreateTitle = function(_, t) title = t end, CreateButton = function(_, text, fn) menu[#menu + 1] = { text, fn } end, CreateDivider = function() end })
    end }
    local function active() local n, last = 0, nil; for _, t in ipairs(CraftifyCharDB.tasks or {}) do if not t.removed then n, last = n + 1, t end end; return n, last end
    -- (1) the Profit tab: right-click a row -> the menu; its first entry adds the task
    local P = ns.Panel
    P.tab, P.offset = "profit", 0; P.Render()
    local prow
    for _, x in ipairs(P.lastRows) do if x.kind == "profit" then prow = x.frame; break end end
    menu = nil
    if prow then prow._scripts.OnClick(prow, "RightButton") end
    check(menu and menu[1] and menu[1][1]:find("Add to my tasks", 1, true) and title and #menu >= 2, "Profit row right-click: the task menu (" .. tostring(menu and #menu) .. " entries, " .. tostring(title) .. ")")
    menu[1][2]()
    local n, t = active()
    check(n == 1 and t.plan and t.plan.t and t.crafts == tonumber(menu[1][1]:match("(%d+) crafts")), "the menu's first entry adds the task: " .. tostring(t and t.spell) .. " x" .. tostring(t and t.crafts))
    ns.RemoveTask(t.spell)
    check(active() == 0 and t.removed and #CraftifyCharDB.tasks == 1, "RemoveTask: gone from the list, the record stays for the audit")
    -- (2) an unknown recipe: the learn row comes first; buy rows carry ArbEntry's cap; Purchases and Auctionator too
    t = ns.AddTask(spell, "vendor", 10)
    local e = ns.ArbEntry(spell, 300, ns.ExtraChance(185), nil, nil, true)
    local route = ns.TaskRoute(185)
    check(route and route.title == "My tasks" and route.stages[1].name == "Get the recipes" and route.stages[2].name:find("Task: ", 1, true) and route.stages[2].remove,
        "unknown recipe: 'Get the recipes' first, then the task with a Remove button: " .. tostring(route and route.stages[1] and route.stages[1].rows[1] and route.stages[1].rows[1].text))
    local cap = e.mats[1].max
    check(t.plan.mats[1].max == cap and route.buys[1] and route.buys[1].max == cap and route.buys[1].short == q * 10,
        "caps = ArbEntry's m.max (" .. ns.Money(cap, true) .. "), the plan keeps it, the buy is short " .. tostring(route.buys[1] and route.buys[1].short))
    local base1 = math.max(1, r[3] or 1)
    check(t.plan.crafts == 10 and t.plan.mats[1].q == q * 10 and t.plan.mats[1].price == e.mats[1].price and math.abs(t.plan.out - 10 * base1 * 1.5) < 1e-9
        and math.abs(t.plan.net - e.each * 10) < 1e-6 and math.abs(t.plan.revenue - e.sell * 10) < 1e-6 and t.plan.held0 == 0 and t.plan.unit == e.sell / e.yield,
        "plan snapshot: crafts, materials x qty, price, cap, expected output x1.5, revenue, net, held at start")
    local out = {}
    ns.TaskShopRows(out, function() end)
    check(out[1] and out[1].kind == "head" and out[2] and out[2].kind == "shop" and out[2].id == mat and out[2].sub():find(ns.Money(cap, true), 1, true),
        "Purchases: the task's material with its cap: " .. (out[2] and out[2].sub() or "none"))
    P.tab = "shop"; P.Render(); check(ns.lastError == nil, "Purchases renders with the task rows " .. tostring(ns.lastError))
    local terms
    Auctionator = { API = { v1 = { CreateShoppingList = function(_, _, tt) terms = tt end, ConvertToSearchString = function(_, s) return s.searchString .. "<" .. tostring(s.maxPrice) end } } }
    ns.ToAuctionator()
    local hit = false
    for _, s in ipairs(terms or {}) do if s:find("<" .. cap, 1, true) then hit = true end end
    check(hit, "Auctionator list: the task's material with maxPrice = the cap")
    -- (3) the Quest tab and the tracker lead with the task; the arrow follows its NPC
    P.tab, P.offset = "quest", 0; P.Render()
    local first = P.lastItems and P.lastItems[1]
    check(first and first.kind == "head" and first.text == "My tasks" and ns.lastError == nil, "Quest tab: My tasks on top " .. tostring(ns.lastError))
    local tl = {}
    ns.TaskTrackerLines(tl)
    check(tl[1] and tl[1]:find("My tasks", 1, true) and #tl <= 3, "tracker: the task's title and next steps first")
    -- (4) the fact side from the log: a buy before the task (today), crafts, a post and sales
    local prod = r[2]
    local t0 = t.plan.t
    CraftifyDB.log = { { k = "buy", id = mat, n = 20, src = "ah", q = 40, t = t0 - 100 } }
    for i = 1, 10 do CraftifyDB.log[#CraftifyDB.log + 1] = { k = "craft", spell = spell, line = 185, t = t0 + i * 3 } end
    CraftifyDB.log[#CraftifyDB.log + 1] = { k = "post", id = prod, n = 5, dep = 50, t = t0 + 60 }
    CraftifyDB.log[#CraftifyDB.log + 1] = { k = "income", line = 185, kind = "soldVendor", id = prod, c = ns.ITEMS[prod][2] * 6, t = t0 + 70 }
    CraftifyDB.log[#CraftifyDB.log + 1] = { k = "income", line = 185, kind = "soldAH", id = prod, c = 900, n = 5, t = t0 + 80 }
    bags[prod] = 4
    local f = ns.TaskFact(t)
    check(f.from == t0 - 100 and f.bought[mat].n == 20 and f.bought[mat].c == 40 and f.crafts == 10 and f.active == 27
        and f.soldN == 11 and f.soldC == ns.ITEMS[prod][2] * 6 + 900 and f.ahN == 5 and f.out == 15 and f.unsold == 4 and f.depLost == 0
        and math.abs(f.cost - q * 10 * 2) < 1e-9 and math.abs(f.net - (f.soldC - f.cost)) < 1e-9 and f.firstPost == t0 + 60 and f.lastSale == t0 + 80,
        string.format("fact: from the first buy today, bought 20 for 40c, 10 crafts (27 s), sold %d for %d, output %d (x%.1f), cost %d", f.soldN, f.soldC, f.out, f.out / 10, f.cost))
    ns.TaskSince("00:00")
    check(t.since and t.since <= t0 - 100 and ns.TaskFact(t).from == t.since, "/craftify since: the audit window moves back")
    t.since = nil
    -- crafted all and nothing left to sell: done, with the Remove button
    bags[prod] = nil
    route = ns.TaskRoute(185)
    local doneRow
    for _, st in ipairs(route.stages) do for _, row in ipairs(st.rows) do if row.text:find("Done: 10 crafted", 1, true) then doneRow = row end end end
    check(doneRow and t.done, "crafted and sold: the task shows done (the record keeps it)")
    -- (5) the profession window: Blizzard's favourite menu gets our entry; an unlearned recipe opens ours
    local modTag, modCb
    Menu = { ModifyMenu = function(tag, cb) modTag, modCb = tag, cb end }
    ns.TaskHookEvent("PLAYER_LOGIN")
    local spell2 = ns.LineSpells(185)[1] ~= spell and ns.LineSpells(185)[1] or ns.LineSpells(185)[2]
    local function rowFor(sp, learned) local node = { GetData = function() return { recipeInfo = { recipeID = sp, learned = learned } } end }; return { GetElementData = function() return node end } end
    local added = {}
    modCb(rowFor(spell2, true), { CreateDivider = function() end, CreateButton = function(_, text, fn) added[#added + 1] = { text, fn } end })
    check(modTag == "MENU_PROFESSIONS_RECIPE_LIST_FAVORITE" and added[1] and added[1][1]:find("add to my tasks", 1, true), "profession window, learned: our entry in Blizzard's menu")
    added[1][2]()
    local found = false
    for _, x in ipairs(CraftifyCharDB.tasks) do if x.spell == spell2 and not x.removed then found = true end end
    check(found, "profession window: the entry adds the task (mode from the Profit tab or a test craft)")
    ProfessionsFrame:Show()
    GetMouseFoci = function() return { rowFor(spell, false) } end
    menu = nil
    ns.TaskHookEvent("GLOBAL_MOUSE_UP", "RightButton")
    check(menu and menu[1] and menu[1][1]:find("add to my tasks", 1, true), "profession window, unlearned: a right-click opens our menu")
    menu = nil; ns.TaskHookEvent("GLOBAL_MOUSE_UP", "LeftButton"); check(menu == nil, "a left click opens nothing")
    -- (6) an earn pick that's also your task shows once (the task); the arbitrage rows open the task menu
    CraftifyCharDB.known = { [spell] = true }
    local er = ns.EarnRoute(185, 300)
    local dup = false
    for _, st in ipairs(er and er.stages or {}) do for _, row in ipairs(st.rows) do if row.text:find(ns.ClientItemName(prod) .. ":", 1, true) == 1 then dup = true end end end
    check(not dup, "a recipe in your tasks never shows in the earn route too")
    local arb = {}
    ns.ArbitrageRows(arb, 185, 300)
    local clicked
    for _, x in ipairs(arb) do if x.onClick then menu = nil; x.onClick(prow); clicked = menu ~= nil; break end end
    check(clicked, "arbitrage rows: a click opens the task menu")
    for _, lang in ipairs({ "ru", "ua" }) do
        ns.SetLang(lang)
        check(ns.Tr("My tasks") ~= "My tasks" and ns.Tr("Plan: %d crafts – %d, net %s") ~= "Plan: %d crafts – %d, net %s", lang .. ": task strings translated")
        for _, tab in ipairs({ "quest", "shop", "profit" }) do P.tab = tab; P.offset = 0; P.Render() end
        check(ns.lastError == nil, "tasks render in " .. lang .. " " .. tostring(ns.lastError))
    end
    ns.SetLang("en")
    -- an auction task names your share and the market's daily sales
    CraftifyDB.log = {}; ns.AddTask(spell, "ah", 5)
    local post
    for _, st in ipairs(ns.TaskRoute(185).stages) do for _, row in ipairs(st.rows) do if row.text:find("on the AH: ~", 1, true) then post = row.text end end end
    local sold = ns.ITEMS[prod][4]
    check(post and post:find(string.format("~%d a day of ~%d sold", math.max(1, math.floor(sold * 0.1 + 0.5)), math.floor(sold + 0.5)), 1, true), "auction task: share and market in one line: " .. tostring(post))
    MenuUtil, Menu, Auctionator, GetMouseFoci, GetProfessionInfo = saveMU, saveMenu, saveA, saveFoci, saveGP
    if not pfWas then ProfessionsFrame:Hide() end
    for k in pairs(bags) do bags[k] = nil end
    ns.Select(197); ns.questCache = nil; P.tab = "quest"
    CraftifyDB.scanned[mat], CraftifyDB.legacy, CraftifyCharDB.known, CraftifyCharDB.earn, CraftifyCharDB.tasks, CraftifyDB.log = saveScan, saveLeg, saveKnown, saveEarn, saveTasks, saveLog
    ns.LegacyForget(); ns.PricesChanged()
end
-- 90. Measured sell-through: a live sale and its invoice count once,
--     a commodity post sells in parts, median and rate from the log, your sales replace the data's demand from 5 sales on
do
    local saveLog, saveHI, saveII, saveGI, savePBN = CraftifyDB.log, GetInboxHeaderInfo, GetInboxInvoiceInfo, GetInboxItem, ns.ProductByName
    local prod = 4592 -- Longjaw Mud Snapper, a cooking product
    local saveJ = CraftifyCharDB.journey[185]
    CraftifyCharDB.journey[185] = saveJ or { from = 1, t = NOW, ah = 0, vendor = 0, trainer = 0 }
    ns.ProductByName = function(n) if n == "Fish" then return prod end return savePBN(n) end
    CraftifyDB.log = {}
    local before = ns.LedgerPostedOf(prod)
    ns.LedgerOnPost(prod, 10, 500, 20, 2)
    ns.LedgerSoldMsg(string.format(ERR_AUCTION_SOLD_S or "A buyer has been found for your auction of %s.", "Fish"))
    GetInboxHeaderInfo = function() return nil, nil, nil, "Auction successful: Fish", 1900, 0, 29.5 end
    GetInboxInvoiceInfo = function() return "seller", "Fish", "Buyer", 0, 0, 0, 0, 0, 0, 0, 4 end
    ns.LedgerOnTakeMoney(1); runTimers()
    local n, live = 0, nil
    for _, e in ipairs(CraftifyDB.log) do if e.k == "sold" then n, live = n + 1, e end end
    check(n == 1 and live.live and live.n == 4 and ns.LedgerPostedOf(prod) == before + 6, "a live sale and its invoice count once (4 units); 6 of the 10 still listed")
    GetInboxHeaderInfo = function() return nil, nil, nil, "Auction expired: Fish", 0 end
    GetInboxItem = function() return "Fish", prod, 134400, 6 end
    ns.LedgerOnMailBack(1)
    local exp
    for _, e in ipairs(CraftifyDB.log) do if e.k == "expired" then exp = e end end
    check(exp and exp.n == 6 and ns.LedgerPostedOf(prod) == before, "the expired mail: the other 6 unsold, the listing is over")
    GetInboxHeaderInfo = function() return nil, nil, nil, "Auction successful: Fish", 1900, 0, 29.5 end
    ns.LedgerOnTakeMoney(1); runTimers()
    local mail
    for _, e in ipairs(CraftifyDB.log) do if e.k == "sold" and e.mail then mail = e end end
    check(mail and mail.n == 4 and math.abs(mail.t - (NOW - 0.5 * 86400)) < 1, "a sale seen only by mail: dated by the mail (30 days minus days left)")
    -- median and rate: one post of 100, sales 0.5-5 h later, 38 expired
    local t0 = NOW - 10 * 3600
    CraftifyDB.log = { { k = "post", id = prod, n = 100, t = t0 } }
    local hrs, units = { 0.5, 1, 2, 3, 4, 5 }, { 20, 10, 10, 10, 6, 6 }
    for i = 1, 4 do CraftifyDB.log[#CraftifyDB.log + 1] = { k = "sold", id = prod, n = units[i], t = t0 + hrs[i] * 3600 } end
    local st = ns.SellThrough(prod)
    local ctx = { auctionPrice = function() return 10000 end, vendorSell = function() return 10 end, soldPerDay = function() return 0 end }
    check(st.sales == 4 and not st.enough and ns.SellAdvice(prod, 500, ctx) == nil, "4 sales: the data's demand stands (here: none, so no advice)")
    for i = 5, 6 do CraftifyDB.log[#CraftifyDB.log + 1] = { k = "sold", id = prod, n = units[i], t = t0 + hrs[i] * 3600 } end
    CraftifyDB.log[#CraftifyDB.log + 1] = { k = "expired", id = prod, n = 38, t = t0 + 9 * 3600 }
    st = ns.SellThrough(prod)
    check(st.posted == 100 and st.sold == 62 and st.expired == 38 and st.sales == 6 and st.enough and math.abs(st.rate - 12.4) < 1e-9 and math.abs(st.median - 2) < 1e-9,
        "sell-through: 100 posted, 62 sold in 5 h (12.4 an hour), median 2 h after posting, 38 expired")
    local a = ns.SellAdvice(prod, 500, ctx)
    check(a and a.measured and a.mine == math.floor(12.4 * 24 + 0.5) and ns.SellAdviceText("Fish", a):find("your sales", 1, true), "from 5 sales: your measured sales replace the data's demand")
    local txt = ns.SellThroughText(st)
    check(txt:find("100 posted", 1, true) and txt:find("62 sold", 1, true) and txt:find("38 expired", 1, true), "the line: " .. txt)
    ns.SetLang("ru"); check(not ns.SellThroughText(st):find("posted", 1, true), "ru: " .. ns.SellThroughText(st)); ns.SetLang("en")
    CraftifyDB.log, GetInboxHeaderInfo, GetInboxInvoiceInfo, GetInboxItem, ns.ProductByName = saveLog, saveHI, saveII, saveGI, savePBN
    CraftifyCharDB.journey[185] = saveJ
end
-- 99. the first-login guide (Onboarding.lua): a fresh install only; settings -> your professions -> a tour of the panel;
--     Esc keeps the page, Skip and Done set onboarded, nothing opens in combat, EN/RU/UA
do
    local G, P, card = ns.Guide, ns.Panel, CraftifyGuide
    local saveC, savePrint, said = InCombatLockdown, print, {}
    local sGP, sGPI, sKnown = GetProfessions, GetProfessionInfo, CraftifyCharDB.known
    local sAll, sInfo, sBase = C_TradeSkillUI.GetAllRecipeIDs, C_TradeSkillUI.GetRecipeInfo, C_TradeSkillUI.GetBaseProfessionInfo
    local sPF = ProfessionsFrame
    if sPF then sPF:Hide() end
    ProfessionsFrame = nil -- login again with no profession window (earlier tests left a stub page without HookScript)
    print = function(s) said[#said + 1] = tostring(s) end
    local function reset()
        if G.active then G.Finish(true) end
        P:Hide(); P.settings:Hide(); runTimers()
        CraftifyDB.welcomed, CraftifyDB.onboarded, CraftifyDB.tour = nil, nil, nil
        for k in pairs(said) do said[k] = nil end
    end
    local function click(b) b._scripts.OnClick(b) end
    -- a fresh install: login queues it instead of the welcome line; seconds later step 1 opens the settings
    reset(); ns.UIOnEvent(nil, "PLAYER_LOGIN")
    local welcome = false
    for _, s in ipairs(said) do if s:find("open a profession window", 1, true) then welcome = true end end
    check(G.pending and CraftifyDB.welcomed and not welcome and not card:IsShown(), "fresh install: login queues the guide instead of the welcome line")
    runTimers()
    check(card:IsShown() and G.i == 1 and P:IsShown() and P.settings:IsShown() and G.target == P.settings and G.glow:IsShown(), "seconds later: step 1, the settings open with the welcome card and a glow on them")
    check(not card.back:IsShown() and card.next:GetText() == "Next" and card.title:GetText() == "Welcome to Craftify", "step 1: Next and Skip tour, no Back")
    click(card.skip)
    check(CraftifyDB.onboarded == true and CraftifyDB.tour == nil and not card:IsShown() and not G.glow:IsShown() and said[#said]:find("/craftify tour", 1, true), "Skip: onboarded, card and glow gone, one chat line on how to see it again")
    -- an existing user (welcomed before this version): nothing at login
    reset(); CraftifyDB.welcomed = true
    ns.UIOnEvent(nil, "PLAYER_LOGIN"); runTimers()
    check(not G.pending and not G.active and not card:IsShown() and CraftifyDB.onboarded == nil, "an existing user (welcomed set): no guide at login")
    -- due in combat: nothing opens until the fight ends; a fight mid-guide hides it and brings the same page back
    reset(); ns.UIOnEvent(nil, "PLAYER_LOGIN")
    InCombatLockdown = function() return true end
    runTimers()
    check(G.active and G.paused and not card:IsShown() and not P:IsShown() and not P.settings:IsShown(), "in combat when it's due: no frame opens, it waits")
    InCombatLockdown = saveC; fire("PLAYER_REGEN_ENABLED")
    check(card:IsShown() and P.settings:IsShown() and not G.paused, "combat over: the guide opens on step 1")
    InCombatLockdown = function() return true end; fire("PLAYER_REGEN_DISABLED")
    check(G.active and not card:IsShown() and not G.glow:IsShown(), "a fight mid-guide: hidden at once, kept")
    InCombatLockdown = saveC; fire("PLAYER_REGEN_ENABLED"); runTimers()
    check(card:IsShown() and G.i == 1 and P.settings:IsShown(), "and back on the same page after it")
    -- step 2: crafting professions wait for their window, gathering is listed; reading Alchemy's window ticks it
    local alch
    for id, r in pairs(ns.RECIPES) do if r[1] == 171 then alch = id; break end end
    GetProfessions = function() return 1, 2, nil, nil, 5 end
    GetProfessionInfo = function(i)
        if i == 1 then return "Alchemy", 1, 1, 75, 0, 0, 171 elseif i == 2 then return "Mining", 2, 55, 75, 0, 0, 186 end
        return "Cooking", 3, 40, 75, 0, 0, 185
    end
    CraftifyCharDB.known = {}
    click(card.next)
    local body = card.body:GetText()
    check(G.i == 2 and not P.settings:IsShown() and card.back:IsShown() and body:find("ReadyCheck-Waiting:14:14|t Alchemy  1/75", 1, true)
        and body:find("ReadyCheck-Waiting:14:14|t Cooking", 1, true) and body:find("Mining  55/75 — |cffa8977agathering", 1, true), "step 2: Alchemy and Cooking wait for their window, Mining listed as gathering")
    C_TradeSkillUI.GetAllRecipeIDs = function() return { alch } end
    C_TradeSkillUI.GetRecipeInfo = function() return { learned = true } end
    C_TradeSkillUI.GetBaseProfessionInfo = function() return { professionID = 171, skillLevel = 1, maxSkillLevel = 75 } end
    fire("TRADE_SKILL_SHOW"); runTimers()
    body = card.body:GetText()
    check(CraftifyCharDB.known[alch] and body:find("ReadyCheck-Ready:14:14|t Alchemy  1/75 — |cff7fd17f1 recipes read", 1, true)
        and body:find("ReadyCheck-Waiting:14:14|t Cooking", 1, true), "Alchemy's window read: ticked with its recipe count, Cooking still waits")
    C_TradeSkillUI.GetAllRecipeIDs, C_TradeSkillUI.GetRecipeInfo, C_TradeSkillUI.GetBaseProfessionInfo = sAll, sInfo, sBase
    -- step 3: the panel on a profession, one callout per tab and control; no anchor (minimap button hidden) = centred, no glow
    P.reportBtn:Show(); P.achBtn:Show(); P.price:Show() -- shown by default in the game (the harness starts frames hidden)
    CraftifyDB.minimap = false; ns.MinimapRefresh()
    click(card.next)
    check(G.i == 3 and P:IsShown() and P.tab == "quest" and not P.overview and ns.plan and G.target == P.tabs[1] and G.glow:IsShown(), "step 3 opens the panel on the Quest tab, the glow on the tab")
    local seen, glowAt, bad = { [3] = G.target }, { [3] = true }, {}
    for _ = 1, #G.PAGES do
        if G.i >= #G.PAGES then break end
        ns.lastError = nil
        click(card.next)
        local pg = G.PAGES[G.i]
        if not card:IsShown() or ns.lastError then bad[#bad + 1] = G.i .. ":" .. tostring(ns.lastError) end
        if pg.tab and P.tab ~= pg.tab then bad[#bad + 1] = "tab" .. G.i end
        seen[G.i], glowAt[G.i] = G.target, G.glow:IsShown()
    end
    check(#bad == 0 and G.i == #G.PAGES, "all " .. (#G.PAGES - 2) .. " tour pages show without errors, each on its tab (bad: " .. table.concat(bad, ",") .. ")")
    check(seen[4] == P.tabs[2] and seen[7] == P.tabs[5] and seen[9] == P.tabs[7] and seen[10] == P.price and seen[13] == P.reportBtn and seen[14] == P.achBtn and glowAt[14],
        "callouts on Leveling, Reputation, Costs, the price line (no Check prices button away from the auction), the i and the medal")
    check(seen[12] == nil and not glowAt[12] and seen[15] == nil and card.next:GetText() == "Done", "minimap button hidden: centred, no glow; the last page says Done")
    -- Esc keeps the page; /craftify tour goes back to it
    for _ = 1, #G.PAGES do if G.i <= 5 then break end; click(card.back) end
    card:Hide()
    check(not G.active and CraftifyDB.tour and CraftifyDB.tour.i == 5 and CraftifyDB.onboarded == nil and not G.glow:IsShown() and said[#said]:find("/craftify tour", 1, true), "Esc: closed, page 5 kept, not marked done")
    SlashCmdList.CRAFTIFY("tour")
    check(G.active and G.i == 5 and card:IsShown() and P.tab == "shop" and G.target == P.tabs[3], "/craftify tour continues on that page")
    for _ = 1, #G.PAGES do if G.i >= #G.PAGES then break end; click(card.next) end
    click(card.next)
    check(CraftifyDB.onboarded == true and CraftifyDB.tour == nil and not card:IsShown() and not G.active, "Done: onboarded, closed")
    SlashCmdList.CRAFTIFY(" Tour ")
    check(G.active and G.i == 1 and card:IsShown() and P.settings:IsShown(), "/craftify tour replays it from step 1 for anyone")
    -- languages: every row has RU and UA; every page renders in each; the open card follows a language switch
    local rowsOk = true
    for _, r in ipairs(G.ROWS) do rowsOk = rowsOk and #r == 4 and r[4] == "x" and r[2] ~= "" and r[3] ~= "" and r[2] ~= r[1] and r[3] ~= r[1] end
    ns.SetLang("ru")
    check(card.title:GetText() == "Добро пожаловать в Craftify" and card.label:GetText():find("Шаг 1 из 3: Настройки", 1, true) and card.next:GetText() == "Далее", "language switch on step 1: the card is redrawn in Russian")
    local langOk = true
    for _, lang in ipairs({ "ru", "ua", "en" }) do
        ns.SetLang(lang)
        for i = 1, #G.PAGES do G.i = i; langOk = ns.Try("guide test", G.Render) and langOk end
    end
    check(rowsOk and langOk and ns.lastError == nil, #G.ROWS .. " guide rows with RU + UA; every page renders in EN, RU and UA")
    G.Finish(true)
    GetProfessions, GetProfessionInfo, CraftifyCharDB.known = sGP, sGPI, sKnown
    CraftifyDB.minimap = nil; ns.MinimapRefresh(); P:Hide(); P.settings:Hide(); ns.Select(197); runTimers()
    print, ProfessionsFrame = savePrint, sPF -- after the timers: the profession hook retries ran without a window
end
-- 100. buying at a merchant:
-- BulkBuy = one stack (money, stock, batches), our box counts "Bought 20 of 100" across clicks,
--      a refused stack goes back into the box, a quest vendor row only fills the box
do
    local saved = { MerchantFrame, GetMerchantItemID, GetMerchantNumItems, GetMerchantItemInfo, C_MerchantFrame, GetMerchantItemMaxStack, BuyMerchantItem, GetMoney, StackSplitFrame, print, ERR_INV_FULL }
    local calls, purse = {}, 1000000
    local goods = { { id = 2678, price = 25, q = 1, avail = -1, max = 20 }, { id = 990801, price = 10, q = 5, avail = -1, max = 22 } }
    MerchantFrame = frame(); MerchantFrame:Show(); MerchantFrame.selectedTab = 1
    GetMerchantNumItems = function() return #goods end
    GetMerchantItemID = function(i) return goods[i] and goods[i].id end
    GetMerchantItemInfo = nil
    C_MerchantFrame = { GetItemInfo = function(i) local g = goods[i]; return g and { price = g.price, stackCount = g.q, numAvailable = g.avail, name = "Item" .. i } end }
    GetMerchantItemMaxStack = function(i) return goods[i].max end
    BuyMerchantItem = function(i, n)
        local g = goods[i]
        calls[#calls + 1] = n; purse = purse - g.price * n / g.q; bags[g.id] = (bags[g.id] or 0) + n
        if g.avail >= 0 then g.avail = g.avail - n / g.q end
    end
    GetMoney = function() return purse end
    print = function() end
    ERR_INV_FULL = "Inventory is full."
    local function run(idx, total) calls = {}; local n, st, why = ns.BulkBuy(idx, total); runTimers(); return table.concat(calls, ","), n, why end
    local c, n = run(1, 100)
    check(c == "20" and n == 20, "one BulkBuy of 100 at max stack 20 buys one stack of 20, nothing more after the timers (" .. c .. ")")
    check(run(1, 7) == "7" and run(2, 12) == "15" and run(2, 42) == "20", "one stack each: 7 -> 7; batches of 5 (stack 22 -> 20): 12 -> 15, 42 -> 20")
    purse = 25 * 7
    check(run(1, 100) == "7", "the purse covers 7: buys 7")
    purse = 0
    local c0, n0, why0 = run(1, 100)
    check(c0 == "" and n0 == 0 and why0 == "money", "no money: nothing bought, why = money")
    purse = 1000000; goods[1].avail = 0
    local c1, n1, why1 = run(1, 100)
    check(c1 == "" and n1 == 0 and why1 == "stock", "vendor out of stock: nothing bought, why = stock")
    goods[1].avail = -1
    -- our box under Blizzard's split box: merchant items only; each Buy click = one stack, the rest stays in the box
    StackSplitFrame = frame()
    fire("MERCHANT_SHOW"); runTimers()
    local owner = frame(); owner.GetName = function() return "MerchantBuyBackItemItemButton" end; owner.GetID = function() return 1 end
    StackSplitFrame.owner = owner; StackSplitFrame:Show()
    check(not (ns.BulkBox and ns.BulkBox:IsShown()), "split box on the buyback item: no bulk box")
    StackSplitFrame:Hide()
    owner.GetName = function() return "MerchantItem1ItemButton" end
    StackSplitFrame:Show()
    local B = ns.BulkBox
    check(B and B:IsShown() and B.idx == 1, "split box on a merchant item: the bulk box shows under it")
    local function click() B.buy._scripts.OnClick(B.buy); runTimers() end
    B.edit:SetText("60"); calls = {}
    click()
    check(table.concat(calls, ",") == "20" and B.edit:GetText() == "40" and B.status:GetText():find("Bought 20 of 60", 1, true)
        and B.status:GetText():find("next 20", 1, true) and B:IsShown(), "box: Buy 60 = one stack of 20; 'Bought 20 of 60 - click Buy again for the next 20', 40 left in the box")
    click(); click()
    check(table.concat(calls, ",") == "20,20,20" and B.edit:GetText() == "" and B.status:GetText() == "Bought 60 of 60", "box: two more clicks = 20 + 20, 'Bought 60 of 60'")
    B.edit:SetText("5"); calls = {}; click()
    check(table.concat(calls, ",") == "5" and B.status:GetText() == "Bought 5 of 5", "box: a new number typed starts a new count (5 of 5)")
    B.edit:SetText("30"); calls = {}; click(); fire("UI_ERROR_MESSAGE", 3, ERR_INV_FULL) -- the server answers after the click
    check(#calls == 1 and B.edit:GetText() == "30" and B.status:GetText():find("bags are full", 1, true), "box: a stack the server refuses (bags full) goes back into the box: 30, 'bags are full'")
    fire("MERCHANT_CLOSED")
    check(not B:IsShown(), "box: closes with the merchant window")
    MerchantFrame:Show()
    -- a quest vendor row: the click only fills the box with the missing 38 (50 needed, 12 owned); Buy then buys one stack
    calls = {}
    ns.QuestAct({ kind = "vendor", id = 2678, need = 50, got = 12, npc = {} })(); runTimers()
    check(#calls == 0 and B:IsShown() and B.idx == 1 and B.edit:GetText() == "38", "quest vendor row at the merchant: fills 38 into the box, buys nothing")
    click()
    check(table.concat(calls, ",") == "20" and B.status:GetText():find("Bought 20 of 38", 1, true) and B.status:GetText():find("next 18", 1, true), "then Buy = 20, 'next 18'")
    calls = {}; B:Hide()
    ns.QuestAct({ kind = "vendor", id = 4291, need = 5, got = 0, npc = {} })(); ns.QuestAct({ kind = "vendor", id = 2678, need = 5, got = 5, done = true, npc = {} })(); runTimers()
    check(#calls == 0 and not B:IsShown(), "a row this merchant doesn't sell, or a done row: no box, nothing bought")
    MerchantFrame, GetMerchantItemID, GetMerchantNumItems, GetMerchantItemInfo, C_MerchantFrame, GetMerchantItemMaxStack, BuyMerchantItem, GetMoney, StackSplitFrame, print, ERR_INV_FULL =
        saved[1], saved[2], saved[3], saved[4], saved[5], saved[6], saved[7], saved[8], saved[9], saved[10], saved[11]
    bags[2678], bags[990801] = nil, nil
end
-- 101. a player, LW 106: Dark Leather Gloves known, they need Fine Leather Gloves whose pattern (2408, AH 4s 49c) he
-- doesn't know: the route gets the pattern (buy row + learn row, never "Ready") or buys the gloves; never a bare "craft first"
do
    GetProfessionInfo = function() return "Leatherworking", 0, 106, 150, 0, 0, 165 end
    local savedKnown, sc, savedSell = CraftifyCharDB.known, CraftifyDB.scanned, CraftifyDB.sellMode
    local old = { sc[2408], sc[2312], sc[4248] }
    CraftifyCharDB.known = { [3765] = true }
    CraftifyDB.sellMode = "ah" -- the gloves' resale is what keeps them on the route here
    for k in pairs(bags) do bags[k] = nil end
    sc[2408], sc[2312], sc[4248] = { 449, time() }, { 1298, time() }, { 30000, time() } -- the gloves he makes sell well: the route keeps them
    local function replan()
        ns.plan = nil; ns.Select(165); ns.state.skill, ns.state.max = 106, 150; ns.SetTarget(150); ns.questCache = nil; CraftifyCharDB.route = {}; ns.PricesChanged(); ns.Recalc()
    end
    replan()
    local st = ns.plan.steps[1]
    check(st and st.spell == 3765, "LW 106: the NOW step is Dark Leather Gloves -> " .. tostring(st and st.spell))
    local glove, pat
    for _, it in ipairs(ns.Shopping({ st }, ns.plan.ctx)) do if it.id == 2312 then glove = it elseif it.id == 2408 then pat = it end end
    check(glove and glove.source == "craft" and pat and pat.recipe and pat.price == 449, "Fine Leather Gloves made: the unknown pattern is on the step's list at 4s 49c")
    local buy, learn, make, bare
    for _, o in ipairs(ns.BuildQuest().objectives) do
        if (o.kind == "ah" or o.kind == "vendor") and o.id == 2408 then buy = o end
        if o.kind == "pattern" and o.spell == 2164 then learn = o end
        if o.kind == "make" and o.spell == 2164 then make = o end
        if o.kind == "getpattern" and o.spell == 2164 then bare = o end
    end
    check(buy and learn and make and not bare, "quest: buy Pattern: Fine Leather Gloves, learn it, then make the gloves")
    ns.Panel.tab = "route"; ns.Panel:Show(); ns.Panel.Render()
    local now
    for _, r in ipairs(ns.Panel.lastRows) do if r.kind == "now" then now = r.frame end end
    local first = now and now.first._text or ""
    check(not first:find("Ready", 1, true) and first:find("Fine Leather Gloves", 1, true), "NOW card: no 'Ready', it says get the pattern first: " .. first)
    -- the pattern costs more than buying the 4 gloves: buy them, no pattern, no make
    sc[2408] = { 500000, time() }; replan()
    st = ns.plan.steps[1]
    local made
    for _, it in ipairs(ns.Shopping({ st }, ns.plan.ctx)) do if it.id == 2408 or (it.id == 2312 and it.source == "craft") then made = it end end
    check(st.spell == 3765 and not made, "a dear pattern: the gloves are bought, no pattern, nothing to craft first -> " .. tostring(st.spell) .. " " .. tostring(made and made.id))
    sc[2408], sc[2312], sc[4248] = old[1], old[2], old[3]
    CraftifyCharDB.known = savedKnown; CraftifyCharDB.route = {}; CraftifyDB.sellMode = savedSell; ns.PricesChanged()
end
-- 102. a fresh install loads with no mode stored (Balanced values until
--      its first plan picks by the purse, ns.PurseDefault, test 110); someone who already used Craftify keeps Balanced
do
    local saved = CraftifyDB
    CraftifyDB = {}; fire("ADDON_LOADED", "Craftify")
    local fresh, freshTV = CraftifyDB.routeMode, ns.TIME_VALUE
    CraftifyDB = { welcomed = true }; fire("ADDON_LOADED", "Craftify")
    local old = CraftifyDB.routeMode
    CraftifyDB = saved; ns.ApplyRouteMode(CraftifyDB.routeMode)
    check(fresh == nil and freshTV == ns.ROUTE_MODES.balanced[1] and old == "balanced", "route mode default: fresh " .. tostring(fresh) .. ", existing " .. tostring(old))
    -- an update (new files, same saved variables): load keeps the user's settings, tour state and mode as they were
    local saved2, char2 = CraftifyDB, CraftifyCharDB
    CraftifyDB = { welcomed = true, onboarded = true, routeMode = "fast", theme = "x", scanVer = 2, scanned = { [2589] = { 10, time() } } }
    CraftifyCharDB = { known = { [3] = true }, targets = { [171] = 300 } }
    fire("ADDON_LOADED", "Craftify")
    local d, c = CraftifyDB, CraftifyCharDB
    CraftifyDB, CraftifyCharDB = saved2, char2; ns.ApplyRouteMode(CraftifyDB.routeMode)
    check(d.onboarded == true and d.routeMode == "fast" and d.theme == "x" and d.scanned[2589] and c.known[3] and c.targets[171] == 300, "update: saved settings, tour state and route mode survive the load")
    do -- an old CraftPath folder next to the new one: switched off, one reload popup; nothing when it is absent
        local sA, sD, sS, off, shown = C_AddOns, StaticPopupDialogs, StaticPopup_Show, {}, nil
        C_AddOns = { IsAddOnLoaded = function(n) return n == "CraftPath" end, DisableAddOn = function(n) off[#off + 1] = n end }
        StaticPopupDialogs, StaticPopup_Show = {}, function(w) shown = w end
        local r = ns.RetireOld(); table.remove(timers)()
        check(r == true and off[1] == "CraftPath" and #off == 2 and shown == "CRAFTIFY_OLD_COPY" and StaticPopupDialogs.CRAFTIFY_OLD_COPY.OnAccept, "update: an old CraftPath copy is switched off and a reload is offered")
        C_AddOns.IsAddOnLoaded = function() return false end; off = {}
        check(ns.RetireOld() == nil and #off == 0, "update: no old copy, nothing is switched off")
        C_AddOns, StaticPopupDialogs, StaticPopup_Show = sA, sD, sS
    end
end
-- 103. Pattern: Azure Silk Cloak is sold only at Hammerfall (Arathi). Each mode
--      either skips it, or goes once: the stage's shopping in Orgrimmar first, then one trip (the Expert rank in Undercity,
--      never Winterspring), learn and craft after it, back to Undercity
do
    for k in pairs(bags) do bags[k] = nil end
    local saveKnown, saveMode, saveLevel, saveMap = CraftifyCharDB.known, CraftifyDB.routeMode, UnitLevel, C_Map.GetBestMapForUnit
    UnitLevel = function() return 40 end
    C_Map.GetBestMapForUnit = function() return ns.ZONE_MAP["Orgrimmar"] end -- the character stands in Orgrimmar
    local went = {}
    for _, mode in ipairs({ "budget", "balanced", "fast" }) do
        CraftifyDB.routeMode = mode; ns.ApplyRouteMode(mode)
        CraftifyCharDB.known = {}
        for spell, r in pairs(ns.RECIPES) do if r[1] == 197 and r[8] == "t" and r[7] <= 140 then CraftifyCharDB.known[spell] = true end end
        GetProfessionInfo = function() return "Tailoring", 0, 140, 150, 0, 0, 197 end
        CraftifyCharDB.farm = nil; ns.plan = nil; CraftifyCharDB.route = {}; ns.Select(197); ns.SetTarget(225)
        ns.questCache = nil
        local q = ns.BuildQuest()
        local lastHome, firstAway, firstCraft, rank, arathi = 0, 999, 999, nil, false
        for i, o in ipairs(q.objectives) do
            local z = (o.npc or o.from or {}).zone
            if o.kind == "craft" or o.kind == "make" then firstCraft = math.min(firstCraft, i)
            elseif o.kind == "ah" or ((o.kind == "vendor" or o.kind == "mail") and (not z or z == "Orgrimmar" or z == "any capital")) then lastHome = i
            elseif z and z ~= "Orgrimmar" and o.kind ~= "sell" then firstAway = math.min(firstAway, i) end
            if o.kind == "rank" then rank = o end
            arathi = arathi or z == "Arathi Highlands"
        end
        local rz = rank and rank.npc and rank.npc.zone
        check(rz == "Undercity" or rz == "Hillsbrad Foothills", mode .. ": Expert Tailoring in Undercity or Tarren Mill, not Winterspring (" .. tostring(rz) .. ")")
        if arathi then
            went[#went + 1] = mode
            check(lastHome < firstAway and firstAway < firstCraft and q.trip and q.trip.back == "Undercity",
                string.format("%s: Hammerfall on one trip - buy here (last %d), travel (first %d), craft (%d); back to %s", mode, lastHome, firstAway, firstCraft, tostring(q.trip and q.trip.back)))
        end
    end
    io.write("   modes that go to Hammerfall: " .. (went[1] and table.concat(went, ", ") or "none") .. string.char(10))
    CraftifyDB.routeMode = saveMode; ns.ApplyRouteMode(saveMode); CraftifyCharDB.known = saveKnown; UnitLevel = saveLevel; C_Map.GetBestMapForUnit = saveMap
    CraftifyCharDB.route = {}; ns.plan = nil
end
-- 103b. one far trip covers its neighbours (Hillsbrad + Arathi), and a far pattern costs its real trip: after the
--       Hillsbrad trip the Arathi pattern rides along; alone, a recipe taught here wins over it
do
    local saveR, saveVM, saveNP = ns.RECIPES, ns.VENDOR_MATS, ns.NPC_PLACES
    ns.NPC_PLACES = setmetatable({ [990211] = { "Hill Vendor", "Hillsbrad Foothills", 50, 50, "H" }, [990212] = { "Arathi Vendor", "Arathi Highlands", 50, 50, "H" },
                                   [990213] = { "Here Vendor", "Orgrimmar", 50, 50, "H" } }, { __index = saveNP })
    ns.VENDOR_MATS = setmetatable({ [990311] = { 100, { 990211 } }, [990312] = { 100, { 990212 } }, [990313] = { 500, { 990213 } } }, { __index = saveVM })
    local function plan(withHill)
        ns.RECIPES = { [990022] = { 9999, 990032, 1, 20, 30, 35, 40, "i", 990312, { 2320, 1 } }, -- Arathi pattern
                       [990023] = { 9999, 990033, 1, 20, 30, 35, 40, "s", 0, { 990313, 1 } } } -- here, 5s a craft
        if withHill then ns.RECIPES[990021] = { 9999, 990031, 1, 10, 20, 25, 30, "i", 990311, { 2320, 1 } } end -- Hillsbrad pattern
        local ok, steps = pcall(ns.LevelPlan, 9999, withHill and 10 or 20, 40, ns.MakeCtx({ faction = "H", now = time(), here = "Orgrimmar", level = 60 }))
        ns.RECIPES = saveR
        assert(ok, tostring(steps))
        local at = {}
        for _, s in ipairs(steps) do at[#at + 1] = s.spell end
        return withHill and steps[2] and steps[2].spell or steps[1].spell, table.concat(at, " ") -- the pick at 20
    end
    local mates = {}
    for _, z in ipairs(ns.TripMates("Hillsbrad Foothills")) do mates[z] = true end
    check(mates["Arathi Highlands"] and mates.Undercity and #ns.TripMates("Orgrimmar") == 1, "Hillsbrad, Arathi and Undercity: one trip")
    local alone, a1 = plan(false)
    local after, a2 = plan(true)
    check(alone == 990023 and after == 990022, "Arathi pattern: alone a real trip (" .. a1 .. "), after the Hillsbrad trip on the way (" .. a2 .. ")")
    ns.VENDOR_MATS, ns.NPC_PLACES = saveVM, saveNP
end
-- 104. Engineering from Orgrimmar on Fast stays in the city: every route recipe is taught or sold in Orgrimmar (or the
--      auction), except at the one zone the Artisan rank needs anyway (Tanaris); a far trainer is a far trip on Fast
do
    local saveMode, saveMap, saveKnown = CraftifyDB.routeMode, C_Map.GetBestMapForUnit, CraftifyCharDB.known
    C_Map.GetBestMapForUnit = function() return ns.ZONE_MAP["Orgrimmar"] end
    CraftifyDB.routeMode = "fast"; ns.ApplyRouteMode("fast")
    check(ns.TRIP_HONEST and ns.TripCost("Tanaris", "H", "Orgrimmar", nil, not ns.TRIP_HONEST) == ns.TRIP_FAR, "Fast: a far trainer costs a far trip")
    CraftifyCharDB.known = {}
    for spell, r in pairs(ns.RECIPES) do if r[1] == 202 and r[8] == "s" then CraftifyCharDB.known[spell] = true end end
    GetProfessionInfo = function() return "Engineering", 0, 1, 75, 0, 0, 202 end
    CraftifyCharDB.farm = nil; ns.plan = nil; CraftifyCharDB.route = {}; ns.Select(202); ns.SetTarget(300)
    local away = {}
    for _, s in ipairs(ns.plan.steps) do
        local r = ns.RECIPES[s.spell]
        if r[8] ~= "s" and not ns.TeachesHere(s.spell, r, ns.plan.ctx) then
            local z = "?"
            if r[8] == "t" then local t = ns.NearestTrainers(202, r[4], 1, s.spell)[1]; z = t and t[3] or z
            else local _, npc = ns.Vendor(r[9], "H"); z = npc and ns.NPC_PLACES[npc] and ns.NPC_PLACES[npc][2] or z end
            away[z] = (away[z] or "") .. " " .. s.spell
        end
    end
    local zs = {}
    for z, sp in pairs(away) do zs[#zs + 1] = z .. ":" .. sp end
    -- clean data: Forever's own 289-300 recipes have no known source yet ("?" until the recipe-source collector), so
    -- the last points need Winterspring's schematic; anything else away is a regression
    local okZ = true
    for z in pairs(away) do okZ = okZ and (z == "Tanaris" or z == "Winterspring") end
    check(okZ, "Engineering on Fast from Orgrimmar: recipes away only where the rank goes (+ Winterspring until 0.3) (" .. (zs[1] and table.concat(zs, "; ") or "none") .. ")")
    CraftifyDB.routeMode = saveMode; ns.ApplyRouteMode(saveMode); C_Map.GetBestMapForUnit = saveMap; CraftifyCharDB.known = saveKnown
    CraftifyCharDB.route = {}; ns.plan = nil
end
-- 105. writs and crates: crate bundles parsed from the crate's text and priced, the cheapest
-- marked; one fixture per writ state; "craft it myself" -> Purchases "Orders" apart from the route; an order's purchase
-- never commits or re-plans
do
    local P = ns.Panel
    local saveName, saveTime = C_Item.GetItemNameByID, GetTime
    -- a. bundle parsing: a dash, an en dash or a bullet; names to ids; a Russian client's names
    local b = ns.ParseBundles("Use: fill the crate with one bundle:\n- 20 Strange Dust\n- 4 Greater Magic Essence\n– 6 Small Glimmering Shard\n• 2 Large Glimmering Shard\nRequires level 10")
    check(#b == 4 and b[1].id == 10940 and b[1].n == 20 and b[2].id == 10939 and b[3].id == 10978 and b[3].n == 6 and b[4].id == 11084 and b[4].n == 2, "crate bundles parsed from its text: 4 lines, names -> ids")
    C_Item.GetItemNameByID = function(id) if id == 4359 then return "Горсть медных болтов" end end
    GetTime = function() return NOW + 100 end -- the name index rebuilds on a miss at most every 30 s
    local ru = ns.ParseBundles("- 16 Горсть медных болтов\r\n- 4 Неизвестная вещь")
    C_Item.GetItemNameByID, GetTime = saveName, saveTime
    check(#ru == 2 and ru[1].id == 4359 and ru[1].n == 16 and ru[2].id == nil and ru[2].name == "Неизвестная вещь", "Russian crate text: client names resolve, an unknown one is kept to resolve later")
    -- b. the cheapest bundle at today's prices, the crate's own price, the tooltip, the Writs tab rows
    CraftifyDB.scanned = { [10940] = { 300, time() }, [10939] = { 2500, time() }, [10978] = { 480, time() }, [11084] = { 2000, time() }, [248685] = { 120, time() } }
    ns.PricesChanged()
    local ctx = ns.Ctx()
    local list, best = ns.CratePrices(248685, ctx)
    check(best == 3 and list[3].cost == 2880 and list[1].cost == 6000, "cheapest bundle: 6 Small Glimmering Shard for 28s 80c (" .. tostring(best) .. ")")
    local fill = ns.CrateFillText(248685, ctx)
    check(fill == "Fill with: 6 Small Glimmering Shard ~" .. ns.Money(2880, true), "fill line: " .. tostring(fill))
    local lines = {}
    local tt = { AddLine = function(_, t) lines[#lines + 1] = t end, AddDoubleLine = function(_, l, r) lines[#lines + 1] = l .. " = " .. r end }
    ns.CrateTip(tt, 248685)
    local all = table.concat(lines, " | ")
    check(lines[1]:find("Fill with: 6 Small Glimmering Shard", 1, true) and lines[4]:find("^> 6 Small Glimmering Shard") and all:find("Empty crate on the auction = " .. ns.Money(120, true), 1, true)
        and all:find("Hand in at: Durotar Supply and Logistics", 1, true), "crate tooltip: fill line, cheapest marked, empty crate price, the camp: " .. all)
    lines = {}; ns.CrateTip(tt, 248682)
    check(#lines == 0, "a crate whose bundles aren't known yet: no tooltip lines")
    C_Item.GetItemNameByID = function(id) if id == 248682 then return "Waylaid Crate: Apprentice Herbs" end end
    ns.SeenTip(nil, { id = 248682, lines = { { leftText = "Waylaid Crate: Apprentice Herbs" }, { leftText = "|cff00ff00- 20 Peacebloom|r" }, { leftText = "- 20 Silverleaf" } } })
    C_Item.GetItemNameByID = saveName
    local cb, src = ns.CrateBundles(248682)
    check(src == "seen" and #cb == 2 and cb[1].n == 20 and CraftifyDB.collect.cratePrefix.enUS == "Waylaid Crate", "hovered crate: its bundles learned from the tooltip, the client's crate word kept")
    local out = {}; ns.CrateRows(out)
    check(out[1].kind == "head" and #out == 4 and out[2].text:find("Fill with: 6 Small Glimmering Shard", 1, true) and out[2].text:find("crate ~", 1, true)
        and out[2].text:find("in all ~" .. ns.Money(3000, true), 1, true), "Writs tab crate rows: the crate on the auction first, with what it costs filled: " .. out[2].text:gsub("\n", " / "))
    check(out[3].text:find("not on the auction now", 1, true) and out[4].text:find("not on the auction now", 1, true), "the crates not listed today come after it and say so")
    lines = {}; ns.CrateTip(tt, 248685)
    check(table.concat(lines, " | "):find("Crate and the cheapest fill = " .. ns.Money(3000, true), 1, true), "crate tooltip: the crate and its cheapest fill together")
    do
        local asked, pinned; local realS, realP = ns.SearchAuction, ns.Pin
        ns.SearchAuction = function(n) asked = n end; ns.Pin = function(z) pinned = z end
        out[2].onClick(); AuctionHouseFrame:Show(); out[2].onClick(); AuctionHouseFrame:Hide()
        ns.SearchAuction, ns.Pin = realS, realP
        check(pinned == "The Barrens" and asked and asked:find("Crate", 1, true), "a crate row answers a click: the supply camp on the map, the crate's search at the auction")
        check(out[2].kind == "crate" and out[2].id == 248685 and out[2].fill and out[2].fill.id == 10978 and out[2].fill.n == 6,
            "a crate row carries its icon and today's cheapest fill")
        local P2 = ns.Panel
        local tab0, h0, lh0 = P2.tab, P2.GetHeight, P2.list._h
        P2.tab, P2.offset = "writs", 0; P2.list._h = 20000; P2.GetHeight = function() return 20000 end; P2:Show(); P2.Render()
        local fr
        for _, r in ipairs(P2.lastRows) do if r.kind == "crate" and r.d.id == 248685 then fr = r.frame end end
        local s = {}; ns.SearchAuction = function(n) s[#s + 1] = n end
        if fr then fr.crateB._scripts.OnClick(fr.crateB); fr.fillB._scripts.OnClick(fr.fillB) end
        ns.SearchAuction = realS
        P2.tab, P2.GetHeight, P2.list._h = tab0, h0, lh0
        check(fr and fr.fillB._shown and #s == 2 and s[1]:find("Crate", 1, true) and s[2] == "Small Glimmering Shard" and ns.lastError == nil,
            "the crate's two icons search the auction: the crate, then its cheapest fill (" .. table.concat(s, " / ") .. ")")
        -- a writ names its item a little differently from the item itself
        check(ns.ProductNear("Elixir of Ogre's Strength") == 3391 and ns.ProductNear("Gyromatic Micro-Adjuster") == 10498 and ns.ProductNear("Potion of Demonslaying") == 9224
            and ns.ProductNear("Elixir of Something Else") == nil, "a writ's item is found by a name spelled a little differently; a stranger name finds nothing")
        local saveW = CraftifyDB.collect.writs
        CraftifyDB.collect.writs = { [264011] = { name = "Craftsman's Writ: Elixir of Ogre's Strength", seen = time() } }
        ns.BuildWrits()
        check(ns.WRITS[-264011][2] == 3391, "a writ seen before its item could be named gets it from its name")
        CraftifyDB.collect.writs = saveW; ns.BuildWrits()
    end
    -- c. one fixture per state (Leatherworking 250)
    GetProfessions = function() return 1 end
    GetProfessionInfo = function() return "Leatherworking", 0, 250, 300, 0, 0, 165 end
    ns.Select(165)
    local pick = {}
    local keys = {}
    for k in pairs(ns.WRITS) do keys[#keys + 1] = k end
    table.sort(keys, function(x, y) return ns.WRITS[x][1] < ns.WRITS[y][1] end)
    for _, k in ipairs(keys) do
        local w = ns.WRITS[k]
        local sp = ns.WritMaker(w[2]); local r = sp and ns.RECIPES[sp]
        if r and r[1] == 165 and r[4] <= 250 and not pick.craft then pick.craft = w
        elseif r and r[1] == 165 and r[4] > 250 and not pick.skill then pick.skill = w
        elseif r and r[1] ~= 165 and not pick.buy then pick.buy = w
        elseif r and r[1] ~= 165 and not pick.ready then pick.ready = w
        elseif r and r[1] ~= 165 and not pick.done then pick.done = w end
    end
    local saveKnown = CraftifyCharDB.known
    CraftifyCharDB.known = { [ns.WritMaker(pick.craft[2])] = true }
    bags[pick.ready[2]] = 1
    CraftifyDB.collect.writs[pick.done[1]] = { quest = 95002, name = "done writ" }; ns.BuildWrits()
    local saveQ = C_QuestLog
    C_QuestLog = { IsQuestFlaggedCompleted = function(q) return q == 95002 end }
    local rows = ns.WritBoard(ns.Ctx(), ns.WritMe())
    local by = {}
    for _, r in ipairs(rows) do by[r.id] = r end
    local okLW = true
    for _, r in ipairs(rows) do
        local sr = r.spell and ns.RECIPES[r.spell]
        if sr and sr[1] == 165 and sr[4] <= 250 and r.id ~= pick.craft[1] then okLW = okLW and (r.state == "learn" or r.state == "recipe") end
    end
    check(by[pick.craft[1]].state == "craft" and by[pick.skill[1]].state == "skill" and by[pick.skill[1]].needSkill > 250 and by[pick.buy[1]].state == "buy"
        and by[pick.ready[1]].state == "ready" and by[pick.done[1]].state == "done" and okLW, "writ states: craft (known, skill) / skill N / buy / ready (item in bags) / done today; unknown LW recipes learn or recipe")
    check(ns.WritStateText(by[pick.skill[1]]):find("needs skill " .. by[pick.skill[1]].needSkill, 1, true) and ns.WritStateText(by[pick.ready[1]]):find("can turn in", 1, true), "state tags: " .. ns.WritStateText(by[pick.skill[1]]))
    bags[pick.ready[2]] = nil; CraftifyDB.collect.writs[pick.done[1]] = nil; ns.BuildWrits(); C_QuestLog = saveQ; CraftifyCharDB.known = saveKnown
    -- d. craft it myself -> Purchases "Orders" (route + order counts), the route untouched
    GetProfessionInfo = function() return "Tailoring", 0, 142, 150, 0, 0, 197 end
    CraftifyCharDB.route = {}; ns.Select(197); ns.SetTarget(225)
    local routeIds = {}
    for _, it in ipairs(ns.plan.shopping) do if it.source ~= "craft" then routeIds[it.id] = it.count end end
    local order, shared
    for _, k in ipairs(keys) do
        local w = ns.WRITS[k]
        local sp = ns.WritMaker(w[2]); local r = sp and ns.RECIPES[sp]
        if r and r[1] == 197 then
            for i = 1, #r[10], 2 do if routeIds[r[10][i]] and not shared then order, shared = w, r[10][i] end end
            order = order or w
        end
    end
    check(order ~= nil, "a Tailoring writ to order" .. (shared and (", sharing item " .. shared .. " with the route") or ""))
    ns.CommitRoute()
    local function snap() local s = {}; for _, st in ipairs(ns.plan.steps) do s[#s + 1] = st.spell .. ":" .. st.from .. "-" .. st.to end; return table.concat(s, ",") end
    local before, commit = snap(), CraftifyCharDB.route[197] and CraftifyCharDB.route[197].committed
    ns.ToggleOrder(order[1])
    check(CraftifyCharDB.orders[order[1]] and snap() == before and CraftifyCharDB.route[197].committed == commit, "Craft myself: the order is kept, the route and its commitment untouched")
    P.overview = false; P.tab, P.offset, P.shopScope = "shop", 0, "all"; P:Show()
    local oldH, oldListH = P.GetHeight, P.list._h
    P.list._h = 20000; P.GetHeight = function() return 20000 end; P.Render()
    local head, rowsO = nil, {}
    for _, r in ipairs(P.lastRows) do
        if r.kind == "head" and r.d.text == "Orders" then head = r end
        if r.kind == "shop" and r.d.order and not r.d.recipeFor then rowsO[#rowsO + 1] = r.d end
    end
    local mats = ns.OrderMats(order)
    local okCount = #rowsO == #mats
    for _, d in ipairs(rowsO) do
        local need = 0
        for _, m in ipairs(mats) do if m.id == d.id then need = m.need end end
        okCount = okCount and d.count == need + ns.RouteNeed(d.id) and d.source == string.format("route %d · orders %d", ns.RouteNeed(d.id), need)
    end
    check(ns.lastError == nil and head and okCount and #rowsO > 0, "Purchases: an Orders section with " .. #rowsO .. " materials, each route + order (" .. (rowsO[1] and rowsO[1].source or "?") .. ")")
    -- e. an order's purchase (the route already covered) neither commits nor re-plans; a route purchase still commits
    local id = shared or mats[1].id
    bags[id] = ns.RouteNeed(id) -- the route's share is in the bags
    local commits, recalcs = 0, 0
    local realC, realR = ns.CommitRoute, ns.Recalc
    ns.CommitRoute = function() commits = commits + 1 end; ns.Recalc = function() recalcs = recalcs + 1 end
    ns.PendingBuy(id, 5, 0, ns.RouteNeed(id) > 0 and 197 or nil, time()); ns.OnBought()
    check(commits == 0 and recalcs == 0, "an order's purchase: no commit, no re-plan (item " .. id .. ", route keeps " .. ns.RouteNeed(id) .. ")")
    local other
    -- only this stage's net need commits (ns.StageNet); a later stage's material is no commit
    local later
    for rid in pairs(routeIds) do
        if rid ~= id and not ns.OrderBuy(rid, 0) then
            if ns.StageNet(rid) > 0 then if not other or rid < other then other = rid end elseif not later or rid < later then later = rid end
        end
    end
    if later then ns.PendingBuy(later, 1, 0, 197, time()); ns.OnBought() end
    check(commits == 0, "a later stage's material (" .. tostring(later) .. ") bought: no commit")
    recalcs = 0
    ns.PendingBuy(other, 1, 0, 197, time()); ns.OnBought()
    check(commits == 1 and recalcs == 1, "a material of this stage bought: the route commits and re-plans as before")
    ns.CommitRoute, ns.Recalc = realC, realR
    bags[id] = nil; CraftifyCharDB.mail = nil
    ns.ToggleOrder(order[1])
    P.Render()
    local gone = true
    for _, r in ipairs(P.lastRows) do if r.kind == "head" and r.d.text == "Orders" then gone = false end end
    check(gone and next(CraftifyCharDB.orders) == nil, "Undo order: the Orders section goes")
    P.GetHeight, P.list._h = oldH, oldListH
    CraftifyDB.scanned = {}; ns.PricesChanged(); CraftifyCharDB.route = {}
end
-- 106. instance / combat mode (Forever: unit names, GUIDs, chat text, cooldowns and facing are secret values there). Every
--      tab and mode, hovers (tooltips), the guide, writs, crates, tasks, the bulk box, settings, report, achievements, item and
--      unit tooltips and every event with secret arguments; then the same in combat. Nothing may reach the error handler or
--      Craftify's own error log (ns.Try), and no protected action may run (the taint guard at the top)
do
    armForbidden()
    local P, G = ns.Panel, ns.Guide
    local savePF = ProfessionsFrame
    ProfessionsFrame = frame(); ProfessionsFrame.CraftingPage = frame() -- a whole window (earlier tests left a stub page without HookScript)
    ProfessionsFrame.CraftingPage.SchematicForm = { GetRecipeInfo = function() return nil end }; ProfessionsFrame.CraftingPage.RecipeList = {}
    local rawtype, secretOf = type, setmetatable({}, { __mode = "k" })
    local function boom() error("attempt to use a secret value", 2) end
    local function secret(kind) -- the game's secret value: throws on index, compare, arithmetic, length; type() still says its kind
        local p = newproxy(true); local mt = getmetatable(p)
        for _, m in ipairs({ "__index", "__newindex", "__lt", "__le", "__add", "__sub", "__mul", "__div", "__mod", "__pow", "__unm", "__len", "__call" }) do mt[m] = boom end
        mt.__concat = function() return p end -- secret .. text stays secret
        mt.__tostring = function() return "<secret " .. kind .. ">" end
        secretOf[p] = kind
        return p
    end
    local s0 = secret("string")
    check(not pcall(function() return s0:match("x") end) and not pcall(function() return s0 < "a" end) and not pcall(function() return #s0 end), "secret stand-in throws on index, compare and length")
    local saved = { type = type, issecretvalue = issecretvalue, UnitName = UnitName, UnitGUID = UnitGUID, GetPlayerFacing = GetPlayerFacing, UnitCastingInfo = UnitCastingInfo,
                    GetSpellCooldown = GetSpellCooldown, GetItemCooldown = GetItemCooldown, C_Spell = C_Spell, C_NamePlate = C_NamePlate, OpenWorldMap = OpenWorldMap,
                    InCombatLockdown = InCombatLockdown, IsInInstance = IsInInstance, IsInGuild = IsInGuild, SendChatMessage = SendChatMessage, print = print,
                    OpenRecipe = C_TradeSkillUI.OpenRecipe, GetRecipeCooldown = C_TradeSkillUI.GetRecipeCooldown, GetPlayerMapPosition = C_Map.GetPlayerMapPosition,
                    GetBestMapForUnit = C_Map.GetBestMapForUnit, GetUnit = GameTooltip.GetUnit, MenuUtil = MenuUtil }
    type = function(v) return secretOf[v] or rawtype(v) end
    issecretvalue = function(v) return v ~= nil and secretOf[v] ~= nil end
    UnitName = function() return secret("string"), secret("string") end
    UnitGUID = function() return secret("string") end
    GetPlayerFacing = function() return secret("number") end
    UnitCastingInfo = function() return secret("string"), secret("string"), 136243, secret("number"), secret("number") end
    GetSpellCooldown = function() return secret("number"), secret("number"), 1 end
    GetItemCooldown = function() return secret("number"), secret("number"), 1 end
    C_Spell = setmetatable({ GetSpellCooldown = function() return { startTime = secret("number"), duration = secret("number") } end }, { __index = saved.C_Spell })
    C_TradeSkillUI.GetRecipeCooldown = function() return secret("number") end
    C_Map.GetBestMapForUnit = function() return ns.ZONE_MAP["Orgrimmar"] end
    C_Map.GetPlayerMapPosition = function() return { x = secret("number"), y = secret("number") } end
    local plate = frame(); plate.namePlateUnitToken = "nameplate1"; plate.IsForbidden = function() return false end
    C_NamePlate = { GetNamePlateForUnit = function() return plate end, GetNamePlates = function() return { plate } end }
    OpenWorldMap = function() if InCombatLockdown() then forbiddenCalls[#forbiddenCalls + 1] = "OpenWorldMap in combat" end end
    C_TradeSkillUI.OpenRecipe = function() if timerNow or InCombatLockdown() then forbiddenCalls[#forbiddenCalls + 1] = "OpenRecipe without the player's click" end end
    local sent = {}
    SendChatMessage = function(msg, ch) sent[#sent + 1] = ch end
    IsInGuild = function() return true end
    print = function() end
    MenuUtil = { CreateContextMenu = function(owner, gen) gen(owner, { CreateTitle = function() end, CreateButton = function() end, CreateDivider = function() end }) end }
    local errs, realLog = {}, ns.LogError
    ns.LogError = function(where, err) errs[#errs + 1] = tostring(where) .. ": " .. tostring(err); return realLog(where, err) end
    local function step(name, fn, ...) local ok, err = pcall(fn, ...); if not ok then errs[#errs + 1] = name .. ": " .. tostring(err) end end
    local function S(k) return secret(k or "string") end
    local function events() -- every event Craftify listens to that carries a value the game may hide
        for _, e in ipairs({ "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED" }) do
            step(e, fire, e, S(), S(), S("number")); step(e .. " player", fire, e, "player", S(), 2387)
        end
        for _, e in ipairs({ "CHAT_MSG_SYSTEM", "CHAT_MSG_SKILL", "CHAT_MSG_COMBAT_FACTION_CHANGE", "UI_ERROR_MESSAGE", "NEW_RECIPE_LEARNED" }) do step(e, fire, e, S(), S()) end
        step("CHAT_MSG_ADDON", fire, "CHAT_MSG_ADDON", S(), S(), "WHISPER", S())
        step("QUEST_TURNED_IN", fire, "QUEST_TURNED_IN", S("number"), S("number"), S("number"))
        step("COMMODITY_PRICE_UPDATED", fire, "COMMODITY_PRICE_UPDATED", S("number"), S("number"))
        for _, e in ipairs({ "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "UPDATE_MOUSEOVER_UNIT", "PLAYER_TARGET_CHANGED", "BAG_UPDATE_COOLDOWN", "TRADE_SKILL_SHOW", "SKILL_LINES_CHANGED" }) do step(e, fire, e, "nameplate1") end
        step("notice filter", ns.MarketNoticeFilter, nil, "CHAT_MSG_CHANNEL_NOTICE", S(), S(), S())
        for _, fn in ipairs(tipPost[Enum.TooltipDataType.Item] or {}) do
            step("item tip secret", fn, GameTooltip, { id = S("number") })
            step("item tip", fn, GameTooltip, { id = ns.plan and ns.plan.shopping[1] and ns.plan.shopping[1].id or 2589, lines = { { leftText = S() } } })
        end
        GameTooltip.GetUnit = function() return S(), "mouseover" end
        for _, fn in ipairs(tipPost[Enum.TooltipDataType.Unit] or {}) do step("unit tip", fn, GameTooltip, {}) end
        GameTooltip.GetUnit = saved.GetUnit
        step("pin", ns.Pin, "Orgrimmar", 50, 50, "Someone", false, "why")
        step("nav", ns.NavUpdate); step("is npc", ns.IsNpc, "nameplate1", "Someone"); step("plates", ns.FarmPlatesRefresh); step("nav plates", ns.NavPlatesRefresh)
        step("cooldown spell", function() assert(ns.CooldownRemaining(17187, ns.CooldownRecipes()[17187]) == nil, "a secret cooldown must read as unknown") end)
        step("cooldown item", ns.CooldownRemaining, 19566, ns.CooldownRecipes()[19566]); step("cooldown scan", ns.CooldownScan)
        step("learned line", function() assert(ns.LearnedFromSystem(S()) == nil) end)
        step("timers", runTimers)
    end
    local function hovers() -- every row's tooltip and every row's click on this page
        for _, r in ipairs(P.lastRows or {}) do
            local f = r.frame
            if f and f._scripts.OnEnter then step("hover " .. tostring(r.kind), f._scripts.OnEnter, f) end
            if f and f._scripts.OnLeave then step("leave", f._scripts.OnLeave, f) end
        end
    end
    local function pages(tag) -- every tab and mode of the panel
        P:Show(); P.overview = false
        for _, mode in ipairs({ "alone", "dock", "ah", "trainer", "book" }) do
            P.mode = mode
            for _, tab in ipairs({ "quest", "route", "shop", "writs", "rep", "rare", "costs", "profit" }) do
                P.tab, P.offset = tab, 0
                step(tag .. " " .. mode .. " " .. tab, P.Render); hovers()
            end
        end
        P.mode = "alone"
        P.overview = true; step(tag .. " overview", P.Render); runTimers(); hovers(); P.overview = false
        step(tag .. " tracker", ns.TrackerUpdate)
        step(tag .. " settings", function() P.settings:Show(); P.settings.Refresh(); P.settings:Hide() end)
        step(tag .. " report", function() ns.ReportShow(); CraftifyReport:Hide() end)
        step(tag .. " achievements", function() ns.AchShow(); ns.AchRender(); CraftifyAchievements:Hide() end)
        step(tag .. " workshop", function() ns.ShowWorkshop(); ns.MarketRender(); CraftifyWorkshop:Hide() end)
        step(tag .. " writs", function() local out = {}; ns.CrateRows(out); ns.WritBoard(ns.Ctx(), ns.WritMe()); ns.CrateTip(GameTooltip, 248685) end)
    end
    local function professions(tag)
        GetProfessionInfo = function() return "Tailoring", 0, 142, 150, 0, 0, 197 end
        ns.Select(197); ns.SetTarget(225); pages(tag .. " tailoring")
        GetProfessionInfo = function() return "Cooking", 0, 300, 300, 0, 0, 185 end
        local leg = CraftifyDB.legacy; CraftifyDB.legacy = { [185] = 5 }; ns.PricesChanged()
        ns.Select(185); ns.SetTarget(300); ns.state.skill, ns.state.max = 300, 300; ns.questCache = nil; pages(tag .. " cooking mastered")
        step(tag .. " task", function() local spell; for sp, r in pairs(ns.RECIPES) do if r[1] == 185 then spell = sp; break end end; ns.AddTask(spell, "vendor", 5); P.tab = "quest"; P.Render(); ns.TrackerUpdate(); ns.RemoveTask(spell) end)
        CraftifyDB.legacy = leg; ns.PricesChanged()
        GetProfessionInfo = function() return "Alchemy", 0, 300, 300, 0, 0, 171 end
        ns.Select(171); ns.SetTarget(300); ns.state.skill, ns.state.max = 300, 300; ns.questCache = nil; pages(tag .. " alchemy mastered")
        step(tag .. " fishing", function() ns.Select(ns.FISHING); P.Render(); hovers() end)
        GetProfessionInfo = function() return "Tailoring", 0, 142, 150, 0, 0, 197 end
        ns.Select(197); ns.SetTarget(225)
    end
    -- the guide and its tour, the bulk box, achievements share, announce
    local function extras(tag)
        step(tag .. " guide", function()
            SlashCmdList.CRAFTIFY("tour"); runTimers()
            for _ = 1, #G.PAGES + 1 do if not G.active then break end; CraftifyGuide.next._scripts.OnClick(CraftifyGuide.next); runTimers() end
            if G.active then G.Finish(true) end
        end)
        step(tag .. " bulk box", function()
            local keep = { MerchantFrame, GetMerchantItemID, GetMerchantNumItems, C_MerchantFrame, GetMerchantItemMaxStack, BuyMerchantItem, GetMoney }
            MerchantFrame = frame(); MerchantFrame:Show(); MerchantFrame.selectedTab = 1
            GetMerchantNumItems = function() return 1 end; GetMerchantItemID = function() return 2678 end; GetMoney = function() return 100000 end
            C_MerchantFrame = { GetItemInfo = function() return { price = 25, stackCount = 1, numAvailable = -1, name = "Item" } end }
            GetMerchantItemMaxStack = function() return 20 end
            local bought = 0; BuyMerchantItem = function() bought = bought + 1 end
            local split = frame(); local owner = frame(); owner.GetName = function() return "MerchantItem1ItemButton" end; owner.GetID = function() return 1 end
            split.owner = owner; ns.BulkBoxShow(split)
            local B = ns.BulkBox; B.edit:SetText("30"); B.buy._scripts.OnClick(B.buy)
            fire("UI_ERROR_MESSAGE", S(), S()); fire("MERCHANT_CLOSED"); runTimers()
            assert(bought <= 1, "one click buys at most one stack")
            MerchantFrame, GetMerchantItemID, GetMerchantNumItems, C_MerchantFrame, GetMerchantItemMaxStack, BuyMerchantItem, GetMoney = keep[1], keep[2], keep[3], keep[4], keep[5], keep[6], keep[7]
        end)
        step(tag .. " craft row", function() -- a craft row's click with the window open selects; never from a timer, never in combat
            ProfessionsFrame:Show()
            ns.QuestAct({ kind = "craft", spell = ns.plan.steps[1].spell, need = 1, got = 0 })(); runTimers()
        end)
    end
    events(); professions("secret"); extras("secret")
    -- chat in an instance: kept, not sent (a blocked action on this engine); achievements share says why
    IsInInstance = function() return true end
    CraftifyDB.ach = CraftifyDB.ach or {}; CraftifyDB.ach[ns.ACH[1].id] = { t = time(), char = "Name-Realm" }
    sent = {}; ns.Announce("test"); step("announce flush", ns.AnnounceFlush); step("ach share", ns.AchShare, ns.ACH[1].id)
    check(#sent == 0, "in an instance: no chat sent by Craftify (announce waits, share refuses)")
    IsInInstance = saved.IsInInstance
    -- combat: the same pages, events and clicks; no secure frame moves, no map opens, no CVar changes
    InCombatLockdown = function() return true end
    local row = frame(); row.GetLeft = function() return 100 end; row.GetTop = function() return 500 end; row.GetWidth = function() return 400 end
    row.GetHeight = function() return 22 end; row.GetEffectiveScale = function() return 1 end
    CraftifyDB.enchantBtn = true
    step("combat hover", ns.ProfHover, row, { kind = "craft", spell = ns.plan.steps[1].spell }); step("combat overlay", ns.ProfOverlayHide, true)
    step("combat enchant", ns.EnchantButtonUpdate); step("combat plates", ns.FriendlyPlates, true)
    events(); pages("combat"); extras("combat")
    InCombatLockdown = saved.InCombatLockdown; fire("PLAYER_REGEN_ENABLED"); runTimers()
    CraftifyDB.enchantBtn = nil
    for k, v in pairs(saved) do if _G[k] ~= nil or k == "MenuUtil" or k == "IsInInstance" then _G[k] = v end end
    type, issecretvalue, C_Spell = saved.type, saved.issecretvalue, saved.C_Spell
    C_TradeSkillUI.OpenRecipe, C_TradeSkillUI.GetRecipeCooldown, C_Map.GetPlayerMapPosition, C_Map.GetBestMapForUnit = saved.OpenRecipe, saved.GetRecipeCooldown, saved.GetPlayerMapPosition, saved.GetBestMapForUnit
    ns.LogError = realLog
    ProfessionsFrame:Hide(); ProfessionsFrame = savePF
    local uniq, seen = {}, {}
    for _, e in ipairs(errs) do local k = e:sub(1, 160); if not seen[k] then seen[k] = true; uniq[#uniq + 1] = k end end
    check(#uniq == 0, "instance/combat mode: no error anywhere (" .. #errs .. "): " .. table.concat(uniq, " || "))
    check(#forbiddenCalls == 0, "no protected action in the whole run (" .. table.concat(forbiddenCalls, ", ") .. ")")
end
-- 107. static scan of every addon file (the toc's): no protected call, no commented-out one, Blizzard's recipe list, search box
--      and split box untouched, no child on a name plate. Audited exceptions are counted: ProfOpen's one BuyMerchantItem (one
--      stack per click) and the secure buttons' SetAttribute, each with an InCombatLockdown guard just above it
do
    local CALLS = { "SetPassThroughButtons", "SetPropagateMouseClicks", "SetPropagateKeyboardInput", "SetRaidTarget", "CastSpellByName", "CastSpellByID", "CastSpell",
                    "UseAction", "TargetUnit", "RunMacroText", "RunMacro", "ClearOverrideBindings", "SetOverrideBinding", "SetOverrideBindingClick", "SetOverrideBindingSpell",
                    "SetOverrideBindingMacro", "SetOverrideBindingItem", "PickupContainerItem", "UseContainerItem", "UseInventoryItem", "BuyMerchantItem", "SetCVar",
                    "SetAttribute", "CraftRecipe", "SpellStopCasting" }
    local ALLOW = { ["ProfOpen.lua"] = { BuyMerchantItem = 1, SetAttribute = 4 }, ["UI.lua"] = { SetAttribute = 2 } } -- ProfOpen: 3 profession opener + 1 secureSet (the secure buttons)
    local GUARDED = { SetAttribute = true } -- each allowed call needs InCombatLockdown on its line or within 30 lines above
    local OTHER = { { "[%.:]SelectRecipe%s*%(", "Blizzard's recipe list select" }, { "[%.:]SearchBox[^%w_]", "Blizzard's search box" },
                    { "CreateFrame%([^)]*,%s*plate%s*[,)]", "a child on a name plate" }, { "StackSplitFrame[%w_%.]*%s*=[^=]", "a write into StackSplitFrame" },
                    { "OpenStackSplitFrame", "opening the split box" }, { "SetPassThroughButtons", "SetPassThroughButtons" } }
    local bad, counts = {}, {}
    for _, f in ipairs(ADDON_FILES) do
        local lines = {}
        for l in io.open("Craftify/" .. f):read("*a"):gmatch("([^\n]*)\n?") do lines[#lines + 1] = l end
        counts[f] = {}
        for n, raw in ipairs(lines) do
            local i = raw:find("--", 1, true)
            local code, note = i and raw:sub(1, i - 1) or raw, i and raw:sub(i) or ""
            for _, name in ipairs(CALLS) do
                local k = 0
                for _ in code:gmatch("%f[%w_]" .. name .. "%s*%(") do k = k + 1 end
                for _ in code:gmatch("pcall%(%s*[%w_%.:]-%f[%w_]" .. name .. "%s*,") do k = k + 1 end
                if k > 0 then
                    counts[f][name] = (counts[f][name] or 0) + k
                    if not (ALLOW[f] and ALLOW[f][name]) then bad[#bad + 1] = f .. ":" .. n .. " " .. name end
                    if GUARDED[name] then
                        local ok = false
                        for j = math.max(1, n - 30), n do ok = ok or lines[j]:find("InCombatLockdown", 1, true) ~= nil end
                        if not ok then bad[#bad + 1] = f .. ":" .. n .. " " .. name .. " without an InCombatLockdown guard" end
                    end
                end
                if note:find("%f[%w_]" .. name .. "%s*%(") then bad[#bad + 1] = f .. ":" .. n .. " commented-out " .. name .. "()" end
            end
            for _, o in ipairs(OTHER) do
                if code:find(o[1]) and not code:find("ns%.SelectRecipe") then bad[#bad + 1] = f .. ":" .. n .. " " .. o[2] end
            end
            if code:find("CreateFrame%(.-Secure") and not code:find("UIParent", 1, true) then bad[#bad + 1] = f .. ":" .. n .. " a secure frame not on UIParent" end
        end
    end
    for f, allow in pairs(ALLOW) do for name, k in pairs(allow) do
        if (counts[f] and counts[f][name] or 0) ~= k then bad[#bad + 1] = f .. ": " .. tostring(counts[f] and counts[f][name] or 0) .. " " .. name .. " calls, audited " .. k end
    end end
    check(#bad == 0 and #ADDON_FILES > 40, "static scan of " .. #ADDON_FILES .. " files: no protected or commented-out call (" .. table.concat(bad, "; ") .. ")")
    -- the scanner itself: a planted call and a commented one are caught
    local probe = 'x:SetPassThroughButtons("RightButton") -- SetRaidTarget("target", 8)'
    local cut = probe:find("--", 1, true)
    local pc, pn = probe:sub(1, cut - 1), probe:sub(cut)
    local c1, c2, c3 = pc:find("%f[%w_]SetPassThroughButtons%s*%("), pn:find("%f[%w_]SetRaidTarget%s*%("), ("pcall(CastSpellByName, x)"):find("pcall%(%s*[%w_%.:]-%f[%w_]CastSpellByName%s*,")
    check(c1 and c2 and c3, "the scanner catches a call, a pcall'd call and a commented-out one")
end
-- 108. commitment v4 (c.steps, CommitPatch, v3 migration), planVersion + persisted hysteresis + strict tie order,
--      the frozen proposal, commit scope + reservation ledger. reload() = rebuild from SavedVariables only (everything else
--      in memory is gone, like a /reload or relog)
do
    local function deep(t) local o = {}; for k, v in pairs(t) do o[k] = type(v) == "table" and deep(v) or v end; return o end
    local function reload()
        CraftifyDB, CraftifyCharDB = deep(CraftifyDB), deep(CraftifyCharDB)
        ns.plan, ns.planOf, ns.chanceAdj, ns.routeBanner, ns.questCache, ns.lastSkill = nil, nil, nil, nil, nil, {}
    end
    local function sigOf(steps) local o = {}; for _, s in ipairs(steps or {}) do o[#o + 1] = s.spell .. "@" .. s.from .. "-" .. s.to .. ":" .. math.ceil(s.crafts or 0) end; return table.concat(o, " ") end
    local function sig() return sigOf(ns.plan.steps) end
    local function shape() local o = {}; for _, s in ipairs(ns.plan.steps) do if s.to > ns.state.skill then o[#o + 1] = s.spell .. "@" .. s.to end end; return table.concat(o, " ") end
    local skill = 60
    local saveGPI, saveHere = GetProfessionInfo, ns.HereZone
    GetProfessionInfo = function() return "Tailoring", 0, skill, 75, 0, 0, 197 end
    for k in pairs(bags) do bags[k] = nil end
    CraftifyCharDB.farm, CraftifyCharDB.mail = nil, nil; ns.plan = nil; CraftifyCharDB.route = {}; ns.routeBanner = nil
    local saveScope = ns.Panel.shopScope; ns.Panel.shopScope = "next" -- the commitment is this stage (an earlier test left "all")
    ns.Select(197); ns.SetTarget(150)
    -- v4 record
    ns.CommitRoute(); ns.Recalc()
    local c = CraftifyCharDB.route[197].committed
    check(c and c.v == 4 and #c.steps > 0 and next(c.prices) and next(c.chance) and next(c.bags) and c.bought and c.planV and c.est and c.est.crafts,
        "the commitment keeps its live step list, unit prices, chance factors, bags, bought, planV, estimate (v4)")
    -- /reload and relog inside a commitment keep the steps identical
    local s60, first60 = sig(), ns.plan.steps[1].spell
    reload(); ns.Select(197)
    check(sig() == s60, "/reload inside a commitment: steps identical (" .. s60:sub(1, 60) .. ")")
    skill = 63; ns.Select(197)
    local s63 = sig()
    reload(); ns.Select(197)
    check(sig() == s63 and s63 ~= s60, "relog after 3 skill-ups: the same refreshed steps")
    -- position sweep capital -> far zone -> capital: 0 changes
    local zs, same = { "Orgrimmar", "Swamp of Sorrows", "Badlands", "Orgrimmar" }, true
    for _, z in ipairs(zs) do ns.HereZone = function() return z end; ns.Recalc(); same = same and sig() == s63 end
    ns.HereZone = saveHere
    check(same, "flying capital -> far zones -> capital inside a commitment: 0 changes (ctx.farDrop is gone)")
    -- after an Undo: the forced change is undone into the commitment itself, so a /reload keeps the old steps
    local old = ns.plan.steps
    ns.CommitPatch(197, function(cc) cc.steps = ns.StepsSave({ old[1] }) end) -- (a forced span re-plan wrote another list)
    ns.routeBanner = { line = 197, t = time(), kind = "forced", undo = old, to = ns.state.target }
    ns.RouteUndo()
    c = CraftifyCharDB.route[197].committed
    check(sigOf(ns.TrimSteps(ns.StepsLoad(c.steps), skill, ns.plan.ctx)) == s63, "Undo is written through CommitPatch into c.steps")
    reload(); ns.Select(197)
    check(sig() == s63, "/reload after an Undo: steps identical")
    -- an over-step open at `until` keeps the scope; the scope end hands the rest over as the proposal (offer, no jump)
    c = CraftifyCharDB.route[197].committed
    local U = c["until"]
    ns.CommitPatch(197, function(cc) table.insert(cc.steps, 1, { spell = cc.steps[1].spell, from = U, to = U + 2, crafts = 3, unit = 1, learn = 0, own = true, over = true }) end)
    local overR = ns.RECIPES[c.steps[1].spell]
    for k = 1, #overR[10], 2 do bags[overR[10][k]] = 999 end -- its leftovers (an over-step lives while they last)
    skill = U; ns.Select(197)
    check(ns.CommitLeft() == U and CraftifyCharDB.route[197].committed, "an over-step still open at until " .. U .. ": the scope holds")
    for k in pairs(bags) do bags[k] = nil end
    ns.CommitPatch(197, function(cc) table.remove(cc.steps, 1); for _, s in ipairs(cc.steps) do if s.to <= U then s.rung = "done" end end end)
    local tail = sigOf(ns.TrimSteps(ns.StepsLoad(CraftifyCharDB.route[197].committed.steps), U, ns.plan.ctx))
    ns.Select(197)
    local sv = CraftifyCharDB.route[197]
    check(not sv.committed and sv.proposal and sig() == tail and (not ns.routeBanner or ns.routeBanner.kind == "offer"),
        "scope end: the carried-over list stays (" .. tail:sub(1, 40) .. "), the next stage is only an offer, never a re-plan")
    ns.routeBanner = nil
    -- v3 -> v4 migration: an old record is never dropped; it gets c.steps once, then refreshes like any other
    skill = 62
    CraftifyCharDB.route = { [197] = { to = 150, committed = { v = 3, spells = { first60 }, from = { 60 }, to = { 75 }, ["until"] = 75, at = 60, t = time(), prices = {} } } }
    ns.plan = nil; ns.Select(197)
    c = CraftifyCharDB.route[197].committed
    local L = CraftifyDB.log or {}
    local migrated = false
    for i = #L, math.max(1, #L - 10), -1 do if L[i].rule == "migrate" then migrated = true end end
    check(c and c.v == 4 and c.steps and c.steps[1] and c.steps[1].spell == first60 and migrated and c.bags and c.chance,
        "v3 -> v4: migrated once (logged), its recipe kept: " .. tostring(c and c.v) .. " " .. tostring(c and c.steps and c.steps[1] and c.steps[1].spell) .. " " .. tostring(migrated))
    local m62 = sig(); reload(); ns.Select(197)
    check(sig() == m62, "v3 -> v4: after the migration a /reload keeps the steps")
    -- no commitment = the frozen proposal under bags / mail / skill / a single search: 0 structural changes
    skill = 10; GetProfessionInfo = function() return "Tailoring", 0, skill, 75, 0, 0, 197 end
    CraftifyCharDB.route = {}; ns.plan = nil; ns.Select(197); ns.SetTarget(75)
    local p0, moved = shape(), {}
    local function same2(why) if shape() ~= p0 then moved[#moved + 1] = why .. ": " .. shape() end end
    bags[2589] = 60; ns.Recalc(); same2("bags")
    CraftifyCharDB.mail = { t = time(), items = { [2996] = 5, [2589] = 20 } }; ns.Recalc(); same2("mail")
    skill = 12; ns.Select(197); same2("skill")
    CraftifyDB.scanned[2589] = { 1, time() + 5 }; ns.Recalc(); same2("single search")
    reload(); ns.Select(197); same2("reload")
    check(#moved == 0 and ns.SameV(CraftifyCharDB.route[197].proposal.planV, ns.PlanV()), "frozen proposal under noise: 0 structural changes " .. table.concat(moved, "; "))
    CraftifyDB.scanned[2589] = nil; CraftifyCharDB.mail = nil; for k in pairs(bags) do bags[k] = nil end
    -- hysteresis at plan level: a newer priceV is a breakpoint; a challenger must win at two distinct priceV, else no A -> B -> A
    local saveSG = ns.SwitchGain
    local A = { { spell = 2385, from = 10, to = 40, crafts = 40, unit = 10, learn = 0, net = 0 } }
    local B = { { spell = 2386, from = 10, to = 40, crafts = 40, unit = 10, learn = 0, net = 0 } }
    local C = { { spell = 2387, from = 10, to = 40, crafts = 40, unit = 10, learn = 0, net = 0 } }
    local prev = { line = 197, from = 10, to = 75, steps = A }
    local ctx = ns.MakeCtx({ faction = "H", now = 0 })
    ns.SwitchGain = function() return 5000, 3000, { old = 10000, new = 5000, waste = 0, changed = 1 } end
    CraftifyCharDB.route[197] = {}
    local seq = {}
    for _, ch in ipairs({ B, C, B }) do ns.PricesChanged(); seq[#seq + 1] = ns.HoldRoute(prev, ch, 10, ctx) and "A" or ch[1].spell end
    local p = CraftifyCharDB.route[197].pending
    check(table.concat(seq, ",") == "A,A,A" and p and p.shape == "2386-40", "B, then C, then B at new prices: A stays (another challenger replaces the pending one, never A -> B -> A)")
    ns.PricesChanged()
    check(ns.HoldRoute(prev, B, 10, ctx) == nil, "B confirmed at a second distinct priceV: one switch")
    ns.SwitchGain = saveSG
    -- the hash order of pairs never decides (known and price tables built in another order: same plan)
    local function rev(t) local ks = {}; for k in pairs(t) do ks[#ks + 1] = k end; table.sort(ks, function(a, b) return a > b end); local o = {}; for _, k in ipairs(ks) do o[k] = t[k] end; return o end
    local known, scan = {}, {}
    for spell, r in pairs(ns.RECIPES) do if r[1] == 197 and r[8] == "t" and r[4] <= 150 then known[spell] = true end end
    for id, it in pairs(ns.ITEMS) do if it[3] and it[3] > 0 and id < 20000 then scan[id] = { it[3], 1000 } end end
    local a = sigOf(ns.LevelPlan(197, 1, 225, ns.MakeCtx({ faction = "H", now = 1000, known = known, scanned = scan })))
    local b = sigOf(ns.LevelPlan(197, 1, 225, ns.MakeCtx({ faction = "H", now = 1000, known = rev(known), scanned = rev(scan) })))
    check(a == b and a ~= "", "tables filled in another order give the identical plan")
    -- the alternatives list is a strict order (bucket, the route's recipe, then the ID)
    local alts = ns.Alternatives(197, 60, ctx, 10)
    local okSort = true
    for i = 2, #alts do local x, y = alts[i - 1], alts[i]; if x.b > y.b or (x.b == y.b and x.spell > y.spell) then okSort = false end end
    check(okSort and ns.Bucket(-math.huge) == -math.huge, "alternatives sorted by bucket then ID")
    -- a purchase commits only for this stage's net need; it is kept in c.bought; order mats never commit
    skill = 60; GetProfessionInfo = function() return "Tailoring", 0, skill, 75, 0, 0, 197 end
    CraftifyCharDB.route = {}; ns.plan = nil; ns.Select(197); ns.SetTarget(150)
    local stageId, laterId
    for _, it in ipairs(ns.plan.shopping) do
        if it.source ~= "craft" and it.id > 0 then if ns.StageNet(it.id) > 0 then stageId = stageId or it.id else laterId = laterId or it.id end end
    end
    if laterId then ns.CommitBuy(laterId, 5) end
    check(not CraftifyCharDB.route[197].committed, "a material only later stages use (" .. tostring(laterId) .. "): no commit")
    check(stageId and ns.CommitBuy(stageId, 1) and CraftifyCharDB.route[197].committed and CraftifyCharDB.route[197].committed.bought[stageId] == 1,
        "this stage's material commits the route and lands in c.bought")
    -- two lines sharing cloth (Linen Cloth: First Aid's bandages, Tailoring's bolts): the older commitment keeps
    -- its stock, the newer line plans a top-up
    CraftifyCharDB.route = { [129] = { to = 75, committed = { v = 4, ["until"] = 60, at = 1, t = 1, spells = { 3275 }, from = { 1 }, to = { 60 },
        steps = { { spell = 3275, from = 1, to = 60, crafts = 200, unit = 1, learn = 0 } }, prices = {}, chance = {}, bags = {}, bought = {} } } }
    ns.lastSkill = { [129] = 1 }
    bags[2589] = 200 -- exactly the 200 bandages the First Aid commitment needs
    local aid = deep(CraftifyCharDB.route[129])
    skill = 10; GetProfessionInfo = function() return "Tailoring", 0, skill, 75, 0, 0, 197 end
    ns.plan = nil; ns.Select(197); ns.SetTarget(75)
    local left = 0
    for _, it in ipairs(ns.plan.shopping) do if it.id == 2589 then left = ns.LeftToBuy(it, ns.plan.ctx.have(2589)) end end
    check(ns.Reserved(2589, 197) == 200 and ns.plan.ctx.have(2589) == 0 and left > 0 and sigOf(CraftifyCharDB.route[129].committed.steps) == sigOf(aid.committed.steps),
        "Tailoring sees 0 of the 200 linen First Aid committed first, buys " .. left .. "; First Aid keeps its steps ("
        .. ns.Reserved(2589, 197) .. "/" .. ns.plan.ctx.have(2589) .. " " .. sig():sub(1, 60) .. ")")
    check(ns.Reserved(2589, 129) == 0, "the older commitment is reserved against nobody")
    ns.questCache = nil
    local q, row = ns.BuildQuest(), nil
    for _, o in ipairs(q and q.objectives or {}) do if o.id == 2589 and (o.kind == "ah" or o.kind == "vendor") and not o.done then row = o end end
    check(row, "the newer line's quest has a buy row for the linen the older line holds")
    -- replay (optional, REPLAY_LOG=<file>): a recorded Engineering log (its plan events: skill-ups, bag changes, purchases, the profession
    -- window) driven through the harness: 0 structural changes inside a commitment, re-plans outside counted
    local f = os.getenv("REPLAY_LOG") and io.open(os.getenv("REPLAY_LOG"), "r")
    if f then
        local ev = {}
        for ln in f:lines() do local sk, why = ln:match(" plan .-skill=(%d+) .-why=(.*)$"); if sk then ev[#ev + 1] = { tonumber(sk), why } end end
        f:close()
        CraftifyCharDB.route = {}; ns.lastSkill = {}; for k in pairs(bags) do bags[k] = nil end
        skill = ev[1][1]; GetProfessionInfo = function() return "Engineering", 0, skill, skill < 75 and 75 or 150, 0, 0, 202 end
        ns.plan = nil; ns.Select(202); ns.SetTarget(150)
        local inside, outside, commits, prevSteps, prevC = 0, 0, 0, nil, nil
        for _, e in ipairs(ev) do
            skill = math.max(skill, e[1])
            if e[2]:find("bought") then
                for _, it in ipairs(ns.plan.shopping) do
                    if it.source ~= "craft" and it.id > 0 and ns.StageNet(it.id) > 0 then bags[it.id] = (bags[it.id] or 0) + it.count; if ns.CommitBuy(it.id, it.count) then commits = commits + 1 end; break end
                end
            elseif e[2]:find("bags") then bags[2589] = (bags[2589] or 0) + 5 end
            ns.recalcWhy = e[2]:find("^skill") and nil or e[2]; ns.Select(202)
            local c = ns.CommitLeft() and CraftifyCharDB.route[202].committed
            if prevSteps then
                local want, got = {}, {}
                for _, s in ipairs(prevSteps) do if s.to > skill then want[#want + 1] = s.spell .. "@" .. s.to end end
                for _, s in ipairs(ns.plan.steps) do got[#got + 1] = s.spell .. "@" .. s.to end
                if table.concat(want, " ") ~= table.concat(got, " ") then if c and c == prevC then inside = inside + 1 else outside = outside + 1 end end
            end
            prevSteps, prevC = {}, c
            for _, s in ipairs(ns.plan.steps) do prevSteps[#prevSteps + 1] = { spell = s.spell, to = s.to } end
        end
        check(commits > 0 and inside == 0, "replay of a recorded log (" .. #ev .. " events, " .. commits .. " purchases): 0 structural changes inside a commitment; outside/at breakpoints " .. outside)
        for k in pairs(bags) do bags[k] = nil end
    end
    for k in pairs(bags) do bags[k] = nil end
    GetProfessionInfo = saveGPI; CraftifyCharDB.route = {}; ns.plan = nil; ns.lastSkill = {}; ns.routeBanner = nil; ns.Panel.shopScope = saveScope
end
-- 109. live chance and learned fee 0, grey-here (game colour first, streak fallback),
--      overshoot (latched, survives /reload), slide vs forced span, exact top-up, purse portion,
--      sold out only on proof
do
    local function deep(t) local o = {}; for k, v in pairs(t) do o[k] = type(v) == "table" and deep(v) or v end; return o end
    local function reload()
        CraftifyDB, CraftifyCharDB = deep(CraftifyDB), deep(CraftifyCharDB)
        ns.plan, ns.planOf, ns.chanceAdj, ns.routeBanner, ns.questCache, ns.lastSkill = nil, nil, nil, nil, nil, {}
    end
    local function sigOf(steps) local o = {}; for _, s in ipairs(steps or {}) do o[#o + 1] = s.spell .. "@" .. s.from .. "-" .. s.to .. ":" .. math.ceil(s.crafts or 0) .. (s.over and "o" or "") end; return table.concat(o, " ") end
    local skill = 60
    local saveGPI, saveKnown, saveLP = GetProfessionInfo, CraftifyCharDB.known, ns.LevelPlan
    GetProfessionInfo = function() return "Tailoring", 0, skill, 75, 0, 0, 197 end
    for k in pairs(bags) do bags[k] = nil end
    CraftifyCharDB.farm, CraftifyCharDB.mail, CraftifyCharDB.greyHere = nil, nil, nil; ns.plan = nil; CraftifyCharDB.route = {}; ns.routeBanner = nil
    local saveScope = ns.Panel.shopScope; ns.Panel.shopScope = "next"
    ns.Select(197); ns.SetTarget(150)
    ns.CommitRoute(); ns.Recalc()
    local st1 = ns.plan.steps[1]
    local r1 = ns.RECIPES[st1.spell]
    -- the game shows green where the data says otherwise: the live chance is lower, the step's count grows; the
    -- frozen chance (structure) is untouched
    local before, frozen = ns.plan.steps[1].crafts, ns.Chance(r1, skill)
    local probe = { { spell = st1.spell, from = skill - 1, to = skill + 3, crafts = 3, unit = 1, learn = 0 } } -- the main recipe alone
    local m0 = ns.TrimSteps(probe, skill, ns.plan.ctx)[1].mean
    ns.gameColour[st1.spell] = { skill, 2 }
    local m1 = ns.TrimSteps(probe, skill, ns.plan.ctx)[1].mean
    ns.Recalc()
    check(ns.LiveChance(st1.spell, skill) < frozen and ns.Chance(r1, skill) == frozen and ns.plan.steps[1].spell == st1.spell and m1 > m0,
        string.format("green in the game at %d -> live chance %.2f < frozen %.2f, mean crafts for 3 points %.1f -> %.1f, same recipe", skill, ns.LiveChance(st1.spell, skill), frozen, m0, m1))
    ns.gameColour[st1.spell] = nil; ns.Recalc()
    check(ns.plan.steps[1].crafts == before, "no colour from the game -> the frozen count again")
    check(ns.LearnCost(st1.spell, r1, { known = { [st1.spell] = true } }) == 0, "a learned recipe's fee is 0")
    -- the step reached its end with reagents left in the bags -> an over-step after it, latched, kept on /reload
    skill = 47; CraftifyCharDB.route = {}; ns.plan = nil; ns.Select(197); ns.SetTarget(150); ns.CommitRoute(); ns.Recalc()
    local c = CraftifyCharDB.route[197].committed
    st1 = ns.StepsLoad(c.steps)[1]; r1 = ns.RECIPES[st1.spell]
    check(st1.to < c["until"] and c.steps[2].spell ~= st1.spell, "setup: " .. sigOf(ns.plan.steps):sub(1, 50) .. " until " .. c["until"])
    for k = 1, #r1[10], 2 do bags[r1[10][k]] = 400 end
    skill = st1.to; ns.Select(197)
    c = CraftifyCharDB.route[197].committed
    local ov = ns.plan.steps[1]
    check(ov and ov.over and ov.spell == st1.spell and ov.from == skill and ov.crafts >= ns.OverMax(st1.crafts) and c.steps[1].rung == "over" and c.steps[2].over,
        "lucky: " .. tostring(ov and ov.crafts) .. " extra crafts of the finished step offered (" .. sigOf(ns.plan.steps):sub(1, 50) .. ")")
    local q = ns.BuildQuest()
    local row
    for _, o in ipairs(q.objectives) do if o.kind == "craft" and o.over then row = o end end
    check(row and ns.QuestText(row):find("Keep crafting", 1, true), "the craft row says " .. tostring(row and ns.QuestText(row)))
    local sOver = sigOf(ns.plan.steps)
    reload(); ns.Select(197)
    check(sigOf(ns.plan.steps) == sOver, "/reload after an over-step: steps identical")
    for k in pairs(bags) do bags[k] = nil end
    ns.Select(197)
    c = CraftifyCharDB.route[197].committed
    check(not ns.plan.steps[1].over and not c.steps[2].over and c.steps[1].rung == "over", "leftovers gone -> the over-step ends, the rung stays latched (no second offer)")
    for k = 1, #r1[10], 2 do bags[r1[10][k]] = 400 end
    ns.Select(197)
    check(not ns.plan.steps[1].over, "mats back in the bags later -> no new over-step for a latched step")
    for k in pairs(bags) do bags[k] = nil end
    -- over-step unit: 3 extra crafts at a ~0.2 chance (OVER_MAX = max(3, 25%)); more only if cheaper than the next recipe;
    -- the decision uses the commitment's prices, so +-5% live price noise changes nothing
    local fake = 999901
    ns.RECIPES[fake] = { 197, 2996, 1, 1, 40, 55, 70, "t", 0, { 2589, 2 } }
    local ctxN = ns.plan.ctx
    local n3, p3 = ns.OverDecide({ spell = fake, crafts = 8 }, nil, 10, 66, {}, ctxN)
    check(n3 == 3 and p3 == 1 and ns.Chance(ns.RECIPES[fake], 66) < 0.25, "3 extra crafts offered at a " .. string.format("%.2f", ns.Chance(ns.RECIPES[fake], 66)) .. " chance, ~1 point")
    check(ns.OverDecide({ spell = fake, crafts = 8 }, nil, 10, 69, {}, ctxN) == nil, "under P_KEEP (0.15) nothing is offered")
    local nxt = { spell = st1.spell }
    local prices = { [2589] = 50 }
    for k = 1, #r1[10], 2 do prices[r1[10][k]] = 100000 end -- the next recipe is dear: all the leftovers are worth crafting
    local function noisy(f) return setmetatable({ buy = function(id) local p, s = ctxN.buy(id); return p and p * f, s end,
                                                  auctionPrice = function(id) local p = ctxN.auctionPrice(id); return p and p * f end }, { __index = ctxN }) end
    local a = { ns.OverDecide({ spell = fake, crafts = 8 }, nxt, 40, 60, prices, noisy(0.95)) }
    local b = { ns.OverDecide({ spell = fake, crafts = 8 }, nxt, 40, 60, prices, noisy(1.05)) }
    check(a[1] == 40 and a[1] == b[1] and a[2] == b[2], "(b) / 13.4.6: cheaper than the next recipe -> all 40 leftovers; +-5% noise: same answer (" .. tostring(a[1]) .. "/" .. tostring(b[1]) .. ")")
    -- the next step's mats already bought (no auction for them: resale = vendor): they cost resale, not the 10g buy
    local isR1 = {}
    for k = 1, #r1[10], 2 do bags[r1[10][k]] = 400; isR1[r1[10][k]] = true end
    local dearVendor = setmetatable({ buy = function(id) if isR1[id] then return 100000 end return ctxN.buy(id) end,
                                      auctionPrice = function(id) if not isR1[id] then return ctxN.auctionPrice(id) end end }, { __index = ctxN })
    local h = { ns.OverDecide({ spell = fake, crafts = 8 }, nxt, 40, 60, { [2589] = 50 }, dearVendor) }
    for k = 1, #r1[10], 2 do bags[r1[10][k]] = 0 end
    local h0 = { ns.OverDecide({ spell = fake, crafts = 8 }, nxt, 40, 60, { [2589] = 50 }, dearVendor) }
    check(h0[1] == 40, "(b): control: next mats not bought and dear -> all 40 leftovers (" .. tostring(h0[1]) .. ")")
    check(h[1] == 3, "(b): the next step's mats already in the bags -> only OVER_MAX (3), the bought step is not swallowed (" .. tostring(h[1]) .. ")")
    for k in pairs(bags) do bags[k] = nil end
    ns.RECIPES[fake] = nil
    -- 2000 crafts at p = 0.75, no game colour: false grey-here < 1 per profession (300 points)
    local saveCh = ns.Chance
    ns.Chance = function() return 0.75 end
    CraftifyCharDB.greyHere, ns.missRun = {}, {}
    local seed, flags, ups, sk = 7, 0, 0, 1
    local function rnd() seed = (seed * 1103515245 + 12345) % 2147483648; return seed / 2147483648 end
    for _ = 1, 2000 do
        local after = rnd() < 0.75 and sk + 1 or sk
        ns.GreyStreak(2385, ns.RECIPES[2385], sk, after)
        if after > sk then ups = ups + 1 end
        sk = after
        if next(CraftifyCharDB.greyHere) then flags = flags + 1; CraftifyCharDB.greyHere = {} end
    end
    ns.Chance = saveCh
    check(flags * 300 / ups < 1, string.format("%d false grey-here in 2000 crafts at 0.75 (%d points): %.2f per profession", flags, ups, flags * 300 / ups))
    CraftifyCharDB.greyHere = {}
    local o5 = ns.RECIPES[2385][4] -- its orange start
    ns.GreyStreak(2385, ns.RECIPES[2385], o5, o5); ns.GreyStreak(2385, ns.RECIPES[2385], o5, o5)
    check(not CraftifyCharDB.greyHere[2385], "2 misses where the data says orange: not yet")
    ns.GreyStreak(2385, ns.RECIPES[2385], o5, o5) -- orange in our data, 3 misses in a row: grey here
    check(CraftifyCharDB.greyHere[2385] and ns.LiveChance(2385, o5) == 0 and ns.Chance(ns.RECIPES[2385], o5) == 1, "3 misses where the data says orange -> grey here (live 0, frozen 1)")
    ns.GreyStreak(2385, ns.RECIPES[2385], o5, o5 + 1); ns.Breakpoint()
    check(CraftifyCharDB.greyHere[2385], "one point is not enough to clear it")
    ns.GreyStreak(2385, ns.RECIPES[2385], o5 + 1, o5 + 2)
    check(CraftifyCharDB.greyHere[2385], "2 points clear it only at a breakpoint")
    ns.Breakpoint()
    check(not CraftifyCharDB.greyHere[2385], "2 points + a breakpoint: cleared")
    -- the game shows the current committed recipe grey 3 points before its end; the next one is known and gives points
    -- here -> one slide, no LevelPlan. 9 points before (> SLIDE_MAX) -> a forced span re-plan without the grey recipe
    local function setup(back)
        skill = 47; CraftifyCharDB.route = {}; CraftifyCharDB.greyHere = {}; ns.plan = nil; ns.lastSkill = {}; ns.LevelPlan = saveLP
        ns.Select(197); ns.SetTarget(150); ns.CommitRoute(); ns.Recalc()
        local list = ns.StepsLoad(CraftifyCharDB.route[197].committed.steps)
        for i = 1, #list - 1 do
            local cur, nx = list[i], list[i + 1]
            local nr, at = ns.RECIPES[nx.spell], cur.to - back
            if at >= cur.from and at >= 47 and nx.spell ~= cur.spell and nr[4] <= at and ns.Chance(nr, at) >= ns.MIN_CHANCE and cur.over == nil then return cur, nx, at end
        end
    end
    local cur, nx, at = setup(3)
    check(cur, "setup: a committed step with a next recipe that gives points 3 below its end")
    CraftifyCharDB.known = CraftifyCharDB.known or {}; CraftifyCharDB.known[nx.spell] = true
    skill = at; ns.Select(197)
    local lp, saveOC = 0, ns.OfferCheck
    ns.OfferCheck = nil -- (its own look at the free route calls LevelPlan; not a re-plan)
    ns.LevelPlan = function(...) lp = lp + 1; return saveLP(...) end
    ns.gameColour[cur.spell] = { at, 3 }; CraftifyCharDB.greyHere[cur.spell] = { skill = at, at = time(), ups = 0, game = true }
    ns.Recalc()
    check(lp == 0 and ns.plan.steps[1].spell == nx.spell and ns.plan.steps[1].from == at, "game grey at " .. at .. " -> slide to the next recipe, 0 LevelPlan (" .. sigOf(ns.plan.steps):sub(1, 40) .. " lp " .. lp .. " cur " .. cur.spell .. " nx " .. nx.spell .. ")")
    ns.gameColour[cur.spell] = nil
    cur, nx, at = setup(9)
    if cur then
        CraftifyCharDB.known[nx.spell] = true
        skill = at; ns.Select(197)
        lp = 0; ns.LevelPlan = function(...) lp = lp + 1; return saveLP(...) end
        CraftifyCharDB.greyHere[cur.spell] = { skill = at, at = time(), ups = 0 }
        ns.Recalc()
        check(lp >= 1 and ns.plan.steps[1].spell ~= cur.spell, "grey 9 below the end (no slide) -> forced span re-plan without it (" .. sigOf(ns.plan.steps):sub(1, 40) .. ")")
    end
    ns.LevelPlan, ns.OfferCheck = saveLP, saveOC; CraftifyCharDB.greyHere = nil; CraftifyCharDB.known = saveKnown
    -- a stage material mostly in the bags -> one row with the exact top-up and what it reaches; a thin purse gets
    -- its portion
    skill = 60; CraftifyCharDB.route = {}; ns.plan = nil; ns.Select(197); ns.SetTarget(150); ns.questCache = nil
    local r0
    for _, o in ipairs(ns.BuildQuest().objectives) do if (o.kind == "ah" or o.kind == "vendor") and not o.recipe and o.id > 0 and o.need >= 10 then r0 = r0 or o end end
    if r0 then
        local min0 = r0.need
        for _, it in ipairs(ns.Shopping(ns.BuildQuest().steps, ns.plan.ctx)) do if it.id == r0.id then min0 = it.min or it.count end end
        local own = math.ceil(min0 * 0.85) -- 15% short of the average need (the margin on top)
        local me = { skill = 60, max = 75, level = 60, zone = "Orgrimmar", faction = "H", known = CraftifyCharDB.known, money = 1,
                     have = function(id) return id == r0.id and own or 0 end, owned = function(id) return id == r0.id and own or 0 end,
                     inMail = function() return 0 end, inBags = function(id) return id == r0.id and own or 0 end }
        local row2
        for _, o in ipairs(ns.BuildQuest(me).objectives) do if o.id == r0.id and (o.kind == "ah" or o.kind == "vendor") then row2 = o end end
        local txt = row2 and ns.QuestText(row2) or ""
        check(row2 and type(row2.topUp) == "table" and row2.topUp.n > 0 and row2.topUp.n <= row2.need - own and row2.topUp.to > 60 and txt:find("more to", 1, true),
            "15% short -> one row, top up " .. tostring(row2 and type(row2.topUp) == "table" and row2.topUp.n) .. ": " .. txt)
        check(row2.portion and row2.portion.n == 0 and txt:find("(you have", 1, true), "a 1c purse -> the row says what it covers")
    end
    local stp = ns.plan.steps
    ns.topD = {}
    local d1, d2, d3, d4 = ns.TopUpInfo(ns.plan, stp, 2321, 10, 60).n, ns.TopUpInfo(ns.plan, stp, 2321, 9, 60).n, ns.TopUpInfo(ns.plan, stp, 2321, 7, 60).n, ns.TopUpInfo(ns.plan, stp, 2321, 12, 60).n
    check(d1 == 10 and d2 == 10 and d3 == 7 and d4 == 12, "the top-up grows at once, shrinks only by 3 or more (10, 9->10, 7, 12)")
    -- sold out only on proof (your own search found no lot, recently, no vendor); a partial scan is not proof
    local ctx0 = ns.plan.ctx
    local saveScan = CraftifyDB.scanned
    CraftifyDB.scanned = {}
    check(not ns.SoldOut(4306, ctx0), "never searched -> not sold out")
    CraftifyDB.scanned[4306] = { false, time() }
    check(ns.SoldOut(4306, ctx0), "your search found no lot just now -> sold out")
    CraftifyDB.scanned[4306] = { false, time() - 3 * 3600 }
    check(not ns.SoldOut(4306, ctx0), "an empty search 3 h old -> not proof any more")
    CraftifyDB.scanned[2320] = { false, time() }
    check(not ns.SoldOut(2320, ctx0), "a vendor sells it -> never sold out")
    CraftifyDB.scanned = saveScan
    for k in pairs(bags) do bags[k] = nil end
    GetProfessionInfo = saveGPI; CraftifyCharDB.route = {}; ns.plan = nil; ns.lastSkill = {}; ns.routeBanner = nil; ns.Panel.shopScope = saveScope
end
-- 110. quest view calm-down (done fold, here in place, stage numbers, tracker,
--      text budget, purse default), recipes ahead, Pause, bank snapshot + mail-out
do
    local function sigOf(steps) local o = {}; for _, s in ipairs(steps or {}) do o[#o + 1] = s.spell .. "@" .. s.from .. "-" .. s.to end; return table.concat(o, " ") end
    local saveGPI, saveKnown, saveMoney, saveCount = GetProfessionInfo, CraftifyCharDB.known, GetMoney, C_Item.GetItemCount
    local saveScope = ns.Panel.shopScope; ns.Panel.shopScope = "next"
    local P = ns.Panel
    local function open(line, name, skill, max, target)
        GetProfessionInfo = function() return name, 0, skill, max, 0, 0, line end
        for k in pairs(bags) do bags[k] = nil end
        CraftifyCharDB.farm, CraftifyCharDB.mail, CraftifyCharDB.quest, CraftifyCharDB.skip = nil, nil, {}, nil
        ns.plan = nil; CraftifyCharDB.route = {}; ns.routeBanner = nil; ns.questCache = nil
        ns.Select(line); ns.SetTarget(target or 300); ns.state.skill, ns.state.max = skill, max; ns.questCache = nil; ns.Recalc()
    end
    -- every fixture in EN/RU/UA: <= 12 visible rows (optional sections folded), no row over 70 letters
    local worst, worstTxt, maxRows, fixtures = 0, "", 0, 0
    for _, lang in ipairs({ "en", "ru", "ua", "de", "fr", "es", "pt" }) do
        ns.SetLang(lang)
        for _, fx in ipairs({ { 197, "Tailoring", 60, 75, 150 }, { 197, "Tailoring", 125, 225, 225 }, { 202, "Engineering", 1, 75, 150 },
                              { 171, "Alchemy", 130, 150, 225 }, { 333, "Enchanting", 75, 150, 150 }, { 164, "Blacksmithing", 100, 150, 225 },
                              { 165, "Leatherworking", 150, 225, 225 }, { 185, "Cooking", 1, 75, 150 }, { 129, "First Aid", 40, 75, 150 } }) do
            open(fx[1], fx[2], fx[3], fx[4], fx[5])
            P.sellOpen, P.keepOpen, P.doneAll, P.rowsAll = false, false, nil, nil
            local items = ns.QuestItems()
            local n = 0
            for _, d in ipairs(items) do
                if d.kind == "qobj" then
                    n = n + 1
                    local len = ns.PlainLen(ns.QRowText(d))
                    if len > worst then worst, worstTxt = len, lang .. " " .. fx[2] .. ": " .. ns.QRowText(d) end
                end
            end
            fixtures = fixtures + 1
            maxRows = math.max(maxRows, n)
        end
    end
    ns.SetLang("en")
    check(fixtures == 63 and maxRows <= 12 and worst <= 70, string.format("%d fixtures x 7 languages: at most %d rows (<= 12), longest row %d letters (<= 70): %s", fixtures, maxRows, worst, worstTxt))
    check(ns.Budget("Buy at the auction: Linen Cloth  |cffa8977a(for Bolt of Linen Cloth, Linen Belt, Linen Boots and more)|r") == "Buy at the auction: Linen Cloth",
        "the detail that doesn't fit goes to the tooltip, the first part stays")
    -- done rows past the 8 s grace fold into "Done (N)" above the work: the last 3, "+K earlier", Show all; one done
    -- a moment ago stays in its place; "(already had)" for one done when the stage began
    open(202, "Engineering", 1, 75, 150)
    local q = ns.BuildQuest(); ns.QuestTrack(q)
    for _, it in ipairs(ns.Shopping(q.steps, ns.plan.ctx)) do if it.source ~= "craft" then bags[it.id] = it.count + 5 end end
    ns.questCache = nil; ns.Recalc(); q = ns.BuildQuest(); ns.QuestTrack(q)
    local rec = CraftifyCharDB.quest[202]
    local doneKeys = {}
    for _, o in ipairs(q.objectives) do if o.done and o.kind ~= "sell" and o.kind ~= "collect" then doneKeys[#doneKeys + 1] = ns.QuestKey(o) end end
    local inGrace = 0
    for k in pairs(rec.doneAt) do if rec.doneAt[k] > 0 and time() - rec.doneAt[k] < 8 then inGrace = inGrace + 1 end end
    local items = ns.QuestItems()
    local headDone = false
    for _, d in ipairs(items) do if d.kind == "head" and tostring(d.text):find("^Done") then headDone = true end end
    check(#doneKeys >= 1 and inGrace >= 1 and not headDone, string.format("%d rows just done -> still in place (8 s grace), no fold yet", inGrace))
    for i, k in ipairs(doneKeys) do rec.doneAt[k] = i == 1 and 0 or time() - 60 - i end
    items = ns.QuestItems()
    local foldAt, objAt, shownDone, earlier, had = nil, nil, 0, false, false
    for i, d in ipairs(items) do
        if d.kind == "head" and tostring(d.text):find("^Done") then foldAt = i; earlier = tostring(d.text):find("earlier", 1, true) ~= nil end
        if d.kind == "head" and d.text == "Objectives" then objAt = i end
        if foldAt and not objAt and d.kind == "qobj" then shownDone = shownDone + 1; had = had or d.had end
    end
    check(foldAt and objAt and foldAt < objAt and shownDone == math.min(3, #doneKeys) and (earlier == (#doneKeys > 3)),
        string.format("Done (%d) above the work, %d shown, '+K earlier' %s", #doneKeys, shownDone, tostring(earlier)))
    P.doneAll = true; items = ns.QuestItems(); P.doneAll = nil
    local all = 0
    for i, d in ipairs(items) do if d.kind == "qobj" and d.o.done and d.o.kind ~= "sell" then all = all + 1 end end
    check(all >= #doneKeys, "Show all lists every done row")
    do -- six done rows: the last 3 by time, "+3 earlier"
        local fake = { }
        for k, v in pairs(q) do fake[k] = v end
        fake.objectives = {}
        for i, o in ipairs(q.objectives) do local c = {}; for k, v in pairs(o) do c[k] = v end; c.done = true; fake.objectives[i] = c end
        while #fake.objectives < 6 do local c = {}; for k, v in pairs(fake.objectives[1]) do c[k] = v end; c.id = (c.id or 0) + 100000 + #fake.objectives; c.kind = "ah"; fake.objectives[#fake.objectives + 1] = c end
        fake.objectives = { unpack(fake.objectives, 1, 6) }
        for i, o in ipairs(fake.objectives) do rec.doneAt[ns.QuestKey(o)] = time() - 100 + i end
        local saveBQ = ns.BuildQuest; ns.BuildQuest = function() return fake end
        local its = ns.QuestItems()
        ns.BuildQuest = saveBQ
        local head, shown3, newest = nil, 0, nil
        for _, d in ipairs(its) do
            if d.kind == "head" and tostring(d.text):find("^Done") then head = d.text end
            if head and d.kind == "qobj" and shown3 < 99 then shown3 = shown3 + 1; newest = newest or d.o end
            if d.kind == "head" and d.text == "Objectives" then break end
        end
        -- 20 open rows -> 12 visible and one "8 more rows" row (Show all)
        local big = {}
        for k, v in pairs(fake) do big[k] = v end
        big.objectives = {}
        for i = 1, 20 do local c = {}; for k, v in pairs(q.objectives[1]) do c[k] = v end; c.kind, c.id, c.done, c.need, c.got, c.npc = "ah", 200000 + i, false, 5, 0, nil; big.objectives[i] = c end
        ns.BuildQuest = function() return big end
        local cnt, more = 0, nil
        for _, d in ipairs(ns.QuestItems()) do if d.kind == "qobj" then cnt = cnt + 1 end; if d.kind == "head" and tostring(d.text):find("more rows", 1, true) then more = d.text end end
        P.rowsAll = true
        local cntAll = 0
        for _, d in ipairs(ns.QuestItems()) do if d.kind == "qobj" then cntAll = cntAll + 1 end end
        P.rowsAll = nil; ns.BuildQuest = saveBQ
        check(cnt == 12 and more and more:find("8", 1, true) and cntAll == 20, string.format("20 open rows -> %d shown + '%s'; Show all -> %d", cnt, tostring(more), cntAll))
        check(head and head:find("Done (6)", 1, true) and head:find("+3 earlier", 1, true) and shown3 == 3 and newest == fake.objectives[6],
            "six done -> '" .. tostring(head) .. "', " .. shown3 .. " shown, newest first")
    end
    local hadTxt = ""
    for _, d in ipairs(items) do if d.kind == "qobj" and d.had then hadTxt = ns.QRowText(d) end end
    -- the tracker title carries done/total
    CraftifyCharDB.track = true; ns.TrackerUpdate()
    local title = CraftifyTracker.title:GetText() or ""
    check(title:find(string.format("· %d/%d", q.total - q.open, q.total), 1, true) ~= nil or not CraftifyTracker:IsShown(), "tracker title '" .. title .. "'")
    -- stage numbers stay through a price change (new planVersion) and through learning a later recipe
    local saveKB = CraftifyDB.scanned[3356]; CraftifyDB.scanned[3356] = { 1500, time() } -- Kingsblood: vendors hold 1, the auction ~15s
    open(171, "Alchemy", 140, 225, 225) -- the trainer at 140 also teaches a recipe of the next stage (7845)
    CraftifyCharDB.known = CraftifyCharDB.known or {}
    q = ns.BuildQuest(); ns.QuestTrack(q)
    local n0, sig0 = q.stageN, sigOf(ns.plan.steps)
    ns.PricesChanged(); ns.questCache = nil; ns.Recalc(); q = ns.BuildQuest(); ns.QuestTrack(q)
    local n1 = q.stageN
    local laterRow, laterTxt
    for _, o in ipairs(q.objectives) do if o.kind == "learn" and o.later and not o.at then laterRow = o; laterTxt = ns.QuestText(o) end end
    local learned = laterRow and laterRow.spell
    if learned then CraftifyCharDB.known[learned] = true; ns.recalcWhy = "learned a recipe"; ns.questCache = nil; ns.Recalc() end
    q = ns.BuildQuest(); ns.QuestTrack(q)
    check(n0 and n0 == n1 and q.stageN == n0 and sigOf(ns.plan.steps) == sig0,
        string.format("S17/A2: stage %s -> %s (new priceV) -> %s after learning %s; route identical", tostring(n0), tostring(n1), tostring(q.stageN), tostring(learned)))
    check(laterRow ~= nil and laterTxt:find("for later", 1, true), "a later stage's recipe at this trainer: " .. tostring(laterTxt))
    CraftifyDB.scanned[3356] = saveKB
    local to = q.to
    GetProfessionInfo = function() return "Alchemy", 0, to, 225, 0, 0, 171 end
    ns.state.skill = to; ns.questCache = nil; ns.Recalc(); q = ns.BuildQuest(); ns.QuestTrack(q)
    check(q.stageN == n0 + 1, string.format("the stage done (skill %d) -> stage %s", to, tostring(q.stageN)))
    if learned then CraftifyCharDB.known[learned] = nil end
    -- the order is the one the stage began with; arriving elsewhere relabels rows "Here:" in place
    open(197, "Tailoring", 60, 75, 150)
    q = ns.BuildQuest(); ns.QuestTrack(q)
    local order0 = {}
    for _, o in ipairs(q.objectives) do order0[#order0 + 1] = ns.QuestKey(o) end
    CraftifyCharDB.quest[197].zone = "Undercity" -- as if the stage had begun in Undercity: Orgrimmar rows don't jump up
    ns.questCache = nil; q = ns.BuildQuest()
    local here = 0
    for _, o in ipairs(q.objectives) do if o.hereNow then here = here + 1 end end
    check(here >= 1, string.format("rows of the place you stand in carry 'Here' (%d)", here))
    -- a 4g character's first plan -> Balanced with the reason; a rich one -> Fast; your own pick always wins
    local saveMode = CraftifyDB.routeMode
    CraftifyDB.modeChosen, CraftifyCharDB.purse = nil, nil
    GetMoney = function() return 40000 end
    CraftifyDB.routeMode = "fast"; ns.ApplyRouteMode("fast")
    open(197, "Tailoring", 150, 225, 225)
    local pu = CraftifyCharDB.purse
    local why = ""
    for _, d in ipairs(ns.QuestItems()) do if d.kind == "hint" and tostring(d.text):find("gold covers about", 1, true) then why = d.text end end
    check(pu and pu.mode == "balanced" and ns.RouteMode() == "balanced" and CraftifyDB.routeMode == "fast" and pu.pct < 100 and why ~= "",
        string.format("4g, Fast first stage ~%s -> Balanced (%s%%): %s", tostring(pu and pu.est), tostring(pu and pu.pct), why))
    CraftifyCharDB.purse = nil; GetMoney = function() return 100000000 end
    open(197, "Tailoring", 150, 225, 225)
    check(CraftifyCharDB.purse and CraftifyCharDB.purse.mode == "fast" and ns.RouteMode() == "fast", "a full purse -> Fast")
    local p2 = CraftifyCharDB.purse; GetMoney = function() return 1 end
    open(197, "Tailoring", 150, 225, 225)
    check(CraftifyCharDB.purse == p2 and ns.RouteMode() == "fast", "only at the first plan (later plans never switch)")
    -- the purse pick belongs to this character: another character without one keeps the account's mode
    CraftifyDB.routeMode = "balanced"
    local mainChar = CraftifyCharDB; CraftifyCharDB = { purse = { line = 197, mode = "budget" } }
    local otherMode = ns.RouteMode(); CraftifyCharDB = { known = {} }
    local freshMode = ns.RouteMode(); CraftifyCharDB = mainChar
    check(ns.RouteMode() == "fast" and otherMode == "budget" and freshMode == "balanced",
        "route mode: a purse pick stays with its character, never switches the others (" .. tostring(otherMode) .. ", " .. tostring(freshMode) .. ")")
    CraftifyCharDB.purse = nil; CraftifyDB.modeChosen = true; CraftifyDB.routeMode = "budget"; ns.ApplyRouteMode("budget")
    open(197, "Tailoring", 150, 225, 225)
    check(CraftifyCharDB.purse == nil and CraftifyDB.routeMode == "budget", "a mode you picked is never overwritten")
    CraftifyDB.routeMode = saveMode; ns.ApplyRouteMode(saveMode); GetMoney = saveMoney
    -- paused -> no arrow, no announcement, no new commitment, offers wait; the commitment you have stays
    open(197, "Tailoring", 60, 75, 150)
    ns.SetPaused(true)
    ns.CommitRoute()
    check(not ns.CommitLeft(), "paused -> no new commitment")
    local sent, saveSend, saveGuild = {}, SendChatMessage, IsInGuild
    SendChatMessage = function(msg, ch) sent[#sent + 1] = ch end; IsInGuild = function() return true end
    ns.Announce("Tailoring 75!"); runTimers()
    check(#sent == 0, "paused -> no announcement")
    ns.mapTarget = { name = "Someone", map = 1454, x = 0.5, y = 0.5, zone = "Orgrimmar", auto = true }
    ns.NavUpdate()
    check(not CraftifyArrow:IsShown(), "paused -> no arrow")
    q = ns.BuildQuest(); ns.QuestFeedback(q)
    check(ns.mapTarget == nil, "paused -> the quest sets no target")
    ns.routeBanner = { line = 197, t = time(), kind = "offer", reason = "price changed", gain = 5000, diff = { added = {}, removed = {}, moved = {} }, alt = ns.plan.steps }
    local rows = {}; ns.RouteBanner(rows)
    check(#rows == 0 and ns.routeBanner ~= nil, "paused -> the offer waits")
    CraftifyCharDB.track = true; ns.TrackerUpdate()
    check((CraftifyTracker.title:GetText() or ""):find("paused", 1, true) ~= nil or not CraftifyTracker:IsShown(), "the tracker says paused")
    ns.SetPaused(false)
    rows = {}; ns.RouteBanner(rows)
    check(#rows >= 1, "resumed -> the offer shows")
    ns.routeBanner = nil
    ns.CommitRoute()
    local c0 = ns.CommitLeft()
    ns.SetPaused(true); ns.CommitRoute(); ns.Recalc()
    check(c0 and ns.CommitLeft() == c0, "paused keeps the commitment you have")
    ns.SetPaused(false)
    SlashCmdList.CRAFTIFY("pause"); check(ns.Paused(), "/craftify pause")
    SlashCmdList.CRAFTIFY("resume"); check(not ns.Paused(), "/craftify resume")
    SendChatMessage, IsInGuild = saveSend, saveGuild
    -- the bank snapshot is a floor for the count when the client counts only the bags; buy rows say "+B in the bank"
    open(197, "Tailoring", 60, 75, 150)
    local buy
    for _, o in ipairs(ns.BuildQuest().objectives) do if (o.kind == "ah" or o.kind == "vendor") and not o.recipe and (o.id or 0) > 0 and o.need >= 4 then buy = buy or o end end
    local bank = {}
    C_Item.GetItemCount = function(id, withBank) return (bags[id] or 0) + (withBank and ns.bankOpen and bank[id] or 0) end
    bank[buy.id] = 3
    fire("BANKFRAME_OPENED")
    check(CraftifyCharDB.bankSnap[buy.id] == 3, "the open bank is snapshotted")
    fire("BANKFRAME_CLOSED")
    check(ns.Have(buy.id) == 3 and ns.InBags(buy.id) == 0, "bank closed, the client counts bags only -> the snapshot still counts 3")
    ns.questCache = nil
    local row
    for _, o in ipairs(ns.BuildQuest().objectives) do if o.id == buy.id and (o.kind == "ah" or o.kind == "vendor") then row = o end end
    check(row and row.got == 3 and ns.QuestText(row):find("+3 in the bank", 1, true), "U3/U4: the buy row counts it and says so: " .. (row and ns.QuestText(row) or "?"))
    C_Item.GetItemCount = saveCount; CraftifyCharDB.bankSnap = nil
    -- mailing 12 away -> the row says "(mailed 12 to Alt ...)", the route doesn't change
    open(197, "Tailoring", 60, 75, 150)
    ns.CommitRoute(); ns.Recalc()
    local sigA = sigOf(ns.plan.steps)
    bags[buy.id] = 12
    local saveSMI, saveLink = GetSendMailItem, GetSendMailItemLink
    GetSendMailItem = function(i) if i == 1 then return "Cloth", buy.id, 134400, 12, 1 end end
    GetSendMailItemLink = function(i) if i == 1 then return "|cffffffff|Hitem:" .. buy.id .. "::::::::|h[Cloth]|h|r" end end
    SendMailNameEditBox = { GetText = function() return "Alt" end }
    fire("MAIL_SEND_INFO_UPDATE")
    bags[buy.id] = 0
    fire("MAIL_SEND_SUCCESS")
    ns.questCache = nil; ns.Recalc()
    row = nil
    for _, o in ipairs(ns.BuildQuest().objectives) do if o.id == buy.id and (o.kind == "ah" or o.kind == "vendor") then row = o end end
    check(CraftifyCharDB.sent[buy.id] and CraftifyCharDB.sent[buy.id].n == 12 and row and ns.QuestText(row):find("mailed 12 to Alt", 1, true) and sigOf(ns.plan.steps) == sigA,
        "mail 12 away -> 'mailed' suffix, 0 route changes: " .. (row and ns.QuestText(row) or "?"))
    GetSendMailItem, GetSendMailItemLink, SendMailNameEditBox = saveSMI, saveLink, nil
    CraftifyCharDB.sent = nil
    -- a recipe item of this profession that is not on the route, in the bags -> optional "learn it or sell"
    open(197, "Tailoring", 60, 75, 150)
    local onRoute = {}
    for _, s in ipairs(ns.plan.steps) do onRoute[s.spell] = true end
    for _, it in ipairs(ns.plan.shopping) do if it.spell then onRoute[it.spell] = true end end
    local off
    for _, ri in ipairs(ns.RecipeItems(197)) do if not off and not onRoute[ri[1]] and not CraftifyCharDB.known[ri[1]] then off = ri end end
    bags[off[2]] = 1; ns.questCache = nil
    local sellRow
    for _, o in ipairs(ns.BuildQuest().objectives) do if o.recipeOpt and o.id == off[2] then sellRow = o end end
    check(sellRow and ns.QuestText(sellRow):find("not on your route", 1, true), "an off-route recipe in the bags -> " .. (sellRow and ns.QuestText(sellRow) or "no row"))
    -- a route step's recipe item held -> "Recipe in your bags: X - learn it" (or "learn it at N")
    local held
    for _, s in ipairs(ns.plan.steps) do local r = ns.RECIPES[s.spell]; if not held and r[8] == "i" and not CraftifyCharDB.known[s.spell] then held = { s.spell, r[9], r[4] } end end
    if held then
        bags[held[2]] = 1; ns.questCache = nil; q = ns.BuildQuest()
        local pr
        for _, o in ipairs(q.objectives) do if o.kind == "pattern" and o.spell == held[1] then pr = o end end
        check(pr ~= nil or held[3] > q.to, string.format("route recipe item held (learn at %d, stage to %d) -> %s", held[3], q.to, pr and ns.QuestText(pr) or "a later stage's (shown with it)"))
    end
    for k in pairs(bags) do bags[k] = nil end
    GetProfessionInfo = saveGPI; CraftifyCharDB.known = saveKnown; CraftifyCharDB.route = {}; CraftifyCharDB.quest = {}; ns.plan = nil
    ns.routeBanner = nil; ns.Panel.shopScope = saveScope; ns.mapTarget = nil; CraftifyCharDB.track = nil
end
-- 111. margin from the cost of running short (z monotonic in C_short, z unchanged by flying,
-- the floor once per step), quantity prices (fill price of the route's need from scanned[id][4], pass 2 input),
--      segment DP behind ns.DP_PICK (same return shape, shuffled input -> same pick), deciding term, hint slot
--      (one hint at a time, rate limit, none while paused, route unchanged), visit skill
do
    local function sigOf(steps) local o = {}; for _, s in ipairs(steps or {}) do o[#o + 1] = s.spell .. "@" .. s.from .. "-" .. s.to end; return table.concat(o, " ") end
    local saveGPI, saveKnown, saveScan = GetProfessionInfo, CraftifyCharDB.known, CraftifyDB.scanned
    local function open(line, name, skill, max, target)
        GetProfessionInfo = function() return name, 0, skill, max, 0, 0, line end
        for k in pairs(bags) do bags[k] = nil end
        CraftifyCharDB.farm, CraftifyCharDB.quest, CraftifyCharDB.skip, CraftifyCharDB.hint = nil, {}, nil, nil
        ns.plan = nil; CraftifyCharDB.route = {}; ns.routeBanner = nil; ns.questCache = nil
        ns.Select(line); ns.SetTarget(target or 300); ns.state.skill, ns.state.max = skill, max; ns.questCache = nil; ns.Recalc()
    end
    -- z never falls as running short gets dearer; clamped to [0, 1.3]; unknown costs -> LUCK_Z
    local prev, mono = -1, true
    for _, cs in ipairs({ 0.01, 100, 500, 1000, 2500, 5000, 10000, 25000, 100000, 1e6 }) do
        local z = ns.MarginZ(cs, 2500)
        if z < prev or z < 0 or z > 1.3 then mono = false end
        prev = z
    end
    check(mono and ns.MarginZ(nil, 100) == ns.LUCK_Z and ns.MarginZ(100, 0) == 1.3 and ns.MarginZ(1, 1e6) == 0,
        "z monotonic in C_short, clamped [0, 1.3], LUCK_Z when unknown")
    open(197, "Tailoring", 60, 75, 150)
    local ctx = ns.plan.ctx
    local st1 = ns.plan.steps[1]
    local _, parts = ns.RecipeCost(ns.RECIPES[st1.spell], ctx)
    local hereWas, homeWas = ctx.here, ctx.home
    local z1 = ns.StepZ(parts, ctx)
    ctx.here = "Tanaris"; local z2 = ns.StepZ(parts, ctx); ctx.here = hereWas
    ctx.home = nil; local z3 = ns.StepZ(parts, ctx); ctx.home = homeWas
    local withZ = 0
    for _, s in ipairs(ns.plan.steps) do if s.z then withZ = withZ + 1 end end
    check(z1 ~= nil and z1 == z2 and z3 == nil and withZ >= 1 and st1.z == z1,
        string.format("step z %.2f stored once per plan (%d steps), unchanged by flying to Tanaris, LUCK_Z without a home", z1 or -1, withZ))
    -- the floor: once per step (a recount re-derives it, never adds a second)
    local probe = {}
    for k, v in pairs(st1) do probe[k] = v end
    probe.z = 0
    local t1 = ns.TrimSteps({ probe }, st1.from + 1, ctx) -- a recount happens when the skill moves
    local t2 = t1 and ns.TrimSteps(t1, st1.from + 2, ctx)
    local okFloor = ns.WithMargin(10, 0.25, 0) == 11 and ns.WithMargin(2, 0.25, 0) == 2 and ns.WithMargin(10, 0, 0) == 10
    for _, t in ipairs({ t1 and t1[1], t2 and t2[1] }) do
        if t.sd > 0 and t.mean >= 3 and t.crafts ~= math.ceil(t.mean + 1 - 1e-9) then okFloor = false end
    end
    check(okFloor and t1 and t2, "the floor (+1 craft) once per step, also after a recount; none for a sure step or < 3 crafts")
    -- the fill price of the route's whole need over the stored price levels; past them the next source
    check(math.abs(ns.QtyPrice({ { 100, 10 }, { 200, 10 } }, 15) - 2000 / 15) < 1e-6 and ns.QtyPrice({ { 100, 10 }, { 200, 10 } }, 25, 300) == 180
        and ns.QtyPrice({}, 5) == nil, "QtyPrice = average over the levels, the rest at the next source")
    CraftifyDB.scanned = { [2589] = { 100, time(), nil, { { 100, 10 }, { 200, 10 } }, 20, 10 } }
    local qctx = ns.Memo(ns.Ctx())
    local p1 = qctx.buy(2589)
    qctx.qty = { [2589] = 15 }; ns.Memo(qctx)
    local p2 = qctx.buy(2589)
    local need = ns.QtyNeed({ { spell = 2963, from = 1, to = 30, crafts = 40, mean = 38, learn = 0, unit = 200 } }, qctx)
    CraftifyDB.scanned = saveScan
    local none = ns.QtyNeed(ns.plan.steps, ns.Memo(ns.Ctx())) -- the fixture's scan has no price levels: pass 2 is skipped
    check(p1 == 100 and math.abs(p2 - 2000 / 15) < 1e-6 and need and need[2589] and none == nil,
        string.format("Linen Cloth unit %s -> %s for 15 (pass 2), route need %s, no levels -> no pass 2", tostring(p1), tostring(p2), tostring(need and need[2589])))
    -- the DP returns the same shape; reversing the candidate order changes nothing
    local saveDP = ns.DP_PICK
    ns.DP_PICK = 1
    local dctx = ns.Memo(ns.Ctx())
    local a, ta = ns.LevelPlan(197, 60, 150, dctx)
    local ls = ns.LineSpells(197)
    local rev = {}
    for i = #ls, 1, -1 do rev[#rev + 1] = ls[i] end
    for i = 1, #ls do ls[i] = rev[i] end
    local b = ns.LevelPlan(197, 60, 150, ns.Memo(ns.Ctx()))
    table.sort(ls)
    ns.DP_PICK = saveDP
    local shape, cont = true, true
    for i, s in ipairs(a or {}) do
        if not (s.spell and s.from and s.to and s.crafts and s.unit and s.learn and s.cost and s.spend and s.mean) then shape = false end
        if i > 1 and s.from ~= a[i - 1].to and not s.afterGap then cont = false end
    end
    check(a and #a >= 1 and shape and cont and type(ta) == "table" and ta.cost and ta.crafts and sigOf(a) == sigOf(b),
        "DP_PICK plan has the walk's shape, contiguous, reversed candidates -> same pick: " .. sigOf(a))
    -- the deciding term comes from the plan's decision, not one sentence
    local alts = ns.Alternatives(197, st1.from, ctx, 3)
    local term = ns.WhyTerm(st1, ns.plan, alts)
    local ownCopy = {}; for k, v in pairs(st1) do ownCopy[k] = v end; ownCopy.own = true
    local overCopy = {}; for k, v in pairs(st1) do overCopy[k] = v end; overCopy.over = true
    CraftifyCharDB.route[197] = CraftifyCharDB.route[197] or {}
    local saveC = CraftifyCharDB.route[197].committed
    CraftifyCharDB.route[197].committed = { ["until"] = 75 }
    local termC = ns.WhyTerm(ns.plan.steps[1], ns.plan, alts)
    CraftifyCharDB.route[197].committed = saveC
    check(type(term) == "string" and ns.WhyTerm(ownCopy, ns.plan, alts) == "materials you already have" and ns.WhyTerm(overCopy, ns.plan, alts) == "leftovers of the step before"
        and termC == "you bought for it: the stage stays" and ns.Tr(term) ~= "" , "deciding term '" .. tostring(term) .. "', own / over / committed differ")
    -- one hint at a time, rate-limited, none while paused, never touches the route
    local q = ns.BuildQuest()
    local ah
    for _, o in ipairs(q.objectives) do if not ah and o.kind == "ah" and not o.done then ah = o end end
    local sig0 = sigOf(ns.plan.steps)
    if ah then
        local s = CraftifyDB.scanned[ah.id]
        local saveS, saveH = s, CraftifyDB.priceHist
        CraftifyDB.scanned[ah.id] = { (s and s[1] or 100) , time() }
        local base = CraftifyDB.scanned[ah.id][1]
        CraftifyDB.priceHist = { [ah.id] = {} }
        for i = 1, 5 do CraftifyDB.priceHist[ah.id][i] = { math.floor(base / 1.5), time() - i * 3600 } end
        CraftifyCharDB.hint = nil
        local saveUCI = UnitCastingInfo; UnitCastingInfo = nil -- (a mock from an earlier test: not crafting here)
        local h1 = ns.HintSlot(q)
        local h1b = ns.HintSlot(q) -- still true: the same one
        CraftifyCharDB.hint = { key = "something else", at = time() }
        local h2 = ns.HintSlot(q) -- a new hint within 10 min of the last: none
        CraftifyCharDB.hint = { key = "something else", at = time() - 601 }
        local h3 = ns.HintSlot(q)
        ns.SetPaused(true); local h4 = ns.HintSlot(q); ns.SetPaused(false)
        local items = ns.QuestItems()
        local rows = 0
        for _, d in ipairs(items) do if d.hintKey then rows = rows + 1 end end
        CraftifyDB.scanned[ah.id], CraftifyDB.priceHist = saveS, saveH
        UnitCastingInfo = saveUCI
        check(h1 and h1.key == "priceHi" and h1.text:find("above your usual", 1, true) and h1b and h1b.key == h1.key and h2 == nil
            and h3 and h3.key == "priceHi" and CraftifyCharDB.hint.key == "priceHi" and h4 == nil and rows <= 1 and sigOf(ns.plan.steps) == sig0,
            "U8/U9: price +50% over your 7-day median -> one hint (" .. tostring(h1 and h1.text) .. "); stays; rate limit 10 min; paused -> none; <= 1 hint row; route unchanged")
    else
        check(false, "the fixture has no auction row")
    end
    -- Fast: a trainer visit teaches only what its skill allows: a later recipe there needs another trip
    local saveMode = CraftifyDB.routeMode
    CraftifyDB.routeMode = "fast"; ns.ApplyRouteMode("fast")
    local fctx = ns.Memo(ns.Ctx())
    local steps202 = ns.LevelPlan(202, 200, 300, fctx)
    CraftifyDB.routeMode = saveMode; ns.ApplyRouteMode(saveMode)
    check(steps202 and #steps202 >= 1, "Fast Engineering 200-300 plans with visit skills (" .. sigOf(steps202) .. ")")
    for k in pairs(bags) do bags[k] = nil end
    GetProfessionInfo = saveGPI; CraftifyCharDB.known = saveKnown; CraftifyCharDB.route = {}; CraftifyCharDB.quest = {}; ns.plan = nil
    CraftifyCharDB.hint, CraftifyCharDB.hintNow, CraftifyCharDB.hintLeft = nil, nil, nil
end
-- 112. travel core (regression lock, travel times, brute force exact for
--      n <= 7, NN + 2-opt within 3%, shuffled input -> same order), taxi collection + freeze, flight timing, ground
--      speed, Auctionator net, sweep (paging, abort on your own search, completion), writ run (same inputs -> same run,
--      held order added -> insertion only), a held writ's own quest rows, receipts (unknown favor -> hidden; pricey band),
--      tour keep, hearth back, top-up text
do
    -- flag off or an empty table -> TripCost identical
    local me = { level = 20 }
    local zonesT = { "Orgrimmar", "Undercity", "Thunder Bluff", "Tanaris", "Stranglethorn Vale", "Arathi Highlands", "Darnassus", "Mount Hyjal" }
    local function costs() local o = {}; for _, z in ipairs(zonesT) do o[#o + 1] = ns.TripCost(z, "H", "Orgrimmar", me) .. "/" .. ns.TripCost(z, "H", "Orgrimmar", me, true) end; return table.concat(o, " ") end
    local base = costs()
    local saveN, saveFlag = ns.TAXI_NODES, ns.TRAVEL_TABLE
    ns.TRAVEL_TABLE = true; ns.TAXI_NODES = {}
    local emptyT = costs()
    ns.TAXI_NODES = saveN
    local withT = costs()
    ns.TRAVEL_TABLE = saveFlag
    check(emptyT == base and costs() == base and withT ~= base, "empty TAXI_NODES (flag on) and the flag off -> every TripCost unchanged; the table moves some")
    -- the same value in every mode
    local okM = true
    for _, m in ipairs({ "budget", "balanced", "fast" }) do ns.ApplyRouteMode(m); if ns.TravelCopper(240) ~= ns.TRIP_COPPER then okM = false end end
    ns.ApplyRouteMode(CraftifyDB.routeMode or "balanced")
    check(okM, "TravelCopper(240) == TRIP_COPPER in budget, balanced and fast")
    -- travel times (reported; the gate itself is the in-game measurement)
    local tb, uc = ns.TravelTime("Orgrimmar", "Thunder Bluff", "H"), ns.TravelTime("Orgrimmar", "Undercity", "H")
    local tan, hy = ns.TravelTime("Orgrimmar", "Tanaris", "H"), ns.TravelTime("Orgrimmar", "Mount Hyjal", "H")
    check(tb and uc and tan and hy == nil and math.abs(tb - 240) <= 60, string.format("Org-TB %.1f min, Org-UC %.1f, Org-Tanaris %.1f; Mount Hyjal not in the table -> nil (flat)", tb / 60, uc / 60, tan / 60))
    -- brute force exact (n <= 7) vs nearest neighbour + 2-opt; shuffled input -> same order
    local pool = { "Tanaris", "Stranglethorn Vale", "Arathi Highlands", "Hillsbrad Foothills", "Feralas", "Desolace", "Swamp of Sorrows", "Thousand Needles", "Badlands", "Winterspring" }
    local worst, det = 0, true
    for n = 3, 7 do
        local set = {}
        for i = 1, n do set[i] = pool[(i * 3) % #pool + 1] end
        local o1, c1 = ns.OrderStops(set, "Orgrimmar", { side = "H", backs = { "Orgrimmar" } })
        local rev = {}
        for i = #set, 1, -1 do rev[#rev + 1] = set[i] end
        local o2 = ns.OrderStops(rev, "Orgrimmar", { side = "H", backs = { "Orgrimmar" } })
        if table.concat(o1, ",") ~= table.concat(o2, ",") then det = false end
        local function sec(a, b) return (ns.LegSec(a, b, "H")) end
        local nn = ns.OrderStopsNN(o1, "Orgrimmar", sec)
        local c, at = 0, "Orgrimmar"
        for _, z in ipairs(nn) do c = c + sec(at, z); at = z end
        c = c + sec(at, "Orgrimmar")
        worst = math.max(worst, (c - c1) / c1)
        if c < c1 - 1 then det = false end -- brute force is exhaustive: nothing beats it
    end
    check(det and worst <= 0.03, string.format("OrderStops: brute force exact for n <= 7, shuffled input same order; NN + 2-opt worst +%.1f%%", worst * 100))
    -- precedence holds in the brute force
    local oP = ns.OrderStops({ "Tanaris", "Feralas", "Desolace" }, "Orgrimmar", { side = "H", after = { Tanaris = { "Desolace" } } })
    local pos = {}
    for i, z in ipairs(oP) do pos[z] = i end
    check(pos.Desolace < pos.Tanaris, "precedence mask kept (Desolace before Tanaris: " .. table.concat(oP, " > ") .. ")")
    -- taxi collection: the open flight map; the planner sees it only after a breakpoint
    local saveTM, saveE, saveTNC, saveGNR = C_TaxiMap, Enum.FlightPathState, TaxiNodeCost, GetNumRoutes
    C_TaxiMap = { GetAllTaxiNodes = function() return {
        { nodeID = 23, position = { x = 0.5, y = 0.6 }, name = "Orgrimmar", state = 0, slotIndex = 1 },
        { nodeID = 25, position = { x = 0.4, y = 0.7 }, name = "Crossroads", state = 1, slotIndex = 2 },
        { nodeID = 40, position = { x = 0.5, y = 0.9 }, name = "Gadgetzan", state = 1, slotIndex = 3 },
        { nodeID = 44, position = { x = 0.6, y = 0.4 }, name = "Valormok", state = 2, slotIndex = 4 } } end }
    Enum.FlightPathState = { Current = 0, Reachable = 1, Unreachable = 2 }
    TaxiNodeCost = function(slot) return slot * 100 end
    GetNumRoutes = function(slot) return slot == 2 and 1 or 2 end
    CraftifyCharDB.taxiKnown, CraftifyCharDB.taxiFrozen = nil, nil
    if CraftifyDB.collect then CraftifyDB.collect.taxi = nil end
    fire("TAXIMAP_OPENED"); runTimers() -- a player: the known paths only, the map itself is not kept
    check(CraftifyCharDB.taxiKnown and CraftifyCharDB.taxiKnown[40] and not (CraftifyDB.collect and CraftifyDB.collect.taxi), "taxi (player): known flight paths kept, the flight map not saved")
    CraftifyCharDB.taxiKnown = nil
    CraftifyDB.devCollect = true -- the developer collector keeps nodes, fares, hops and flight times
    fire("TAXIMAP_OPENED"); runTimers()
    local t = CraftifyDB.collect.taxi
    local beforeBP = ns.TaxiKnown()
    ns.Breakpoint()
    local afterBP = ns.TaxiKnown()
    check(t and t.nodes[25] and t.fare["23:40"] == 300 and t.hops["23:25"] and not t.hops["23:40"] and CraftifyCharDB.taxiKnown[40] and not CraftifyCharDB.taxiKnown[44]
        and beforeBP == nil and afterBP and afterBP[23] and afterBP[40], "taxi: nodes, fares, direct hops, known paths recorded; the planner gets them only at a breakpoint")
    -- control lost on a taxi -> control gained at the destination node
    local saveUP, saveOT, saveGS = UnitPosition, UnitOnTaxi, GetUnitSpeed
    local onTaxi = true
    UnitOnTaxi = function() return onTaxi end
    UnitPosition = function() return 1678, -4316, 0, 1 end -- Orgrimmar's flight master
    ns.taxiAt = nil
    fire("PLAYER_CONTROL_LOST"); runTimers()
    local saveNow = NOW
    GetTime = function() return NOW + 200 end
    UnitPosition = function() return -7049, -3780, 0, 1 end -- Gadgetzan (Horde)
    fire("PLAYER_CONTROL_GAINED")
    GetTime = function() return NOW end
    local timed = t.timed["23>40"]
    -- ground speed: the fastest off a flight, capped at 14
    onTaxi = false
    GetUnitSpeed = function() return 11.2 end
    CraftifyCharDB.groundSpeed = nil
    fire("PLAYER_STARTED_MOVING"); runTimers()
    GetUnitSpeed = function() return 30 end
    fire("PLAYER_STARTED_MOVING"); runTimers()
    check(timed and timed[2] == 1 and math.abs(timed[1] - 199) <= 2 and CraftifyCharDB.groundSpeed == 14, "flight 23>40 timed by control lost/gained (" .. tostring(timed and timed[1]) .. " s, no hook); ground speed capped at 14")
    CraftifyDB.devCollect = nil
    C_TaxiMap, Enum.FlightPathState, TaxiNodeCost, GetNumRoutes = saveTM, saveE, saveTNC, saveGNR
    UnitPosition, UnitOnTaxi, GetUnitSpeed = saveUP, saveOT, saveGS
    CraftifyCharDB.taxiFrozen, CraftifyCharDB.taxiKnown = nil, nil
    -- Auctionator saw an unknown writ id in the range -> it joins the board
    local seedId
    for id in pairs(ns.WritSeedIds()) do if not seedId or id > seedId then seedId = id end end
    local newId = seedId + 7
    local saveName = C_Item.GetItemNameByID
    C_Item.GetItemNameByID = function(id) if id == newId then return "Craftsman's Writ: Heavy Linen Bandage" end return saveName(id) end
    Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) if id == newId then return 5000 end end, GetAuctionAgeByItemID = function(_, id) if id == newId then return 0 end end } } }
    local found = ns.WritNet()
    ns.PullAuctionator()
    local onBoard = false
    for _, r in ipairs((ns.WritBoard(ns.Ctx(), ns.WritMe()))) do if r.id == newId then onBoard = true end end
    check(found[1] == newId and onBoard and CraftifyDB.scanned[newId] and CraftifyDB.scanned[newId][1] == 5000, "an unseen writ id from Auctionator's scan appears on the board with its price")
    -- lag fix: Auctionator writes after every search; the same prices again must not re-plan, a moved one must
    local v0 = ns.pricesVersion
    ns.PullAuctionator()
    local same = ns.pricesVersion == v0
    local savePrice = Auctionator.API.v1.GetAuctionPriceByItemID
    Auctionator.API.v1.GetAuctionPriceByItemID = function(_, id) if id == newId then return 6000 end end
    ns.PullAuctionator()
    Auctionator.API.v1.GetAuctionPriceByItemID = savePrice
    check(same and ns.pricesVersion == v0 + 1, "Auctionator pull: unchanged prices keep the plan, a moved price re-plans")
    -- lag fix: the disenchant rows are built once per price version
    local band = ns.DE_BANDS[1]
    local r1, r2 = ns.DERows(band, ns.Ctx().live), nil
    local live = ns.Ctx().live
    r1, r2 = ns.DERows(band, live), ns.DERows(band, live)
    ns.PricesChanged()
    local r3 = ns.DERows(band, live)
    check(r1 == r2 and r3 ~= r1 and #r3 == #r1, "disenchant rows: memo per price version")
    local m1, m2 = ns.DEMatSources(10938, live), ns.DEMatSources(10938, live)
    ns.PricesChanged()
    local m3 = ns.DEMatSources(10938, live)
    check(m1 == m2 and m3 ~= m1 and #m3 == #m1 and ns.DEMatSources(10938, nil) ~= ns.DEMatSources(10938, nil),
        "disenchant sources of a material: memo per price version (the Shopping tab asked on every redraw)")
    -- Auctionator's own database update pulls prices in without a /reload, once per burst
    local dbcb, pulls, savePull = nil, 0, ns.PullAuctionator
    Auctionator.API.v1.RegisterForDBUpdate = function(who, cb) if who == "Craftify" then dbcb = cb end end
    fire("PLAYER_LOGIN"); runTimers()
    ns.PullAuctionator = function() pulls = pulls + 1 end
    if dbcb then dbcb(); dbcb(); dbcb() end
    runTimers()
    ns.PullAuctionator = savePull
    check(dbcb and pulls == 1, "an Auctionator database update pulls its prices once per burst, no reload (" .. pulls .. ")")
    Auctionator = nil
    -- the sweep pages, stops on your own search, completes into writNone + writV + the depth scan
    local sent, more, pages = {}, 0, 0
    local saveAH = {}
    for _, k in ipairs({ "SendBrowseQuery", "RequestMoreBrowseResults", "GetBrowseResults", "HasFullBrowseResults" }) do saveAH[k] = C_AuctionHouse[k] end
    C_AuctionHouse.SendBrowseQuery = function(q) sent[#sent + 1] = q.searchString end
    C_AuctionHouse.RequestMoreBrowseResults = function() more = more + 1 end
    C_AuctionHouse.GetBrowseResults = function() return { { itemKey = { itemID = newId }, minPrice = 4000, totalQuantity = 1 } } end
    C_AuctionHouse.HasFullBrowseResults = function() return pages >= 2 end
    AuctionHouseFrame:Show()
    local depth = 0
    local v0 = ns.Ver().writ
    check(ns.WritSweep(function() depth = depth + 1 end) and ns.scan.running, "the sweep starts from the button")
    pages = 1; ns.SweepEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"); runTimers() -- direct: the fake fire() calls a frame once per event it registered
    ns.SweepEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") -- you searched yourself while we asked for page 2
    check(ns.sweep == nil and depth == 0 and more == 1, "a search of your own stops the sweep (no completion)")
    sent, more, pages = {}, 0, 0
    ns.WritSweep(function() depth = depth + 1 end)
    pages = 1; ns.SweepEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"); runTimers()
    pages = 2; ns.SweepEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED"); runTimers()
    ns.SweepEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"); runTimers() -- the crate word's first (full) page
    check(ns.sweep == nil and depth == 1 and #sent == 2 and sent[1] == "Craftsman's Writ" and more == 1 and ns.Ver().writ == v0 + 1
        and CraftifyDB.writNone[newId] == nil and CraftifyDB.writNone[seedId] == ns.Ver().price, "pages, then 'Waylaid'; completed: writs not seen -> writNone at priceV, writV + 1, depth scan once")
    ns.WritSweep(function() end); fire("AUCTION_HOUSE_CLOSED")
    check(ns.sweep == nil, "closing the auction stops the sweep")
    for k, f in pairs(saveAH) do C_AuctionHouse[k] = f end
    AuctionHouseFrame:Hide()
    -- writ run: two held orders; same inputs -> same run; a third held order -> inserted, the others keep their order
    local held = {}
    for _, w in pairs(ns.WRITS) do if w[2] > 0 and #held < 3 then held[#held + 1] = w end end
    table.sort(held, function(a, b) return a[1] < b[1] end)
    local zs = { "Tanaris", "Arathi Highlands", "Stranglethorn Vale" }
    for i, w in ipairs(held) do w[4] = { "Customer " .. i, zs[i], 50, 50 } end
    CraftifyCharDB.orders = { [held[1][1]] = { t = 1 }, [held[2][1]] = { t = 1 } }
    CraftifyCharDB.writs = nil
    local function run() local rows = ns.WritBoard(ns.Ctx(), ns.WritMe()); return (ns.WritRun(rows)) end
    local r1 = table.concat(run(), ",")
    local r2 = table.concat(run(), ",")
    CraftifyCharDB.orders[held[3][1]] = { t = 1 }
    local r3 = run()
    local keep = {}
    for _, z in ipairs(r3) do if z ~= "Stranglethorn Vale" then keep[#keep + 1] = z end end
    check(r1 == r2 and #r3 == #run() and table.concat(keep, ",") == r1 and #r3 == select(2, r1:gsub(",", "")) + 2, "writ run: same inputs -> same run (" .. r1 .. "); a held order added -> insertion only (" .. table.concat(r3, ",") .. ")")
    -- a held writ is its own quest at the top of the Writs tab
    local items = {}; ns.WritQuestRows(items)
    local head, rowsW = false, 0
    for _, d in ipairs(items) do
        if d.kind == "head" and d.text and d.text:find("Writs", 1, true) then head = true end
        if d.kind == "hint" and d.text and d.text:find("Customer", 1, true) then rowsW = rowsW + 1 end
    end
    check(head and rowsW == 3, "a held writ shows its own quest (item + turn-in row each): " .. rowsW)
    -- an order's exact top-up
    local shop = {}
    ns.OrderShopRows(shop)
    local more2 = false
    for _, d in ipairs(shop) do if d.kind == "shop" and d.order and d.sub():find("more", 1, true) then more2 = true end end
    check(more2, "order rows say how many more to buy")
    CraftifyCharDB.orders, CraftifyCharDB.writs = {}, nil
    for _, w in ipairs(held) do w[4] = nil end
    -- the orders as one run: learn (only what the book lacks, only your professions), the auction, craft, hand in
    do
        local saveProf, saveInfo, saveHere, saveNear, saveKnown = GetProfessions, GetProfessionInfo, ns.HereZone, ns.NearestTrainers, CraftifyCharDB.known
        GetProfessions = function() return 1 end
        GetProfessionInfo = function() return "Leatherworking", 0, 250, 300, 0, 0, 165 end
        local line0 = ns.plan and ns.plan.line
        ns.Select(165)
        CraftifyCharDB.known = {}
        ns.HereZone = function() return "Orgrimmar" end
        local function board() return ns.WritBoard(ns.Ctx(), ns.WritMe()) end
        local learn, other = {}, nil
        for _, row in ipairs(board()) do
            if row.state == "learn" and #learn < 3 then learn[#learn + 1] = row end
            if row.state == "buy" and row.line and (ns.WritMe().skills[row.line] or 0) == 0 and not other then other = row end
        end
        table.sort(learn, function(a, b) return a.id < b.id end)
        -- three recipes, each taught in one capital only: where you stand comes first, the rest by the shorter trip
        local city = { [learn[1].spell] = "Orgrimmar", [learn[2].spell] = "Undercity", [learn[3].spell] = "Thunder Bluff" }
        ns.NearestTrainers = function(_, _, _, spell) return { { "Trainer of " .. city[spell], 300, city[spell], 40, 60 } } end
        CraftifyCharDB.orders, CraftifyCharDB.writs = {}, nil
        for i, row in ipairs(learn) do row.w[4] = { "Buyer " .. i, "Tanaris", 50, 50 }; CraftifyCharDB.orders[row.id] = { t = 1 } end
        other.w[4] = { "Buyer 4", "Tanaris", 50, 50 }; CraftifyCharDB.orders[other.id] = { t = 1 } -- not your profession: never a learn step
        local order, sec, _, _, plan = ns.WritRun(board())
        local n, mine = 0, true
        for _, g in ipairs(plan.learn) do for _, row in ipairs(g.rows) do n = n + 1; mine = mine and (ns.WritMe().skills[row.line] or 0) > 0 and row.state == "learn" end end
        check(#plan.learn == 3 and n == 3 and mine and plan.learn[1].zone == "Orgrimmar", "order plan: 3 recipes to learn, all of professions you have, the city you stand in first (" .. table.concat(order, " > ") .. ")")
        local function trip(a, b) return ns.LegSec("Orgrimmar", a, "H") + ns.LegSec(a, b, "H") + ns.LegSec(b, "Tanaris", "H") end
        local got, alt = trip(plan.learn[2].zone, plan.learn[3].zone), trip(plan.learn[3].zone, plan.learn[2].zone)
        check(got <= alt and plan.ah == plan.learn[3].zone and order[#order] == "Tanaris" and #order == 4,
            string.format("order plan: the shorter way round (%d s, the other %d s); the auction in the last learning city, then the hand-in", got, alt))
        local out = {}
        ns.WritPlanRows(out, plan, order)
        local pinned; local realPin = ns.Pin; ns.Pin = function(z) pinned = z end
        out[1].onClick(); ns.Pin = realPin
        local P = ns.Panel
        local tab0 = P.tab
        out[4].onClick(); local t4 = P.tab
        if out[5].onClick then out[5].onClick() end; local t5 = P.tab
        P.tab = tab0
        check(#out == 6 and out[1].text:find("^1%. Learn") and out[4].text:find("^4%. Auction") and out[5].text:find("^5%. Craft: 3") and out[6].text:find("^6%. Hand in: ")
            and pinned == "Orgrimmar" and t4 == "shop" and t5 == t4 and not out[5].onClick, "order plan rows: learn x3, auction, craft, hand in; craft stays on the writs below")
        local items, seen = {}, false
        ns.WritQuestRows(items)
        for _, d in ipairs(items) do if d.kind == "hint" and d.text and d.text:find("^1%. Learn") then seen = true end end
        check(seen, "the Writs tab's writ quests carry the order plan")
        -- kept: moving on never re-orders the cities
        ns.HereZone = function() return "Thunder Bluff" end
        local order2, _, _, _, plan2 = ns.WritRun(board())
        check(table.concat(order2, ",") == table.concat(order, ",") and plan2.ah == plan.ah, "order plan: the same cities in the same order from anywhere")
        -- a recipe already in your book is never a learn step
        CraftifyCharDB.known[learn[1].spell] = true
        ns.PricesChanged()
        local _, _, _, _, plan3 = ns.WritRun(board())
        local still = false
        for _, g in ipairs(plan3.learn) do for _, row in ipairs(g.rows) do if row.spell == learn[1].spell then still = true end end end
        check(#plan3.learn == 2 and not still and plan3.craftN == 3, "order plan: a recipe in your book drops its learn step, the craft stays")
        for _, row in ipairs(learn) do CraftifyCharDB.known[row.spell] = true end
        ns.PricesChanged()
        local order4, _, _, _, plan4 = ns.WritRun(board())
        check(#plan4.learn == 0 and #plan4.stops == 0 and order4[#order4] == "Tanaris", "order plan: everything known: no trainer stops, the hand-in run only")
        for _, row in ipairs(learn) do row.w[4] = nil end
        other.w[4] = nil
        CraftifyCharDB.orders, CraftifyCharDB.writs, CraftifyCharDB.known = {}, nil, saveKnown
        GetProfessions, GetProfessionInfo, ns.HereZone, ns.NearestTrainers = saveProf, saveInfo, saveHere, saveNear
        ns.PricesChanged()
        if line0 then ns.Select(line0) end
    end
    -- no collected favor -> no receipt path, never pricey; collected -> band 1.1x in, below 1.0x out, frozen per writV
    CraftifyDB.collect.receipt, CraftifyDB.collect.favorCopper = nil, nil
    local row = { id = 999001, est = 30000, rep = 100 }
    check(ns.ReceiptRep() == nil and ns.RepValue() == 200 and ns.WritPricey(row) == false, "favor unknown -> receipt path hidden, REP_VALUE 200 c/rep, nothing pricey")
    local crate = ns.CrateIds()[1]
    CraftifyDB.collect.receipt, CraftifyDB.collect.favorCopper = { favor = 15, rep = 50 }, 1000
    CraftifyDB.scanned[crate] = { 500, time(), "check" }
    local rr = ns.ReceiptRep() -- (15 x 1000 + 500) / 50 = 310 c/rep
    CraftifyCharDB.writPricey = nil
    local p1 = ns.WritPricey({ id = 999001, est = 35000, rep = 100 }) -- 350 > 1.1 x 310 = 341
    local v = ns.Ver(); v.writ = v.writ + 1
    local p2 = ns.WritPricey({ id = 999001, est = 32000, rep = 100 }) -- 320: inside the band, stays pricey
    v.writ = v.writ + 1
    local p3 = ns.WritPricey({ id = 999001, est = 30000, rep = 100 }) -- 300 < 310: leaves
    check(rr == 310 and p1 and p2 and not p3, "receiptRep 310 c/rep; pricey enters at > 1.1x, holds inside the band, leaves below 1.0x")
    CraftifyDB.collect.receipt, CraftifyDB.collect.favorCopper, CraftifyCharDB.writPricey = nil, nil, nil
    -- tour keep: insert / remove / tick keep the relative order
    local o = ns.TourKeep({ "Tanaris", "Feralas", "Desolace" }, { "Tanaris", "Desolace", "Thousand Needles" }, "H")
    local rel = {}
    for _, z in ipairs(o) do if z ~= "Thousand Needles" then rel[#rel + 1] = z end end
    check(o[1] == "Tanaris" and table.concat(rel, ",") == "Tanaris,Desolace" and #o == 3, "tour insert/remove keeps the relative order (" .. table.concat(o, " > ") .. ")")
    -- hearth ready and bound to Orgrimmar -> the tour ends with the stone
    local saveHZ = ns.HearthZone
    ns.HearthZone = function() return "Orgrimmar" end
    local q = { trip = { zones = { "Tanaris", "Thousand Needles" }, back = "Thunder Bluff" }, to = 999 }
    ns.StageTour(q, 171, "Undercity", { faction = "H", skill = 1 })
    ns.HearthZone = saveHZ
    check(q.trip.hearth and q.trip.back == "Orgrimmar" and q.trip.sec > 0 and ns.TripCard(q.trip):find("hearth back", 1, true), "T6/T14: " .. ns.TripCard(q.trip))
end

-- 113. world positions turned into map percent in game (no zone-bounds table ships), collectors
-- (the game's recipe source text, own sell-through as sales a day, loot and fishing catches)
do
    -- the shipped data names no stand-in, and every W row is world yards marked with its continent
    for _, f in ipairs({ "Data_Trainers.lua", "Data_Recipes.lua", "Data_Farm.lua", "Data_FishPlaces.lua", "Data_Zones.lua", "Data_Drops.lua" }) do
        local h = assert(io.open("Craftify/" .. f, "r")); local body = h:read("*a"); h:close()
        check(not body:find("STAND-IN", 1, true) and not body:find("map_bounds", 1, true), "" .. f .. " ships no zone-bounds stand-in")
    end
    local worldRows, farmWorld = 0, 0
    for _, p in pairs(ns.NPC_PLACES) do if p.w ~= nil then worldRows = worldRows + 1 end end
    for _, list in pairs(ns.FARM_SPOTS) do for _, sp in ipairs(list) do if sp.w ~= nil then farmWorld = farmWorld + 1 end end end
    check(worldRows > 300 and farmWorld > 500, "" .. worldRows .. " vendor rows and " .. farmWorld .. " farm spots carry world yards (w = continent)")
    local mallory
    for _, t in ipairs(ns.TRAINERS[171] or {}) do if t[7] == 1215 then mallory = t end end
    check(not mallory or (mallory.w == nil and mallory[3] == "Elwynn Forest"), "a hand fix in map percent drops the world marker (Mallory)")
    -- the conversion: the client's answer wins, a failed pass keeps a good answer, no client -> zone middle, approx
    local saveNP, saveGM, saveCV, saveTR, saveFP = ns.NPC_PLACES, C_Map.GetMapPosFromWorldPos, CreateVector2D, ns.TRAINERS, ns.FISH_PLACES
    local saveDO = ns.DOORS; ns.TRAINERS, ns.FISH_PLACES, ns.DOORS = {}, {}, {} -- every PLACE_XY table: pairs order is random (flaky 1 in 3)
    CreateVector2D = function(x, y) return { x = x, y = y } end
    local row = { "Test Vendor", "Orgrimmar", 1630, -4373, "H", w = 1 }
    local asked
    ns.NPC_PLACES = { [990301] = row }
    C_Map.GetMapPosFromWorldPos = function(cont, v, ui) asked = { cont, v.x, v.y, ui }; return ui, { x = 0.4567, y = 0.123 } end
    ns.WorldPlaces()
    check(asked and asked[1] == 1 and asked[2] == 1630 and asked[3] == -4373 and asked[4] == ns.ZONE_MAP["Orgrimmar"] and row[3] == 45.7 and row[4] == 12.3 and row.wx == 1630 and not row.approx,
        "world (1630, -4373) on continent 1 -> Orgrimmar map 45.7, 12.3 via C_Map.GetMapPosFromWorldPos")
    C_Map.GetMapPosFromWorldPos = function() return nil end
    ns.WorldPlaces()
    check(row[3] == 45.7 and row[4] == 12.3, "a later pass without map data keeps the good spot")
    local row2 = { "Test Vendor 2", "Orgrimmar", 1600, -4400, "H", w = 1 }
    ns.NPC_PLACES = { [990302] = row2 }
    ns.WorldPlaces()
    check(row2[3] == 50 and row2[4] == 50 and row2.approx and row2.wx == 1600, "no map data -> the zone's middle, marked approx, world point kept for the next pass")
    C_Map.GetMapPosFromWorldPos = function(cont, v, ui) return ui, { x = 0.25, y = 0.75 } end
    ns.WorldPlaces()
    check(row2[3] == 25 and row2[4] == 75 and not row2.approx, "the next pass with map data fixes the approx spot")
    ns.NPC_PLACES, C_Map.GetMapPosFromWorldPos, CreateVector2D, ns.TRAINERS, ns.FISH_PLACES = saveNP, saveGM, saveCV, saveTR, saveFP; ns.DOORS = saveDO
    -- our own bounds dump for the generator (read-only C_Map calls)
    local saveCh, saveW = C_Map.GetMapChildrenInfo, C_Map.GetWorldPosFromMapPos
    C_Map.GetMapChildrenInfo = function(cont) return cont == 1414 and { { mapID = 1411, name = "Durotar" } } or {} end
    C_Map.GetWorldPosFromMapPos = function(m, v) return 1, { x = 1000 - v.x * 500, y = -3000 - v.y * 400 } end
    CreateVector2D = function(x, y) return { x = x, y = y } end
    ns.CollectMapBounds()
    check(not (CraftifyDB.collect and CraftifyDB.collect.mapBounds), "a player's saved data keeps no map bounds")
    CraftifyDB.devCollect = true; ns.CollectMapBounds(); CraftifyDB.devCollect = nil
    local b = CraftifyDB.collect.mapBounds and CraftifyDB.collect.mapBounds[1411]
    check(b and b[1] == "Durotar" and b[2] == 1 and b[3] == 1000 and b[6] == -3400, "own uiMap bounds dump (collect.mapBounds, developer switch)")
    C_Map.GetMapChildrenInfo, C_Map.GetWorldPosFromMapPos, CreateVector2D, CraftifyDB.collect.mapBounds = saveCh, saveW, saveCV, nil
    -- recipe source: the profession window stores the game's text for unlearned recipes, the Rare tab and RecipeWhere show it
    local unknown
    for sp, r in pairs(ns.RECIPES) do if r[8] == "?" and r[1] == 197 then unknown = sp; break end end
    local saveTS = C_TradeSkillUI
    C_TradeSkillUI = { GetAllRecipeIDs = function() return { unknown } end, GetRecipeInfo = function() return { name = "Test", learned = false } end,
                       GetBaseProfessionInfo = function() return { professionID = 197, skillLevel = 120 } end,
                       GetRecipeSourceText = function() return "|cFFFFD200Vendor: |rBlimo Gadgetspring|n|cFFFFD200Zone: |rAzshara" end }
    ns.CollectProfession()
    C_TradeSkillUI = saveTS
    local said = ns.CollectedSource(unknown)
    check(said == "Vendor: Blimo Gadgetspring · Zone: Azshara", "the game's recipe source text stored and cleaned: " .. tostring(said))
    local lines = ns.RecipeWhere(unknown)
    check(lines[1]:find("Blimo Gadgetspring", 1, true) ~= nil, "a '?' recipe says where the game says it comes from: " .. lines[1])
    CraftifyDB.collect.recipes[unknown].src = nil
    lines = ns.RecipeWhere(unknown)
    check(lines[1]:find("being clarified", 1, true) ~= nil, "without the text it still says 'being clarified'")
    -- sales a day: your own measured sell-through replaces UNKNOWN_SOLD, only when there are enough sales
    local saveST = ns.SellThrough
    ns.SellThrough = function(id) if id == 2589 then return { enough = true, perDay = 3.5 } end return { enough = false } end
    local measured = ns.plan.ctx.soldPerDay(2589)
    local other = ns.plan.ctx.soldPerDay(2592)
    ns.SellThrough = saveST
    check(measured == 3.5 and (other == ns.UNKNOWN_SOLD or other == 0), "own sell-through 3.5/day used where measured; elsewhere " .. tostring(other))
    -- loot and fishing: one count per kill (a reopened window is the same kill), drop rates for the Rare tab
    local saveL = { GetNumLootItems, GetLootSlotLink, GetLootSourceInfo, IsFishingLoot, C_Map.GetBestMapForUnit }
    CraftifyDB.collect.loot, CraftifyDB.collect.catch = nil, nil
    GetNumLootItems = function() return 2 end
    GetLootSlotLink = function(i) return i == 1 and "|cffffffff|Hitem:2589::::::::|h[Linen Cloth]|h|r" or "|cffffffff|Hitem:999999::::::::|h[Junk]|h|r" end
    GetLootSourceInfo = function() return "Creature-0-1-0-1-1234-0000ABCD", 2 end
    IsFishingLoot = function() return false end
    ns.CollectLoot(); ns.CollectLoot()
    GetLootSourceInfo = function() return "Creature-0-1-0-1-1234-0000ABCE", 1 end
    GetLootSlotLink = function() return "|cffffffff|Hitem:999999::::::::|h[Junk]|h|r" end
    ns.CollectLoot()
    local l = CraftifyDB.collect.loot[1234]
    check(l and l.n == 2 and l[2589] == 1 and l[999999] == nil, "loot counted once per kill, known items only: 2 kills, 1 Linen Cloth")
    ns.ApplyCollectedLoot()
    local fd = ns.FDROPS[2589] and ns.FDROPS[2589][1]
    check(fd and fd[1] == 1234 and fd[3] == 50 and fd[4] == 2, "own drop rate 50% of 2 loots for the Rare tab")
    IsFishingLoot = function() return true end
    C_Map.GetBestMapForUnit = function() return 1411 end
    GetNumLootItems = function() return 1 end
    GetLootSlotLink = function() return "|cffffffff|Hitem:6291::::::::|h[Raw Brilliant Smallfish]|h|r" end
    ns.CollectLoot()
    check(not CraftifyDB.collect.catch, "a player's fishing catches are not saved (nothing in game reads them)")
    CraftifyDB.devCollect = true; ns.CollectLoot(); CraftifyDB.devCollect = nil
    local z = CraftifyDB.collect.catch and CraftifyDB.collect.catch[1411]
    check(not ns.ITEMS[6291] or (z and z.n == 1 and z[6291] == 1), "a fishing catch counted per zone map (developer switch)")
    GetNumLootItems, GetLootSlotLink, GetLootSourceInfo, IsFishingLoot, C_Map.GetBestMapForUnit = saveL[1], saveL[2], saveL[3], saveL[4], saveL[5]
    CraftifyDB.collect.loot, CraftifyDB.collect.catch, ns.FDROPS = nil, nil, {}
end
-- 114. the target button (a player-clicked "/targetexact <name>", names learned in game, changed only
--      out of combat), the next-item button (recipe -> writ -> crate, type item, cooldown cleared on secrets, CLICK bindings),
--      the session block in the report, bag space with the product's partial stack, Sell greys (only at an open vendor, one
--      slot per click, never by itself). Harness rules: secure buttons on UIParent, no secure change in combat
do
    armForbidden()
    local calls0 = #forbiddenCalls
    local B = ns.QuestButtons
    local TB, IB, SB = B.target, B.item, B.sell
    local parented = false
    for _, c in ipairs(forbiddenCalls) do parented = parented or tostring(c):find("parented", 1, true) ~= nil end
    check(TB and IB and SB and not parented, "25/26/28: three secure buttons, all on UIParent (the harness records any other parent)")
    local h = assert(io.open("Craftify/Bindings.xml", "r")); local xml = h:read("*a"); h:close()
    check(xml:find('name="CLICK CraftifyTargetButton:LeftButton"', 1, true) and xml:find('name="CLICK CraftifyItemButton:LeftButton"', 1, true)
        and BINDING_HEADER_CRAFTIFY == "Craftify" and _G["BINDING_NAME_CLICK CraftifyTargetButton:LeftButton"] and _G["BINDING_NAME_CLICK CraftifyItemButton:LeftButton"],
        "25/26: Bindings.xml has a CLICK binding for each button, with its header and names")
    -- 25: English client: the data name; the button sits by the tracker and shows
    local saveLoc, saveG, saveN, saveSplit, saveSV, savePaused = GetLocale, UnitGUID, UnitName, strsplit, issecretvalue, CraftifyCharDB.pause
    strsplit = strsplit or function(sep, str) local out = {}; for part in (str .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do out[#out + 1] = part end; return unpack(out) end
    GetLocale, CraftifyCharDB.pause = nil, nil
    local t1, t2 = ns.TRAINERS[197][1], ns.TRAINERS[197][2]
    CraftifyTracker:Show()
    ns.mapTarget = { name = t1[1], map = 1, x = 0.5, y = 0.5 }
    ns.QuestButtonsApply()
    check(TB:GetAttribute("type") == "macro" and TB:GetAttribute("macrotext") == "/targetexact " .. t1[1] and TB:IsShown(), "25: English client: the target button is '/targetexact " .. t1[1] .. "', shown by the tracker")
    TB._scripts.OnEnter(TB); TB._scripts.OnLeave(TB)
    CraftifyTracker:Hide(); ns.QuestButtonsApply()
    check(not TB:IsShown() and TB:GetAttribute("macrotext") == "/targetexact " .. t1[1], "25: tracker off: the button hides, its key binding still targets")
    CraftifyTracker:Show()
    ns.SetPaused(true); ns.QuestButtonsApply()
    check(TB:GetAttribute("macrotext") == "" and not TB:IsShown(), "25: paused: no target")
    ns.SetPaused(false); ns.mapTarget = { name = t1[1], map = 1, x = 0.5, y = 0.5 }; ns.QuestButtonsApply()
    -- in combat nothing secure changes; the change waits for PLAYER_REGEN_ENABLED
    InCombatLockdown = function() return true end
    ns.mapTarget = { name = t2[1], map = 1, x = 0.4, y = 0.4 }
    ns.QuestButtonsDirty(); runTimers()
    fire("BAG_UPDATE_DELAYED"); fire("MERCHANT_SHOW"); fire("QUEST_ACCEPTED"); fire("NEW_RECIPE_LEARNED"); fire("MERCHANT_CLOSED"); runTimers()
    check(TB:GetAttribute("macrotext") == "/targetexact " .. t1[1] and #forbiddenCalls == calls0, "25/26/28: in combat no secure button changes (events, rebuilds, the next stop moved)")
    InCombatLockdown = function() return false end
    fire("PLAYER_REGEN_ENABLED"); runTimers()
    check(TB:GetAttribute("macrotext") == "/targetexact " .. t2[1], "25: the change waits for PLAYER_REGEN_ENABLED, then applies")
    -- a Russian client: no English guess; the name is learned from a mouse-over of an NPC our data knows
    GetLocale = function() return "ruRU" end
    CraftifyDB.npcNames = nil
    ns.mapTarget = { name = t1[1], map = 1, x = 0.5, y = 0.5 }; ns.QuestButtonsApply()
    check(TB:GetAttribute("macrotext") == "" and not TB:IsShown(), "25: Russian client, name not seen yet: no macro, no button (never the English name)")
    UnitGUID = function() return "Player-1-0000ABCD" end; UnitName = function() return "Игрок" end
    fire("UPDATE_MOUSEOVER_UNIT")
    UnitGUID = function() return "Creature-0-1-0-1-999998-0000ABCD" end; UnitName = function() return "Чужой" end
    fire("PLAYER_TARGET_CHANGED")
    check(CraftifyDB.npcNames == nil or next(CraftifyDB.npcNames.ruRU or {}) == nil, "25: players and NPCs our data doesn't know are never stored")
    local SEC = {}
    issecretvalue = function(v) return v == SEC end
    UnitGUID = function() return "Creature-0-1-0-1-" .. t1[7] .. "-0000ABCD" end; UnitName = function() return SEC end
    fire("UPDATE_MOUSEOVER_UNIT")
    check(CraftifyDB.npcNames == nil or (CraftifyDB.npcNames.ruRU or {})[t1[7]] == nil, "25: a secret name is never stored or compared")
    issecretvalue = saveSV
    UnitName = function() return "Тестовый Тренер" end
    fire("UPDATE_MOUSEOVER_UNIT"); runTimers()
    check(CraftifyDB.npcNames.ruRU[t1[7]] == "Тестовый Тренер" and TB:GetAttribute("macrotext") == "/targetexact Тестовый Тренер" and TB:IsShown(),
        "25: learned on mouse-over (by creature id), the button rebuilt: /targetexact Тестовый Тренер")
    check(ns.NpcLocalName("Bad\n/run x") == nil and ns.NpcLocalName("Gornek's Helper") == "Gornek's Helper", "25: a name with a line break never reaches a macro; a client-collected name passes as is")
    GetLocale, UnitGUID, UnitName = saveLoc, saveG, saveN
    -- 26: the next useful item, first match wins: route recipe in the bags -> writ -> sealed writ -> crate
    local ri = ns.RecipeItems(197)[1]
    local savePlan, saveSkill, saveLine, saveKnown = ns.plan, ns.state.skill, ns.state.line, CraftifyCharDB.known
    local saveBags, saveQL, saveUse = {}, C_QuestLog, C_Item.IsUsableItem
    local writIds = {}
    for _, w in pairs(ns.WRITS) do writIds[#writIds + 1] = w[1] end
    table.sort(writIds)
    for _, id in ipairs(writIds) do saveBags[id] = bags[id]; bags[id] = nil end
    for id in pairs(ns.SEALED_IDS) do saveBags[id] = bags[id]; bags[id] = nil end
    ns.plan = { line = 197, steps = { { spell = ri[1], from = 1, to = 2 } }, shopping = {} }
    ns.state.line, ns.state.skill, CraftifyCharDB.known = 197, 300, {}
    bags[ri[2]] = 1
    local w1, w2 = writIds[1], writIds[2]
    bags[w1], bags[w2] = 1, 1
    local id, kind = ns.NextItem()
    check(id == ri[2] and kind == "learn", "26: a route recipe in the bags you can learn now comes first (" .. tostring(id) .. ")")
    ns.state.skill = 0
    check(select(2, ns.NextItem()) == "writ", "26: a recipe above your skill waits; the writ is next")
    ns.state.skill, CraftifyCharDB.known = 300, { [ri[1]] = true }
    id, kind = ns.NextItem()
    check(id == w1 and kind == "writ", "26: recipe known -> the writ with the lowest id (fixed order, never pairs()): " .. tostring(id))
    local wr = ns.WRITS[-w1] or select(2, next(ns.WRITS))
    for _, w in pairs(ns.WRITS) do if w[1] == w1 then wr = w end end
    local saveQuest = wr.quest
    wr.quest = 990114
    C_QuestLog = setmetatable({ IsOnQuest = function(q) return q == 990114 end }, { __index = saveQL })
    check(ns.NextItem() == w2, "26: a writ whose order is already in the quest log is skipped")
    bags[w1], bags[w2] = nil, nil
    bags[262888] = 1
    check(select(2, ns.NextItem()) == "sealed", "26: then a sealed writ to open")
    bags[262888] = nil
    local crate = ns.CrateIds()[1]
    local bundle = ns.CrateBundles(crate)[1]
    bags[crate], bags[bundle.id] = 1, bundle.n
    id, kind = ns.NextItem()
    check(id == crate and kind == "crate", "26: then a crate whose bundle is in the bags (" .. tostring(bundle.n) .. " x " .. tostring(bundle.id) .. ")")
    C_Item.IsUsableItem = function() return false end
    check(ns.NextItem() == nil, "26: a crate the game calls not usable gets no button")
    C_Item.IsUsableItem = saveUse
    bags[crate], bags[bundle.id], bags[ri[2]] = nil, nil, nil
    wr.quest, C_QuestLog = saveQuest, saveQL
    ns.plan, ns.state.skill, ns.state.line, CraftifyCharDB.known = savePlan, saveSkill, saveLine, saveKnown
    -- the button: type item, item:<id>, beside the tracker; hidden at a vendor (a click there would sell it)
    bags[w1] = 1
    ns.QuestButtonsApply()
    check(IB:GetAttribute("type") == "item" and IB:GetAttribute("item") == "item:" .. w1 and IB:IsShown(), "26: the item button = type item, item:" .. w1)
    IB._scripts.OnEnter(IB); IB._scripts.OnLeave(IB)
    fire("MERCHANT_SHOW")
    check(IB:GetAttribute("item") == nil and not IB:IsShown(), "26: a vendor window opens: the item comes off at once, not a frame later (a key press would sell it)")
    runTimers()
    check(IB:GetAttribute("item") == nil and not IB:IsShown(), "26: a vendor window open: no item on the button (a click would sell it)")
    fire("MERCHANT_CLOSED"); fire("BANKFRAME_OPENED"); runTimers()
    check(IB:GetAttribute("item") == nil, "26: same at the bank")
    fire("BANKFRAME_CLOSED"); runTimers()
    check(IB:GetAttribute("item") == "item:" .. w1, "26: windows closed: the item is back")
    -- the cooldown swirl: set from the item's cooldown, cleared when the numbers are secret
    local cdSet, cdClear = 0, 0
    IB.cd.SetCooldown = function() cdSet = cdSet + 1 end; IB.cd.Clear = function() cdClear = cdClear + 1 end
    local saveCD = C_Container.GetItemCooldown
    C_Container.GetItemCooldown = function() return 1000, 30, 1 end
    fire("BAG_UPDATE_COOLDOWN")
    check(cdSet >= 1, "26: the item's cooldown shows as a swirl") -- (the fake fire() calls a frame once per event it registered)
    issecretvalue = function(v) return v == SEC end
    C_Container.GetItemCooldown = function() return SEC, SEC, 1 end
    local set0 = cdSet
    fire("SPELL_UPDATE_COOLDOWN")
    check(cdSet == set0 and cdClear >= 1, "26: secret cooldown numbers clear the swirl (never compared)")
    issecretvalue, C_Container.GetItemCooldown = saveSV, saveCD
    -- a fight: the item comes off at the last moment secure buttons may change (a vendor opened in combat could not take it
    -- off any more), stays off through the fight, comes back after it
    fire("PLAYER_REGEN_DISABLED")
    check(IB:GetAttribute("item") == nil and not IB:IsShown(), "26: a fight starts: the item comes off and the button hides")
    InCombatLockdown = function() return true end
    fire("MERCHANT_SHOW"); fire("BAG_UPDATE_DELAYED"); fire("MERCHANT_CLOSED"); runTimers()
    check(IB:GetAttribute("item") == nil and #forbiddenCalls == calls0, "26: in combat (a vendor opened and closed) the item stays off, no secure change")
    InCombatLockdown = function() return false end
    fire("PLAYER_REGEN_ENABLED"); runTimers()
    check(IB:GetAttribute("item") == "item:" .. w1 and IB:IsShown(), "26: the fight ends: the item is back")
    bags[w1] = nil
    for i, v in pairs(saveBags) do bags[i] = v end
    -- 28: Sell greys, only while a vendor is open, one grey slot per click, re-checked by PreClick, never by itself
    local saveC = { C_Container.GetContainerNumSlots, C_Container.GetContainerItemInfo, C_Item.GetItemInfo, MerchantFrame }
    local slots = { [1] = { itemID = 2934, quality = 0, stackCount = 6 }, [2] = { itemID = 3300, quality = 0, stackCount = 3 }, [3] = { itemID = 2589, quality = 1, stackCount = 5 },
                    [4] = { itemID = 3301, quality = 0, hasNoValue = true } }
    C_Container.GetContainerNumSlots = function(b) return b == 0 and 4 or 0 end
    C_Container.GetContainerItemInfo = function(b, s) return b == 0 and slots[s] or nil end
    C_Item.GetItemInfo = function(i) if i == 3300 then return "Broken Fang", nil, 0, 1, 1, "Junk", "Junk", 20, "", 0, 7 end end
    local list, n, worth = ns.Greys()
    check(n == 1 and list[1][1] == 0 and list[1][2] == 2 and worth == 21,
        "28: greys = Poor quality with a vendor price (3 x 7c), not the no-value one, not white cloth, not a grey crafting material (slot 1: leather scraps)")
    check(ns.QuestText({ kind = "space", crafts = 10, need = 3, got = 1, greys = 1, greyWorth = 21 }):find("1 grey items", 1, true) ~= nil, "28: the bag-space row names the greys to sell")
    MerchantFrame = frame()
    fire("MERCHANT_CLOSED"); runTimers()
    check(not SB:IsShown() and SB:GetAttribute("macrotext") == "", "28: no vendor open: no Sell greys button")
    MerchantFrame:Show(); fire("MERCHANT_SHOW"); runTimers()
    check(SB:IsShown() and SB:GetAttribute("type") == "macro" and SB:GetAttribute("macrotext") == "/use 0 2" and SB._text:find("(1)", 1, true) and #forbiddenCalls == calls0,
        "28: at a vendor: 'Sell greys (1)' = /use 0 2 on your click; nothing sold by itself")
    SB._scripts.OnEnter(SB); SB._scripts.OnLeave(SB)
    slots[2] = nil; slots[4] = { itemID = 3300, quality = 0, stackCount = 1 }
    SB._scripts.PreClick(SB)
    check(SB:GetAttribute("macrotext") == "/use 0 4", "28: the click re-checks the slot first: the next grey (slot 4), never what moved into slot 2")
    slots[4] = nil; SB._scripts.PreClick(SB)
    check(SB:GetAttribute("macrotext") == "" and not SB:IsShown(), "28: no greys left: the click does nothing, the button goes")
    slots[2] = { itemID = 3300, quality = 0, stackCount = 3 }; fire("BAG_UPDATE_DELAYED"); runTimers()
    fire("PLAYER_REGEN_DISABLED")
    check(SB:GetAttribute("macrotext") == "" and not SB:IsShown(), "28: a fight starts: the sale stops at the last moment secure buttons may change")
    fire("MERCHANT_CLOSED"); runTimers()
    check(not SB:IsShown(), "28: vendor closed: no button")
    C_Container.GetContainerNumSlots, C_Container.GetContainerItemInfo, C_Item.GetItemInfo, MerchantFrame = saveC[1], saveC[2], saveC[3], saveC[4]
    -- 28: bag space counts the product's partial stack (5 more fit on 15 of 20) before Create All
    local sp
    for s, r in pairs(ns.RECIPES) do if r[2] and r[2] > 0 and (r[3] or 1) == 1 and r[1] == 197 then sp = s; break end end
    local prod = ns.RECIPES[sp][2]
    local saveFree, saveGI = C_Container.GetContainerNumFreeSlots, C_Item.GetItemInfo
    C_Container.GetContainerNumFreeSlots = function() return 0, 0 end
    C_Item.GetItemInfo = function(i) if i == prod then return "P", nil, 1, 1, 1, "", "", 20, "", 0, 1 end end
    bags[prod] = 15
    check(ns.SpaceFor({ spell = sp, crafts = 5 }) == nil, "28: 5 crafts fit on the partial stack (15 of 20): no warning with 0 free slots")
    bags[prod] = nil
    local need, free = ns.SpaceFor({ spell = sp, crafts = 5 })
    check(need == 1 and free == 0, "28: without that stack 5 crafts need 1 slot")
    C_Container.GetContainerNumFreeSlots, C_Item.GetItemInfo = saveFree, saveGI
    -- 27: the session block: crafts, points and money since the login snapshot; rates from 3 points on
    local saveJ = CraftifyCharDB.journey[197]
    CraftifyCharDB.journey[197] = { from = 100, t = time(), ah = 500, vendor = 0, trainer = 0 } -- (earlier sections finished Tailoring's journey)
    ns.SessionStart()
    local s0 = ns.SessionOf(197)
    check(s0 and s0.n == 0 and s0.ups == 0 and s0.net == 0, "27: a fresh session starts at zero")
    for i = 1, 2 do ns.Log({ k = "craft", line = 197, spell = sp, before = 100 + i, after = 101 + i }) end
    local _, sold0 = ns.LedgerOf(CraftifyCharDB.journey[197])
    ns.JourneySpend(197, "ah", 3000, 2589, 10)
    local _, sold1 = ns.LedgerOf(CraftifyCharDB.journey[197]) -- (the ledger also books sales it finds in the bags then)
    local s1 = ns.SessionOf(197)
    check(s1.n == 2 and s1.ups == 2 and s1.net == 3000 - (sold1 - sold0), "27: 2 crafts, 2 points, 30s spent this session minus its sales (the 5s before it not counted)")
    local function reportHas(text) for _, f in ipairs(FITS) do if f._text == text and f._shown ~= false then return true end end end
    ns.ReportShow()
    check(reportHas("This session") and reportHas("— (from 3 points)"), "27: the report shows 'This session'; rates wait for 3 points")
    ns.Log({ k = "craft", line = 197, spell = sp, before = 103, after = 104 })
    ns.ReportRender()
    local s3 = ns.SessionOf(197)
    local per = s3.net >= 0 and ns.Money(math.floor(s3.net / 3 + 0.5), true) or ("+" .. ns.Money(math.floor(-s3.net / 3 + 0.5), true))
    check(s3.ups == 3 and reportHas("1.0") and reportHas(per), "27: 3 points: 1.0 crafts per point, " .. per .. " per point")
    CraftifyReport:Hide()
    CraftifyCharDB.journey[197] = saveJ
    GetLocale, UnitGUID, UnitName, strsplit, issecretvalue, CraftifyCharDB.pause = saveLoc, saveG, saveN, saveSplit, saveSV, savePaused
    check(#forbiddenCalls == calls0, "no protected action and no secure change in combat in this whole section (" .. table.concat(forbiddenCalls, ", ") .. ")")
end
-- 115. (a) the quest never lists to sell what the route or this stage still buys (Light Leather, a starting
--      recipe's product bought for Fine Leather Belts, was listed to sell right after the purchase: 45 buy/sell rounds in LW);
--      (b) DP_PICK = 2: both pickers, the DP only when its own weight is DP_EDGE lower and no stock step, deterministic
do
    for k in pairs(bags) do bags[k] = nil end
    GetProfessionInfo = function() return "Leatherworking", 0, 101, 150, 0, 0, 165 end
    local saveKnown = CraftifyCharDB.known
    CraftifyCharDB.known = { [2881] = true, [2149] = true, [2152] = true, [3753] = true, [3763] = true, [3766] = true, [3817] = true }
    CraftifyCharDB.route = {}; ns.plan = nil; ns.Select(165); ns.SetTarget(125)
    bags[2318], bags[4246], bags[2320] = 28, 2, 6 -- Light Leather bought for the belts, two belts, thread
    ns.Recalc(); ns.questCache = nil
    local q = ns.BuildQuest()
    local wanted = {}
    for _, it in ipairs(ns.plan.shopping) do wanted[it.id] = true end
    for _, o in ipairs(q.objectives) do if o.kind == "ah" or o.kind == "vendor" then wanted[o.id] = true end end
    local bad = {}
    for _, o in ipairs(q.objectives) do
        if o.kind == "sell" and not o.keep and not o.surplus and wanted[o.id] then bad[#bad + 1] = tostring(o.id) end
    end
    check(wanted[2318] and #bad == 0, "Light Leather on the route's list is never listed to sell (sell rows of wanted items: " .. table.concat(bad, ",") .. ")")
    CraftifyCharDB.known = saveKnown
    for k in pairs(bags) do bags[k] = nil end
    -- (b) best of two
    local function sigOf(steps) local t = {}; for _, s in ipairs(steps) do t[#t + 1] = s.spell .. "@" .. s.from .. "-" .. s.to end; return table.concat(t, " ") end
    local save = ns.DP_PICK
    check(save == 2, "the shipped picker is DP_PICK = 2 (both pickers)")
    for _, line in ipairs({ 333, 171, 164, 185, 129 }) do
        local ctx = ns.Ctx(true)
        ns.DP_PICK = 0; local sw, tw = ns.LevelPlan(line, 1, 300, ctx)
        ns.DP_PICK = 1; local sd, td = ns.LevelPlan(line, 1, 300, ctx)
        ns.DP_PICK = 2; local sb, tb = ns.LevelPlan(line, 1, 300, ctx); local sb2 = ns.LevelPlan(line, 1, 300, ctx)
        ns.DP_PICK = save
        local dp = not (tw.own or tw.finish or td.own or td.finish) and td.weight < tw.weight * (1 - ns.DP_EDGE)
        check(sigOf(sb) == sigOf(sb2) and sigOf(sb) == sigOf(dp and sd or sw) and (tb.picker == "dp") == dp,
            "line " .. line .. " picks the " .. (dp and "DP" or "walk") .. " plan (weights walk " .. math.floor(tw.weight) .. ", DP " .. math.floor(td.weight) .. "), same plan twice")
    end
end
-- 116. the corner grip: drag = zoom 70-150 % with the top-left corner kept, right-click = 100 %, never in combat
do
    local f = CreateFrame("Frame", nil, UIParent)
    f.SetScale = function(self, s) self._scale = s end
    f.GetEffectiveScale = function(self) return self._scale or 1 end
    f.GetLeft = function() return 100 end; f.GetTop = function() return 500 end
    f.GetWidth = function() return 200 end; f.GetHeight = function() return 100 end
    f.GetParent = function() return UIParent end
    local at; f.SetPoint = function(_, a, rel, b, x, y) at = { a, b, x, y } end
    local saved = 0; f:SetScript("OnDragStop", function() saved = saved + 1 end)
    local saveUS, saveCur, saveCombat = UIParent.GetEffectiveScale, GetCursorPosition, InCombatLockdown
    UIParent.GetEffectiveScale = function() return 1 end
    InCombatLockdown = function() return false end
    CraftifyDB.scale = nil
    local g = ns.AddScaleGrip(f, "test116", 0)
    check(ns.UserScale("test116") == 1 and f._scale == 1, "116: a new window starts at 100%")
    GetCursorPosition = function() return 100 + 200 * 1.2, 500 - 100 * 1.2 end
    g:GetScript("OnMouseDown")(g, "LeftButton"); g:GetScript("OnUpdate")(g)
    check(math.abs(CraftifyDB.scale.test116 - 1.2) < 1e-6 and math.abs(f._scale - 1.2) < 1e-6, "116: the corner dragged to 120%: zoom 1.2 saved -> " .. tostring(f._scale))
    check(at and at[1] == "TOPLEFT" and at[2] == "BOTTOMLEFT" and math.abs(at[3] * 1.2 - 100) < 1e-6 and math.abs(at[4] * 1.2 - 500) < 1e-6, "116: the top-left corner stays where it was on screen")
    GetCursorPosition = function() return 5000, -5000 end; g:GetScript("OnUpdate")(g)
    check(CraftifyDB.scale.test116 == 1.5, "116: never above 150%")
    g:GetScript("OnMouseUp")(g)
    check(saved == 1 and g:GetScript("OnUpdate") == nil, "116: letting go saves the window's place once and stops following the mouse")
    f.baseScale = 0.8; g:GetScript("OnClick")(g)
    check(CraftifyDB.scale.test116 == nil and math.abs(f._scale - 0.8) < 1e-6 and saved == 2, "116: right-click = back to 100% (on top of the docked panel's own fit)")
    InCombatLockdown = function() return true end
    GetCursorPosition = function() return 100 + 200 * 1.4, 500 - 100 * 1.4 end
    g:GetScript("OnMouseDown")(g, "LeftButton")
    check(not g:GetScript("OnUpdate") and CraftifyDB.scale.test116 == nil, "116: no zoom in combat (the quest buttons beside the tracker cannot move then)")
    InCombatLockdown = function() return false end
    CraftifyDB.scale = { test116 = 1.3 }
    ns.ResetScales()
    check(CraftifyDB.scale.test116 == nil, "116: Settings' Reset window puts every window back to 100%")
    CraftifyDB.scale = nil
    UIParent.GetEffectiveScale, GetCursorPosition, InCombatLockdown = saveUS, saveCur, saveCombat
end
do -- make-or-buy hint for in-between items (Rough Stone -> Rough Sharpening Stone), Fast buys the ready one
    local prices = { [2862] = 50, [2835] = 10 }
    local ctx = { buy = function(id) return prices[id], "ah" end }
    local b, m, sp = ns.MakeOrBuy(2862, ctx)
    check(b == 50 and m == 10 and sp == 2660, "make-or-buy: ready 50c, made 10c, by 2660: " .. tostring(b) .. " " .. tostring(m))
    ctx.known = {}
    check(ns.MakeOrBuy(2862, ctx) == nil or ns.RECIPES[2660][8] == "s", "make-or-buy: an unknown non-starter recipe gives no hint")
    ctx.known = nil
    local savePlan, saveMode = ns.plan, CraftifyDB.routeMode
    ns.plan = { ctx = ctx, steps = {} }
    local txt = ns.ChainText(2835, 2660, 1000)
    check(txt ~= nil and txt:find("1000", 1, true) ~= nil and txt:find("~", 1, true) ~= nil, "chain text: 1000 stones -> 1000 sharpening stones, with the saving: " .. tostring(txt))
    ns.plan.steps = { { spell = 2660 } }
    check(ns.ChainText(2835, 2660, 1000) == nil, "chain text: none when the recipe is a route step itself")
    ns.plan = savePlan
    -- Fast values the in-between craft's time: a ready stone 15c dearer is bought in Fast, made in Budget
    prices[2862] = 25
    local r = { 164, 1, 1, 1, 1, 1, 1, "s", 0, { 2862, 1 } }
    ns.ApplyRouteMode("fast"); local _, pf = ns.RecipeCost(r, ctx)
    ns.ApplyRouteMode("budget"); local _, pb = ns.RecipeCost(r, ctx)
    ns.ApplyRouteMode(saveMode or "balanced")
    check(pf[1].source == "ah" and pb[1].source == "craft", "Fast buys the ready stone, Budget makes it: " .. tostring(pf[1].source) .. " / " .. tostring(pb[1].source))
end
do -- /craftify fit: walks every tab and window without an error and restores the tab (the game's IsTruncated does the measuring)
    local P = ns.Panel; local tab = P.tab; ns.lastError = nil
    local ok, n = pcall(ns.FitCheck)
    check(ok and type(n) == "number" and P.tab == tab, "/craftify fit runs over every tab and restores it: " .. tostring(n))
end
do -- the walkthrough: one profession you pick, live steps that tick from the game, the button to press glows
    local G, P, card = ns.Guide, ns.Panel, CraftifyGuide
    local sGP, sGPI, sKnown, sAHF, sGIC, sPrint = GetProfessions, GetProfessionInfo, CraftifyCharDB.known, AuctionHouseFrame, GetItemCount, print
    local said = {}; print = function(s) said[#said + 1] = tostring(s) end
    if G.active then G.Finish(true) end
    local alch; for id, r in pairs(ns.RECIPES) do if r[1] == 171 then alch = id; break end end
    GetProfessions = function() return 1, 2 end
    GetProfessionInfo = function(i) if i == 1 then return "Alchemy", 1, 1, 75, 0, 0, 171 end; return "Mining", 2, 55, 75, 0, 0, 186 end
    CraftifyCharDB.known = {}; CraftifyDB.practice = nil
    AuctionHouseFrame = frame(); AuctionHouseFrame:Hide()
    P:Hide(); ns.lastError = nil
    SlashCmdList.CRAFTIFY("practice")
    check(G.active and G.pages == G.PRACTICE and G.i == 1 and card:IsShown() and card.picks[1]:IsShown() and not card.picks[2]:IsShown() and not card.next:IsShown()
        and card.picks[1]:GetText():find("Alchemy", 1, true), "/craftify practice: the pick page, one button per crafting profession (Mining gathers)")
    card.picks[1]._scripts.OnClick(card.picks[1])
    check(G.i == 2 and G.line == 171 and card.next:GetText() == "Skip step" and card.label:GetText():find("Alchemy", 1, true), "Alchemy picked: step 2 (open its window), Skip step instead of Next")
    G.Poll()
    check(G.i == 2, "nothing read yet: the step waits")
    CraftifyCharDB.known = { [alch] = true }; G.Poll()
    check(G.i == 3, "its recipes read: the step ticks by itself")
    ns.ShowAlone(); P.overview, P.picked, P.tab = false, true, "route"; P.Render(); G.Poll()
    check(G.i == 3 and G.target == P.tabs[1] and G.glow:IsShown(), "panel open on another tab: the Quest tab glows")
    P.tab = "quest"; P.Render(); G.Poll()
    check(G.i == 4 and card.next:GetText() == "Next", "on the Quest tab: ticked; the next-step card is a read-and-Next page")
    card.next._scripts.OnClick(card.next)
    check(G.i == 5 and G.target == nil, "go to the auction: no glow away from it")
    AuctionHouseFrame:Show(); G.Poll()
    check(G.i == 6, "at the auction: ticked")
    P.tab = "route"; P.Render(); G.Poll()
    check(G.target == P.tabs[3], "check prices: the Shopping tab glows first")
    P.tab = "shop"; P.Render(); G.Poll()
    check(G.target == P.check and G.glow:IsShown(), "on Shopping: Check prices glows")
    ns.CheckPrices(); runTimers(); if ns.scan then ns.scan.running = false end; G.Poll()
    check(G.i >= 7, "prices checked: ticked (page " .. G.i .. ")")
    -- a step that doesn't apply passes by itself: no writ cards on screen skips Find and Craft myself
    while G.i < 11 do card.next._scripts.OnClick(card.next) end
    P.tab = "writs"; for _, f in ipairs(P.pools.writ or {}) do f:Hide() end
    check(G.i == 11 and G.PRACTICE[11].title == "Check today's orders", "page 11: check today's orders")
    card.next._scripts.OnClick(card.next)
    check(G.i == #G.PRACTICE and card.next:GetText() == "Done" and not card.skip:IsShown(), "no writs on screen: Find and Craft myself pass, the last page says Done")
    -- Esc (closing the auction) keeps it; Stop ends it with one line; the tour's last page leads into it
    card:Hide(); runTimers()
    check(G.active and card:IsShown(), "Esc: the walkthrough stays on screen (Stop ends it)")
    card.back._scripts.OnClick(card.back); card.skip._scripts.OnClick(card.skip)
    check(not G.active and not card:IsShown() and CraftifyDB.practice == nil and G.pages == G.PAGES and said[#said]:find("/craftify practice", 1, true), "Stop: closed, one chat line how to start it again")
    SlashCmdList.CRAFTIFY("tour"); G.i = #G.PAGES; G.Show()
    check(card.skip:GetText() == "Walk me through", "the tour's last page offers the walkthrough")
    card.skip._scripts.OnClick(card.skip)
    check(G.active and G.pages == G.PRACTICE and G.i == 1 and CraftifyDB.onboarded == true, "Walk me through: the tour counts as done, the walkthrough starts on the pick page")
    local bad = {}
    for _, lang in ipairs({ "ru", "ua", "de", "fr", "es", "pt", "en" }) do
        ns.SetLang(lang)
        for i = 1, #G.PRACTICE do
            G.i, G.line = i, 171; ns.lastError = nil; G.Render()
            local function w(b, min) return b:IsShown() and math.max(min, b.text:GetStringWidth() + 24) or 0 end -- the width Render gives it (the stub has no SetWidth)
            local row = w(card.skip, 90) + w(card.back, 90) + w(card.next, 104) + 16
            if ns.lastError or row > 380 - 28 then bad[#bad + 1] = lang .. i .. ":" .. row end
        end
    end
    check(#bad == 0, "every walkthrough page renders in 7 languages, its buttons fit the card (bad: " .. table.concat(bad, ",") .. ")")
    G.Finish(true)
    GetProfessions, GetProfessionInfo, CraftifyCharDB.known, AuctionHouseFrame, GetItemCount, print = sGP, sGPI, sKnown, sAHF, sGIC, sPrint
    check(ns.lastError == nil, "walkthrough: no errors " .. tostring(ns.lastError))
end
do -- price chart: your daily lows + Auctionator's own history, one bar a day in the tooltip
    local id, today = 2449, math.floor(time() / 86400)
    local sA, sPD = Auctionator, CraftifyDB.priceDay
    CraftifyDB.priceDay = {}
    ns.PriceDayNote(id, 120, time()); ns.PriceDayNote(id, 100, time()); ns.PriceDayNote(id, 140, time())
    check(CraftifyDB.priceDay[id][today] == 100, "a day keeps its lowest price")
    ns.PriceDayNote(id, 80, time() - 2 * 86400)
    Auctionator = { API = { v1 = { GetAuctionAgeByItemID = function() return 1 end } },
                    Database = { GetPriceHistory = function(_, key) assert(key == tostring(id)); return { { rawDay = "500", minSeen = 90 }, { rawDay = "495", minSeen = 60 }, { rawDay = "460", minSeen = 10 } } end } }
    local s = ns.PriceSeries(id, 30)
    local by = {}; for _, e in ipairs(s) do by[today - e[1]] = e[2] end
    check(#s == 4 and by[0] == 100 and by[1] == 90 and by[2] == 80 and by[6] == 60 and by[41] == nil, "series: own days and Auctionator's (placed by its age), 30 days only, oldest first")
    local bars = ns.PriceChart(s)
    local _, nBars = bars:gsub(":3:0:", "")
    local _, nGreen = bars:gsub(":90:210:90|t", "")
    check(nBars == 4 and nGreen == 3 and bars:find(":150:150:150|t", 1, true), "one bar a day: the first grey, then green for each rise")
    local down = ns.PriceChart({ { 1, 100 }, { 2, 70 } })
    check(down:find(":230:80:70|t", 1, true), "a fall is red")
    local lines = {}
    local tt = { AddLine = function(_, l) lines[#lines + 1] = l end }
    ns.PriceTip(tt, id)
    check(lines[1] and lines[1]:find("Craftify price, 7 days", 1, true) and lines[2]:find("+67%", 1, true), "tooltip: now/low/high over the days we have, and 7 days: +67% (60 -> 100): " .. tostring(lines[1]) .. " | " .. tostring(lines[2]))
    lines = {}; Auctionator = nil; CraftifyDB.priceDay = { [id] = { [today] = 5 } }; ns.PriceTip(tt, id)
    check(#lines == 0, "under 3 days: no chart")
    CraftifyDB.priceDay = { [id] = { [today - 40] = 5, [today] = 6 } }
    CraftifyDB.lastPrune = nil
    Auctionator, CraftifyDB.priceDay = sA, sPD or {}
end
do -- button collectors: with LibDataBroker / LibDBIcon loaded by another add-on, Craftify registers there (one button)
    local sLS, sObj, sDbi, sBtn, sIcon = LibStub, ns.ldbObj, ns.dbi, ns.MinimapButton, CraftifyDB.ldbIcon
    local made, reg, shown = nil, nil, nil
    local fakeBtn = frame()
    local libs = {
        ["LibDataBroker-1.1"] = { NewDataObject = function(_, name, o) made = { name = name, o = o }; return o end },
        ["LibDBIcon-1.0"] = { Register = function(_, name, o, db) reg = { name = name, o = o, db = db } end, GetMinimapButton = function() return fakeBtn end,
                              Show = function() shown = true end, Hide = function() shown = false end },
    }
    LibStub = setmetatable({}, { __call = function(_, name) return libs[name] end })
    ns.ldbObj, ns.dbi = nil, nil
    ns.MinimapBrokers(); CraftifyDB.minimap = nil; ns.MinimapRefresh()
    check(made and made.name == "Craftify" and made.o.type == "launcher" and made.o.icon and reg and reg.db == CraftifyDB.ldbIcon, "a broker launcher and a LibDBIcon button named Craftify")
    check(shown == true and not sBtn:IsShown() and ns.MinimapButton == fakeBtn, "LibDBIcon's button replaces ours: one button, the tour lights it")
    CraftifyDB.minimap = false; ns.MinimapRefresh()
    check(shown == false and CraftifyDB.ldbIcon.hide == true, "Settings' Minimap button off hides the LibDBIcon one too")
    local lines = {}; made.o.OnTooltipShow({ AddLine = function(_, l) lines[#lines + 1] = l end })
    check(lines[1] == "Craftify", "the broker tooltip")
    LibStub, ns.ldbObj, ns.dbi, ns.MinimapButton, CraftifyDB.ldbIcon, CraftifyDB.minimap = sLS, sObj, sDbi, sBtn, sIcon, nil
    ns.MinimapRefresh()
    check(sBtn:IsShown(), "no libraries: our own button, as before")
end
do -- a blank tab label comes back on the next render, and what we saw is kept once
    local P = ns.Panel
    CraftifyDB.tabBlank = nil
    if not P:IsShown() then ns.ShowAlone(true) end
    P.tabs[5].text._text = ""
    P.Render()
    check(P.tabs[5].text:GetText() ~= "" and CraftifyDB.tabBlank and CraftifyDB.tabBlank.tab == "rep", "blank Reputation label restored, its state saved")
    CraftifyDB.tabBlank = nil
end
do -- dungeon doors: drops inside a dungeon pin its entrance, hover lists its mobs; quest givers inside get the door
    local zg
    for item, rows in pairs(ns.DROPS) do for _, d in ipairs(rows) do if d[3] == "Zul'Gurub" then zg = rows end end end
    check(ns.DOORS["Zul'Gurub"] and ns.DOORS["Zul'Gurub"][1] == "Stranglethorn Vale", "ZG door in Stranglethorn")
    check(ns.DOORS["Blackfathom Deeps"][1] == "Ashenvale" and ns.DOORS["Scarlet Monastery"][1] == "Tirisfal Glades", "door zones: BFD Ashenvale, SM Tirisfal")
    local n, door, who = ns.DropDoor(zg)
    check(zg == nil or (n == "Zul'Gurub" and door and who:find("%%")), "a ZG drop pins its door with mobs and chances")
    local _, _, who2 = ns.DropDoor({ { 1, "Boss A", "Deadmines", 1, 1, "boss", 1200 }, { 2, "Mob B", "Deadmines", 1, 1, "", 5 }, { 3, "Out", "Westfall", 1, 1, "", 50 } })
    check(who2 == "Boss A: 12%\nMob B: 0.05%", "door list: only that dungeon's mobs, chance each")
    check(ns.DropDoor({ { 3, "Out", "Westfall", 1, 1, "", 50 } }) == nil, "outdoor drop: no door")
    check(ns.NPC_PLACES[15042] and ns.NPC_PLACES[15042].door == "Zul'Gurub", "Zanza pinned at ZG's door")
    local q = 0
    for _, list in pairs(ns.REP_QUESTS) do for _, r in ipairs(list) do if r[1] == 9208 then q = r[7] end end end
    check(q == 15042, "Savage Guard quest has its giver now")
end
do -- a local moved into a do-block or deleted but still read becomes a nil global: no error offline (the stubs
   -- answer everything) yet wrong or broken in game. Scan the bytecode for lowercase global reads.
    local okU, ju = pcall(require, "jit.util")
    local okB, bit = pcall(require, "bit")
    local okV, vm = pcall(require, "jit.vmdef")
    if okU and okB and okV then
        local ALLOW = {}
        for n in ("_G assert date debugstack hooksecurefunc ipairs issecretvalue math next pairs pcall print rawget rawset select setfenv setmetatable string strsplit table time tonumber tostring type unpack"):gmatch("%S+") do ALLOW[n] = true end
        local function walk(fn, out, f)
            local pc = 0
            while true do
                local ins = ju.funcbc(fn, pc); if not ins then break end
                local o = bit.band(ins, 0xff)
                if vm.bcnames:sub(o * 6 + 1, o * 6 + 4) == "GGET" then
                    local k = ju.funck(fn, -bit.rshift(ins, 16) - 1)
                    if type(k) == "string" and k:match("^[a-z_]") and not ALLOW[k] then out[#out + 1] = f .. ": " .. k end
                end
                pc = pc + 1
            end
            local i = -1
            while true do local k = ju.funck(fn, i); if k == nil then break end; if type(k) == "proto" then walk(k, out, f) end; i = i - 1 end
        end
        local bad = {}
        for _, f in ipairs(ADDON_FILES) do if not f:match("^Data_") and not f:match("^Locale") then walk(assert(loadfile("Craftify/" .. f)), bad, f) end end
        check(#bad == 0, "no lowercase global reads (a lost local): " .. table.concat(bad, ", "))
    end
end
-- every open quest row answers a click (where to go, what to buy, what to craft), in every profession at every skill;
-- one craft's money adds up: materials - what the result sells for = the loss shown
do
    local NAMES = { [171] = "Alchemy", [164] = "Blacksmithing", [333] = "Enchanting", [202] = "Engineering", [165] = "Leatherworking", [197] = "Tailoring", [185] = "Cooking", [129] = "First Aid" }
    local rows, dead = 0, nil
    for _, line in ipairs({ 129, 164, 165, 171, 185, 197, 202, 333 }) do
        for skill = 1, 296, 5 do
            local max = math.min(300, (math.floor(skill / 75) + 1) * 75)
            GetProfessionInfo = function() return NAMES[line], 0, skill, max, 0, 0, line end
            for k in pairs(bags) do bags[k] = nil end
            CraftifyCharDB.farm, CraftifyCharDB.quest, CraftifyCharDB.skip, CraftifyCharDB.hint = nil, {}, nil, nil
            ns.plan = nil; CraftifyCharDB.route = {}; ns.questCache = nil
            ns.Select(line); ns.SetTarget(300); ns.state.skill, ns.state.max = skill, max; ns.questCache = nil; ns.Recalc()
            -- no quest only where no recipe covers the range without auction prices: Tailoring 280+ (its patterns are drops)
            local q = ns.BuildQuest()
            if not q and not (line == 197 and skill >= 280) then dead = dead or ("no quest " .. line .. "@" .. skill) end
            for _, o in ipairs(q and q.objectives or {}) do
                if not o.done then
                    rows = rows + 1
                    if not ns.QuestAct(o) and o.kind ~= "bank" and o.kind ~= "mail" and o.kind ~= "target" then
                        dead = dead or (o.kind .. " " .. line .. "@" .. skill .. ": " .. ns.QuestText(o))
                    end
                end
            end
            for _, st in ipairs(ns.plan.steps) do
                local cost, back, where, net = ns.CraftEcon(st.spell, ns.plan.ctx)
                assert(cost >= 0 and back >= 0 and math.abs(cost - back - net) < 1e-6 and (back == 0) == (where == nil), "craft money adds up: " .. st.spell)
            end
        end
    end
    check(rows > 2000 and not dead, "every open quest row answers a click (" .. rows .. " rows, 8 professions): " .. tostring(dead))
    check(ns.QuestAct({ kind = "space", need = 10, got = 2 }) and ns.QuestAct({ kind = "pattern", id = 14486 }) and ns.QuestAct({ kind = "sell", id = 2589, need = 5 }),
        "bag room, a pattern with no seller and a sale row: a click opens the bags or Shopping")
end
-- the profession cover (ProfOpen.lua): every row that opens a recipe raises it over a shut window; never over the right
-- window that reports its line late (a 2nd cast closes it); never for a disenchant step (a spell on an item)
do
    local O, P = ns.ProfOverlay, ns.Panel
    local function placed(row)
        row.GetLeft = function() return 100 end; row.GetTop = function() return 500 end
        row.GetWidth = function() return 400 end; row.GetHeight = function() return 22 end
        row.GetEffectiveScale = function() return 1 end
        return row
    end
    local saveUS, savePF, saveBase = UIParent.GetEffectiveScale, ProfessionsFrame, C_TradeSkillUI.GetBaseProfessionInfo
    UIParent.GetEffectiveScale = function() return 1 end
    local tailor; for s, r in pairs(ns.RECIPES) do if r[1] == 197 and r[8] == "t" and (not tailor or s < tailor) then tailor = s end end
    ProfessionsFrame = frame(); ProfessionsFrame:Hide()
    O:Hide(); ns.ProfHover(placed(frame()), { kind = "craft", spell = 13262 })
    check(not O:IsShown(), "cover: a disenchant step never casts Enchanting")
    O:Hide(); ns.ProfHover(placed(frame()), { kind = "craft", spell = tailor })
    check(O:IsShown(), "cover: a craft row over a shut window")
    ProfessionsFrame:Show()
    for _, info in ipairs({ { professionID = 0 }, false }) do
        C_TradeSkillUI.GetBaseProfessionInfo = function() return info or nil end
        O:Hide(); ns.ProfHover(placed(frame()), { kind = "craft", spell = tailor })
        check(not O:IsShown(), "cover: none over an open window that reports no line yet (" .. tostring(info and 0 or nil) .. ")")
    end
    C_TradeSkillUI.GetBaseProfessionInfo = saveBase
    ProfessionsFrame:Hide()
    local cover, saveKnown = {}, CraftifyCharDB.known
    CraftifyCharDB.known = {}
    for _, st in ipairs(ns.plan.steps) do CraftifyCharDB.known[st.spell] = true end
    for _, tab in ipairs({ "route", "writs" }) do
        P.mode = "alone"; P.tab, P.offset, P.overview = tab, 0, false
        P:Show(); pcall(P.Render)
        for _, r in ipairs(P.lastRows) do
            local f = r.frame
            if f and rawget(f, "profO") then
                placed(f); O:Hide()
                local fn = f:GetScript("OnEnter"); if fn then pcall(fn, f) end
                if O:IsShown() then cover[r.kind] = true end
            end
        end
    end
    local ks = {}; for k in pairs(cover) do ks[#ks + 1] = k end; table.sort(ks)
    check(cover.now, "cover: a known recipe's NOW card raises it over a shut window (" .. table.concat(ks, ",") .. ")")
    CraftifyCharDB.known = saveKnown
    O:Hide()
    ProfessionsFrame, UIParent.GetEffectiveScale = savePF, saveUS
end
-- /craftify perf: off by default; on, a handler over 30 ms is noted (by event name), the summary groups them, off clears
do
    local saveP, saveD, said = print, debugprofilestop, {}
    local clock = 0
    debugprofilestop = function() return clock end
    print = function(s) said[#said + 1] = s end
    ns.Try("core event", function() clock = clock + 50 end, nil, "AUCTION_HOUSE_SHOW")
    check(CraftifyDB.perfLog == nil, "perf: off by default, nothing noted")
    SlashCmdList.CRAFTIFY("perf")
    ns.Try("core event", function() clock = clock + 50 end, nil, "AUCTION_HOUSE_SHOW")
    ns.Try("core event", function() clock = clock + 80 end, nil, "AUCTION_HOUSE_SHOW")
    ns.Try("replan", function() clock = clock + 10 end)
    said = {}
    SlashCmdList.CRAFTIFY("perf")
    check(#CraftifyDB.perfLog == 2 and said[1] and said[1]:find("core event AUCTION_HOUSE_SHOW: 2 times, the slowest 80 ms", 1, true), "perf: slow handlers noted by event and summed up: " .. tostring(said[1]))
    SlashCmdList.CRAFTIFY("perf off")
    check(CraftifyDB.perf == nil and CraftifyDB.perfLog == nil, "perf off: stops and clears")
    print, debugprofilestop = saveP, saveD
end
-- trainers, vendors and rows that must never send you the wrong way or promise a click that does nothing
do
    local saveSaw, saveHZ, saveF, saveGuid, saveP = CraftifyDB.trainerSaw, ns.HereZone, ns.Faction, UnitGUID, print
    ns.HereZone = function() return "Orgrimmar" end
    ns.Faction = function() return "H" end
    UnitGUID = function(u) return u == "player" and "Player-1-ME" or nil end
    -- another character's complete list of Zamja without Smoked Bear Meat: the window hid what that character knew
    local bear = ns.RECIPES[2541]
    CraftifyDB.trainerSaw = { [3399] = { spells = {}, ranks = {}, line = 185, skill = 300, avail = true, unavail = true, who = "Player-1-ALT" } }
    local alt = ns.NearestTrainers(185, bear[4], 1, 2541)[1]
    CraftifyDB.trainerSaw[3399].who = "Player-1-ME"
    local mine = ns.NearestTrainers(185, bear[4], 3, 2541)
    local stillZamja = false
    for _, t in ipairs(mine) do if t[7] == 3399 then stillZamja = true end end
    check(alt and alt[7] == 3399 and not stillZamja, "a trainer here lacking a recipe on another character's list is still sent to; on your own list he is not ("
        .. tostring(alt and alt[1]) .. ")")
    CraftifyDB.trainerSaw = nil
    -- Goldthorn Tea (Cooking 175): Expert Cooking is a book, so the 150 trainers teach the higher recipes too
    local tea = ns.NearestTrainers(185, 175, 1, 13028)[1]
    check(tea ~= nil, "a Cooking recipe above the trainers' tier still has a trainer: " .. tostring(tea and tea[1]))
    -- a taught-by list with only the other side's trainers: an Alliance alchemist still gets an Alliance trainer
    ns.Faction = function() return "A" end; ns.HereZone = function() return "Stormwind City" end
    local lion = ns.NearestTrainers(171, ns.RECIPES[2329][4], 3, 2329)
    local allA = #lion > 0
    for _, t in ipairs(lion) do if ns.TrainerSide(t) == "H" then allA = false end end
    check(allA, "taught-by list of Horde trainers only: the Alliance gets its own trainers (" .. #lion .. ")")
    -- plain goods whose known sellers are the other side's keep the item's own vendor price, with no seller named; a
    -- recipe item without a seller is no vendor good
    local logsH, sellerH = ns.Vendor(272941, "H")
    local logsA, sellerA = ns.Vendor(272941, "A")
    check(logsH ~= nil and sellerH ~= nil and logsA ~= nil and sellerA == nil and ns.Vendor(18487, "H") == nil and ns.Vendor(18487, "A") == nil,
        "goods sold by the other side's vendors: a price without a seller; a pattern nobody sells: no vendor price")
    -- Recipe: Shadow Oil: Bliztik stands in Westfall, an Alliance zone, so a Horde row never sends you to him
    ns.Faction = function() return "H" end; ns.HereZone = function() return "Westfall" end
    local g = ns.VendorGroups({ { id = 6068, source = "vendor", count = 1, price = 1500 } }, "H", "Westfall", function() return 0 end)[1]
    check(not g or g.npc ~= 2481, "a neutral vendor in the other side's zone is not your vendor: " .. tostring(g and g.name))
    -- one NPC's reputation price stays with that NPC
    local saveNF, saveVF = CraftifyCharDB.npcFactor, CraftifyCharDB.vendorFactor
    CraftifyCharDB.npcFactor, CraftifyCharDB.vendorFactor = { [3399] = 0.9 }, 1
    check(ns.VendorFactor(3399) == 0.9 and ns.VendorFactor(4552) == 1 and ns.TrainerFactor(3399) == 0.9, "a price factor applies to the NPC it was seen at")
    CraftifyCharDB.npcFactor, CraftifyCharDB.vendorFactor = saveNF, saveVF
    -- quest rows without an NPC on the map: the click still says or shows something
    local said = {}
    print = function(s) said[#said + 1] = s end
    ns.QuestAct({ kind = "learn", spell = 13028 })()
    check(said[1] and said[1]:find("No trainer of your side", 1, true), "a learn row without a trainer: the click says what to do: " .. tostring(said[1]))
    print = saveP
    local P = ns.Panel
    local saveTab = P.tab
    ns.QuestAct({ kind = "vendor", id = 2320, need = 1, got = 0, npc = { any = true } })()
    check(P.tab == "shop" and P.shopFocus == 2320, "an any-vendor row: the click opens Shopping on the item")
    P.tab = saveTab
    -- a writ row with no click: its tooltip promises none
    local wid, w = next(ns.WRITS)
    local tl = {}
    local oldAdd = GameTooltip.AddLine
    GameTooltip.AddLine = function(_, t) tl[#tl + 1] = t end
    pcall(ns.OrderTip, { state = "buy", item = 0, n = 1, w = w, id = wid }, false)
    GameTooltip.AddLine = oldAdd
    local promise = false
    for _, t in ipairs(tl) do if tostring(t):find("Click:", 1, true) then promise = true end end
    check(not promise, "a writ row without a click: no click line in its tooltip")
    CraftifyDB.trainerSaw, ns.HereZone, ns.Faction, UnitGUID = saveSaw, saveHZ, saveF, saveGuid
end
-- a dropped profession's cooldown timer goes at the next profession window; one you still have stays
do
    local saveGPI, saveCD = GetProfessionInfo, CraftifyDB.cooldowns
    CraftifyDB.cooldowns = nil
    ns.CooldownStore(17187, 3600)
    GetProfessionInfo = function() return "Alchemy", 0, 300, 300, 0, 0, 171 end
    ns.CooldownScan()
    local key = next(CraftifyDB.cooldowns)
    local kept = CraftifyDB.cooldowns[key][17187] ~= nil
    GetProfessionInfo = function() return "Tailoring", 0, 300, 300, 0, 0, 197 end
    ns.CooldownScan()
    check(kept and CraftifyDB.cooldowns[key][17187] == nil, "cooldowns: a dropped profession's timer is removed, a kept one stays")
    GetProfessionInfo, CraftifyDB.cooldowns = saveGPI, saveCD
end
-- at the rank cap with nothing to craft below the next rank (mining 225/225): the rank row, and the level it needs
do
    local saveState = { ns.state.skill, ns.state.max, ns.state.target }
    local saveLevel = UnitLevel
    ns.state.skill, ns.state.max, ns.state.target = 225, 225, 300
    UnitLevel = function() return 40 end
    local out = {}
    local shown = ns.CapRankRow(out)
    UnitLevel = function() return 34 end
    local out2 = {}
    ns.CapRankRow(out2)
    ns.state.skill = 200
    local below = ns.CapRankRow({})
    check(shown and out[1].kind == "rank" and out[1].cap == 225 and #out == 1 and out2[2] and out2[2].text:find("level 35", 1, true) and not below,
        "at the cap with no step: the next rank's row, blocked by level when it must be; below the cap no row")
    ns.state.skill, ns.state.max, ns.state.target = saveState[1], saveState[2], saveState[3]
    UnitLevel = saveLevel
    -- both primary slots taken: no learn row for a third primary profession; secondary ones stay free
    local saveGP = GetProfessions
    GetProfessions = function() return 1, 2 end
    local full, cook = ns.PrimarySlotsFull(197), ns.PrimarySlotsFull(185)
    GetProfessions = function() return 1 end
    local one = ns.PrimarySlotsFull(197)
    GetProfessions = function() return 1, 2 end
    local saveGPI = GetProfessionInfo
    GetProfessionInfo = function(i) return "x", nil, 1, 75, 0, 0, i == 1 and 197 or 164 end
    local held = ns.PrimarySlotsFull(197)
    GetProfessionInfo = saveGPI
    GetProfessions = saveGP
    check(full and not cook and not one and not held, "primary slots: two taken blocks a third primary, never Cooking, never one you hold")
end
-- fishing: trainers by the zone you stand in (its English name), your capital before the far zones
do
    local saveHZ = ns.HereZone
    ns.HereZone = function() return "Undercity" end
    ns.Select(ns.FISHING); ns.Panel:Show(); ns.lastError = nil; ns.Panel.Render()
    local first, after
    for _, d in ipairs(ns.Panel.lastItems or {}) do
        if d.kind == "hint" and tostring(d.text):find("any fishing trainer", 1, true) then after = true
        elseif after and d.kind == "vendor" then first = d.group.name; break end
    end
    check(ns.lastError == nil and first == "Armand Cromwell", "fishing in Undercity: its own trainer first (" .. tostring(first) .. ")")
    ns.HereZone = saveHZ
end
-- a miner at the cap below the level the next rank needs: the blocked stage, not "mine up to N"
do
    CraftifyCharDB.farm = nil; ns.plan = nil; CraftifyCharDB.route = {}; ns.Select(186); ns.SetTarget(225)
    ns.state.skill, ns.state.max = 150, 150
    ns.plan.steps = { { spell = 3308, from = 155, to = 170, crafts = 15, mean = 15, net = 0, unit = 0, learn = 0 } }
    ns.plan.total.gaps = {}; ns.questCache = nil
    local q = ns.BuildQuest({ skill = 150, max = 150, level = 19, zone = "Orgrimmar", faction = "H", known = {},
                              have = function() return 0 end, owned = function() return 0 end, inMail = function() return 0 end,
                              inBags = function() return 0 end })
    check(q ~= nil and q.blocked ~= nil and q.blocked.level == 20, "mining 150/150 at level 19: the stage says the rank is blocked by level ("
        .. tostring(q and q.blocked and q.blocked.level) .. ")")
    ns.plan = nil; CraftifyCharDB.route = {}; ns.questCache = nil
end
io.write("ALL PASSED" .. string.char(10))

-- ---------- dump what the player sees: lua5.1 tests/Craftify_ui_test.lua dump ----------
if arg and arg[1] == "dump" then
    local out = {}
    local function clean(t)
        t = tostring(t or "")
        t = t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T[^|]*|t", "")
        return t
    end
    local function texts(f)
        local keys = {}
        for k, v in pairs(f) do if type(v) == "table" and v._kind == "fs" and v._text and v._text ~= "" and not rawget(v, "_hid") then keys[#keys + 1] = k end end
        table.sort(keys)
        local parts = {}
        for _, k in ipairs(keys) do parts[#parts + 1] = clean(f[k]._text) end
        for _, k in ipairs({ "a", "b", "c", "map", "right", "btn" }) do if type(f[k]) == "table" and f[k]._text and f[k]._shown then parts[#parts + 1] = "[" .. clean(f[k]._text) .. "]" end end
        return table.concat(parts, "  |  ")
    end
    local P = ns.Panel
    if arg[2] then ns.SetLang(arg[2]) end -- dump ru / dump ua: the same screens in that language
    local function screen(title)
        P._shown = true; ns.lastError = nil; P.Render()
        out[#out + 1] = "### " .. title
        out[#out + 1] = "```"
        out[#out + 1] = "HEADER: " .. clean(P.title._text) .. " · " .. clean(P.sub._text) .. "   (" .. clean(P.sell.text._text) .. ")"
        if P.money._shown then
            out[#out + 1] = "MONEY:  " .. clean(P.mLabel._text) .. " = " .. clean(P.mBig._text)
            out[#out + 1] = "        " .. clean(P.mLine._text) .. (P.mWarn._shown and "   [! warning icon: depends on auction sales]" or "")
            out[#out + 1] = "PRICES: " .. clean(P.price._text) .. (P.check._shown and "   [Check prices]" or "")
        end
        out[#out + 1] = "TAB:    " .. P.tab
        for _, r in ipairs(P.lastRows) do out[#out + 1] = string.format("%-8s %s", r.kind, texts(r.frame)) end
        if P.scrollHint._text and P.scrollHint._text ~= "" then out[#out + 1] = "(" .. clean(P.scrollHint._text) .. ")" end
        out[#out + 1] = "```"
        if ns.lastError then out[#out + 1] = "ERROR: " .. tostring(ns.lastError) end
    end
    P.list._h = 394
    for k in pairs(bags) do bags[k] = nil end
    CraftifyDB.scanned = {}; ns.PricesChanged()
    AuctionHouseFrame:Hide(); ClassTrainerFrame:Hide()
    -- A. no profession yet
    local keep = ns.plan; ns.plan = nil; P.mode = "alone"; screen("A. First open with /craftpath, no profession chosen"); ns.plan = keep
    -- B. tailoring 142 / 150, target 225
    ns.Select(197); ns.SetTarget(225)
    for _, tab in ipairs({ "quest", "route", "shop", "rep", "rare", "costs", "profit" }) do P.tab, P.offset = tab, 0; screen("B. Tailoring 142/150, target 225 — " .. tab) end
    CraftifyCharDB.farm = true; CraftifyCharDB.route = {}; ns.PricesChanged(); ns.Recalc(); P.tab, P.offset = "quest", 0; screen("B2. Own farm mode — quest")
    CraftifyCharDB.farm = nil; CraftifyCharDB.route = {}; ns.PricesChanged(); ns.Recalc()
    P.tab, P.shopScope = "shop", "all"; screen("B. Shopping — whole route")
    P.tab, P.rareFilter = "rare", "drop"; screen("B. Rare — drops")
    P.tab, P.rareFilter = "rare", "all"; screen("B. Rare — all")
    -- C. at the auction after a price check, half the silk in the bags
    AuctionHouseFrame:Show(); P.mode = "ah"; P.tab = "shop"; P.shopScope = "next"
    ns.CheckPrices()
    for _ = 1, 60 do if not ns.scan.running then break end; fire("COMMODITY_SEARCH_RESULTS_UPDATED", results.last); runTimers() end
    local list = ns.Shopping(ns.plan.steps, ns.plan.ctx)
    for _, it in ipairs(list) do if it.source ~= "vendor" then bags[it.id] = math.floor(it.count / 2); CraftifyDB.scanned[it.id] = { it.price, time() } end end
    ns.PricesChanged(); ns.Recalc()
    screen("C. At the auction after Check prices, half of the auction items already bought")
    for _, it in ipairs(list) do if it.source ~= "vendor" then bags[it.id] = it.count end end
    screen("C2. At the auction, everything from the auction bought")
    AuctionHouseFrame:Hide()
    -- D. blacksmithing not learned
    GetProfessionInfo = function() return "Mining", 0, 120, 150, 0, 0, 186 end
    ns.Select(164); P.mode = "alone"; P.tab = "route"; screen("D. Blacksmithing not learned (planning from 1)")
    P.tab = "costs"; screen("D. Blacksmithing — costs")
    -- D2. route gaps: leatherworking 225 -> 300 with "Only buyable now"
    GetProfessionInfo = function() return "Leatherworking", 0, 225, 300, 0, 0, 165 end
    CraftifyDB.onlyNow = true; ns.PricesChanged(); ns.Select(165); ns.SetTarget(300); P.tab = "route"; P.offset = 0
    screen("D2. Leatherworking 225 -> 300, only buyable now (route gaps)")
    CraftifyDB.onlyNow = nil; ns.PricesChanged()
    -- E. trainer
    GetProfessionInfo = function() return "Tailoring", 0, 142, 150, 0, 0, 197 end
    ns.Select(197); ns.SetTarget(225)
    names = { "Expert Tailoring" }
    for _, st in ipairs(ns.plan.steps) do if ns.RECIPES[st.spell][8] == "t" then names[#names + 1] = "Spell " .. st.spell end end
    for _, it in ipairs(ns.plan.shopping) do if it.source == "craft" then names[#names + 1] = "Spell " .. it.spell end end
    names[#names + 1] = "Spell 3915"; names[#names + 1] = "Spell 2385"
    ClassTrainerFrame:Show(); fire("TRAINER_SHOW"); runTimers()
    screen("E. At the tailoring trainer, 142/150, route to 225 (panel docked to the trainer)")
    fire("TRAINER_CLOSED"); ClassTrainerFrame:Hide()
    GetProfessions = function() return 1, nil, nil, 4 end
    GetProfessionInfo = function(i) if i == 4 then return "Fishing", 0, 84, 150, 0, 0, 356, 0 end return "Tailoring", 0, 142, 150, 0, 0, 197 end
    ns.Select(ns.FISHING); P.mode = "alone"; P.offset = 0; screen("F. Fishing 84/150")
    GetProfessions = function() return 1 end
    GetProfessionInfo = function() return "Enchanting", 0, 5, 75, 0, 0, 333 end
    ns.Select(333); ns.state.skill, ns.state.max = 5, 75; ns.questCache = nil; P.mode = "alone"
    for _, tab in ipairs({ "quest", "route", "shop" }) do P.tab, P.offset = tab, 0; screen("G. Enchanting 5/75, disenchanting on the route — " .. tab) end
    GetProfessionInfo = function() return "Enchanting", 0, 75, 150, 0, 0, 333 end
    ns.Select(333); ns.state.skill, ns.state.max = 75, 150; ns.questCache = nil; CraftifyCharDB.route = {}; ns.Recalc()
    for _, tab in ipairs({ "quest", "route", "shop" }) do P.tab, P.offset = tab, 0; screen("H. Enchanting 75/150, the wand loop — " .. tab) end
    AuctionHouseFrame:Show(); P.mode = "ah"; P.tab, P.offset = "shop", 0; screen("H2. Enchanting 75/150 at the auction — shop"); AuctionHouseFrame:Hide()

    local f = io.open("craftpath_screens" .. (arg[2] and ("_" .. arg[2]) or "") .. ".md", "w")
    f:write("# Craftify — what the player sees (offline render, real data)\n\nRows: kind, then the texts of that row (|  separates labels; [x] = a button).\n\n" .. table.concat(out, "\n") .. "\n")
    f:close()
    io.write("dump written: craftpath_screens.md" .. string.char(10))
end
