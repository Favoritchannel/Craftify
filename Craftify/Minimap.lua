-- Craftify. Copyright (c) 2026 Favoritchannel. License: GPL-2.0-or-later (see LICENSE and NOTICE).
-- The Craftify button on the minimap's edge. Own small implementation, no library shipped;
-- LibDataBroker / LibDBIcon are used when another add-on loaded them (button collectors need those).
-- Left-click: open/close the window. Right-click: Settings. Drag: move it around the edge (the angle is saved).
local ADDON, ns = ...
local ICON = "Interface\\AddOns\\" .. ADDON .. "\\media\\craftify_icon"
if not Minimap then return end

local b = CreateFrame("Button", "CraftifyMinimapButton", Minimap)
b:SetSize(31, 31); b:SetFrameStrata("MEDIUM"); b:SetFrameLevel(8); b:Hide()
b:RegisterForClicks("LeftButtonUp", "RightButtonUp"); b:RegisterForDrag("LeftButton")
b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
local bg = b:CreateTexture(nil, "BACKGROUND"); bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background"); bg:SetSize(20, 20); bg:SetPoint("TOPLEFT", 7, -5) -- the tracking border's hole is off-centre: the standard minimap-button offsets
local icon = b:CreateTexture(nil, "ARTWORK"); icon:SetTexture(ICON); icon:SetSize(18, 18); icon:SetPoint("TOPLEFT", 7, -6) -- inside the ring, not shifted
local border = b:CreateTexture(nil, "OVERLAY"); border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder"); border:SetSize(53, 53); border:SetPoint("TOPLEFT")
ns.MinimapButton = b -- the offline test

-- around the minimap's edge at `angle` degrees (0 = right, counter-clockwise)
function ns.MinimapPlace(angle)
    angle = tonumber(angle) or 200
    local w = Minimap:GetWidth()
    local r = (type(w) == "number" and w or 140) / 2 + 10
    b:ClearAllPoints()
    b:SetPoint("CENTER", Minimap, "CENTER", math.cos(math.rad(angle)) * r, math.sin(math.rad(angle)) * r)
end
-- the angle of the cursor around the minimap's centre (the drag)
function ns.MinimapAngleAt(cx, cy)
    local mx, my = Minimap:GetCenter()
    return (math.deg(math.atan2(cy - (my or 0), cx - (mx or 0))) + 360) % 360
end
local function dragging()
    local x, y = GetCursorPosition()
    local s = Minimap:GetEffectiveScale()
    s = type(s) == "number" and s > 0 and s or 1
    CraftifyDB.minimapAngle = ns.MinimapAngleAt(x / s, y / s)
    ns.MinimapPlace(CraftifyDB.minimapAngle)
end
b:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", dragging) end)
b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
local function click(button) ns.Try("minimap", function()
    if button == "RightButton" then -- Settings live on the window: open it first
        local P = ns.Panel
        if not P:IsShown() then ns.ShowAlone() end
        P.settings:Show()
    elseif Craftify_Toggle then Craftify_Toggle() end
end) end
local function tipLines(tt)
    tt:AddLine("Craftify", 1, 0.82, 0)
    tt:AddLine(ns.Tr("Left-click: open or close. Right-click: settings. Drag: move."), 1, 1, 1, true)
end
b:SetScript("OnClick", function(_, button) click(button) end)
b:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_LEFT"); tipLines(GameTooltip); GameTooltip:Show() end)
b:SetScript("OnLeave", function() GameTooltip:Hide() end)

-- minimap-button collectors and broker bars only take LibDataBroker / LibDBIcon buttons.
-- When another add-on has loaded those libraries we register with them at login (nothing of theirs is shipped here);
-- with LibDBIcon its button replaces ours, so there is one Craftify button either way.
function ns.MinimapBrokers()
    local LS = _G.LibStub
    local ldb = LS and LS("LibDataBroker-1.1", true)
    if not ldb or ns.ldbObj then return end
    ns.ldbObj = ldb:NewDataObject("Craftify", { type = "launcher", text = "Craftify", icon = ICON,
        OnClick = function(_, button) click(button) end, OnTooltipShow = tipLines })
    local dbi = LS("LibDBIcon-1.0", true)
    if dbi and ns.ldbObj then
        CraftifyDB.ldbIcon = CraftifyDB.ldbIcon or {}
        dbi:Register("Craftify", ns.ldbObj, CraftifyDB.ldbIcon)
        ns.dbi = dbi
        ns.MinimapButton = dbi.GetMinimapButton and dbi:GetMinimapButton("Craftify") or b -- the tour lights this one
    end
end
-- shown unless switched off in Settings (default on)
function ns.MinimapRefresh()
    if not CraftifyDB then return end
    ns.MinimapPlace(CraftifyDB.minimapAngle)
    local on = CraftifyDB.minimap ~= false
    if ns.dbi then
        b:Hide()
        CraftifyDB.ldbIcon.hide = not on
        if on then ns.dbi:Show("Craftify") else ns.dbi:Hide("Craftify") end
    else b:SetShown(on) end
end
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function() ns.Try("minimap brokers", ns.MinimapBrokers); ns.Try("minimap", ns.MinimapRefresh) end)
