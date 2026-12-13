-- Craftify. Copyright (c) 2026 Favoritchannel. License: GPL-2.0-or-later (see LICENSE and NOTICE).
-- Craftify achievements, the screen side: the medal button in the panel header, the badge window (locked = grey,
-- progress bars, tooltips, Share on the unlocked ones) and the unlock toast (our frame in the game's alert style).
-- Lives here because UI.lua is at Lua's 200-locals limit. Painted by the current theme (Theme.lua).
local _, ns = ...
local P = ns.Panel
local GOLD = { 1, 0.82, 0.25 }
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local COLS, TILE_W, TILE_H, GAP, BAR_W = 6, 96, 86, 4, 76

local function fs(parent, font, w, wrap)
    local f = parent:CreateFontString(nil, "OVERLAY", font)
    ns.SkinFont(f, font); f:SetWordWrap(wrap and true or false)
    if w then f:SetWidth(w) end
    return f
end
local function sound()
    local k = SOUNDKIT and (SOUNDKIT.UI_ACHIEVEMENT_TOAST or SOUNDKIT.IG_QUEST_LIST_COMPLETE)
    if k then pcall(PlaySound, k) end
end

-- ---------- the window ----------
local A = CreateFrame("Frame", "CraftifyAchievements", UIParent)
local rows = math.ceil(#ns.ACH / COLS)
A:SetSize(32 + COLS * TILE_W + (COLS - 1) * GAP, 52 + rows * (TILE_H + GAP) + 40)
A:SetPoint("CENTER", 0, 30); A:SetFrameStrata("MEDIUM"); A:SetToplevel(true); A:EnableMouse(true); A:SetMovable(true); A:SetClampedToScreen(true)
A:RegisterForDrag("LeftButton"); A:SetScript("OnDragStart", A.StartMoving); A:SetScript("OnDragStop", A.StopMovingOrSizing); A:Hide()
ns.SkinPanel(A, true)
if UISpecialFrames then table.insert(UISpecialFrames, "CraftifyAchievements") end
A.title = fs(A, "GameFontNormalLarge", 300); A.title:SetPoint("TOPLEFT", 16, -14); A.title:SetJustifyH("LEFT")
A.count = fs(A, "GameFontHighlightSmall", 160); A.count:SetPoint("TOPRIGHT", -46, -20); A.count:SetJustifyH("RIGHT")
local x = ns.CloseButton(A, 24, 22); x:SetPoint("TOPRIGHT", -12, -12); x:SetScript("OnClick", function() A:Hide() end)

A.tiles = {}
local function buildTiles() -- on the first open, not at login (~14 frames and textures a badge)
if A.tiles[1] then return end
for i, d in ipairs(ns.ACH) do
    local t = CreateFrame("Frame", nil, A); t:SetSize(TILE_W, TILE_H); t:EnableMouse(true)
    t:SetPoint("TOPLEFT", 16 + ((i - 1) % COLS) * (TILE_W + GAP), -48 - math.floor((i - 1) / COLS) * (TILE_H + GAP))
    ns.SkinCard(t)
    t.icon = t:CreateTexture(nil, "ARTWORK"); t.icon:SetSize(32, 32); t.icon:SetPoint("TOP", 0, -6); t.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    t.name = fs(t, "GameFontHighlightSmall", TILE_W - 6, true); t.name:SetMaxLines(2); t.name:SetJustifyH("CENTER"); t.name:SetPoint("TOP", t.icon, "BOTTOM", 0, -3)
    t.track = t:CreateTexture(nil, "ARTWORK"); t.track:SetSize(BAR_W, 9); t.track:SetPoint("BOTTOM", 0, 6); t.track:SetColorTexture(1, 1, 1, 0.08)
    t.fill = t:CreateTexture(nil, "ARTWORK", nil, 1); t.fill:SetHeight(9); t.fill:SetPoint("LEFT", t.track, "LEFT")
    t.num = fs(t, "GameFontDisableSmall", BAR_W); t.num:SetJustifyH("CENTER"); t.num:SetPoint("CENTER", t.track, "CENTER", 0, 0)
    t.share = ns.MakeButton(t); t.share:SetSize(20, 16); t.share:SetPoint("TOPRIGHT", -3, -3)
    local si = t.share:CreateTexture(nil, "ARTWORK"); si:SetSize(12, 12); si:SetPoint("CENTER"); si:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-Chat-Up")
    t.share:SetScript("OnClick", function() ns.AchShare(d.id) end)
    t.share:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:AddLine(ns.Tr("Share"))
        GameTooltip:AddLine(ns.AchShareLine(d.id), 1, 1, 1, true); GameTooltip:Show()
    end)
    t.share:SetScript("OnLeave", function() GameTooltip:Hide() end)
    t:SetScript("OnEnter", function(self)
        local got = CraftifyDB.ach and CraftifyDB.ach[d.id]
        local hidden = d.secret and not got
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(hidden and ns.Tr("Secret") or ns.AchName(d), GOLD[1], GOLD[2], GOLD[3])
        GameTooltip:AddLine(hidden and ns.Tr("Keep crafting to find out.") or string.format(ns.Tr(d.desc), d.goal), 1, 1, 1, true)
        if got then GameTooltip:AddLine(string.format(ns.Tr("Unlocked %s by %s"), date("%Y-%m-%d", got.t), tostring(got.char)), 0.6, 0.9, 0.6, true) end
        GameTooltip:Show()
    end)
    t:SetScript("OnLeave", function() GameTooltip:Hide() end)
    A.tiles[i] = t
end
end

-- footer: where Share posts (a click only); the whisper name box shows for Whisper
local foot = fs(A, "GameFontNormalSmall", 70); foot:SetPoint("BOTTOMLEFT", 16, 16)
A.chans = {}
local CHANS = { { "GUILD", "Guild" }, { "PARTY", "Party" }, { "SAY", "Say" }, { "WHISPER", "Whisper" } }
local prev
for i, c in ipairs(CHANS) do
    local b = CreateFrame("Button", nil, A); b:SetSize(76, 18); ns.SkinSeg(b)
    if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("BOTTOMLEFT", 90, 14) end
    b.text = fs(b, "GameFontHighlightSmall", 70); b.text:SetJustifyH("CENTER"); b.text:SetPoint("CENTER")
    b.key, b.label = c[1], c[2]
    b:SetScript("OnClick", function() CraftifyDB.achChan = c[1]; ns.AchRender() end)
    A.chans[i] = b; prev = b
end
A.whisper = CreateFrame("EditBox", nil, A, "InputBoxTemplate"); A.whisper:SetSize(120, 18); A.whisper:SetPoint("LEFT", prev, "RIGHT", 12, 0)
A.whisper:SetAutoFocus(false); A.whisper:SetMaxLetters(48)
A.whisper:SetScript("OnTextChanged", function(self) CraftifyDB.achWhisper = self:GetText() end)
A.whisper:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
A.whisper:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

function ns.AchRender()
    if not CraftifyDB then return end
    buildTiles()
    local th, got, g, n = ns.Theme(), CraftifyDB.ach or {}, ns.AchAggregate(), 0
    A.title:SetText(ns.Tr("Achievements"))
    for i, d in ipairs(ns.ACH) do
        local t, u = A.tiles[i], got[d.id]
        local hidden = d.secret and not u
        if u then n = n + 1 end
        t.icon:SetTexture(hidden and QUESTION or d.icon); t.icon:SetDesaturated(not u); t.icon:SetAlpha(u and 1 or 0.5)
        t.name:SetText(hidden and ns.Tr("Secret") or ns.AchName(d))
        if u then t.name:SetTextColor(1, 1, 1) else t.name:SetTextColor(0.62, 0.62, 0.66) end
        ns.PaintCard(t)
        if u then t.rbEdge:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], 0.75) end
        local v = math.min(ns.AchProgress(d, g), d.goal)
        local bar = d.goal > 1 and not hidden
        t.track:SetShown(bar); t.num:SetShown(bar)
        t.fill:SetShown(bar and v > 0)
        if bar then
            t.fill:SetWidth(math.max(1, BAR_W * v / d.goal)); t.fill:SetColorTexture(th.bar[1], th.bar[2], th.bar[3], 0.9)
            t.num:SetText(v .. " / " .. d.goal)
        end
        t.share:SetShown(u ~= nil)
    end
    A.count:SetText(string.format(ns.Tr("%d / %d unlocked"), n, #ns.ACH))
    foot:SetText(ns.Tr("Share to:"))
    local cur = CraftifyDB.achChan or "GUILD"
    for _, b in ipairs(A.chans) do b.text:SetText(ns.Tr(b.label)); ns.PaintSeg(b, b.key == cur) end
    A.whisper:SetShown(cur == "WHISPER")
    if cur == "WHISPER" and (CraftifyDB.achWhisper or "") == "" then -- your target, if it is a player
        local tn = UnitIsPlayer and ns.safe(UnitIsPlayer, "target") and ns.safe(UnitName, "target")
        if tn then CraftifyDB.achWhisper = tn end
    end
    if cur == "WHISPER" and A.whisper:GetText() ~= (CraftifyDB.achWhisper or "") then A.whisper:SetText(CraftifyDB.achWhisper or "") end
end
function ns.AchShow() if A:IsShown() then ns.AchRender() else A:Show() end end -- OnShow renders
A:SetScript("OnShow", function() ns.Try("achievements ui", ns.AchRender) end)
ns.On(function() if A:IsShown() then ns.Try("achievements ui", ns.AchRender) end end) -- language changes
table.insert(ns.themeHooks, function() if A:IsShown() then ns.AchRender() end end)

-- the medal: a quiet silver outline right after the profession's name, apart from the "All" / Profit / Workshop / gear
-- group. No frame, no gold; 75% until the mouse is on it
local medal = CreateFrame("Button", nil, P); medal:SetSize(18, 18); medal:SetPoint("LEFT", P.title, "RIGHT", 10, 0); medal:SetAlpha(0.75)
local mi = medal:CreateTexture(nil, "ARTWORK"); mi:SetAllPoints(); mi:SetTexture("Interface\\AddOns\\Craftify\\media\\medal")
local mh = medal:CreateTexture(nil, "HIGHLIGHT"); mh:SetAllPoints(); mh:SetTexture("Interface\\AddOns\\Craftify\\media\\medal"); mh:SetBlendMode("ADD"); mh:SetAlpha(0.35)
medal:SetScript("OnClick", function() if A:IsShown() then A:Hide() else ns.AchShow() end end)
medal:SetScript("OnEnter", function(self)
    self:SetAlpha(1)
    local got, n = CraftifyDB and CraftifyDB.ach or {}, 0
    for _, d in ipairs(ns.ACH) do if got[d.id] then n = n + 1 end end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:AddLine(ns.Tr("Achievements"))
    GameTooltip:AddLine(string.format(ns.Tr("%d / %d unlocked"), n, #ns.ACH), 1, 1, 1)
    GameTooltip:AddLine(ns.Tr("Badges for your progress on every character. Share any unlocked one to chat."), 1, 1, 1, true); GameTooltip:Show()
end)
medal:SetScript("OnLeave", function(self) self:SetAlpha(0.75); GameTooltip:Hide() end)
P.achBtn = medal

-- ---------- the toast: one at a time, 5 s each, a click opens the window ----------
local T = CreateFrame("Frame", "CraftifyAchToast", UIParent); T:SetSize(320, 70); T:SetPoint("TOP", 0, -150)
T:SetFrameStrata("HIGH"); T:Hide()
ns.SkinCard(T, GOLD)
local bg = T:CreateTexture(nil, "BACKGROUND", nil, -7); bg:SetPoint("TOPLEFT", 2, -2); bg:SetPoint("BOTTOMRIGHT", -2, 2); bg:SetColorTexture(0.05, 0.04, 0.03, 0.92)
T.icon = T:CreateTexture(nil, "ARTWORK"); T.icon:SetSize(44, 44); T.icon:SetPoint("LEFT", 13, 0); T.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
local ring = T:CreateTexture(nil, "OVERLAY"); ring:SetSize(50, 50); ring:SetPoint("CENTER", T.icon); ring:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.18)
T.head = fs(T, "GameFontNormalSmall", 236); T.head:SetPoint("TOPLEFT", T.icon, "TOPRIGHT", 12, -4); T.head:SetJustifyH("LEFT"); T.head:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
T.name = fs(T, "GameFontNormal", 236, true); T.name:SetMaxLines(2); T.name:SetPoint("TOPLEFT", T.head, "BOTTOMLEFT", 0, -5); T.name:SetJustifyH("LEFT"); T.name:SetTextColor(1, 1, 1)
local queue, token = {}, 0
local function nextToast()
    local q = table.remove(queue, 1)
    if not q then T:Hide(); return end
    T.icon:SetTexture(q[1]); T.head:SetText(q[2]); T.name:SetText(q[3])
    T:Show(); sound()
    token = token + 1
    local mine = token
    C_Timer.After(5, function() if mine == token then nextToast() end end)
end
local function push(icon, head, text)
    queue[#queue + 1] = { icon, head, text }
    if not T:IsShown() then nextToast() end
end
function ns.AchToast(d) push(d.icon, ns.Tr("Achievement unlocked"), ns.AchName(d)) end
function ns.AchToastSummary(n) push("Interface\\PvPRankBadges\\PvPRank09", ns.Tr("Achievements"), string.format(ns.Tr("%d achievements unlocked from your saved progress"), n)) end
-- the toast itself lets clicks through to the world; only its badge
-- icon takes a click, which opens the window
T:EnableMouse(false)
T.hit = CreateFrame("Button", nil, T); T.hit:SetAllPoints(T.icon)
T.hit:SetScript("OnClick", function() token = token + 1; queue = {}; T:Hide(); ns.AchShow() end)
ns.AchToastFrame = T -- the offline test
