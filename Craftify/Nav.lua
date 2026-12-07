-- Craftify. Copyright (c) 2026 Favoritchannel. License: GPL-2.0-or-later (see LICENSE and NOTICE).
-- Craftify quest guide.
-- Where the quest sends you now (a trainer to learn from, a vendor with a pattern or thread) is ns.mapTarget, set by
-- UI.lua. This file draws the two in-world parts: a "?" over that NPC's name plate and a small arrow with the
-- distance. The map "?" is in FishMap.lua. Display only: it never moves you, targets or clicks anything.
local ADDON, ns = ...
local safe = ns.safe
-- our green "!". 128px, so it stays sharp when big
-- (the game's 16px gossip icon looked pixelated over a name plate)
ns.Q_ICON = "Interface\\AddOns\\" .. ADDON .. "\\media\\quest_violet" -- Craftify violet, pearl gradient
ns.Q_ICON_MAP = "Interface\\AddOns\\" .. ADDON .. "\\media\\quest_violet_map" -- a dark violet outline: 16px on the map
function ns.SetQuestMark(tex, small)
    local f = small and ns.Q_ICON_MAP or ns.Q_ICON
    if not pcall(tex.SetTexture, tex, f, nil, nil, "TRILINEAR") then tex:SetTexture(f) end
end
local HERE = 12 -- yards: close enough to talk

-- a map point in world yards (continent, north, west); nil inside instances or before the map data loads
local function world(map, x, y)
    local cont, v = safe(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x, y))
    if cont and type(v) == "table" and v.x then return cont, v.x, v.y end
end

-- from you to the target: yards and the arrow's turn (radians, counter-clockwise, 0 = straight ahead; nil = facing
-- unknown); false = the target is on another continent; nil = your position is unknown here
function ns.NavTo(t)
    if not (t and t.map) then return nil end
    local map = safe(C_Map.GetBestMapForUnit, "player")
    local pos = map and safe(C_Map.GetPlayerMapPosition, map, "player")
    if not (pos and pos.x) or ns.Secret(pos.x, pos.y) then return nil end
    local pc, pn, pw = world(map, pos.x, pos.y)
    local tc, tn, tw = world(t.map, t.x, t.y)
    if not (pc and tc) then return nil end
    if pc ~= tc then return false end
    local dn, dw = tn - pn, tw - pw
    local face = safe(GetPlayerFacing) -- nil when secret (safe)
    return math.sqrt(dn * dn + dw * dw), type(face) == "number" and (math.atan2(dw, dn) - face) or nil, dn, dw, face
end

-- ---------- the same "?" on the minimap: at the NPC, or stuck to the edge in their direction when further away ----------
-- minimap diameter in yards per zoom level (outdoors; the same table map-pin libraries use for the classic minimap)
local MINI_YARDS = { [0] = 466.67, 400, 333.33, 266.67, 200, 133.33 }
local MINI_YARDS_IN = { [0] = 300, 240, 180, 120, 80, 50 } -- indoors (caves, buildings) the minimap zooms in: the outdoor scale made the ? drift with you
local mini
local function miniPin()
    if mini or not Minimap then return mini end
    -- 14 px was lost on the minimap; 22 px in a pulsing violet ring reads as "go here"
    mini = CreateFrame("Frame", "CraftifyMinimapPin", Minimap); mini:SetSize(22, 22); mini:SetFrameLevel(Minimap:GetFrameLevel() + 8)
    mini.ring = mini:CreateTexture(nil, "ARTWORK"); mini.ring:SetSize(32, 32); mini.ring:SetPoint("CENTER")
    mini.ring:SetTexture("Interface\\AddOns\\" .. ADDON .. "\\media\\ring"); mini.ring:SetVertexColor(0.78, 0.62, 1, 0.95) -- Craftify violet
    local ag = mini.ring:CreateAnimationGroup(); ag:SetLooping("BOUNCE")
    local a = ag:CreateAnimation("Alpha"); a:SetFromAlpha(1); a:SetToAlpha(0.35); a:SetDuration(0.9); ag:Play()
    mini.t = mini:CreateTexture(nil, "OVERLAY"); mini.t:SetAllPoints(); ns.SetQuestMark(mini.t) -- the glowing one: 22 px is big enough
    mini:SetScript("OnEnter", function(s)
        local t = ns.mapTarget
        if not t then return end
        GameTooltip:SetOwner(s, "ANCHOR_LEFT"); GameTooltip:AddLine(t.name or "", 0.45, 1, 0.45)
        for line, list in pairs(ns.TRAINERS or {}) do -- who this is: "Blacksmithing trainer"
            for _, tr in ipairs(list) do
                if tr[1] == t.name then GameTooltip:AddLine(string.format(ns.Tr("%s trainer"), ns.Tr(ns.LINE_NAMES[line] or "")), 0.8, 0.8, 0.8); break end
            end
        end
        if t.why and t.why ~= "" then GameTooltip:AddLine(t.why, 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    mini:SetScript("OnLeave", function() GameTooltip:Hide() end)
    mini:Hide()
    return mini
end
-- where on the minimap (pixels from its centre); edge = true when the NPC is beyond its radius
function ns.MinimapSpot(dn, dw, face, zoom, rotate, radiusPx, indoors, viewYards)
    local dist = math.sqrt(dn * dn + dw * dw)
    local rel = math.atan2(dw, dn) - (rotate and (face or 0) or 0) -- west is +dw: left on a north-up minimap
    -- the game's own answer first (yards in the minimap's radius right now: zoom, indoors, zone); the tables are the fallback
    local yards = (type(viewYards) == "number" and viewYards > 0) and viewYards or ((indoors and MINI_YARDS_IN or MINI_YARDS)[zoom or 0] or (indoors and 300 or 466.67)) / 2
    local r, edge = dist / yards * radiusPx, false
    if r > radiusPx - 7 then r, edge = radiusPx - 7, true end
    return -math.sin(rel) * r, math.cos(rel) * r, edge
end
assert(math.abs(select(1, ns.MinimapSpot(0, 100, 0, 0, false, 70)) + 100 / 233.335 * 70) < 0.01) -- 100 yd west: left of centre
assert(math.abs(select(1, ns.MinimapSpot(0, 50, 0, 0, false, 70, true)) + 50 / 150 * 70) < 0.01) -- indoors: the zoomed-in scale
assert(math.abs(select(1, ns.MinimapSpot(0, 50, 0, 0, false, 70, false, 100)) + 50 / 100 * 70) < 0.01) -- the game's view radius wins

-- ---------- the arrow: name, why you go there, distance ----------
local A = CreateFrame("Button", "CraftifyArrow", UIParent)
A:SetSize(220, 122); A:SetClampedToScreen(true); A:SetMovable(true); A:EnableMouse(true); A:Hide()
A:RegisterForDrag("LeftButton"); A:RegisterForClicks("LeftButtonUp", "RightButtonUp")
A.arrow = A:CreateTexture(nil, "ARTWORK"); A.arrow:SetSize(48, 48); A.arrow:SetPoint("TOP", 0, 0) -- 15% bigger, on top
A.arrow:SetTexture("Interface\\Minimap\\MinimapArrow"); A.arrow:SetVertexColor(1, 0.82, 0.2)
A.q = A:CreateTexture(nil, "OVERLAY"); A.q:SetSize(24, 24); A.q:SetPoint("TOP", A.arrow, "BOTTOM", 0, 2); ns.SetQuestMark(A.q) -- the ? under the arrow, never over it
local function text(obj, y)
    local f = A:CreateFontString(nil, "OVERLAY", obj); ns.SkinFont(f, obj)
    f:SetPoint("TOP", 0, y); f:SetWidth(220); f:SetJustifyH("CENTER"); f:SetWordWrap(false)
    f:SetShadowColor(0, 0, 0, 1); f:SetShadowOffset(1, -1)
    return f
end
A.name, A.dist, A.why = text("GameFontNormal", -72), text("GameFontHighlightSmall", -86), text("GameFontHighlightSmall", -100)
A.dist:SetTextColor(1, 0.82, 0.2)
A.why:SetWordWrap(true); if A.why.SetMaxLines then A.why:SetMaxLines(2) end -- the quest line ("Learn Bolt of Runecloth from ...") may need two lines

A:SetScript("OnDragStart", function(s) s:StartMoving() end)
A:SetScript("OnDragStop", function(s) -- saved from the centre: place() puts it back by the centre (QA: it jumped)
    s:StopMovingOrSizing(); if s.SetUserPlaced then s:SetUserPlaced(false) end
    local x, y = s:GetCenter()
    local ux, uy = UIParent:GetCenter()
    if x and ux then CraftifyDB.navPos = { x - ux, y - uy } end
end)
A:SetScript("OnClick", function(_, button)
    local t = ns.mapTarget
    if not t then return end
    if button == "RightButton" then t.dismissed = true; A:Hide() -- until the quest sends you somewhere else
    elseif not InCombatLockdown() then pcall(OpenWorldMap, t.map) end
end)
A:SetScript("OnEnter", function(s)
    GameTooltip:SetOwner(s, "ANCHOR_BOTTOM")
    GameTooltip:AddLine(ns.Tr("Quest guide"))
    GameTooltip:AddLine(ns.Tr("Points to where the quest sends you. Click: the map. Right-click: hide until the next place. Drag: move."), 1, 1, 1, true)
    GameTooltip:Show()
end)
A:SetScript("OnLeave", function() GameTooltip:Hide() end)

local function place()
    A:ClearAllPoints()
    local p = CraftifyDB and CraftifyDB.navPos
    if type(p) == "table" and p[1] then A:SetPoint("CENTER", UIParent, "CENTER", p[1], p[2]) else A:SetPoint("TOP", UIParent, "TOP", 0, -110) end
end

-- one tick: show or hide, turn the arrow, write the distance (called 10x a second while there's a target)
local function miniUpdate(t, yards, dn, dw, face)
    local m = miniPin()
    if not m then return end
    if not t or yards == nil or yards == false or not dn or (CraftifyDB and CraftifyDB.nav == false) then m:Hide(); return end
    local getCVar = (C_CVar and C_CVar.GetCVar) or GetCVar
    local rotate = getCVar and safe(getCVar, "rotateMinimap") == "1"
    local zoom = safe(Minimap.GetZoom, Minimap) or 0
    local rpx = (Minimap:GetWidth() or 140) / 2
    local view = C_Minimap and C_Minimap.GetViewRadius and safe(C_Minimap.GetViewRadius)
    local x, y, edge = ns.MinimapSpot(dn, dw, face, zoom, rotate, rpx, IsIndoors and safe(IsIndoors) and true or false, view)
    m:ClearAllPoints(); m:SetPoint("CENTER", Minimap, "CENTER", x, y)
    m:SetAlpha(edge and 0.7 or 1); m:Show()
end
local function setText(f, s) if rawget(f, "navText") ~= s then f.navText = s; f:SetText(s) end end -- same text: no layout work
local bearing -- the target's direction (radians from north) at the last full update: the arrow turns between updates
function ns.NavUpdate()
    local t = not (ns.Paused and ns.Paused()) and ns.mapTarget or nil -- U6: paused = no arrow
    local inside = IsInInstance and IsInInstance()
    local yards, turn, dn, dw, face
    if t and not inside and not t.dismissed then
        yards, turn, dn, dw, face = ns.NavTo(t)
        pcall(miniUpdate, t, yards, dn, dw, face)
    elseif mini then mini:Hide() end
    bearing = nil
    if not t or t.dismissed or (CraftifyDB and CraftifyDB.nav == false) or inside then A:Hide(); return end
    if yards == nil then A:Hide(); return end
    if not A:IsShown() then place(); A:Show() end
    setText(A.name, t.name or "")
    setText(A.why, t.why or "")
    if yards == false then -- another continent: no arrow, just where to travel
        A.arrow:Hide()
        setText(A.dist, string.format(ns.Tr("Travel to %s"), t.zone or "?"))
    elseif yards <= HERE then
        A.arrow:Hide()
        setText(A.dist, ns.Tr("Here: talk to them"))
    else
        A.arrow:SetShown(turn ~= nil)
        if turn then A.arrow:SetRotation(turn); bearing = turn + face end
        setText(A.dist, string.format(ns.Tr("%d yd"), math.floor(yards + 0.5)))
    end
end
-- full update (position, distance, minimap) 10x a second; between them only the arrow turns with your facing, ~30x a
-- second, so it follows the camera smoothly without the map lookups
local tick, spin = 0, 0
local driver = CreateFrame("Frame")
driver:SetScript("OnUpdate", function(_, el)
    tick, spin = tick + el, spin + el
    if tick >= 0.1 then
        tick, spin = 0, 0
        if ns.mapTarget or A:IsShown() then
            local ok, err = pcall(ns.NavUpdate)
            if not ok then ns.LogError("arrow", err); A:Hide() end
        end
    elseif spin >= 0.033 and bearing and A:IsShown() then
        spin = 0
        local face = safe(GetPlayerFacing)
        if type(face) == "number" then A.arrow:SetRotation(bearing - face) end -- safe(): never a secret
    end
end)

-- ---------- the "?" over the NPC's name plate (friendly NPC name plates must be on: Settings) ----------
-- the NPC the quest points at, by creature ID (review #13: names come localized from the client, our data's are English).
-- Our data's ids for a name: NPC places and trainers; a name we have no id for falls back to the name.
local idsByName, knownIds
function ns.NpcIdsFor(name)
    if not idsByName then
        idsByName, knownIds = {}, {}
        local function add(n, id) if n and id then local s = idsByName[n] or {}; idsByName[n] = s; s[id] = true; knownIds[id] = true end end
        for id, p in pairs(ns.NPC_PLACES or {}) do add(p[1], id) end
        for _, list in pairs(ns.TRAINERS or {}) do for _, t in ipairs(list) do add(t[1], t[7]) end end
    end
    return name and idsByName[name]
end
-- route v2 step 25: NPC names in the client's language, learned in game (never from anyone else's tables): a mouse-over,
-- target or window of an NPC our data knows stores its UnitName per client language in CraftifyDB.npcNames[locale][id]
local function locale() return (GetLocale and safe(GetLocale)) or "enUS" end
function ns.LearnNpcName(unit)
    local id = not ns.Secret(unit) and ns.NpcID and ns.NpcID(unit) -- nil for players, objects and hidden GUIDs
    if not id or not CraftifyDB then return end
    ns.NpcIdsFor(nil)
    local writ = false
    for _, w in pairs(ns.WRITS or {}) do if w[7] == id then writ = true; break end end
    if not (knownIds[id] or writ) then return end
    local name = safe(UnitName, unit) -- a secret name comes back nil: never stored or compared
    if type(name) ~= "string" or name == "" or name:find("[\r\n]") then return end
    local all = CraftifyDB.npcNames or {}; CraftifyDB.npcNames = all
    local t = all[locale()] or {}; all[locale()] = t
    if t[id] ~= name then t[id] = name; if ns.QuestButtonsDirty then ns.QuestButtonsDirty() end end
end
-- the name "/targetexact" needs for a quest NPC (our data's names are English): the one learned in this client's language,
-- else the data name on an English client, else nil (the target button waits until you have seen them once). A name our
-- data has no id for came from your own client (a writ customer seen in game) and is used as it is
function ns.NpcLocalName(name)
    if type(name) ~= "string" or name == "" or name:find("[\r\n]") then return nil end
    local ids = ns.NpcIdsFor(name)
    if not ids then return name end
    local learned = CraftifyDB and CraftifyDB.npcNames and CraftifyDB.npcNames[locale()]
    local list = {}
    for id in pairs(ids) do list[#list + 1] = id end
    table.sort(list) -- same answer every time (13.4.9)
    for _, id in ipairs(list) do if learned and learned[id] then return learned[id] end end
    local loc = locale()
    if loc == "enUS" or loc == "enGB" then return name end
    return nil
end
function ns.IsNpc(unit, name)
    if not name or ns.Secret(unit) or safe(UnitIsPlayer, unit) then return false end -- safe: a secret answer comes back nil
    local ids, id = ns.NpcIdsFor(name), ns.NpcID and ns.NpcID(unit)
    if ids and id then return ids[id] == true end
    local n = safe(UnitName, unit) -- nil when secret: a secret can't be compared (it would throw and leave an old "?")
    return type(n) == "string" and n == name
end
local marks = {}
-- shortcut: the "?" over name plates is off until the "blocked" popup is traced (taint.log); turn back on when it's cleared
ns.PLATE_MARKS = false
local function plateMark(unit)
    if not ns.PLATE_MARKS then return end
    local plate = C_NamePlate and C_NamePlate.GetNamePlateForUnit and safe(C_NamePlate.GetNamePlateForUnit, unit)
    if not plate or (plate.IsForbidden and plate:IsForbidden()) then return end
    local t = ns.mapTarget
    local want = t and t.name and ns.IsNpc(unit, t.name)
    local f = marks[plate]
    if want and not f then
        -- our own frame on UIParent, only anchored to the plate: no addon children on Blizzard's protected name plates (taint)
        f = CreateFrame("Frame", nil, UIParent); f:SetSize(40, 40); f:SetPoint("BOTTOM", plate, "TOP", 0, 2) -- about the game's own "!"
        f.t = f:CreateTexture(nil, "OVERLAY"); f.t:SetAllPoints(); ns.SetQuestMark(f.t)
        local ag = f:CreateAnimationGroup(); ag:SetLooping("BOUNCE") -- a slow bob, like the game's quest marks
        local a = ag:CreateAnimation("Translation"); a:SetOffset(0, 6); a:SetDuration(0.8)
        f.anim = ag
        marks[plate] = f
    end
    if f then
        f:SetShown(want and true or false)
        if want and f.anim and not f.anim:IsPlaying() then f.anim:Play() end
    end
end
ns.PlateMark = plateMark -- the offline test
function ns.NavPlatesRefresh()
    for _, plate in ipairs(C_NamePlate and safe(C_NamePlate.GetNamePlates) or {}) do
        local uf = rawget(plate, "UnitFrame")
        local u = rawget(plate, "namePlateUnitToken") or (type(uf) == "table" and rawget(uf, "unit"))
        if u then pcall(plateMark, u) end
    end
end
local ev = CreateFrame("Frame")
pcall(ev.RegisterEvent, ev, "NAME_PLATE_UNIT_ADDED"); pcall(ev.RegisterEvent, ev, "NAME_PLATE_UNIT_REMOVED")
local LEARN = { UPDATE_MOUSEOVER_UNIT = "mouseover", PLAYER_TARGET_CHANGED = "target", GOSSIP_SHOW = "npc", MERCHANT_SHOW = "npc",
                TRAINER_SHOW = "npc", QUEST_DETAIL = "npc", QUEST_PROGRESS = "npc", QUEST_COMPLETE = "npc" } -- step 25: whose name to learn
for e in pairs(LEARN) do pcall(ev.RegisterEvent, ev, e) end
ev:SetScript("OnEvent", function(...) ns.Try("nav event", ns.NavOnEvent, ...) end) -- errors logged (review #11)
ns.NavOnEvent = (function(_, e, unit)
    if LEARN[e] then ns.LearnNpcName(LEARN[e])
    elseif e == "NAME_PLATE_UNIT_ADDED" then pcall(plateMark, unit)
    else
        local plate = C_NamePlate and C_NamePlate.GetNamePlateForUnit and safe(C_NamePlate.GetNamePlateForUnit, unit)
        if plate and marks[plate] then marks[plate]:Hide() end
    end
end)

-- friendly NPC name plates: the game's own setting, changed only from our Settings switch (a click)
local getCVar = (C_CVar and C_CVar.GetCVar) or GetCVar
local setCVar = (C_CVar and C_CVar.SetCVar) or SetCVar
-- friendly NPC plates also need the friendly plates master switch; we put it back as it was when you turn ours off
function ns.FriendlyPlates(on)
    local function get(k) return getCVar and safe(getCVar, k) end
    if on == nil then return get("nameplateShowFriendlyNPCs") == "1" and get("nameplateShowFriends") == "1" end
    if InCombatLockdown() or not setCVar then return end
    if on then
        if CraftifyDB.platesPrev == nil then CraftifyDB.platesPrev = get("nameplateShowFriends") or "0" end
        pcall(setCVar, "nameplateShowFriends", "1")
    elseif CraftifyDB.platesPrev ~= nil then
        pcall(setCVar, "nameplateShowFriends", CraftifyDB.platesPrev); CraftifyDB.platesPrev = nil
    end
    pcall(setCVar, "nameplateShowFriendlyNPCs", on and "1" or "0")
    ns.NavPlatesRefresh()
end

-- the game's own 3D quest mark. The client draws that mark itself; an
-- addon can only show a model by its file path. /craftpath mark3d tries the likely paths and says which this client has,
-- so the next step can use it. Display only, nothing is changed in the game files.
local MODELS = { "World\\Generic\\PassiveDoodads\\Quest\\QuestExclamation.m2", "World\\Generic\\PassiveDoodads\\Quest\\QuestQuestionMark.m2",
                 "World\\Generic\\Quest\\QuestExclamation.m2", "Interface\\Buttons\\QuestExclamation.m2", "World\\Expansion02\\Doodads\\Generic\\Quest\\QuestExclamation.m2" }
function ns.Probe3D()
    local m = CreateFrame("PlayerModel", nil, UIParent)
    for _, path in ipairs(MODELS) do
        pcall(m.ClearModel, m); pcall(m.SetModel, m, path)
        local ok, id = pcall(m.GetModelFileID, m)
        print("|cff7fd17fCraftify 3D:|r " .. path .. " -> " .. ((ok and id) and ("found, file " .. tostring(id)) or "not in this client"))
    end
    m:Hide()
end

-- ---------- dungeon doors: a recipe that drops inside a dungeon is pinned at its entrance ----------
-- the first dungeon among a recipe's drops (DROPS rows: zone field = dungeon name when DOORS has it), its door row and
-- the hover text: every mob there that drops it, with the chance
function ns.DropDoor(drops)
    for _, d in ipairs(drops or {}) do
        local door = ns.DOORS and ns.DOORS[d[3]]
        if door then
            local lines = {}
            for _, o in ipairs(drops) do
                if o[3] == d[3] then lines[#lines + 1] = string.format("%s: %s%%", o[2], o[7] >= 100 and string.format("%.0f", o[7] / 100) or string.format("%.2g", o[7] / 100)) end
            end
            return d[3], door, table.concat(lines, "\n")
        end
    end
end
