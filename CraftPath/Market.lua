-- Craftify Workshop (the author): players with Craftify on your realm and side can find who crafts an item and for how
-- much (their own materials, or for the work with yours). Off by default. When on, the addon sends small hidden addon
-- messages (not chat): it answers "who can make X?" with your price and asks the same for you. It never trades,
-- whispers or mails for you; "Write" only opens the chat line with a ready text, you press Enter yourself.
-- Only your realm and faction: the hidden channel is per realm, and every message carries realm + side, checked.
local _, ns = ...
local safe = ns.safe
local PREFIX, CHANNEL = "CraftPathMk", "CraftPathMarket"

local function realm() return (safe(GetNormalizedRealmName) or safe(GetRealmName) or "?"):gsub("[%s%-]", "") end
local function enabled() return CraftPathCharDB and CraftPathCharDB.market and CraftPathCharDB.market.on end
local function settings()
    CraftPathCharDB.market = CraftPathCharDB.market or {}
    return CraftPathCharDB.market
end
ns.MarketEnabled = enabled

-- what you can make: item -> recipe spell (known recipes of every profession Craftify has seen)
local function myMakes()
    local out = {}
    for spell in pairs(CraftPathCharDB.known or {}) do
        local r = ns.RECIPES[spell]
        if r and r[2] and r[2] > 0 then out[r[2]] = spell end
    end
    return out
end
-- your price for one: own materials = their cost at today's prices + your markup; work only (their materials) = markup
function ns.MarketPrice(spell)
    local r = ns.RECIPES[spell]
    local cost = ns.RecipeCost(r, ns.Ctx()) or 0
    local mk = (settings().markup or 25) / 100
    local per = math.max(1, r[3] or 1)
    local own = math.ceil(cost * (1 + mk) / per / 100) * 100        -- round up to silver
    local labor = math.max(100, math.ceil(cost * mk / per / 100) * 100)
    return own, labor
end

-- ---------- the hidden channel ----------
local function channelId()
    local id = safe(GetChannelName, CHANNEL)
    return type(id) == "number" and id > 0 and id or nil
end
local function joinChannel()
    if channelId() then return channelId() end
    pcall(JoinTemporaryChannel or JoinChannelByName, CHANNEL)
    for i = 1, NUM_CHAT_WINDOWS or 10 do -- keep it out of the chat windows
        local cf = _G["ChatFrame" .. i]
        if cf and ChatFrame_RemoveChannel then pcall(ChatFrame_RemoveChannel, cf, CHANNEL) end
    end
    return channelId()
end
-- Classic once switched addon messages in custom channels off (1.13.3); Forever allows them today, but if the server
-- refuses, we stop using the channel for an hour and ask your guild instead. Throttle / lockdown: just don't resend.
local function failed(res)
    if res == false then return true end
    if type(res) ~= "number" then return false end -- nil/true: older API or success
    local R = Enum and Enum.SendAddonMessageResult
    return res ~= (R and R.Success or 0)
end
local function refused(res)
    local R = Enum and Enum.SendAddonMessageResult or {}
    return res == R.InvalidChannel or res == R.NotInChannel or res == R.ChannelNotFound or res == false
end
local function rawSend(msg, kind, target)
    local ok, res = pcall(C_ChatInfo.SendAddonMessage, PREFIX, msg, kind, target)
    if not ok then return false, false end
    return not failed(res), res
end
local function send(msg, kind, target)
    if not C_ChatInfo or not C_ChatInfo.SendAddonMessage then return false end
    if kind == "CHANNEL" then
        local paused = time() < (CraftPathDB.marketPause or 0)
        local id = not paused and joinChannel()
        if id then
            local ok, res = rawSend(msg, "CHANNEL", tostring(id))
            if ok then return true end
            if refused(res) then CraftPathDB.marketPause = time() + 3600 end
        end
        if IsInGuild and IsInGuild() then return (rawSend(msg, "GUILD")) end -- the fallback
        return false
    end
    return (rawSend(msg, kind, target))
end
ns.MarketSend = send -- the offline test replaces the game call

-- ---------- asking and answering ----------
ns.marketOffers = {} -- item -> { [sender] = { name, own, labor, skill, t } }
local answered, asked, told = {}, {}, {}
ns.marketLastAsk = 0 -- one ask every 2 seconds at most (the offline test resets it)
function ns.MarketAsk(item)
    if not enabled() or time() - ns.marketLastAsk < 2 then return false end
    ns.marketLastAsk = time()
    if not (asked[item] and time() - asked[item] < 30 and ns.marketOffers[item]) then -- a repeat keeps the answers (QA)
        ns.marketOffers = { [item] = {} } -- only the item you look at now: the list can't grow forever
    end
    asked[item] = time()
    if C_Timer then C_Timer.After(10, function() ns.MarketRender() end) end -- "asking..." turns into the answer
    return send(string.format("Q|%d|%s|%s", item, realm(), ns.Faction()), "CHANNEL")
end

-- a message from another player: untrusted data, parsed strictly
local function onMessage(text, sender, dist)
    if not enabled() or type(text) ~= "string" or #text > 200 or type(sender) ~= "string" then return end
    local me = safe(UnitName, "player")
    if sender == me or sender:match("^([^%-]+)") == me then return end
    local p = {}
    for part in (text .. "|"):gmatch("([^|]*)|") do p[#p + 1] = part end
    local kind, a, b, c, d, e, f = p[1], p[2], p[3], p[4], p[5], p[6], p[7]
    if kind == "Q" then -- someone asks who can make item a; b realm, c side
        local item = tonumber(a)
        if not item or b ~= realm() or c ~= ns.Faction() then return end
        local spell = myMakes()[item]
        if not spell then return end
        local key = sender .. ":" .. item
        local now, recent = time(), 0
        for k, t in pairs(answered) do -- forget old answers while counting the recent ones (the table stays small)
            if now - t >= 30 then answered[k] = nil elseif now - t < 10 then recent = recent + 1 end
        end
        if answered[key] then return end
        -- the game allows about 10 addon messages per prefix in a burst: never more than 5 answers in 10 seconds
        if recent >= 5 then return end
        answered[key] = now
        local own, labor = ns.MarketPrice(spell)
        local skill = ns.Skill(ns.RECIPES[spell][1]) or 0
        send(string.format("O|%d|%d|%d|%d|%s|%s", item, own, labor, skill, realm(), ns.Faction()), "WHISPER", sender)
        if not told[sender] or now - told[sender] > 60 then -- a line in your chat, at most once a minute per player
            told[sender] = now
            print(ns.CHAT .. string.format(ns.Tr("%s is looking for %s: you can make it (your price %s)."), sender, ns.ItemName and ns.ItemName(item) or item, ns.MoneyText and ns.MoneyText(own) or own))
        end
    elseif kind == "O" then -- an offer for item a: own b, labor c, skill d, realm e, side f
        local item, own, labor, skill = tonumber(a), tonumber(b), tonumber(c), tonumber(d)
        if not (item and own and labor) or e ~= realm() or f ~= ns.Faction() then return end
        if own < 0 or own > 1e9 or labor < 0 or labor > 1e9 then return end
        -- only answers to what YOU asked in the last minute, sent to you by whisper: no fake offers pushed to everyone (review)
        if dist ~= nil and dist ~= "WHISPER" then return end
        if not asked[item] or time() - asked[item] > 60 then return end
        local list = ns.marketOffers[item] or {}
        local n = 0
        for _ in pairs(list) do n = n + 1 end
        if n >= 20 and not list[sender] then return end
        ns.marketOffers[item] = list
        list[sender] = { name = sender, own = own, labor = labor, skill = math.max(0, math.min(300, skill or 0)), t = time() }
        if ns.MarketRender then pcall(ns.MarketRender) end
    end
end
ns.MarketOnMessage = onMessage

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN"); ev:RegisterEvent("CHAT_MSG_ADDON")
ev:SetScript("OnEvent", function(...) ns.Try("market event", ns.MarketOnEvent, ...) end) -- errors logged (review #11)
ns.MarketOnEvent = (function(_, e, prefix, text, dist, sender)
    if e == "PLAYER_LOGIN" then
        if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX) end
        if enabled() then ns.MarketFilterOn(); C_Timer.After(5, function() pcall(joinChannel) end) end
    elseif not ns.Secret(prefix, text, dist, sender) and prefix == PREFIX then -- hidden values (Forever instances): skipped
        pcall(onMessage, text, sender, dist)
    end
end)
-- keep the channel's join/leave notices out of the chat; the filter goes into Blizzard's chat only once the Workshop is on
local function hide(_, _, ...) -- any field naming our channel (the notice events put it in different places)
    for i = 1, select("#", ...) do
        local v = select(i, ...)
        if ns.Secret(v) then return false end -- hidden values: leave the chat alone
        if type(v) == "string" and v:find(CHANNEL, 1, true) then return true end
    end
    return false
end
ns.MarketNoticeFilter = hide -- the offline test
local function filterOn() -- the game ignores a filter added twice
    if not ChatFrame_AddMessageEventFilter then return end
    pcall(ChatFrame_AddMessageEventFilter, "CHAT_MSG_CHANNEL_NOTICE", hide)
    pcall(ChatFrame_AddMessageEventFilter, "CHAT_MSG_CHANNEL_NOTICE_USER", hide)
end
ns.MarketFilterOn = filterOn
function ns.MarketSetEnabled(on)
    settings().on = on or nil
    if on then filterOn(); pcall(joinChannel)
    elseif channelId() and LeaveChannelByName then pcall(LeaveChannelByName, CHANNEL) end
end

-- ---------- the window: search an item, see who makes it ----------
local M = CreateFrame("Frame", "CraftPathWorkshop", UIParent, "BackdropTemplate")
M:SetSize(380, 470); M:SetPoint("CENTER", 0, 40); M:SetFrameStrata("MEDIUM"); M:SetToplevel(true); M:EnableMouse(true); M:SetMovable(true); M:SetClampedToScreen(true)
M:RegisterForDrag("LeftButton"); M:SetScript("OnDragStart", M.StartMoving); M:SetScript("OnDragStop", M.StopMovingOrSizing); M:Hide()
if ns.SkinPanel then ns.SkinPanel(M, true) end -- a full window, not a see-through popup (the author: the panel showed through)
if UISpecialFrames then table.insert(UISpecialFrames, "CraftPathWorkshop") end
local function text(parent, font)
    local t = ns.Translated(parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall"))
    if ns.SkinFont then ns.SkinFont(t, font or "GameFontHighlightSmall") end
    t:SetJustifyH("LEFT")
    return t
end
M.icon = M:CreateTexture(nil, "ARTWORK"); M.icon:SetSize(26, 26); M.icon:SetPoint("TOPLEFT", 16, -12); M.icon:SetTexture("Interface\\Icons\\Trade_BlackSmithing")
M.title = text(M, "GameFontNormalLarge"); M.title:SetPoint("LEFT", M.icon, "RIGHT", 8, 0); M.title:SetText("Workshop")
local x = ns.MakeButton(M); x:SetSize(24, 22); x:SetPoint("TOPRIGHT", -12, -12); x:SetText("×"); x:SetScript("OnClick", function() M:Hide() end)
M.state = text(M); M.state:SetPoint("TOPLEFT", 18, -46); M.state:SetWidth(240)
M.toggle = ns.Translated(ns.MakeButton(M)); M.toggle:SetSize(96, 22); M.toggle:SetPoint("TOPRIGHT", -14, -42)
M.toggle:SetScript("OnClick", function() ns.MarketSetEnabled(not enabled()); ns.MarketRender() end)
local okBox, box = pcall(CreateFrame, "EditBox", "CraftPathWorkshopSearch", M, "SearchBoxTemplate")
M.search = okBox and box or CreateFrame("EditBox", "CraftPathWorkshopSearch", M, "InputBoxTemplate")
M.search:SetSize(340, 20); M.search:SetPoint("TOPLEFT", 22, -78); M.search:SetAutoFocus(false)
local hint = rawget(M.search, "Instructions") -- the grey text inside the empty box, in your language
if hint and hint.SetText then hint:SetText(ns.Tr("Item to order: 3+ letters")) end
M.search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
M.search:HookScript("OnTextChanged", function(self)
    local q = self:GetText()
    if type(q) == "string" and q == "" then M.picked = nil end -- an empty box: back to "how it works" (QA)
    ns.MarketRender()
end)
M.rows, M.offers = {}, {}
M.foot = text(M); M.foot:SetPoint("BOTTOMLEFT", 18, 14); M.foot:SetWidth(344); M.foot:SetWordWrap(true)
M.foot:SetText("Only players with Craftify on your realm and side. The deal is yours: trade window or mail; the addon never sells or pays.")
M.offerHead = text(M, "GameFontNormal"); M.offerHead:SetPoint("TOPLEFT", 18, -270)
-- how it works, while nothing is searched (the beginner QA: an empty window said nothing)
M.help = text(M); M.help:SetPoint("TOPLEFT", 18, -110); M.help:SetWidth(344); M.help:SetWordWrap(true); M.help:SetSpacing(4)
M.help:SetText("How it works:\n1. Turn it on. Craftify players on your realm and side then see which crafts you can make, and you see theirs.\n2. Type the item you want made and click it. Craftify asks who online makes it.\n3. Click a crafter: a ready whisper opens in your chat line, you press Enter yourself. Trade window or mail: the deal is between you two.")

local productIndex -- every craftable item's name, for the search
local function products()
    if productIndex then return productIndex end
    productIndex = {}
    local seen = {}
    for _, r in pairs(ns.RECIPES) do
        local id = r[2]
        if id and id > 0 and not seen[id] and ns.ITEMS[id] then seen[id] = true; productIndex[#productIndex + 1] = { id = id, name = ns.ITEMS[id][1]:lower() } end
    end
    return productIndex
end
local function money(c) local ok, s = pcall(GetCoinTextureString, c or 0, 12); return ok and s or (ns.Money and ns.Money(c) or tostring(c)) end
ns.MoneyText = money

local function row(list, i, parent, y, two) -- two: the name on top, the prices under it (QA: they overlapped)
    local b = list[i]
    if not b then
        b = CreateFrame("Button", nil, parent); b:SetSize(344, two and 36 or 20)
        local hl = b:CreateTexture(nil, "HIGHLIGHT"); hl:SetColorTexture(1, 1, 1, 0.08); hl:SetAllPoints()
        b.t = text(b); b.t:SetWordWrap(false)
        b.r = text(b); b.r:SetWordWrap(false)
        if two then
            b.t:SetPoint("TOPLEFT", 4, -3); b.t:SetWidth(336)
            b.r:SetPoint("BOTTOMLEFT", 14, 4); b.r:SetWidth(326)
        else
            b.t:SetPoint("LEFT", 4, 0); b.t:SetWidth(250)
            b.r:SetPoint("RIGHT", -4, 0); b.r:SetWidth(86); b.r:SetJustifyH("RIGHT")
        end
        list[i] = b
    end
    b:ClearAllPoints(); b:SetPoint("TOPLEFT", 18, y); b:Show()
    return b
end
function ns.MarketRender()
    if not M:IsShown() then return end
    M.state:SetText(enabled() and "|cff7fd17fOn:|r your recipes are visible to others here." or "|cffaaaaaaOff:|r turn it on to find crafters and to be found.")
    M.toggle:SetText(enabled() and "Turn off" or "Turn on")
    for _, b in ipairs(M.rows) do b:Hide() end
    for _, b in ipairs(M.offers) do b:Hide() end
    local q = M.search:GetText()
    q = type(q) == "string" and q:lower() or ""
    local n = 0
    if #q >= 3 then
        for _, p in ipairs(products()) do
            if n >= 8 then break end
            if p.name:find(q, 1, true) then
                n = n + 1
                local b = row(M.rows, n, M, -104 - (n - 1) * 20)
                local mine = myMakes()[p.id]
                b.t:SetText((ns.ItemName and ns.ItemName(p.id) or p.name) .. (mine and "  |cff7fd17f(" .. ns.Tr("you make it") .. ")|r" or ""))
                b.r:SetText(rawget(M, "picked") == p.id and "|cffffd100" .. ns.Tr("asked") .. "|r" or "")
                b.t:SetWidth(rawget(M, "picked") == p.id and 250 or 336)
                b:SetScript("OnClick", function() M.picked = p.id; ns.MarketAsk(p.id); ns.MarketRender() end)
            end
        end
    end
    local item = rawget(M, "picked") -- set by a click on an item
    M.help:SetShown(n == 0 and not item)
    M.offerHead:SetText(item and string.format(ns.Tr("Who makes %s:"), ns.ItemName and ns.ItemName(item) or item) or "")
    local k = 0
    for _, o in pairs(item and ns.marketOffers[item] or {}) do
        k = k + 1
        if k > 5 then break end -- the footer stays clear (QA)
        local b = row(M.offers, k, M, -292 - (k - 1) * 38, true)
        b.t:SetText(string.format("%s  |cffa8977a" .. ns.Tr("skill %d") .. "|r", o.name, o.skill))
        b.r:SetText(string.format(ns.Tr("%s with theirs · %s for the work"), money(o.own), money(o.labor)))
        b:SetScript("OnClick", function() -- opens the chat line with a ready whisper; you send it yourself
            local who = o.name
            local line = string.format(ns.Tr("Hi! Could you craft %s? Your price %s with your materials, or %s for the work with mine."), ns.ItemName and ns.ItemName(item) or item, ns.Money and ns.Money(o.own) or o.own, ns.Money and ns.Money(o.labor) or o.labor)
            if ChatFrame_OpenChat then pcall(ChatFrame_OpenChat, "/w " .. who .. " " .. line) end
        end)
    end
    if item and k == 0 then
        local b = row(M.offers, 1, M, -292, true)
        local waiting = enabled() and asked[item] and time() - asked[item] < 10
        b.t:SetText(not enabled() and ns.Tr("Turn the workshop on to ask.") or waiting and ns.Tr("Asking players online: answers come in a few seconds...")
            or ns.Tr("Nobody online with Craftify makes it yet. Ask again later."))
        b.r:SetText(""); b:SetScript("OnClick", nil)
    end
end
M:SetScript("OnShow", function() ns.MarketRender() end)
function ns.ShowWorkshop() -- opens beside the Craftify panel, never on top of it
    if M:IsShown() then M:Hide(); return end
    local P = ns.Panel
    M:ClearAllPoints()
    if P and P:IsShown() then -- the side with room (the author keeps the panel at the right edge)
        local r, sw = P:GetRight(), UIParent:GetRight()
        if type(r) == "number" and type(sw) == "number" and r + M:GetWidth() + 8 > sw then M:SetPoint("TOPRIGHT", P, "TOPLEFT", -8, 0)
        else M:SetPoint("TOPLEFT", P, "TOPRIGHT", 8, 0) end
    else M:SetPoint("CENTER", 0, 40) end
    M:Show()
end
