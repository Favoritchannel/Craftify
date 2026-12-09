-- Craftify. Copyright (c) 2026 Favoritchannel. License: GPL-2.0-or-later (see LICENSE and NOTICE).
-- Craftify settings (the gear): one compact window, two columns of small checkboxes and dropdowns under short section
-- headers, the version and slash commands as a footer. Painted by the theme (Theme.lua); every label translated.
local ADDON, ns = ...
local P = ns.Panel
local CHECK = "Interface\\Buttons\\UI-CheckBox-Check"
local COL_W, ROW_H, LABEL_W = 236, 22, 92
local DD_W = COL_W - LABEL_W

local S = CreateFrame("Frame", "CraftifySettings", P)
S:SetSize(16 + COL_W * 2 + 18 + 16, 300); S:SetPoint("TOPRIGHT", P, "TOPRIGHT", -12, -40); S:SetFrameStrata("DIALOG"); S:EnableMouse(true); S:Hide()
S._w = 16 + COL_W * 2 + 18 + 16 -- a 16 px margin on both sides: no control touches the frame; the code above was once swallowed by this comment
ns.SkinPanel(S, true, true)
if UISpecialFrames then table.insert(UISpecialFrames, "CraftifySettings") end -- Esc closes it
P.settings = S

local function fs(parent, font, w)
    local f = ns.Translated(parent:CreateFontString(nil, "OVERLAY", font))
    ns.SkinFont(f, font); f:SetJustifyH("LEFT"); f:SetWordWrap(false)
    if w then f:SetWidth(w) end
    return f
end
local function tipOn(f, head, body)
    f:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:AddLine(ns.Tr(head))
        if body then GameTooltip:AddLine(ns.Tr(body), 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

S.title = fs(S, "GameFontNormal"); S.title:SetPoint("TOPLEFT", 16, -12); S.title:SetText("Settings")
local close = ns.CloseButton(S, 22, 18); close:SetPoint("TOPRIGHT", -10, -9); close:SetScript("OnClick", function() S:Hide() end)

local controls = {} -- every checkbox and dropdown: Refresh repaints them from the saved values
local function changed() S.Refresh(); if P.Render then P.Render() end end

-- the dropdown list: one shared popup under the dropdown that opened it
local menu = CreateFrame("Frame", nil, S); menu:SetFrameStrata("FULLSCREEN_DIALOG"); menu:EnableMouse(true); menu:Hide()
ns.RoundBox(menu)
menu.items = {}
local function closeMenu() menu:Hide(); menu.owner = nil end
S:HookScript("OnHide", closeMenu)
local function openMenu(dd)
    if menu.owner == dd then closeMenu(); return end
    local th = ns.Theme()
    ns.Gradient(menu.rbFill, th.popup, 0.8); menu.rbEdge:SetVertexColor(th.edge[1], th.edge[2], th.edge[3], 0.6)
    local w = dd:GetWidth()
    for i, c in ipairs(dd.list) do
        local b = menu.items[i]
        if not b then
            b = CreateFrame("Button", nil, menu); b:SetHeight(18); ns.SkinSeg(b)
            b.text = fs(b, "GameFontNormalSmall"); b.text:SetPoint("LEFT", 6, 0)
            ns.SoftHighlight(b):SetVertexColor(1, 1, 1, 0.12)
            menu.items[i] = b
        end
        pcall(b.text.SetFont, b.text, rawget(dd, "pinFont") or ns.FONT.bold, 11.5, "") -- language names: always our Cyrillic-capable face
        b.text:SetText(c[2])
        local sw = b.text:GetStringWidth()
        if type(sw) == "number" then w = math.max(w, sw + 16) end -- a long translation widens the list, never clips
        b:SetScript("OnClick", function() dd.pick(c[1]); closeMenu(); changed() end)
        ns.PaintSeg(b, dd.isOn(c[1])); b:Show()
    end
    for i = #dd.list + 1, #menu.items do menu.items[i]:Hide() end
    for i = 1, #dd.list do local b = menu.items[i]; b:ClearAllPoints(); b:SetPoint("TOPLEFT", 3, -3 - (i - 1) * 19); b:SetWidth(w - 6); b.text:SetWidth(w - 18) end
    menu:SetSize(w, #dd.list * 19 + 5); menu:ClearAllPoints(); menu:SetPoint("TOPLEFT", dd, "BOTTOMLEFT", 0, -2)
    menu.owner = dd; menu:Show()
end

-- a column cursor: section headers and rows stack down
local function column(x) return { x = x, y = -36 } end
local function header(col, name)
    local h = fs(S, "GameFontNormalSmall", COL_W); h:SetPoint("TOPLEFT", col.x, col.y - 4); h:SetText(name)
    local line = S:CreateTexture(nil, "ARTWORK"); line:SetHeight(1); line:SetColorTexture(1, 1, 1, 0.12)
    line:SetPoint("TOPLEFT", col.x, col.y - 19); line:SetWidth(COL_W)
    col.y = col.y - 24
end
local function dropdown(col, name, list, isOn, pick)
    local l = fs(S, "GameFontHighlightSmall", LABEL_W - 4); l:SetPoint("TOPLEFT", col.x, col.y - 4); l:SetText(name)
    local dd = CreateFrame("Button", nil, S); dd:SetSize(DD_W, 18); dd:SetPoint("TOPLEFT", col.x + LABEL_W, col.y)
    ns.SkinSeg(dd); ns.SoftHighlight(dd):SetVertexColor(1, 1, 1, 0.12)
    dd.text = fs(dd, "GameFontHighlightSmall", DD_W - 22); dd.text:SetPoint("LEFT", 6, 0)
    local arrow = dd:CreateTexture(nil, "ARTWORK"); arrow:SetTexture("Interface\\Buttons\\Arrow-Down-Up"); arrow:SetSize(12, 12); arrow:SetPoint("RIGHT", -4, -3)
    dd.list, dd.isOn, dd.pick = list, isOn, pick
    dd:SetScript("OnClick", openMenu)
    dd.refresh = function()
        ns.PaintSeg(dd, false)
        for _, c in ipairs(list) do if isOn(c[1]) then dd.text:SetText(c[2]) end end
    end
    dd.right = col.x + LABEL_W + DD_W
    controls[#controls + 1] = dd
    col.y = col.y - ROW_H
    return dd
end
local function checkbox(col, name, isOn, set, x, w)
    local b = CreateFrame("Button", nil, S); b:SetSize(14, 14); b:SetPoint("TOPLEFT", col.x + (x or 0), col.y - 2)
    ns.SkinSeg(b)
    local mark = b:CreateTexture(nil, "OVERLAY"); mark:SetTexture(CHECK); mark:SetSize(18, 18); mark:SetPoint("CENTER", 1, 0)
    local l = fs(b, "GameFontHighlightSmall", (w or COL_W) - 20); l:SetPoint("LEFT", b, "RIGHT", 6, 0); l:SetText(name)
    b:SetHitRectInsets(0, -((w or COL_W) - 20), 0, 0) -- the label is clickable too
    b:SetScript("OnClick", function() ns.Try("settings", set, not isOn()); changed() end) -- an error never leaves a dead box
    b.refresh = function() local on = isOn() and true or false; ns.PaintSeg(b, on); mark:SetShown(on) end
    b.GetChecked = function() return isOn() and true or false end -- the offline test
    b.isCheck = true
    b.right = col.x + (x or 0) + (w or COL_W) -- its right edge in the window (the test keeps it off the frame)
    controls[#controls + 1] = b
    if not x then col.y = col.y - ROW_H end
    return b
end

local L, R = column(16), column(16 + COL_W + 18)
-- a new rule: a new route. The step you already bought for stays committed (stress F8, rule 9: bought mats are used
-- first); everything after it is planned under the new rule.
local function replan(full) -- full: the route mode changed, nothing of the old route is kept
    local line, skill = ns.state.line, ns.state.skill
    local sv = line and CraftifyCharDB.route and CraftifyCharDB.route[line]
    local c = not full and sv and ns.CommitLeft() and sv.committed
    ns.ResetRoutes(line)
    for i, sp in ipairs(c and c.spells or {}) do
        if c.from[i] <= skill and c.to[i] > skill then
            c.spells, c.from, c.to, c["until"] = { sp }, { c.from[i] }, { c.to[i] }, c.to[i]
            CraftifyCharDB.route[line] = { to = ns.state.target, committed = c }
            break
        end
    end
    ns.PricesChanged(); if ns.plan then ns.recalcWhy = "you asked"; ns.Recalc() end
end
-- General
header(L, "General")
dropdown(L, "Theme", { { "obsidian", "Obsidian" }, { "leather", "Leather" }, { "arcane", "Arcane" } },
    function(k) return ns.ThemeKey() == k end, function(k) CraftifyDB.theme = k; ns.ApplyTheme() end)
local langDD = dropdown(L, "Language", { { "en", "English" }, { "ru", "Русский" }, { "ua", "Українська" }, { "de", "Deutsch" }, { "fr", "Français" }, { "es", "Español" }, { "pt", "Português" } },
    function(k) return ns.Lang() == k end, function(k) ns.SetLang(k) end)
langDD.pinFont = ns.FONTS.craftify.bold -- "Русский" stays readable under a Latin-only EN font
-- T6: a font per language (Theme.lua ns.FONTS)
local fonts = {}
for _, k in ipairs(ns.FONT_ORDER) do fonts[#fonts + 1] = { k, ns.FONTS[k].label } end
dropdown(L, "Font", fonts, function(k) return ns.FontKey() == k end,
    function(k) CraftifyDB.font = CraftifyDB.font or {}; CraftifyDB.font[ns.Lang()] = k ~= "craftify" and k or nil; ns.ApplyFont() end)
do -- no preview line (the open window already shows the font); a font missing a letter of your language says so in chat
    local apply, said = ns.ApplyFont, nil
    ns.ApplyFont = function()
        apply()
        local fb = ns.fontFallback
        local key = fb and (ns.Lang() .. ns.FontKey()) or nil
        if fb and key ~= said then print(ns.CHAT .. string.format(ns.Tr("no \"%s\" in this font: PT Sans is used"), fb[3])) end
        said = key
    end
end
dropdown(L, "Route", { { "budget", "Budget" }, { "balanced", "Balanced" }, { "fast", "Fast" } }, -- what your time is worth (Prices.lua ROUTE_MODES)
    function(k) return (ns.ROUTE_MODES[CraftifyDB.routeMode or ""] and CraftifyDB.routeMode or "balanced") == k end,
    function(k) CraftifyDB.routeMode = k; CraftifyDB.modeChosen = true; ns.ApplyRouteMode(k); replan(true) end) -- U12: your pick always wins
dropdown(L, "Materials", { { "buy", "Buy them" }, { "auto", "Cheapest way" }, { "farm", "Farm them myself" } }, -- the player's "Jedi path": farm, buy only thread
    function(k) local f = CraftifyCharDB.farm; return (f == "auto" and "auto" or f and "farm" or "buy") == k end,
    function(k) CraftifyCharDB.farm = (k == "farm") or (k == "auto" and "auto") or nil; replan() end)
dropdown(L, "Selling", { { "writs", "Vendor, orders at AH" }, { "ah", "Auction + vendor" }, { "vendor", "Vendor only" } },
    function(k) return (CraftifyDB.sellMode or "writs") == k end,
    function(k) CraftifyDB.sellMode = k ~= "writs" and k or nil; ns.PricesChanged(); if ns.plan then ns.Recalc() end end)
dropdown(L, "Markup", { { 10, "+10%" }, { 25, "+25%" }, { 50, "+50%" } }, -- what others pay you in the Workshop over the materials
    function(k) return ((CraftifyCharDB.market and CraftifyCharDB.market.markup) or 25) == k end,
    function(k) CraftifyCharDB.market = CraftifyCharDB.market or {}; CraftifyCharDB.market.markup = k end)
checkbox(L, "Minimap button", function() return CraftifyDB.minimap ~= false end, -- Minimap.lua, on by default
    function(v) if v then CraftifyDB.minimap = nil else CraftifyDB.minimap = false end; if ns.MinimapRefresh then ns.MinimapRefresh() end end)
checkbox(L, "Cooldown reminders", function() return CraftifyDB.cdRemind ~= false end, -- Cooldowns.lua: chat line + card when one is ready
    function(v) if v then CraftifyDB.cdRemind = nil else CraftifyDB.cdRemind = false end end, 0, COL_W - 70)
do -- which ones (Arcanite yes, hourly Gold no)
    local pick = ns.Translated(ns.MakeButton(S)); pick:SetSize(64, 18); pick:SetPoint("TOPLEFT", L.x + COL_W - 64, L.y); pick:SetText("Choose")
    pick:SetScript("OnClick", function(b) ns.CooldownPicker(b) end)
    tipOn(pick, "Choose", "Which cooldowns remind you. A cooldown of a day or longer (Arcanite, Mooncloth) is on by default; the hourly ones (Iron to Gold) are off.")
    L.y = L.y - ROW_H
end
local deTips = checkbox(L, "Disenchant info without Enchanting", function() return CraftifyDB.deTipsAll == true end, -- Disenchant.lua DisenchantTip: Enchanting = always
    function(v) CraftifyDB.deTipsAll = v or nil end)
tipOn(deTips, "Disenchant info without Enchanting", "Characters who know Enchanting always see what disenchanting an item gives. Tick this to show it on your other characters too: each dust, essence and shard with its chance and price, and the Enchanting skill it needs.")
-- Fishing map
header(L, "Fishing map")
checkbox(L, "Always show", function() return CraftifyDB.fishMap == true end, -- off: only while Fishing is picked
    function(v) CraftifyDB.fishMap = v or nil; if ns.FishMapRender then ns.FishMapRender() end end, 0, COL_W - 110)
local reset = ns.Translated(ns.MakeButton(S)); reset:SetSize(104, 18); reset:SetPoint("TOPLEFT", L.x + COL_W - 104, L.y); reset:SetText("Reset window")
reset:SetScript("OnClick", function() CraftifyDB.dock = nil; if ns.ResetScales then ns.ResetScales() end; if P.mode == "alone" then ns.ShowAlone() elseif P.host then P:ClearAllPoints(); P:SetPoint("TOPLEFT", P.host, "TOPRIGHT", 40, 0) end end)
tipOn(reset, "Reset window", "Puts the panel back where it docks by default, at 100% size.")
L.y = L.y - ROW_H
-- where the panel opens by itself (UI.lua profShow / ahShow / trainerUpdate); off = only its button, /craftify or the minimap
header(L, "Opens by itself")
do
    local t3 = math.floor(COL_W / 3)
    local function auto(key, name, x, w)
        local b = checkbox(L, name, function() return CraftifyDB[key] ~= false end,
            function(v) if v then CraftifyDB[key] = nil else CraftifyDB[key] = false end end, x, w)
        tipOn(b, "Opens by itself", "Ticked: Craftify opens next to this window by itself. Unticked: it stays shut until you click its button (the profession window and the auction keep one), the minimap button or type /craftify.")
    end
    auto("autoProf", "Professions", 0, t3); auto("autoAH", "Auction", t3, t3); auto("autoTrainer", "Trainers", t3 * 2, COL_W - t3 * 2)
    L.y = L.y - ROW_H
end
-- Guidance
header(R, "Guidance")
checkbox(R, "Quest arrow", function() return CraftifyDB.nav ~= false end, -- the arrow to the trainer or vendor the quest sends you to (Nav.lua)
    function(v) if v then CraftifyDB.nav = nil else CraftifyDB.nav = false end end)
checkbox(R, "Quest progress on screen", function() return CraftifyDB.questMsgs ~= false end, -- "Linen Cloth: 3/5" in yellow
    function(v) if v then CraftifyDB.questMsgs = nil else CraftifyDB.questMsgs = false end end)
-- the game's friendly name plates, by your click. Your choice is kept here too: a client without one of the CVars (or a
-- click in combat, when CVars can't change) used to leave the box stuck; the choice is applied after combat
local npc = checkbox(R, "? over NPCs", function()
        if CraftifyDB.npcPlates ~= nil then return CraftifyDB.npcPlates end
        return ns.FriendlyPlates and ns.FriendlyPlates()
    end,
    function(v)
        CraftifyDB.npcPlates = v and true or false
        if InCombatLockdown() then ns.platesPending = true elseif ns.FriendlyPlates then ns.FriendlyPlates(v) end
    end)
tipOn(npc, "? over NPCs", "Shows the game's friendly name plates, so the violet \"?\" can stand over the NPC the quest sends you to.")
-- after combat only a click that combat blocked is applied, once; the player's own plate switches (Shift+V, game options)
-- are never forced back
local regen = CreateFrame("Frame")
regen:RegisterEvent("PLAYER_REGEN_ENABLED")
function ns.PlatesAfterCombat()
    if not ns.platesPending then return end
    ns.platesPending = nil
    if CraftifyDB and CraftifyDB.npcPlates ~= nil and ns.FriendlyPlates then ns.Try("plates", ns.FriendlyPlates, CraftifyDB.npcPlates) end
end
regen:SetScript("OnEvent", function() ns.PlatesAfterCombat() end)
local ench = checkbox(R, "\"Enchant, no question\" button", function() return CraftifyDB.enchantBtn == true end, -- off by default (review)
    function(v) CraftifyDB.enchantBtn = v or nil; if ns.EnchantButtonUpdate then ns.Try("enchant button", ns.EnchantButtonUpdate) end end)
tipOn(ench, "Enchant, no question", "Click: Enchant. When the game asks to replace the enchant, click again: Yes. Same item over and over for skill, no mouse travel. Never answers any other question.")
-- Announce (Announce.lua: guild, party, raid only; never say, yell or channels)
header(R, "Announce")
local third = math.floor(COL_W / 3)
checkbox(R, "Guild", function() return ns.AnnounceSettings().guild end, function(v) ns.AnnounceSettings().guild = v end, 0, third)
checkbox(R, "Party", function() return ns.AnnounceSettings().party end, function(v) ns.AnnounceSettings().party = v end, third, third)
checkbox(R, "Raid", function() return ns.AnnounceSettings().raid end, function(v) ns.AnnounceSettings().raid = v end, third * 2, COL_W - third * 2)
R.y = R.y - ROW_H
dropdown(R, "Recipes", { { 4, "Epic only" }, { 3, "Rare+" } },
    function(k) return (ns.AnnounceSettings().minQ or 4) == k end, function(k) ns.AnnounceSettings().minQ = k end)
checkbox(R, "Always in English", function() return ns.AnnounceSettings().english end, function(v) ns.AnnounceSettings().english = v end)
checkbox(R, "Achievement toasts", function() return CraftifyDB.achToasts ~= false end, -- Achievements.lua, on by default
    function(v) if v then CraftifyDB.achToasts = nil else CraftifyDB.achToasts = false end end)
-- Legacy talents with an extra result (Profit.lua LEGACY_EXTRA): "Auto" reads the rank from the game when it can; no
-- header of its own (the window stays under 330 px)
for line, t in pairs(ns.LEGACY_EXTRA or {}) do
    local list = { { "auto", "Auto" } }
    for k = 0, t.max do list[#list + 1] = { k, k .. "/" .. t.max } end
    dropdown(R, t.name, list, function(k) local v = CraftifyDB.legacy and CraftifyDB.legacy[line]; return (type(v) == "number" and v or "auto") == k end,
        function(k) CraftifyDB.legacy = CraftifyDB.legacy or {}; CraftifyDB.legacy[line] = k ~= "auto" and k or nil; ns.PricesChanged() end)
end

-- About: one line, the longer words in its tooltip
local body = math.min(L.y, R.y) - 6
local foot = S:CreateTexture(nil, "ARTWORK"); foot:SetHeight(1); foot:SetColorTexture(1, 1, 1, 0.12)
foot:SetPoint("TOPLEFT", 16, body); foot:SetPoint("TOPRIGHT", -16, body)
local about = CreateFrame("Frame", nil, S); about:SetPoint("TOPLEFT", 16, body - 4); about:SetPoint("TOPRIGHT", -16, body - 4); about:SetHeight(18); about:EnableMouse(true)
local ver = (C_AddOns and C_AddOns.GetAddOnMetadata and ns.safe(C_AddOns.GetAddOnMetadata, ADDON, "Version")) or (GetAddOnMetadata and ns.safe(GetAddOnMetadata, ADDON, "Version")) or ""
S.about = fs(about, "GameFontDisableSmall", COL_W * 2 + 18); S.about:SetPoint("LEFT")
S.about:SetText((type(ver) == "string" and ver ~= "" and "Craftify " .. ver or "Craftify") .. "  ·  /craftify  ·  /craftify fish  ·  /craftify fishmap")
tipOn(about, "About", "The cheapest way to level a profession, today's best orders and fishing. Information only: it never buys, crafts or posts for you. Data: the game, VMaNGOS (GPL-2.0), LibCrafts (MIT) and your auction checks.")
about:HookScript("OnEnter", function() if GameTooltip:IsOwned(about) then GameTooltip:AddLine(ns.COPYRIGHT, 0.6, 0.6, 0.6, true); GameTooltip:Show() end end) -- authorship
S:SetHeight(-body + 4 + 18 + 10)

function S.Refresh() for _, c in ipairs(controls) do c.refresh() end end
S.controls = controls -- the offline test clicks every one
S:SetScript("OnShow", function() S.Refresh() end)
P.gear:SetScript("OnClick", function() S:SetShown(not S:IsShown()) end)
