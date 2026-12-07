-- Craftify. Copyright (c) 2026 Favoritchannel. License: GPL-2.0-or-later (see LICENSE and NOTICE).
-- The profession report: a quiet silver "i" right after the medal in the panel header opens one window with
-- crafting time (CraftTime.lua), skill points, money (Ledger.lua), cost and time per point, a per-stage table, the
-- materials you hold, plan vs actual from the log's step and stage entries, and the total over your characters.
-- Own file: UI.lua is at Lua's 200-locals limit. Painted by the current theme; scrolls when long.
local _, ns = ...
local P = ns.Panel
local W, ROW_H, HEAD_H = 452, 16, 24
local COLS = { 116, 64, 52, 52, 106 } -- table rows: label + 4 numbers; with 4 gaps of 3 they fit the 406 px body
local SILVER = { 0.80, 0.82, 0.86 }

local function fs(parent, font, w)
    local f = parent:CreateFontString(nil, "OVERLAY", font)
    ns.SkinFont(f, font); f:SetWordWrap(false); f:SetWidth(w)
    return f
end
local M = function(c) return ns.Money(math.floor((c or 0) + 0.5), true) end
local function signed(c) return c >= 0 and M(c) or ("+" .. M(-c)) end -- net spend: a gain shows as +
local function dur(sec) return ns.Duration(sec or 0) end

-- ---------- the window ----------
local R = CreateFrame("Frame", "CraftifyReport", UIParent)
R:SetSize(W, 520); R:SetPoint("CENTER", 40, 20); R:SetFrameStrata("MEDIUM"); R:SetToplevel(true); R:EnableMouse(true)
R:SetMovable(true); R:SetClampedToScreen(true); R:RegisterForDrag("LeftButton")
R:SetScript("OnDragStart", R.StartMoving); R:SetScript("OnDragStop", R.StopMovingOrSizing); R:Hide()
ns.SkinPanel(R, true)
if UISpecialFrames then table.insert(UISpecialFrames, "CraftifyReport") end
R.title = fs(R, "GameFontNormalLarge", W - 70); R.title:SetPoint("TOPLEFT", 16, -14); R.title:SetJustifyH("LEFT")
local x = ns.CloseButton(R, 24, 22); x:SetPoint("TOPRIGHT", -12, -12); x:SetScript("OnClick", function() R:Hide() end)
local sf = CreateFrame("ScrollFrame", "CraftifyReportScroll", R, "UIPanelScrollFrameTemplate")
sf:SetPoint("TOPLEFT", 14, -46); sf:SetPoint("BOTTOMRIGHT", -32, 14)
local body = CreateFrame("Frame", nil, sf); body:SetSize(W - 46, 10); sf:SetScrollChild(body)

local pool, used, y = {}, 0, 0
local function row(kind, cells)
    used = used + 1
    local r = pool[used]
    if not r then
        r = CreateFrame("Frame", nil, body); r:SetSize(W - 46, ROW_H)
        r.c = {}
        for i = 1, #COLS do r.c[i] = fs(r, "GameFontHighlightSmall", COLS[i]) end
        r.head = fs(r, "GameFontNormal", W - 46); r.head:SetPoint("BOTTOMLEFT", 0, 3); r.head:SetJustifyH("LEFT")
        pool[used] = r
    end
    local h = kind == "head" and HEAD_H or ROW_H
    r:ClearAllPoints(); r:SetPoint("TOPLEFT", 0, -y); r:SetHeight(h); r:Show()
    y = y + h
    r.head:SetShown(kind == "head")
    for i = 1, #COLS do r.c[i]:Hide() end
    if kind == "head" then r.head:SetText(cells); return r end
    local th, dim = ns.Theme(), kind == "th"
    if kind == "kv" then -- label + value across the row
        r.c[1]:SetWidth(cells[2] and 200 or W - 46); r.c[1]:SetPoint("LEFT", 0, 0); r.c[1]:SetJustifyH("LEFT"); r.c[1]:SetText(cells[1]); r.c[1]:Show()
        if cells[2] then r.c[2]:SetWidth(W - 252); r.c[2]:SetPoint("LEFT", 204, 0); r.c[2]:SetJustifyH("RIGHT"); r.c[2]:SetText(cells[2]); r.c[2]:Show() end
        r.c[1]:SetTextColor(0.78, 0.78, 0.80); r.c[2]:SetTextColor(1, 1, 1)
        return r
    end
    local left = 0
    for i = 1, #COLS do
        local c = r.c[i]
        c:SetWidth(COLS[i]); c:SetPoint("LEFT", left, 0); c:SetJustifyH(i == 1 and "LEFT" or "RIGHT")
        left = left + COLS[i] + 3
        if cells[i] then c:SetText(cells[i]); c:Show() end
        if dim then c:SetTextColor(th.segText[1], th.segText[2], th.segText[3]) else c:SetTextColor(1, 1, 1) end
    end
    return r
end

local function recipeName(spell)
    local r = ns.RECIPES[spell]
    return ns.SpellName(spell) or (r and r[2] > 0 and ns.ClientItemName(r[2])) or tostring(spell)
end
-- what the profession's materials you hold are worth (resale value: auction share or vendor, never above rebuying)
local function heldValue(line)
    local ctx = ns.plan and ns.plan.line == line and ns.plan.ctx
    if not ctx then return nil end
    local seen, v = {}, 0
    for _, spell in ipairs(ns.LineSpells(line)) do
        local regs = ns.RECIPES[spell][10] or {}
        for i = 1, #regs, 2 do
            local id = regs[i]
            if not seen[id] then
                seen[id] = true
                local n = ns.Have(id)
                if n > 0 then v = v + n * (ns.ResaleValue(id, ctx) or 0) end
            end
        end
    end
    return v
end

function ns.ReportRender()
    if not (CraftifyDB and CraftifyCharDB) then return end
    local line = ns.state.line
    used, y = 0, 0
    local name = line and ns.LINE_NAMES[line] and ns.Tr(ns.LINE_NAMES[line]) or "?"
    R.title:SetText(string.format(ns.Tr("%s: report"), name))
    local ct, j = ns.CraftTimeOf(line), ns.Journey(line)
    local spent, sold, net = ns.LedgerOf(j)
    local sk = ns.Skill(line)
    local points = j and math.max(0, sk - (j.from or sk)) or (ct and ct.ups or 0)
    -- route v2 step 27: this session (since the login or /reload); rates only from 3 points on, so early numbers don't swing
    local s = ns.SessionOf and ns.SessionOf(line)
    if s then
        local rate, none = s.ups >= 3, ns.Tr("— (from 3 points)")
        row("head", ns.Tr("This session"))
        row("kv", { ns.Tr("Played"), dur(s.min * 60) })
        row("kv", { ns.Tr("Time crafting"), dur(s.sec) })
        row("kv", { ns.Tr("Crafts"), tostring(s.n) })
        row("kv", { ns.Tr("Skill points"), tostring(s.ups) })
        row("kv", { ns.Tr("Gold (net)"), signed(s.net) })
        row("kv", { ns.Tr("Minutes per skill point"), rate and string.format("%.1f", s.min / s.ups) or none })
        row("kv", { ns.Tr("Gold per skill point"), rate and signed(s.net / s.ups) or none })
        row("kv", { ns.Tr("Crafts per skill point"), rate and string.format("%.1f", s.n / s.ups) or none })
    end
    row("head", ns.Tr("This character"))
    if not ct and not j then row("kv", { ns.Tr("No crafts tracked yet.") }) end
    local sec, n = ct and ct.sec or 0, ct and ct.n or 0
    row("kv", { ns.Tr("Time crafting"), sec > 0 and string.format(ns.Tr("%s (%.1f crafts/min)"), dur(sec), n * 60 / sec) or dur(0) })
    row("kv", { ns.Tr("Crafts"), tostring(n) })
    row("kv", { ns.Tr("Skill points"), j and string.format(ns.Tr("%d (from %d to %d)"), points, j.from or sk, sk) or tostring(points) })
    -- no leveling journey (mastered at 300): its money is counted per task, not here (it read "Spent 0c" after a 20g run)
    if not j then row("kv", { ns.Tr("After 300, money is counted per task (Plan / Fact).") }) end
    if j then row("kv", { ns.Tr("Spent"), M(spent) }) end
    for _, k in ipairs({ { "ah", "Auction" }, { "vendor", "Vendors" }, { "trainer", "Trainers" }, { "recipe", "Recipes" }, { "deposit", "Deposits" } }) do
        if j and (j[k[1]] or 0) > 0 then row("kv", { "   " .. ns.Tr(k[2]), M(j[k[1]]) }) end
    end
    if j then row("kv", { ns.Tr("Sold"), M(sold) }) end
    if j and (j.soldVendor or 0) > 0 then row("kv", { "   " .. ns.Tr("Vendors"), M(j.soldVendor) }) end
    if j and (j.soldAH or 0) > 0 then row("kv", { "   " .. ns.Tr("Auction"), M(j.soldAH) }) end
    if j then row("kv", { ns.Tr("Net"), signed(net) }) end
    if points > 0 then
        row("kv", { ns.Tr("Cost per skill point"), M(net / points) })
        if sec > 0 then row("kv", { ns.Tr("Time per skill point"), dur(sec / points) }) end
    end
    local held = heldValue(line)
    if held then row("kv", { ns.Tr("Materials on hand"), M(held) }) end

    local stages = ct and ct.stages or {}
    if stages[1] then
        row("head", ns.Tr("Stages"))
        row("th", { ns.Tr("Stage"), ns.Tr("Time"), ns.Tr("Crafts"), ns.Tr("Points"), ns.Tr("Spent") })
        for i, s in ipairs(stages) do
            local nextSpend = stages[i + 1] and stages[i + 1].spend0 or spent
            row("td", { s.from .. "-" .. s.to, dur(s.sec), tostring(s.n), tostring(s.ups), M(math.max(0, nextSpend - (s.spend0 or 0))) })
        end
    end

    -- plan vs actual: the log's stage ends (estimate vs spent) and step ends (planned crafts vs done), newest last
    local stageEnds, stepEnds = {}, {}
    for _, e in ipairs(CraftifyDB.log or {}) do
        if e.line == line and e.k == "quest" and e.estimate then stageEnds[#stageEnds + 1] = e end
        if e.line == line and e.k == "step" and e.ph == "end" then stepEnds[#stepEnds + 1] = e end
    end
    if stageEnds[1] or stepEnds[1] then row("head", ns.Tr("Plan vs actual")) end
    if stageEnds[1] then
        row("th", { ns.Tr("Stage"), "", "", ns.Tr("Planned"), ns.Tr("Spent") })
        for i = math.max(1, #stageEnds - 7), #stageEnds do
            local e = stageEnds[i]
            row("td", { e.from .. "-" .. e.to, "", "", M(e.estimate), e.spent and M(e.spent) or "?" })
        end
    end
    if stepEnds[1] then
        row("th", { ns.Tr("Recipe"), ns.Tr("Skill"), "", ns.Tr("Planned"), ns.Tr("Done") })
        for i = math.max(1, #stepEnds - 9), #stepEnds do
            local e = stepEnds[i]
            row("td", { recipeName(e.spell), e.from .. "-" .. e.to, "", tostring(e.x or "?"), tostring(e.done or 0) })
        end
    end

    -- every character on this account (the ledger mirror carries money and time per profession)
    local chars, tot = {}, { spent = 0, sold = 0, sec = 0, n = 0 }
    for key, per in pairs(CraftifyDB.ledger or {}) do
        local m = type(per) == "table" and per[line]
        if m then chars[#chars + 1] = { key:match("^[^%-]+") or key, m }; for k in pairs(tot) do tot[k] = tot[k] + (m[k] or 0) end end
    end
    if chars[1] then
        table.sort(chars, function(a, b) return a[1] < b[1] end)
        row("head", ns.Tr("All characters"))
        row("th", { ns.Tr("Character"), ns.Tr("Time"), ns.Tr("Crafts"), "", ns.Tr("Net") })
        for _, c in ipairs(chars) do
            local m = c[2]
            row("td", { c[1], dur(m.sec), tostring(m.n or 0), "", M((m.spent or 0) - (m.sold or 0)) })
        end
        if #chars > 1 then row("td", { ns.Tr("Total"), dur(tot.sec), tostring(tot.n), "", M(tot.spent - tot.sold) }) end
    end
    row("kv", { "" })
    row("kv", { ns.Tr("Only time spent casting counts.") })
    for i = used + 1, #pool do pool[i]:Hide() end
    body:SetHeight(math.max(10, y))
end
function ns.ReportShow() if R:IsShown() then ns.Try("report ui", ns.ReportRender) else R:Show() end end -- OnShow renders
R:SetScript("OnShow", function() ns.Try("report ui", ns.ReportRender) end)
ns.On(function() if R:IsShown() then ns.Try("report ui", ns.ReportRender) end end) -- profession, language, money changes
table.insert(ns.themeHooks, function() if R:IsShown() then ns.ReportRender() end end)

-- the icon: a silver "i" after the medal, 75% until hovered, a soft highlight; no frame (matches media/medal.tga)
local btn = CreateFrame("Button", nil, P); btn:SetSize(16, 18); btn:SetAlpha(0.75)
btn:SetPoint("LEFT", P.achBtn or P.title, "RIGHT", 6, 0)
btn.glyph = btn:CreateFontString(nil, "OVERLAY"); btn.glyph:SetPoint("CENTER", 0, 0)
pcall(btn.glyph.SetFont, btn.glyph, ns.FONT and ns.FONT.head or STANDARD_TEXT_FONT, 15, "")
btn.glyph:SetText("i"); btn.glyph:SetTextColor(SILVER[1], SILVER[2], SILVER[3]); btn.glyph:SetShadowOffset(1, -1); btn.glyph:SetShadowColor(0, 0, 0, 0.9)
-- the drawn icon (media/info.tga: silver ring + serif "i", same palette as the medal); the glyph stays as the fallback
btn.icon = btn:CreateTexture(nil, "ARTWORK"); btn.icon:SetSize(16, 16); btn.icon:SetPoint("CENTER")
btn.icon:SetTexture("Interface\\AddOns\\" .. (ns.ADDON or "Craftify") .. "\\media\\info")
if btn.icon:GetTexture() then btn.glyph:Hide() end
btn:SetScript("OnClick", function() if R:IsShown() then R:Hide() else ns.ReportShow() end end)
btn:SetScript("OnEnter", function(self)
    self:SetAlpha(1); self.glyph:SetTextColor(1, 1, 1)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:AddLine(ns.Tr("Profession report"))
    GameTooltip:AddLine(ns.Tr("Crafting time, money, cost per point and plan vs actual."), 1, 1, 1, true); GameTooltip:Show()
end)
btn:SetScript("OnLeave", function(self) self:SetAlpha(0.75); self.glyph:SetTextColor(SILVER[1], SILVER[2], SILVER[3]); GameTooltip:Hide() end)
P.reportBtn = btn
