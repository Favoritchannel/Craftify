-- Craftify. Copyright (c) 2026 Favoritchannel. License: GPL-2.0-or-later (see LICENSE and NOTICE).
-- Fishing on the world map. A zone map: soft blue areas where fish schools spawn (the water worth fishing, drawn
-- like a quest area instead of a pile of pins) and a small card with what you catch there at your skill.
-- A continent map: where to fish now and the next zones of your route. Display only.
local ADDON, ns = ...
local safe = ns.safe
local MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\media\\"
local CONT_MAP = { [0] = 1415, [1] = 1414 }
local BLUE = { 0.25, 0.6, 1 }

local fishToggle
local layer, card, toggle, blobs, pins, nb, np = nil, nil, nil, {}, {}, 0, 0
local spots = {} -- spots[uiMap] = { { x, y, kind } } in that map's 0..1 coordinates

-- where a farm source really stands. The data's zone is a guess from zone map rectangles, which overlap (Jadefire
-- Hellcallers stand in Felwood, the data said Darkshore). The client knows: world point -> continent map -> the zone
-- under it. Worked out once per source; spots come back like FARM_SPOTS rows plus .map, .pts and a localized name.
local placed, placeTry = {}, {}
function ns.FarmPlaceReset() placed, placeTry = {}, {} end -- the offline test
function ns.FarmPlace(src)
    if placed[src] then return placed[src] end
    local try = placeTry[src]
    if try and GetTime() - try.at < 10 then return try.out end
    local raw = ns.FARM_SPOTS and ns.FARM_SPOTS[src]
    if not raw then return nil end
    local by, out, apiOk = {}, {}, false
    for _, sp in ipairs(raw) do
        local zid = ns.ZONE_MAP and ns.ZONE_MAP[sp[1]]
        local pts = {}
        local world = sp.w ~= nil -- shipped VMaNGOS points are world yards on continent sp.w (roadmap 0.2 B)
        for px, py in sp[5]:gmatch("(-?%d+%.?%d*),(-?%d+%.?%d*)") do
            pts[#pts + 1] = world and { tonumber(px), tonumber(py) } or { tonumber(px) / 100, tonumber(py) / 100 }
        end
        for _, p in ipairs(pts) do
            local z, x, y = zid, p[1], p[2]
            local cont, w = nil, nil
            if world then
                z = nil
                if CreateVector2D then cont, w = sp.w, CreateVector2D(x, y) end
                local _, zp = nil, nil
                if zid and w then _, zp = safe(C_Map.GetMapPosFromWorldPos, cont, w, zid) end
                if type(zp) == "table" and zp.x then z, x, y = zid, zp.x, zp.y end
            elseif zid and CreateVector2D then cont, w = safe(C_Map.GetWorldPosFromMapPos, zid, CreateVector2D(x, y)) end
            local cm = cont and CONT_MAP[cont]
            if cm and type(w) == "table" then
                local _, cp = safe(C_Map.GetMapPosFromWorldPos, cont, w, cm)
                apiOk = apiOk or cp ~= nil or (not world)
                local info = cp and safe(C_Map.GetMapInfoAtPosition, cm, cp.x, cp.y)
                if info and info.mapID and info.mapID ~= zid and info.mapID ~= cm then
                    local _, zp = safe(C_Map.GetMapPosFromWorldPos, cont, w, info.mapID)
                    if zp and zp.x then z, x, y = info.mapID, zp.x, zp.y end
                end
            end
            if z then
                local g = by[z]
                if not g then
                    local mi = safe(C_Map.GetMapInfo, z)
                    g = { type(mi) == "table" and mi.name or sp[1], 0, 0, 0, map = z, pts = {} }
                    by[z] = g; out[#out + 1] = g
                end
                g.pts[#g.pts + 1] = { x, y }
                g[4] = g[4] + sp[4] / #pts -- spawns, shared out by the sample points
            end
        end
    end
    for _, g in ipairs(out) do -- the pin goes on the spawn nearest the middle, never between two clusters
        local mx, my = 0, 0
        for _, p in ipairs(g.pts) do mx, my = mx + p[1], my + p[2] end
        mx, my = mx / #g.pts, my / #g.pts
        local best, bd = g.pts[1], math.huge
        for _, p in ipairs(g.pts) do local d = (p[1] - mx) ^ 2 + (p[2] - my) ^ 2; if d < bd then best, bd = p, d end end
        g[2], g[3], g[4] = best[1] * 100, best[2] * 100, math.max(1, math.floor(g[4] + 0.5))
    end
    table.sort(out, function(a, b) return a[4] > b[4] end)
    if apiOk then placed[src] = out else placeTry[src] = { at = GetTime(), out = out } end -- map data not loaded yet: retry in 10 s
    return out
end

-- the fishing spots on the world map: only while Fishing is the profession picked in Craftify,
-- or always if you switched that on in the settings
local function on() -- hidden until you tick "Fishing spots" on the map (or Settings, or /craftify fishmap)
    return CraftifyDB and CraftifyDB.fishMap == true or false
end

-- pool spawns inside one zone, worked out once: world position -> the zone's map, kept only if the continent map
-- says that spot belongs to this zone (zone maps are rectangles that show bits of their neighbours)
function ns.FishSpots(uiMap, cont)
    if spots[uiMap] then return spots[uiMap] end
    local out, contMap, apiOk = {}, CONT_MAP[cont], false
    for x, y, k in (ns.FISH_POOLS[cont] or ""):gmatch("(-?%d+),(-?%d+),(%d+)") do
        local vec = CreateVector2D(tonumber(x), tonumber(y))
        local _, pos = safe(C_Map.GetMapPosFromWorldPos, cont, vec, uiMap)
        apiOk = apiOk or pos ~= nil
        if pos and pos.x >= 0 and pos.x <= 1 and pos.y >= 0 and pos.y <= 1 then
            local owner = true
            local _, cpos = safe(C_Map.GetMapPosFromWorldPos, cont, vec, contMap)
            if cpos then
                local info = safe(C_Map.GetMapInfoAtPosition, contMap, cpos.x, cpos.y)
                if info and info.mapID then owner = info.mapID == uiMap end
            end
            if owner then out[#out + 1] = { pos.x, pos.y, tonumber(k) } end
        end
    end
    if apiOk then spots[uiMap] = out end -- map data not ready yet: try again next time
    return out
end

local function build()
    local child = WorldMapFrame.ScrollContainer.Child
    layer = CreateFrame("Frame", nil, child)
    layer:SetAllPoints()
    layer:SetFrameLevel(math.min(child:GetFrameLevel() + 2400, 9000))
    -- the "Gathering for crafting" box; our own frame, our own setting
    toggle = CreateFrame("CheckButton", "CraftifyGatherToggle", WorldMapFrame.ScrollContainer, "UICheckButtonTemplate")
    toggle:SetSize(24, 24); toggle:SetPoint("TOPLEFT", 44, -6)
    toggle:SetFrameLevel(math.min(child:GetFrameLevel() + 3000, 9500))
    toggle.text = rawget(toggle, "text") or rawget(toggle, "Text") or toggle:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    toggle.text:ClearAllPoints(); toggle.text:SetPoint("LEFT", toggle, "RIGHT", 2, 1); toggle.text:SetShadowColor(0, 0, 0, 1); toggle.text:SetShadowOffset(1, -1)
    toggle:SetScript("OnClick", function(b) CraftifyDB.gatherMap = b:GetChecked() and true or false; ns.FishMapRender() end)
    toggle:SetScript("OnEnter", function(b)
        GameTooltip:SetOwner(b, "ANCHOR_BOTTOMRIGHT"); GameTooltip:AddLine(ns.Tr("Gathering for crafting"))
        GameTooltip:AddLine(ns.Tr("Where to kill, skin or gather what your profession quest still needs: orange areas, an icon per spawn, the chance and about how many kills."), 1, 1, 1, true)
        GameTooltip:Show()
    end)
    toggle:SetScript("OnLeave", function() GameTooltip:Hide() end)
    fishToggle = CreateFrame("CheckButton", "CraftifyFishToggle", WorldMapFrame.ScrollContainer, "UICheckButtonTemplate")
    fishToggle:SetSize(24, 24); fishToggle:SetFrameLevel(toggle:GetFrameLevel())
    fishToggle.text = rawget(fishToggle, "text") or rawget(fishToggle, "Text") or fishToggle:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fishToggle.text:ClearAllPoints(); fishToggle.text:SetPoint("LEFT", fishToggle, "RIGHT", 2, 1); fishToggle.text:SetShadowColor(0, 0, 0, 1); fishToggle.text:SetShadowOffset(1, -1)
    fishToggle:SetScript("OnClick", function(b) CraftifyDB.fishMap = b:GetChecked() and true or nil; ns.FishMapRender() end)
    fishToggle:SetScript("OnEnter", function(b)
        GameTooltip:SetOwner(b, "ANCHOR_BOTTOMRIGHT"); GameTooltip:AddLine(ns.Tr("Fishing spots"))
        GameTooltip:AddLine(ns.Tr("Where the pools are and what you catch there at your skill."), 1, 1, 1, true)
        GameTooltip:Show()
    end)
    fishToggle:SetScript("OnLeave", function() GameTooltip:Hide() end)
    card = CreateFrame("Frame", nil, WorldMapFrame.ScrollContainer, "BackdropTemplate")
    card:SetPoint("BOTTOMLEFT", 12, 12)
    card:SetFrameLevel(math.min(child:GetFrameLevel() + 3000, 9500))
    card:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    card:SetBackdropColor(0.05, 0.07, 0.1, 0.82); card:SetBackdropBorderColor(BLUE[1], BLUE[2], BLUE[3], 0.6)
    card.text = ns.Translated(card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")); ns.SkinFont(card.text, "GameFontHighlightSmall")
    card.text:SetPoint("TOPLEFT", 10, -8); card.text:SetJustifyH("LEFT"); card.text:SetSpacing(3)
    card.close = CreateFrame("Button", nil, card, "UIPanelCloseButton"); card.close:SetSize(20, 20); card.close:SetPoint("TOPRIGHT", 2, 2)
    card.close:SetScript("OnClick", function()
        CraftifyDB.fishMap = nil; card:Hide(); layer:Hide(); if fishToggle then fishToggle:SetChecked(false) end
        print(ns.CHAT .. ns.Tr("fishing map hidden. Tick \"Fishing spots\" on the map to show it again."))
    end)
end

local function blob(W, H, x, y)
    nb = nb + 1
    local t = blobs[nb]
    if not t then
        t = layer:CreateTexture(nil, "ARTWORK"); t:SetTexture(MEDIA .. "blob"); t:SetVertexColor(BLUE[1], BLUE[2], BLUE[3], 0.42)
        blobs[nb] = t
    end
    local size = W * 0.06
    t:SetSize(size, size); t:ClearAllPoints(); t:SetPoint("CENTER", layer, "TOPLEFT", x * W, -y * H); t:Show()
end

local FISH_ICON
local function pin(W, H, x, y, text, gold, icon, rgb, tip) -- rgb: the ring colour (farm areas are orange); tip: hover text
    np = np + 1
    local p = pins[np]
    if not p then
        p = CreateFrame("Frame", nil, layer); p:SetSize(15, 15); p:SetFrameLevel(layer:GetFrameLevel() + 30) -- above the spawn icons; quest-icon size
        p.icon = p:CreateTexture(nil, "ARTWORK"); p.icon:SetAllPoints(); p.ring = p:CreateTexture(nil, "OVERLAY"); p.ring:SetTexture(MEDIA .. "ring"); p.ring:SetPoint("CENTER"); p.ring:SetSize(20, 20)
        p.label = ns.Translated(p:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")); ns.SkinFont(p.label, "GameFontNormalSmall"); p.label:SetPoint("TOP", p, "BOTTOM", 0, -1)
        p.label:SetShadowColor(0, 0, 0, 1); p.label:SetShadowOffset(1, -1)
        p:SetScript("OnEnter", function(s) if s.tip then GameTooltip:SetOwner(s, "ANCHOR_RIGHT"); GameTooltip:AddLine(s.tip, 1, 1, 1, true); GameTooltip:Show() end end)
        p:SetScript("OnLeave", function() GameTooltip:Hide() end)
        pins[np] = p
    end
    FISH_ICON = FISH_ICON or safe(C_Spell.GetSpellTexture, 7620) or 136245
    p.icon:SetTexture(icon or FISH_ICON)
    rgb = rgb or (gold and { 1, 0.82, 0.2 }) or BLUE
    p.ring:SetVertexColor(rgb[1], rgb[2], rgb[3])
    p.label:SetText(text)
    p.tip = tip -- hover only, clicks still reach the map (a click on a continent zone zooms in)
    if p.SetMouseMotionEnabled then p:SetMouseMotionEnabled(tip ~= nil); if p.SetMouseClickEnabled then p:SetMouseClickEnabled(false) end end
    p:ClearAllPoints(); p:SetPoint("CENTER", layer, "TOPLEFT", x * W, -y * H); p:Show()
end

local farmBlobs, nf = {}, 0
local function farmBlob(W, H, x, y)
    nf = nf + 1
    local t = farmBlobs[nf]
    if not t then t = layer:CreateTexture(nil, "ARTWORK"); t:SetTexture(MEDIA .. "blob"); t:SetVertexColor(1, 0.55, 0.15, 0.5); farmBlobs[nf] = t end
    local size = W * 0.05
    t:SetSize(size, size); t:ClearAllPoints(); t:SetPoint("CENTER", layer, "TOPLEFT", x * W, -y * H); t:Show()
end
local ORANGE = { 1, 0.55, 0.15 }
-- "Gathering for crafting": the monsters (herbs, ore) for the quest's materials,
-- the one you clicked plus the best two per material still to get (farm, buy, collect on the way). wide = a continent:
-- only the clicked one and the best one per material of this stage, at its best spot (QA: pins piled up)
local function farmSources(wide)
    local out, seen = {}, {}
    local function add(src, o, s)
        if src and not seen[src .. ":" .. o.id] and ns.FARM_SPOTS and ns.FARM_SPOTS[src] then -- one mob, two materials: both (QA)
            seen[src .. ":" .. o.id] = true
            out[#out + 1] = { src = src, item = o.id, spot = s and s.spot, s = s, left = math.max(0, (o.need or 0) - (o.got or 0)), buy = o.kind == "ah" }
        end
    end
    local ok, q = pcall(function() return ns.plan and ns.BuildQuest and ns.BuildQuest() end)
    local open = {}
    for _, o in ipairs(ok and q and q.objectives or {}) do
        local want = o.kind == "farm" or (o.kind == "ah" and (o.need or 0) > (o.got or 0)) or (o.kind == "collect" and not wide)
        if want and not o.done then open[#open + 1] = { o = o, list = ns.FarmSources and ns.FarmSources(o.id) or {} } end
    end
    for _, e in ipairs(open) do -- the one you clicked, while still needed
        if e.o.id == ns.farmMapItem then
            local hit
            for _, s in ipairs(e.list) do if s.src == ns.farmMapSrc then hit = s end end
            add(ns.farmMapSrc, e.o, hit)
        end
    end
    for _, e in ipairs(open) do
        for k = 1, math.min(wide and 1 or 2, #e.list) do add(e.list[k].src, e.o, e.list[k]) end
    end
    return out
end
ns.FarmMapSources = farmSources -- the offline test
function ns.FarmMapShown() local n = 0; for i = 1, nf do if farmBlobs[i]:IsShown() then n = n + 1 end end; return n end

-- the hover card of a farm icon: who, where, the chance, how many you still need and about how many kills that is
function ns.FarmTipLines(f)
    local s, lines = f.s, {}
    local item = ns.ItemName and ns.ItemName(f.item) or tostring(f.item)
    lines[#lines + 1] = { string.format(ns.Tr("Gathering for crafting: %s"), item), 1, 0.82, 0 }
    local who = ns.FARM_NAMES and ns.FARM_NAMES[f.src] or "?"
    if s and s.lo and s.lo > 0 then -- yellow above your level, red when too high (beginner QA)
        local lvl = UnitLevel and UnitLevel("player") or 60
        local col = s.lo > lvl + 2 and "|cffff5050" or s.lo > lvl and "|cffffd100" or ""
        who = who .. col .. string.format(ns.Tr(" (level %d-%d)"), s.lo, s.hi) .. (col ~= "" and "|r" or "")
    end
    if s and s.elite == 1 then who = who .. " " .. ns.Tr("(elite)") end
    lines[#lines + 1] = { who, 1, 1, 1 }
    if s and s.chance and s.chance > 0 then
        local tries = math.ceil(f.left * 100 / s.chance)
        local fmt = s.kind == "s" and "Skin it: %d%% per corpse, need %d more (skin about %d times)"
            or s.kind == "n" and "Gather it: %d%% per node, need %d more (gather about %d times)"
            or "Drops it: %d%% per kill, need %d more (kill about %d times)"
        lines[#lines + 1] = { string.format(ns.Tr(fmt), math.floor(s.chance + 0.5), f.left, tries), 0.4, 1, 0.45 }
    end
    local line = ns.plan and ns.LINE_NAMES and ns.LINE_NAMES[ns.plan.line]
    if line then lines[#lines + 1] = { string.format(ns.Tr("For your quest: leveling %s"), ns.Tr(line)), 0.8, 0.8, 0.8 } end
    if f.buy then lines[#lines + 1] = { ns.Tr("The plan buys it at the auction; farming it yourself saves gold."), 0.7, 0.7, 0.7 } end
    return lines
end

-- one small icon per spawn, thinned so they don't overlap; hovering lists every source close by
local dots, nd = {}, 0
local function dotEnter(d)
    GameTooltip:SetOwner(d, "ANCHOR_RIGHT")
    local shown, first = {}, true
    for i = 1, nd do
        local o = dots[i]
        if o:IsShown() and not shown[o.f] and math.abs(o.x - d.x) < 0.035 and math.abs(o.y - d.y) < 0.035 then
            shown[o.f] = true
            if not first then GameTooltip:AddLine(" ") end
            first = false
            for _, l in ipairs(ns.FarmTipLines(o.f)) do GameTooltip:AddLine(l[1], l[2], l[3], l[4], true) end
        end
    end
    GameTooltip:Show()
end
local function dot(W, H, x, y, f, icon)
    for i = 1, nd do local o = dots[i]; if o.f == f and math.abs(o.x - x) * 1.5 + math.abs(o.y - y) < 0.025 then return end end -- too close
    nd = nd + 1
    local d = dots[nd]
    if not d then
        d = CreateFrame("Frame", nil, layer); d:SetSize(12, 12); d:SetFrameLevel(layer:GetFrameLevel() + 20)
        d.icon = d:CreateTexture(nil, "ARTWORK"); d.icon:SetAllPoints()
        d.ring = d:CreateTexture(nil, "OVERLAY"); d.ring:SetTexture(MEDIA .. "ring"); d.ring:SetPoint("CENTER"); d.ring:SetSize(16, 16); d.ring:SetVertexColor(ORANGE[1], ORANGE[2], ORANGE[3])
        d:SetScript("OnEnter", dotEnter); d:SetScript("OnLeave", function() GameTooltip:Hide() end)
        if d.SetMouseMotionEnabled then d:SetMouseMotionEnabled(true) end
        if d.SetMouseClickEnabled then d:SetMouseClickEnabled(false) end -- a click still reaches the map
        dots[nd] = d
    end
    d.f, d.x, d.y = f, x, y
    d.icon:SetTexture(icon)
    d:ClearAllPoints(); d:SetPoint("CENTER", layer, "TOPLEFT", x * W, -y * H); d:Show()
end
function ns.FarmDotsShown() local n = 0; for i = 1, nd do if dots[i]:IsShown() then n = n + 1 end end; return n end

local target -- one pin for the NPC you're heading to: the quest "?", a pulsing ring, their name and why you go there
local function targetPin(W, H, x, y, name, why, size)
    if not target then
        -- quest-giver size: a 22px green "!", the name small under it, the reason on hover
        target = CreateFrame("Frame", nil, layer); target:SetSize(22, 22); target:SetFrameLevel(layer:GetFrameLevel() + 50)
        -- the bare "?" vanished on the map; now a dark disc in a violet ring with a wave going out, the size of the game's map circles
        target.disc = target:CreateTexture(nil, "BACKGROUND"); target.disc:SetAllPoints(); target.disc:SetTexture(MEDIA .. "blob"); target.disc:SetVertexColor(0.1, 0.03, 0.18, 0.95)
        target.ring = target:CreateTexture(nil, "BORDER"); target.ring:SetAllPoints(); target.ring:SetTexture(MEDIA .. "ring"); target.ring:SetVertexColor(0.78, 0.62, 1, 1)
        target.wave = target:CreateTexture(nil, "BORDER"); target.wave:SetAllPoints(); target.wave:SetTexture(MEDIA .. "ring"); target.wave:SetVertexColor(0.85, 0.7, 1, 1)
        target.icon = target:CreateTexture(nil, "ARTWORK"); target.icon:SetPoint("CENTER")
        if ns.SetQuestMark then ns.SetQuestMark(target.icon) else target.icon:SetTexture("Interface\\GossipFrame\\AvailableQuestIcon") end
        local ag = target.wave:CreateAnimationGroup(); ag:SetLooping("REPEAT")
        local sc = ag:CreateAnimation("Scale"); if sc.SetScaleFrom then sc:SetScaleFrom(1, 1); sc:SetScaleTo(1.8, 1.8) else sc:SetScale(1.8, 1.8) end; sc:SetDuration(1.2)
        local a = ag:CreateAnimation("Alpha"); a:SetFromAlpha(0.9); a:SetToAlpha(0); a:SetDuration(1.2)
        target.anim = ag
        target.label = ns.Translated(target:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")); ns.SkinFont(target.label, "GameFontNormalSmall")
        target.label:SetPoint("TOP", target, "BOTTOM", 0, 1); target.label:SetShadowColor(0, 0, 0, 1); target.label:SetShadowOffset(1, -1)
        target:SetScript("OnEnter", function(s)
            GameTooltip:SetOwner(s, "ANCHOR_RIGHT"); GameTooltip:AddLine(s.name or "", 0.45, 1, 0.45)
            if s.why and s.why ~= "" then GameTooltip:AddLine(s.why, 1, 1, 1, true) end
            GameTooltip:AddLine(ns.Tr("Right-click: hide until the next place."), 0.6, 0.6, 0.6, true)
            GameTooltip:Show()
        end)
        target:SetScript("OnLeave", function() GameTooltip:Hide() end)
        -- right-click hides the mark (map, minimap, arrow) until the quest sends you somewhere else, like the arrow's
        target:SetScript("OnMouseUp", function(_, button)
            if button ~= "RightButton" or not ns.mapTarget then return end
            ns.mapTarget.dismissed = true; GameTooltip:Hide()
            ns.Try("map pin hide", ns.FishMapRender); if ns.NavUpdate then ns.Try("map pin hide", ns.NavUpdate) end
        end)
    end
    target.name, target.why = name, why
    target.label:SetText("") -- no caption: other quest addons show only the mark, the name is on hover
    target:SetSize(size or 28, size or 28); target.icon:SetSize((size or 28) * 0.7, (size or 28) * 0.7)
    target:ClearAllPoints(); target:SetPoint("CENTER", layer, "TOPLEFT", x * W, -y * H); target:Show()
    if target.anim and not target.anim:IsPlaying() then target.anim:Play() end
end

local function me()
    local skill, _, mod = ns.FishSkill()
    return { skill = math.max(1, skill), mod = mod, side = ns.Faction(), cont = ns.FishContinent(), cook = (ns.Skill(185)) }
end

local function fishLine(list, n)
    local parts = {}
    for k = 1, math.min(#list, n * 2), 2 do
        parts[#parts + 1] = (ns.FISH_NAMES[list[k]] or ("item " .. list[k])):gsub("^Raw ", "") .. string.format(" |cff8fb8d8%.0f%%|r", list[k + 1] / 10)
    end
    return table.concat(parts, ", ")
end

local function render()
    if not WorldMapFrame or not WorldMapFrame:IsShown() then return end -- OnShow draws it when the map opens
    if not layer then build() end
    for i = 1, nb do blobs[i]:Hide() end
    for i = 1, np do pins[i]:Hide() end
    for i = 1, nd do dots[i]:Hide() end
    for i = 1, nf do farmBlobs[i]:Hide() end -- QA: the orange areas stayed on every map after a zoom or zone change
    nb, np, nf, nd = 0, 0, 0, 0
    card:Hide()
    if target then target:Hide() end
    local fishing = on()
    local mapID = WorldMapFrame:GetMapID()
    local info = C_Map.GetMapInfo and safe(C_Map.GetMapInfo, mapID)
    local mt = type(info) == "table" and info.mapType or nil -- 0 cosmic, 1 world, 2 continent, 3+ zone
    local world, wide = (mt and mt < 2) or mapID == 946 or mapID == 947, (mt and mt <= 2) or mapID == 1414 or mapID == 1415
    local gather = CraftifyDB.gatherMap == true -- the map's "Gathering for crafting" box: off until you tick it
    local farm = (world or not gather) and {} or farmSources(wide)
    if toggle then -- the box shows while a profession route is open
        toggle:SetShown(ns.plan ~= nil and not world); toggle:SetChecked(gather)
        toggle.text:SetText(ns.Tr("Gathering for crafting"))
        local showFish = not world and (ns.plan ~= nil or fishing or (ns.state and ns.state.line == ns.FISHING))
        fishToggle:SetShown(showFish and true or false); fishToggle:SetChecked(fishing)
        fishToggle.text:SetText(ns.Tr("Fishing spots"))
        fishToggle:ClearAllPoints(); fishToggle:SetPoint("TOPLEFT", 44, toggle:IsShown() and -30 or -6)
    end
    if not fishing and not ns.mapTarget and not farm[1] then layer:Hide(); return end
    layer:Show()
    local child = WorldMapFrame.ScrollContainer.Child
    local W, H = child:GetWidth(), child:GetHeight()
    -- the NPC you're heading to (trainer, vendor): our own pin with their name. The game's user waypoint shows
    -- nothing in Forever, so the map draws it itself, on the zone and on the continent.
    local t = ns.mapTarget
    if t and not t.dismissed then
        local x, y
        if mapID == t.map then x, y = t.x, t.y
        else
            local a, b, c, d = safe(C_Map.GetMapRectOnMap, t.map, mapID)
            if a and b > a then x, y = a + (b - a) * t.x, c + (d - c) * t.y end
        end
        if x then targetPin(W, H, x, y, t.name, t.why, wide and 24 or 28) end -- the game's map-circle size, a bit smaller on a continent
    end
    -- gathering for crafting: on the zone where they stand, orange areas, an icon per spawn (hover: chance, how many,
    -- about how many kills) and one labelled pin; on a continent or a neighbour's map one pin at the best spot
    for _, f in ipairs(farm) do
        local mob = ns.FARM_NAMES and ns.FARM_NAMES[f.src] or ""
        local label = mob .. (f.item and ns.ItemName and ("\n|cffffffff" .. ns.ItemName(f.item) .. (f.left > 0 and (" ×" .. f.left) or "") .. "|r") or "")
        local icon = f.item and C_Item and safe(C_Item.GetItemIconByID, f.item) or 134400
        local tip = string.format(ns.Tr("Orange areas: where %s stands. Craftify shows them for your quest's materials."), mob)
        local function pinAt(x, y) -- the quest "?" you clicked stands there already: no second label on top of it (QA)
            if t and t.map == mapID and math.abs(t.x - x) < 0.01 and math.abs(t.y - y) < 0.01 then return end
            pin(W, H, x, y, label, false, icon, ORANGE, tip)
        end
        for _, g in ipairs(ns.FarmPlace(f.src) or {}) do
            if g.map == mapID then
                for _, p in ipairs(g.pts) do farmBlob(W, H, p[1], p[2]); dot(W, H, p[1], p[2], f, icon) end
                pinAt(g[2] / 100, g[3] / 100)
            elseif not f.spot or f.spot.map == g.map then
                local a, b, c, d = safe(C_Map.GetMapRectOnMap, g.map, mapID)
                if a and b > a and d > c then
                    local x, y = a + (b - a) * g[2] / 100, c + (d - c) * g[3] / 100
                    if x >= 0 and x <= 1 and y >= 0 and y <= 1 then pin(W, H, x, y, label, false, icon, ORANGE, tip) end
                end
            end
        end
    end
    if not fishing then return end
    local m = me()
    local zid, z = ns.FishZoneByMap(mapID)
    if z then
        local list = ns.FishSpots(mapID, z[3])
        local kinds = {}
        for _, s in ipairs(list) do blob(W, H, s[1], s[2]); kinds[s[3]] = true end
        local c = ns.FishChance(m.skill + m.mod, z[5])
        local lines = { string.format("|cff9fd0ffFishing in %s|r", z[1]),
            string.format("catch %s%d%%|r at your skill %d  ·  100%% from skill %d", c >= 100 and "|cff7fd17f" or "|cffffd27a", c, m.skill + m.mod, math.max(1, z[5] + 95)) }
        if #z[6] > 0 then lines[#lines + 1] = "you catch: " .. fishLine(z[6], 4) else lines[#lines + 1] = "|cffa8977ano catch data for this zone yet|r" end
        local names = {}
        for k in pairs(kinds) do names[#names + 1] = ns.FISH_POOL_NAMES[k] end
        table.sort(names)
        if #list > 0 then lines[#lines + 1] = "|cff8fb8d8blue areas|r: where schools spawn (" .. table.concat(names, ", ") .. ")" end
        card.text:SetWidth(0) -- measure the new text at its natural width, not last zone's
        card.text:SetText(table.concat(lines, "\n"))
        card:SetSize(math.min(460, math.max(card.text:GetStringWidth(), 160)) + 30, card.text:GetStringHeight() + 16)
        card.text:SetWidth(card:GetWidth() - 30)
        card:SetSize(card:GetWidth(), card.text:GetStringHeight() + 16)
        card:Show()
    elseif mapID == 1414 or mapID == 1415 then
        local cont = mapID == 1414 and 1 or 0
        local route = ns.FishRoute(m)
        local labels, order, gold = {}, {}, {} -- one pin per zone; a zone used twice shows "75–225"
        local function mark(id, text, isGold, from, to)
            local zz = ns.FISH_ZONES[id]
            if not zz or zz[3] ~= cont then return end
            local l = labels[id]
            if not l then l = {}; labels[id] = l; order[#order + 1] = id end
            if text then l.text = text end
            if from then l.from = math.min(l.from or from, from); l.to = math.max(l.to or to, to) end
            gold[id] = gold[id] or isGold
        end
        local best = ns.FishZones({ skill = m.skill, mod = m.mod, side = m.side, cont = cont, cook = m.cook })[1]
        if best then mark(best.id, "|cffffd27afish here now|r", true) end
        for _, s in ipairs(route) do mark(s.zone.id, nil, false, s.from, s.to) end
        for _, id in ipairs(order) do
            local l, zz = labels[id], ns.FISH_ZONES[id]
            local minX, maxX, minY, maxY = safe(C_Map.GetMapRectOnMap, zz[2], mapID)
            local range = l.from and ("|cff9fd0ff" .. l.from .. "–" .. l.to .. "|r") or nil
            local text = l.text and range and (l.text .. "\n" .. range) or l.text or range
            if minX then pin(W, H, (minX + maxX) / 2, (minY + maxY) / 2, text, gold[id]) end
        end
    end
end
local function safeRender() local ok, err = pcall(render); if not ok then ns.LogError("fishmap", err) end end
ns.FishMapRender = safeRender
function ns.MapTargetPin() return target end -- the offline test clicks it
function ns.FishMapOn() return on() end -- the offline test

local hooked = false
local function hookMap()
    if hooked or not WorldMapFrame then return end
    hooked = true
    pcall(hooksecurefunc, WorldMapFrame, "OnMapChanged", safeRender)
    WorldMapFrame:HookScript("OnShow", safeRender)
    local child = WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer.Child
    if child then child:HookScript("OnSizeChanged", safeRender) end -- maximise/minimise moves the areas
end
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN"); ev:RegisterEvent("ADDON_LOADED")
ev:SetScript("OnEvent", function(...) ns.Try("fishmap event", ns.FishMapOnEvent, ...) end) -- errors logged (review #11)
ns.FishMapOnEvent = (function(_, e, name)
    if e == "PLAYER_LOGIN" or name == "Blizzard_WorldMap" then hookMap() end
end)
