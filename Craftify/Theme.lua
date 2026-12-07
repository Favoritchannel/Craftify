-- Craftify. Copyright (c) 2026 Favoritchannel. License: GPL-2.0-or-later (see LICENSE and NOTICE).
-- Three looks for Craftify: Obsidian (dark glass, titan runes, gold + teal),
-- Leather (tooled leather, gold, red buttons), Arcane (night sky, violet + gold). Own art (generated locally, see
-- tools/make_panel_art.py), own fonts (Philosopher for titles, PT Sans for text; both OFL, full Cyrillic),
-- rounded boxes from one sliced texture. UI.lua asks for skinned pieces here; ns.ApplyTheme() repaints them all.
local ADDON, ns = ...
local M = "Interface\\AddOns\\" .. ADDON .. "\\media\\"

-- T6: a font per language, CraftifyDB.font = { en =, ru =, ua = } (nil = "craftify", today's look). The others ship
-- with every client (LibSharedMedia's coverage table; Forever's Fonts\ cache holds FRIZQT__ and FRIZQT___CYR): RU/UA
-- get the _CYR files, EN the Latin-1 ones (FRIZQT___CYR has no "·" or accents). Same sizes for every font.
ns.FONTS = {
    craftify = { label = "Craftify (PT Sans)", head = M .. "fonts\\Philosopher-Bold.ttf", body = M .. "fonts\\PTSans-Regular.ttf", bold = M .. "fonts\\PTSans-Bold.ttf" },
    friz = { label = "Friz Quadrata", en = "Fonts\\FRIZQT__.TTF", cyr = "Fonts\\FRIZQT___CYR.TTF" },
    arialn = { label = "Arial Narrow", en = "Fonts\\ARIALN.TTF", cyr = "Fonts\\ARIALN.TTF" },
    morpheus = { label = "Morpheus", en = "Fonts\\MORPHEUS.TTF", cyr = "Fonts\\MORPHEUS_CYR.TTF" },
    skurri = { label = "Skurri", en = "Fonts\\SKURRI.TTF", cyr = "Fonts\\SKURRI_CYR.TTF" },
}
ns.FONT_ORDER = { "craftify", "friz", "arialn", "morpheus", "skurri" }
function ns.FontKey(lang)
    local k = CraftifyDB and CraftifyDB.font and CraftifyDB.font[lang or ns.Lang()]
    return ns.FONTS[k or ""] and k or "craftify"
end
ns.FONT = {}
-- a font must draw every letter its language needs, or its text shows boxes / nothing. The letters each
-- language uses beyond A-Z, plus the signs Craftify prints ("—", "×" in counts)
ns.LANG_LETTERS = { en = "—×", ru = "ЖЩЫЁжщыё—×", ua = "ІЇЄҐіїєґ—×", de = "ÄÖÜäöüß—×", fr = "éèêàçôûœ—×", es = "ñáéíóú¿¡—×", pt = "ãõçáéâêó—×" }
ns.CYR_LANGS = { ru = true, ua = true }
-- nil = the font draws them all (or can't be measured yet: a font still loading measures 0), else the first missing letter.
-- A missing letter measures 0 or exactly like a private-use sign (the client's "no glyph" box)
function ns.FontMissing(file, letters)
    if not (UIParent and UIParent.CreateFontString) then return nil end
    ns.fontProbe = ns.fontProbe or UIParent:CreateFontString(nil, "BACKGROUND") -- (the offline test swaps in a fake)
    local probe = ns.fontProbe
    if not probe:SetFont(file, 14, "") then return "?" end
    local function w(s) probe:SetText(s); local v = probe:GetUnboundedStringWidth(); return type(v) == "number" and v or 0 end
    if w("Hamburg") <= 0 then return nil end -- not loaded yet: measured again at the next font change
    local box = w("\238\128\128")
    for ch in letters:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        local v = w(ch)
        if v <= 0 or (box > 0 and math.abs(v - box) < 0.01) then return ch end
    end
    return nil
end
ns.fontFallback = nil -- { lang, font key, letter }: the chosen font lacked a letter, PT Sans is used for that language
local function pickFont()
    local lang = ns.Lang and ns.Lang() or "en"
    local key = ns.FontKey(lang)
    local d = ns.FONTS[key]
    local file = d[ns.CYR_LANGS[lang] and "cyr" or "en"]
    ns.fontFallback = nil
    if file then
        local miss = ns.FontMissing(file, ns.LANG_LETTERS[lang] or "")
        if miss then ns.fontFallback = { lang, key, miss }; d, file = ns.FONTS.craftify, nil end
    end
    ns.FONT.head, ns.FONT.body, ns.FONT.bold = file or d.head, file or d.body, file or d.bold
end
pickFont()
-- the game's font objects -> our face and size (the object keeps its colour)
local FONT_MAP = {
    GameFontNormalLarge = { "head", 19 }, GameFontHighlightLarge = { "bold", 24 }, GameFontNormal = { "bold", 13 },
    GameFontHighlight = { "body", 13 }, GameFontNormalSmall = { "bold", 11.5 }, GameFontHighlightSmall = { "body", 11.5 },
    GameFontDisableSmall = { "body", 11 },
}
local skinned = setmetatable({}, { __mode = "k" }) -- our own font strings: [f] = { face, size }, re-set by ApplyFont
function ns.SetOwnFont(f, face, size)
    skinned[f] = { face, size }
    pcall(f.SetFont, f, ns.FONT[face], size, "")
end
function ns.SkinFont(f, objName)
    local m = FONT_MAP[objName or ""] or { "body", 13 }
    ns.SetOwnFont(f, m[1], m[2])
    pcall(f.SetShadowOffset, f, 1, -1); pcall(f.SetShadowColor, f, 0, 0, 0, 0.85) -- readable over any background
end
function ns.ApplyFont() -- the language's font on every font string we skinned (never a Blizzard font object)
    pickFont()
    for f, m in pairs(skinned) do pcall(f.SetFont, f, ns.FONT[m[1]], m[2], "") end
end

ns.THEMES = {
    obsidian = { label = "Obsidian", bg = "bg_obsidian", popup = { 0.07, 0.07, 0.09, 0.97 }, shade = { 0.04, 0.04, 0.06, 0.35 }, edge = { 0.91, 0.77, 0.42, 0.55 },
        card = { 1, 1, 1, 0.045 }, cardEdge = { 1, 1, 1, 0.10 }, art = { 0.45, 0.88, 0.86, 0.16 },
        btn = { 1, 1, 1, 0.08 }, btnEdge = { 1, 1, 1, 0.20 }, btnText = { 0.93, 0.90, 0.85 },
        seg = { 1, 1, 1, 0.10 }, segOn = { 0.91, 0.77, 0.42, 0.30 }, segOnText = { 1, 0.90, 0.60 }, segText = { 0.86, 0.82, 0.75 },
        bar = { 0.91, 0.77, 0.42 }, goal = { 0.50, 0.86, 0.82 }, track = { 1, 1, 1, 0.07 }, thumb = { 0.91, 0.77, 0.42, 0.9 }, ring = { 0.91, 0.77, 0.42 } },
    leather = { label = "Leather", bg = "bg_leather", popup = { 0.13, 0.09, 0.06, 0.97 }, shade = { 0.08, 0.05, 0.03, 0.30 }, edge = { 0.85, 0.70, 0.36, 0.95 },
        card = { 0, 0, 0, 0.38 }, cardEdge = { 0.45, 0.33, 0.16, 1 }, art = { 0.96, 0.80, 0.45, 0.18 },
        btn = { 0.45, 0.11, 0.06, 1 }, btnEdge = { 0.85, 0.70, 0.36, 1 }, btnText = { 1, 0.86, 0.64 },
        seg = { 0.24, 0.16, 0.10, 0.95 }, segOn = { 0.55, 0.15, 0.08, 1 }, segOnText = { 1, 0.88, 0.60 }, segText = { 0.92, 0.84, 0.68 },
        bar = { 0.95, 0.80, 0.45 }, goal = { 0.56, 0.85, 1 }, track = { 0, 0, 0, 0.45 }, thumb = { 0.85, 0.70, 0.36, 1 }, ring = { 0.85, 0.70, 0.36 } },
    arcane = { label = "Arcane", bg = "bg_arcane", popup = { 0.06, 0.07, 0.11, 0.97 }, shade = { 0.03, 0.03, 0.06, 0.30 }, edge = { 1, 1, 1, 0.14 },
        card = { 1, 1, 1, 0.06 }, cardEdge = { 1, 1, 1, 0.04 }, art = { 0.66, 0.56, 1, 0.20 },
        btn = { 1, 1, 1, 0.10 }, btnEdge = { 1, 1, 1, 0.06 }, btnText = { 0.90, 0.93, 0.97 },
        seg = { 1, 1, 1, 0.08 }, segOn = { 0.47, 0.36, 0.92, 0.95 }, segOnText = { 1, 1, 1 }, segText = { 0.74, 0.77, 0.86 }, -- selected = arcane violet + white text
        bar = { 0.52, 0.40, 0.96 }, goal = { 0.30, 0.74, 0.88 }, track = { 1, 1, 1, 0.08 }, thumb = { 0.64, 0.84, 1, 0.9 }, ring = { 0.66, 0.56, 1 } },
}
function ns.ThemeKey() local k = CraftifyDB and CraftifyDB.theme; return ns.THEMES[k or ""] and k or "arcane" end -- Arcane until you pick another
function ns.Theme() return ns.THEMES[ns.ThemeKey()] end

-- a rounded box behind a frame: one 64 px texture sliced 16/16/16/16 (corners stay round at any size)
local function sliceM(t, m)
    if t.SetTextureSliceMargins then pcall(t.SetTextureSliceMargins, t, m, m, m, m); if Enum and Enum.UITextureSliceMode then pcall(t.SetTextureSliceMode, t, Enum.UITextureSliceMode.Stretched) end end
end
local function roundTex(f, file, layer, sub)
    local t = f:CreateTexture(nil, layer, nil, sub)
    if t.SetTextureSliceMargins then t:SetTexture(M .. file) else t:SetTexture("Interface\\Buttons\\WHITE8x8") end -- no slicing: square corners
    sliceM(t, 16); t:SetAllPoints()
    return t
end
local function color(t, c) if t and c then t:SetVertexColor(c[1], c[2], c[3], c[4] or 1) end end
-- depth, the way game UIs get it: a soft shadow under a surface, a thin light along its top edge, a gentle gradient
local function shadow(f, size, alpha)
    local t = f:CreateTexture(nil, "BACKGROUND", nil, -8)
    t:SetTexture(M .. "shadow"); sliceM(t, 20)
    t:SetPoint("TOPLEFT", -size, size * 0.6); t:SetPoint("BOTTOMRIGHT", size, -size * 1.3)
    t:SetVertexColor(0, 0, 0, alpha or 0.55)
    return t
end
local function topLight(f, inset, alpha)
    local t = f:CreateTexture(nil, "ARTWORK", nil, 7)
    t:SetColorTexture(1, 1, 1, alpha or 0.07); t:SetHeight(1)
    t:SetPoint("TOPLEFT", inset or 8, -1); t:SetPoint("TOPRIGHT", -(inset or 8), -1)
    return t
end
-- a fill colour as a vertical gradient: lighter at the top, darker at the bottom (flat colour without the API)
local function gradient(t, c, k)
    if not (t and c) then return end
    local a = c[4] or 1
    if t.SetGradient and CreateColor then
        local ok = pcall(t.SetGradient, t, "VERTICAL", CreateColor(c[1] * k, c[2] * k, c[3] * k, a * (k < 1 and 1 or 0.7)), CreateColor(math.min(1, c[1] * (2 - k)), math.min(1, c[2] * (2 - k)), math.min(1, c[3] * (2 - k)), math.min(1, a * 1.25)))
        if ok then return end
    end
    color(t, c)
end
ns.Gradient = gradient
function ns.SoftHighlight(f) -- rows: a rounded, quiet hover instead of the quest-log stripe
    local t = f:CreateTexture(nil, "HIGHLIGHT"); t:SetTexture(M .. "rr"); sliceM(t, 16); t:SetAllPoints(); t:SetVertexColor(1, 1, 1, 0.06)
    return t
end
function ns.PillTex(t) t:SetTexture(M .. "pill"); sliceM(t, 6) end
function ns.RoundBox(f, layer)
    if rawget(f, "rbFill") then return end
    if f.SetBackdrop then pcall(f.SetBackdrop, f, nil) end
    f.rbFill = roundTex(f, "rr", layer or "BACKGROUND", -6)
    f.rbEdge = roundTex(f, "rre", layer or "BACKGROUND", -5)
end

local cards, buttons, panels = {}, {}, {}
-- a card; accent = the colour the old art gave its border (NOW card gold, fishing blue, hints teal) or nil
function ns.SkinCard(f, accent)
    ns.RoundBox(f)
    if not rawget(f, "cardShadow") then f.cardShadow = shadow(f, 5, 0.45); f.cardLight = topLight(f, 10, 0.06) end
    f.cardAccent = accent
    cards[#cards + 1] = f
    ns.PaintCard(f)
end
function ns.PaintCard(f)
    local th, a = ns.Theme(), rawget(f, "cardAccent")
    if a then gradient(f.rbFill, { a[1], a[2], a[3], 0.10 }, 0.55); color(f.rbEdge, { a[1], a[2], a[3], 0.6 })
    else gradient(f.rbFill, th.card, 0.6); color(f.rbEdge, th.cardEdge) end
end

-- a button: rounded pill, our font, a soft highlight; LockHighlight shows "selected" like before
function ns.MakeButton(parent, name)
    local b = CreateFrame("Button", name, parent)
    ns.RoundBox(b, "BACKGROUND")
    local t = b:CreateFontString(nil, "OVERLAY")
    ns.SetOwnFont(t, "bold", 11.5)
    t:SetPoint("LEFT", 6, 0); t:SetPoint("RIGHT", -6, 0); t:SetJustifyH("CENTER"); t:SetWordWrap(false)
    b:SetFontString(t); b.text = t
    local hl = b:CreateTexture(nil, "HIGHLIGHT"); hl:SetTexture(M .. "rr"); sliceM(hl, 16); hl:SetAllPoints(); hl:SetVertexColor(1, 1, 1, 0.12)
    b:SetHighlightTexture(hl)
    b.btnShadow = shadow(b, 3, 0.5); b.btnLight = topLight(b, 6, 0.10)
    pcall(b.SetPushedTextOffset, b, 0, -1)
    b:HookScript("OnMouseDown", function(s) if s.rbFill then s.rbFill:SetAlpha(0.7) end end)
    b:HookScript("OnMouseUp", function(s) if s.rbFill then s.rbFill:SetAlpha(1) end end)
    b:HookScript("OnDisable", function(s) s:SetAlpha(0.45) end)
    b:HookScript("OnEnable", function(s) s:SetAlpha(1) end)
    buttons[#buttons + 1] = b
    ns.PaintButton(b)
    return b
end
function ns.PaintButton(b)
    local th = ns.Theme()
    gradient(b.rbFill, th.btn, 0.6); color(b.rbEdge, th.btnEdge)
    b.text:SetTextColor(th.btnText[1], th.btnText[2], th.btnText[3])
    local x = rawget(b, "xMark"); if x then x:SetVertexColor(th.btnText[1], th.btnText[2], th.btnText[3]) end
end
-- a close button: its X is a texture, never a font glyph
function ns.CloseButton(parent, w, h)
    local b = ns.MakeButton(parent); b:SetSize(w, h)
    local x = b:CreateTexture(nil, "OVERLAY"); x:SetTexture(M .. "close_x"); x:SetSize(math.min(w, h) - 8, math.min(w, h) - 8); x:SetPoint("CENTER")
    b.xMark = x; ns.PaintButton(b)
    return b
end

-- a tab in the segmented control
function ns.SkinSeg(b)
    ns.RoundBox(b)
    if not rawget(b, "segShadow") then b.segShadow = shadow(b, 3, 0.45); b.segLight = topLight(b, 6, 0.09) end
end
function ns.PaintSeg(b, on)
    local key = ns.ThemeKey() .. (on and "+" or "-")
    if rawget(b, "segPainted") == key then return end -- every render repaints the tabs: only a change does work
    b.segPainted = key
    local th = ns.THEMES[ns.ThemeKey()]
    if on then gradient(b.rbFill, th.segOn, 0.65) else gradient(b.rbFill, th.seg, 0.7) end
    color(b.rbEdge, { th.edge[1], th.edge[2], th.edge[3], on and 0.85 or 0.28 }) -- every tab has an edge: it reads as a button
    local c = on and th.segOnText or th.segText
    local t = rawget(b, "text"); if t then t:SetTextColor(c[1], c[2], c[3]) end
end

-- the window: theme picture (rounded by a mask), a shade for the text, the edge, and a profession engraving
function ns.SkinPanel(f, noArt, popup)
    if f.SetBackdrop then pcall(f.SetBackdrop, f, nil) end
    local th = {}
    th.bg = f:CreateTexture(nil, "BACKGROUND", nil, -8); th.bg:SetPoint("TOPLEFT", 1, -1); th.bg:SetPoint("BOTTOMRIGHT", -1, 1)
    if f.CreateMaskTexture then
        local mk = f:CreateMaskTexture(); mk:SetTexture(M .. "mask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE"); mk:SetAllPoints(th.bg)
        pcall(th.bg.AddMaskTexture, th.bg, mk)
    end
    th.shade = roundTex(f, "rr", "BACKGROUND", -7)
    th.edge = roundTex(f, "rre", "BORDER", 7)
    th.inner = roundTex(f, "rre", "BORDER", 6); th.inner:ClearAllPoints(); th.inner:SetPoint("TOPLEFT", 3, -3); th.inner:SetPoint("BOTTOMRIGHT", -3, 3)
    th.drop = shadow(f, 16, 0.65)
    th.headBand = f:CreateTexture(nil, "BACKGROUND", nil, -6); th.headBand:SetTexture("Interface\\Buttons\\WHITE8x8")
    th.headBand:SetPoint("TOPLEFT", 3, -3); th.headBand:SetPoint("TOPRIGHT", -3, -3); th.headBand:SetHeight(90)
    th.footBand = f:CreateTexture(nil, "BACKGROUND", nil, -6); th.footBand:SetTexture("Interface\\Buttons\\WHITE8x8")
    th.footBand:SetPoint("BOTTOMLEFT", 3, 3); th.footBand:SetPoint("BOTTOMRIGHT", -3, 3); th.footBand:SetHeight(64)
    th.art = f:CreateTexture(nil, "BACKGROUND", nil, -4); th.art:SetSize(230, 230); th.art:SetPoint("BOTTOMRIGHT", -14, 54)
    if noArt then th.art:Hide() end
    th.popup = popup
    f.th = th
    panels[#panels + 1] = f
    ns.PaintPanel(f)
end
function ns.PaintPanel(f)
    local th, t = ns.Theme(), f.th
    t.bg:SetTexture(M .. th.bg)
    color(t.shade, th.shade); color(t.edge, th.edge); color(t.art, th.art)
    color(t.inner, { 0, 0, 0, 0.5 })
    if t.headBand.SetGradient and CreateColor then -- darker behind the title, fading into the picture
        pcall(t.headBand.SetGradient, t.headBand, "VERTICAL", CreateColor(0, 0, 0, 0), CreateColor(0, 0, 0, 0.5))
        pcall(t.footBand.SetGradient, t.footBand, "VERTICAL", CreateColor(0, 0, 0, 0.55), CreateColor(0, 0, 0, 0))
    else t.headBand:SetVertexColor(0, 0, 0, 0.25); t.footBand:SetVertexColor(0, 0, 0, 0.25) end
    if t.popup then t.bg:Hide(); gradient(t.shade, th.popup, 0.8); t.footBand:Hide() end
end
-- the engraving of the profession on show (art_<kit>.tga, white lines tinted by the theme)
local ART = { [171] = "alchemy", [164] = "blacksmithing", [333] = "enchanting", [202] = "engineering", [165] = "leatherworking",
              [197] = "tailoring", [185] = "cooking", [129] = "firstaid", [356] = "fishing" }
function ns.SetPanelArt(f, line)
    if not f.th then return end
    local kit = ART[line or 0] or "overview"
    if f.th.artKit ~= kit then f.th.artKit = kit; f.th.art:SetTexture(M .. "art_" .. kit) end
end

ns.themeHooks = {} -- extra repaint steps UI.lua adds (bar, scroll bar, ring)
function ns.ApplyTheme()
    ns.ApplyFont()
    for _, f in ipairs(panels) do pcall(ns.PaintPanel, f) end
    for _, f in ipairs(cards) do pcall(ns.PaintCard, f) end
    for _, b in ipairs(buttons) do pcall(ns.PaintButton, b) end
    for _, fn in ipairs(ns.themeHooks) do pcall(fn, ns.Theme()) end
end

-- The corner grip: drag = zoom the whole window 70-150 %, right-click = 100 %.
-- Zoom, not stretch: the columns are fixed widths and a stretched window would break them. CraftifyDB.scale[key] is the
-- player's factor on top of the window's own base scale (f.baseScale: the docked panel shrinks to fit the screen).
local grips = {}
function ns.UserScale(key)
    local s = CraftifyDB and CraftifyDB.scale and CraftifyDB.scale[key]
    return type(s) == "number" and s or 1
end
local function nums(...) for i = 1, select("#", ...) do if type((select(i, ...))) ~= "number" then return false end end return true end
function ns.AddScaleGrip(f, key, idle)
    local g = CreateFrame("Button", nil, f)
    g:SetSize(16, 16); g:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -3, 3); g:SetFrameLevel((tonumber(f:GetFrameLevel()) or 1) + 20)
    g:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    g:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    g:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    g:RegisterForClicks("RightButtonUp")
    local function base() local b = rawget(f, "baseScale"); return type(b) == "number" and b or 1 end
    local function corner() -- the top-left corner in screen units
        local l, t, e = f:GetLeft(), f:GetTop(), f:GetEffectiveScale()
        if nums(l, t, e) then return l * e, t * e end
    end
    local function apply(u, L, T) -- the top-left corner stays where it is on screen
        u = math.max(0.7, math.min(1.5, u))
        CraftifyDB.scale = CraftifyDB.scale or {}
        CraftifyDB.scale[key] = math.abs(u - 1) > 0.01 and u or nil
        f:SetScale(base() * ns.UserScale(key))
        local e = f:GetEffectiveScale()
        if nums(L, T, e) and e > 0 then f:ClearAllPoints(); f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", L / e, T / e) end
    end
    local function done() -- the window saves its place its own way; the quest buttons beside the tracker follow
        local fn = f:GetScript("OnDragStop"); if fn then fn(f) end
        if ns.QuestButtonsDirty then ns.QuestButtonsDirty() end
    end
    local function fade() g:SetAlpha((g.drag or f:IsMouseOver()) and 1 or idle) end
    g:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" or InCombatLockdown() then return end -- the quest buttons sit beside the tracker: no move in combat
        local L, T = corner()
        local p = f:GetParent()
        local w, h, pe = f:GetWidth(), f:GetHeight(), p and p:GetEffectiveScale()
        if not (L and nums(w, h, pe) and w > 0 and h > 0 and pe > 0) then return end
        g.drag = true
        g:SetScript("OnUpdate", function()
            local cx, cy = GetCursorPosition()
            if not nums(cx, cy) then return end
            local eff = ((cx - L) / w + (T - cy) / h) / 2 -- the bottom-right corner follows the cursor
            apply(eff / (pe * base()), L, T)
        end)
    end)
    g:SetScript("OnMouseUp", function()
        if not g.drag then return end
        g.drag = nil; g:SetScript("OnUpdate", nil); done(); fade()
    end)
    local function reset() if InCombatLockdown() then return end; local L, T = corner(); apply(1, L, T); done() end
    g:SetScript("OnClick", reset)
    g:SetScript("OnEnter", function(s)
        fade(); GameTooltip:SetOwner(s, "ANCHOR_RIGHT"); GameTooltip:AddLine("Craftify")
        GameTooltip:AddLine(ns.Tr("Drag: zoom the window. Right-click: back to 100%."), 1, 1, 1); GameTooltip:Show()
    end)
    g:SetScript("OnLeave", function() fade(); GameTooltip:Hide() end)
    f:HookScript("OnEnter", fade); f:HookScript("OnLeave", fade)
    f:SetScale(base() * ns.UserScale(key)); fade()
    grips[key] = reset
    return g
end
function ns.ResetScales() for _, fn in pairs(grips) do fn() end end
