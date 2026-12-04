-- The Craftify button on the minimap's edge (the author: "like other addons have"). Own small implementation, no library.
-- Left-click: open/close the window. Right-click: Settings. Drag: move it around the edge (the angle is saved).
local ADDON, ns = ...
local ICON = "Interface\\AddOns\\" .. ADDON .. "\\media\\craftify_icon"
if not Minimap then return end

local b = CreateFrame("Button", "CraftifyMinimapButton", Minimap)
b:SetSize(31, 31); b:SetFrameStrata("MEDIUM"); b:SetFrameLevel(8); b:Hide()
b:RegisterForClicks("LeftButtonUp", "RightButtonUp"); b:RegisterForDrag("LeftButton")
b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
local bg = b:CreateTexture(nil, "BACKGROUND"); bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background"); bg:SetSize(20, 20); bg:SetPoint("TOPLEFT", 7, -5) -- the tracking border's hole is off-centre: the standard minimap-button offsets
local icon = b:CreateTexture(nil, "ARTWORK"); icon:SetTexture(ICON); icon:SetSize(18, 18); icon:SetPoint("TOPLEFT", 7, -6) -- inside the ring, not shifted (the author)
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
    CraftPathDB.minimapAngle = ns.MinimapAngleAt(x / s, y / s)
    ns.MinimapPlace(CraftPathDB.minimapAngle)
end
b:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", dragging) end)
b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
b:SetScript("OnClick", function(_, button) ns.Try("minimap", function()
    if button == "RightButton" then -- Settings live on the window: open it first
        local P = ns.Panel
        if not P:IsShown() then ns.ShowAlone() end
        P.settings:Show()
    elseif CraftPath_Toggle then CraftPath_Toggle() end
end) end)
b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT"); GameTooltip:AddLine("Craftify", 1, 0.82, 0)
    GameTooltip:AddLine(ns.Tr("Left-click: open or close. Right-click: settings. Drag: move."), 1, 1, 1, true)
    GameTooltip:Show()
end)
b:SetScript("OnLeave", function() GameTooltip:Hide() end)

-- shown unless switched off in Settings (default on)
function ns.MinimapRefresh()
    if not CraftPathDB then return end
    ns.MinimapPlace(CraftPathDB.minimapAngle)
    b:SetShown(CraftPathDB.minimap ~= false)
end
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function() ns.Try("minimap", ns.MinimapRefresh) end)
