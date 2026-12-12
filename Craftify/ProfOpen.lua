-- Craftify. Copyright (c) 2026 Favoritchannel. License: GPL-2.0-or-later (see LICENSE and NOTICE).
-- A craft row opens its profession: when the game's profession window is shut (or shows another profession), a click
-- on a "craft"/"make" row opens the right one and then selects the recipe. Opening a profession is a spell cast, which only
-- a secure button may do, so one secure button (type "spell") is laid over the row under the mouse, out of combat only.
-- It is placed by screen position (never anchored to our rows, which move while you scroll); in combat the row only selects.
-- Also here (a row click that acts in a game window): the bulk buy at a merchant, at the end of this file.
local _, ns = ...
local safe = ns.safe
local LINE_SPELL = { [171] = 2259, [164] = 2018, [333] = 7411, [202] = 4036, [165] = 2108, [197] = 3908, [185] = 2550, [129] = 3273, [186] = 2656 } -- 2656 Smelting

local function openLine()
    local pf = rawget(_G, "ProfessionsFrame") or rawget(_G, "TradeSkillFrame")
    if not (pf and pf:IsShown()) then return nil end
    local info = C_TradeSkillUI and C_TradeSkillUI.GetBaseProfessionInfo and safe(C_TradeSkillUI.GetBaseProfessionInfo)
    local id = type(info) == "table" and info.professionID
    return (type(id) == "number" and id > 0) and id or true -- open, its line not reported yet (0 for a moment): no cover, a 2nd cast would close it
end
-- the client's name of the profession spell (what the secure button casts)
function ns.ProfessionSpellName(line)
    local id = LINE_SPELL[line or 0]
    return id and ns.SpellName(id) or nil
end

local O = CreateFrame("Button", "CraftifyOpenProfession", UIParent, "SecureActionButtonTemplate")
if not InCombatLockdown() then O:SetAttribute("type", "spell"); O:Hide() end -- a /reload mid-fight: set on the first hover
O:SetFrameStrata("DIALOG")
ns.ProfOverlay = O -- the offline test
-- clicks fire on the edge the game's action buttons use
local function keyDown()
    local down = C_CVar and C_CVar.GetCVarBool and safe(C_CVar.GetCVarBool, "ActionButtonUseKeyDown")
    if down == nil and GetCVarBool then down = safe(GetCVarBool, "ActionButtonUseKeyDown") end
    return down
end
local function registerClicks() O:RegisterForClicks(keyDown() and "LeftButtonDown" or "LeftButtonUp") end
registerClicks()
-- right-click belongs to the row under it ("skip this step"): forwarded below. Never SetPassThroughButtons: it's a
-- protected call on modern clients, and an addon calling it gets "blocked from an action only available to the Blizzard UI"
O.passRight = false
O:SetScript("OnMouseUp", function(self, button)
    if rawget(self, "passRight") or button ~= "RightButton" then return end
    local r = rawget(self, "row"); local fn = r and r:GetScript("OnClick")
    if fn then ns.Try("prof right-click", fn, r, "RightButton") end
end)
O:SetScript("PreClick", function(self) ns.pendingRecipe = rawget(self, "recipe") end)
-- a button that also does its own thing (writtodo's Craft orders the writ) gets its click after the cast
O:SetScript("PostClick", function(self, button)
    local r = rawget(self, "row"); local fn = button == "LeftButton" and r and rawget(r, "clickThrough") and r:GetScript("OnClick")
    if fn then ns.pendingRecipe = nil; ns.Try("prof click", fn, r, "LeftButton") end -- its own click did the job: no "click the row again"
end)
O:SetScript("OnEnter", function(self) local r = rawget(self, "row"); local fn = r and r:GetScript("OnEnter"); if fn then pcall(fn, r) end end)
O:SetScript("OnLeave", function(self)
    GameTooltip:Hide()
    if not InCombatLockdown() then self:Hide() end
end)
-- the panel closed, scrolled or laid its rows out again: the cover must not outlive its row
-- Still over a row after a relayout: that row's own hover covers it again with its current data.
function ns.ProfOverlayHide(relayout)
    if InCombatLockdown() or not O:IsShown() then return end
    local row = rawget(O, "row")
    O:Hide(); O.row = nil
    if relayout and row and C_Timer then
        C_Timer.After(0, function()
            if not (row:IsVisible() and row:IsMouseOver()) then return end
            local fn = row:GetScript("OnEnter"); if fn then pcall(fn, row) end -- its tooltip
            if rawget(row, "profO") then ns.Try("prof hover", ns.ProfHover, row, row.profO) end -- the game's GetScript leaves out HookScript hooks
        end)
    end
end
if ns.Panel then ns.Panel:HookScript("OnHide", function() ns.ProfOverlayHide() end) end

-- the mouse came onto a row: if it's a craft row of a profession that isn't open, cover it with the secure button
function ns.ProfHover(row, o)
    if InCombatLockdown() or not (o and (o.kind == "craft" or o.kind == "make") and o.spell) then return end
    local r = ns.RECIPES and ns.RECIPES[o.spell]
    local line = r and not r.de and r[1] -- a disenchant step is a spell on an item, not the Enchanting window
    local name = ns.ProfessionSpellName(line)
    local open = openLine()
    if not name or open == line or open == true then return end
    local s, us = row:GetEffectiveScale(), UIParent:GetEffectiveScale()
    local l, t, w, h = row:GetLeft(), row:GetTop(), row:GetWidth(), row:GetHeight()
    if type(l) ~= "number" or type(t) ~= "number" or type(s) ~= "number" or type(us) ~= "number" or us == 0 then return end
    local sk = rawget(row, "skip"); if sk and sk:IsShown() then w = w - 24 end -- the row's "x" stays its own button
    O:ClearAllPoints()
    O:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l * s / us, t * s / us)
    O:SetSize(w * s / us, h * s / us)
    O:SetAttribute("type", "spell"); O:SetAttribute("spell", name)
    O.recipe, O.row = o.spell, row
    registerClicks() -- the player may have changed the CVar since
    O:Show()
end
-- after the window opens: select the recipe the click was for
local ev = CreateFrame("Frame")
ev:RegisterEvent("TRADE_SKILL_SHOW"); ev:RegisterEvent("PLAYER_REGEN_DISABLED")
function ns.ProfOpenEvent(e)
    if e == "PLAYER_REGEN_DISABLED" then O:Hide(); return end -- the last moment it may be hidden
    if not InCombatLockdown() then O:Hide() end -- QA P1: the window is open now; a 2nd click on the cover would cast it again (closes it)
    local spell = ns.pendingRecipe
    if not spell then return end
    ns.pendingRecipe = nil
    -- never selected from a timer: the game's OpenRecipe without the player's click is a blocked action.
    -- The window is open now, so the row's next click selects it (UI.lua selectRecipe)
    print(ns.CHAT .. string.format(ns.Tr("Profession open: click the row again to pick %s."), ns.SpellName(spell) or "?"))
end
ev:SetScript("OnEvent", function(_, e) ns.Try("prof open", ns.ProfOpenEvent, e) end)

-- ---- buying at a merchant
-- Blizzard's shift-click box stops at one stack; a box of ours under it (or, after a click on a
-- Craftify vendor row, under the merchant window) holds the total: each click on its Buy buys one stack and says what is
-- left. BuyMerchantItem is not protected and runs only from that click. StackSplitFrame is only hooked (OnShow/OnHide);
-- nothing of Blizzard's is replaced or re-registered (taint, 4.2).
local STOP = { money = "Stopped: not enough money.", stock = "Stopped: the vendor has no more.", bags = "Stopped: your bags are full." }
-- one stack of the open merchant's item `idx` toward `total` (rounded up to whole batches). Returns the units bought and the
-- stack size, or 0, stack and why ("money"/"stock"); nil when it can't be bought here
function ns.BulkBuy(idx, total)
    total = math.floor(tonumber(total) or 0)
    if total <= 0 or not idx or not (MerchantFrame and MerchantFrame:IsShown()) then return nil end
    local price, q, avail, extended = ns.MerchantInfo(idx)
    if not (ns.MerchantItemID(idx) and price) or extended then return nil end -- tokens or honour: Blizzard's own confirmation
    q = math.max(1, q or 1)
    local stack = math.max(q, math.floor((tonumber(safe(GetMerchantItemMaxStack, idx)) or q) / q) * q)
    local byMoney = price > 0 and math.floor((safe(GetMoney) or 0) / price) * q or math.huge -- price is for q units
    local byStock = (avail or -1) >= 0 and avail * q or math.huge -- shortcut: stock read as batches of q, check when a limited batch item shows up
    local n = math.floor(math.min(math.ceil(total / q) * q, stack, byMoney, byStock) / q) * q
    if n <= 0 then return 0, stack, byStock < q and "stock" or "money" end
    BuyMerchantItem(idx, n)
    return n, stack
end
-- the open merchant's index of an item, or nil
function ns.MerchantIndexOf(id)
    if not (id and MerchantFrame and MerchantFrame:IsShown()) then return nil end
    for i = 1, safe(GetMerchantNumItems) or 0 do if ns.MerchantItemID(i) == id then return i end end
end

-- our box: "Total: [100] = 33s  [Buy]", prefilled with what Craftify still needs of the item; a status line under it
local box
local function boxCost()
    local n, idx = tonumber(box.edit:GetText()) or 0, rawget(box, "idx")
    local price, q = ns.MerchantInfo(idx)
    q = math.max(1, q or 1)
    box.cost:SetText((price and n > 0) and ("= " .. ns.Money(price * math.ceil(n / q))) or "")
end
local function boxStatus(text)
    box.status:SetText(text or "")
    box:SetHeight(text and 34 + (box.status:GetStringHeight() or 12) or 30)
end
local function boxLeft(left) -- what is still to buy goes back into the field; a different number there starts a new count
    box.left = left
    box.edit:SetText(left > 0 and tostring(left) or "")
    boxCost()
end
local function boxBuy()
    local want = tonumber(box.edit:GetText()) or 0
    if want <= 0 then return end
    if rawget(box, "left") ~= want then box.total, box.done = want, 0 end
    local n, stack, why = ns.BulkBuy(rawget(box, "idx"), want)
    if not n then return end
    if n == 0 then return boxStatus(ns.Tr(STOP[why])) end
    box.done, box.lastN, box.lastAt = box.done + n, n, GetTime()
    local left = math.max(0, box.total - box.done)
    boxLeft(left)
    local _, q = ns.MerchantInfo(box.idx)
    q = math.max(1, q or 1)
    boxStatus(left > 0 and string.format(ns.Tr("Bought %d of %d — click Buy again for the next %d"), box.done, box.total, math.min(math.ceil(left / q) * q, stack))
        or string.format(ns.Tr("Bought %d of %d"), box.done, box.total))
end
local function makeBox()
    box = CreateFrame("Frame", nil, UIParent)
    box:SetSize(200, 30); box:SetFrameStrata("DIALOG"); box:EnableMouse(true); box:Hide()
    local bg = box:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(0.05, 0.05, 0.05, 0.92)
    box.label = ns.Translated(box:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")); box.label:SetPoint("TOPLEFT", 8, -9); box.label:SetText("Total:")
    box.edit = CreateFrame("EditBox", nil, box, "InputBoxTemplate"); box.edit:SetSize(40, 18); box.edit:SetPoint("LEFT", box.label, "RIGHT", 8, 0)
    box.edit:SetAutoFocus(false); box.edit:SetNumeric(true); box.edit:SetMaxLetters(4)
    box.edit:SetScript("OnTextChanged", function() ns.Try("bulk cost", boxCost) end)
    box.edit:SetScript("OnEnterPressed", function() ns.Try("bulk buy", boxBuy) end)
    box.edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box.cost = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); box.cost:SetPoint("LEFT", box.edit, "RIGHT", 6, 0)
    box.buy = ns.Translated(CreateFrame("Button", nil, box, "UIPanelButtonTemplate")); box.buy:SetSize(52, 20); box.buy:SetPoint("TOPRIGHT", -5, -5); box.buy:SetText("Buy")
    box.buy:SetScript("OnClick", function() ns.Try("bulk buy", boxBuy) end)
    box.buy:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:AddLine("Craftify", 1, 0.82, 0)
        GameTooltip:AddLine(ns.Tr("Type the total, e.g. 100. Each click on Buy buys one stack; click again for the next."), 1, 1, 1, true)
        GameTooltip:Show()
    end)
    box.buy:SetScript("OnLeave", function() GameTooltip:Hide() end)
    box.status = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall") -- texts arrive translated; item names stay as is
    box.status:SetPoint("TOPLEFT", 8, -30); box.status:SetWidth(184); box.status:SetJustifyH("LEFT")
    ns.BulkBox = box -- the offline test
end
-- our box for the merchant's item idx, under `anchor`, filled with n (nil: empty); `note` on the status line
local function boxOpen(idx, n, anchor, note)
    if not box then makeBox() end
    box.idx, box.total, box.done, box.lastN = idx, n, 0, nil
    box:ClearAllPoints(); box:SetPoint("TOP", anchor, "BOTTOM", 0, 2)
    boxLeft(n or 0)
    boxStatus(note)
    box:Show()
end
-- the split box opened: ours under it when it belongs to an item on the merchant's Buy tab
function ns.BulkBoxShow(s)
    local owner = s and s.owner
    local name = owner and owner.GetName and owner:GetName()
    local idx = type(name) == "string" and name:match("^MerchantItem%d+ItemButton$") and owner:GetID()
    local id = idx and MerchantFrame and MerchantFrame:IsShown() and (MerchantFrame.selectedTab or 1) == 1 and ns.MerchantItemID(idx)
    local _, _, _, extended = ns.MerchantInfo(idx or 0)
    if not id or extended then if box then box:Hide() end; return end
    local w = ns.QuestBuys and ns.QuestBuys()[id]
    boxOpen(idx, w and w.n, s)
end
-- a Craftify buy row clicked at a merchant (D1): the n still needed goes into our box under the merchant window, the player
-- presses Buy. false when this merchant doesn't sell it (the row pins the vendor instead)
function ns.MerchantFill(id, n)
    local idx = (n or 0) > 0 and ns.MerchantIndexOf(id)
    if not idx then return false end
    local _, _, _, extended, name = ns.MerchantInfo(idx)
    if extended then return false end
    boxOpen(idx, n, MerchantFrame, ns.ClientItemName(id) or name)
    return true
end
local splitHooked = false
local mev = CreateFrame("Frame")
for _, e in ipairs({ "MERCHANT_SHOW", "MERCHANT_CLOSED", "UI_ERROR_MESSAGE" }) do pcall(mev.RegisterEvent, mev, e) end
local ERRS = { ERR_INV_FULL = "bags", ERR_BAG_FULL = "bags", ERR_ITEM_MAX_COUNT = "bags", ERR_NOT_ENOUGH_MONEY = "money" }
function ns.BulkEvent(e, a, b)
    if e == "UI_ERROR_MESSAGE" then -- the server refused the stack just clicked: it is still to buy
        if ns.Secret(a, b) then return end
        local msg = type(a) == "string" and a or b
        local n = box and rawget(box, "lastN")
        if not (n and box:IsShown() and GetTime() - (box.lastAt or 0) < 2) then return end
        for k, why in pairs(ERRS) do
            if msg and msg == rawget(_G, k) then
                box.done, box.lastN = box.done - n, nil
                boxLeft(box.total - box.done); boxStatus(ns.Tr(STOP[why]))
                return
            end
        end
        return
    end
    local P = ns.Panel
    if e == "MERCHANT_CLOSED" then
        if box then box:Hide() end
        if P and P:IsShown() then P.Render() end -- the buy rows go back to "pin the vendor"
        return
    end
    local s = rawget(_G, "StackSplitFrame")
    if s and not splitHooked then
        splitHooked = true
        s:HookScript("OnShow", function(self) ns.Try("bulk box", ns.BulkBoxShow, self) end)
        s:HookScript("OnHide", function() if box then box:Hide() end end)
    end
    C_Timer.After(0.5, function() if P and P:IsShown() then ns.Try("bulk render", P.Render) end end) -- the goods arrive a moment after the open
end
mev:SetScript("OnEvent", function(_, e, a, b) ns.Try("bulk event", ns.BulkEvent, e, a, b) end)

-- ---- route v2 steps 25, 26, 28: three secure buttons. The game runs their action on YOUR click or key, nothing else ----
-- (clean-room notes 1, 2, 5). Each is a SecureActionButtonTemplate on UIParent, placed by screen position (anchoring one to
-- our frames or the game's would make those protected), changed only out of combat: a change asked for in combat waits
-- for PLAYER_REGEN_ENABLED. No protected call from addon code, no raid mark, no hidden popup, nothing on a timer.
--   25 target: "/targetexact <name>" of the quest's next NPC (ns.mapTarget), the name in your client's language (Nav.lua)
--   26 next item: a route recipe in your bags you can learn now, a writ to open, a crate whose bundle you hold (Quest.lua)
--   28 sell greys: only while a vendor is open, one grey slot per click ("/use bag slot" = the game's own right-click sale)
local function secureSet(b, k, v) -- the only attribute writer of these three (counted by tools/safety_audit.py)
    if InCombatLockdown() then return false end
    b:SetAttribute(k, v)
    return true
end
local function secureButton(name, template)
    local b = CreateFrame("Button", name, UIParent, template and ("SecureActionButtonTemplate," .. template) or "SecureActionButtonTemplate")
    b:SetFrameStrata("MEDIUM")
    if not InCombatLockdown() then b:Hide() end
    b:RegisterForClicks(keyDown() and "AnyDown" or "AnyUp") -- one edge, the one the game's action buttons use (key bindings too)
    return b
end
local TB, IB, SB = secureButton("CraftifyTargetButton"), secureButton("CraftifyItemButton"), secureButton("CraftifySellGreys", "UIPanelButtonTemplate")
for _, b in ipairs({ TB, IB }) do
    b.bg = b:CreateTexture(nil, "BACKGROUND"); b.bg:SetAllPoints(); b.bg:SetColorTexture(0, 0, 0, 0.55)
    b.icon = b:CreateTexture(nil, "ARTWORK"); b.icon:SetPoint("TOPLEFT", 2, -2); b.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
end
IB.cd = CreateFrame("Cooldown", nil, IB, "CooldownFrameTemplate"); IB.cd:SetAllPoints()
ns.QuestButtons = { target = TB, item = IB, sell = SB } -- the offline test
local cur, queued = {}, false
local WHY = { learn = "Recipe in your bags: click to learn it.", writ = "Writ in your bags: click to open it and see the order.",
              sealed = "Sealed writ in your bags: click to open it.", crate = "Crate: the bundle is in your bags. Click to fill it." }
local KEY = "Key: Key Bindings > AddOns > Craftify."
local function tipStart(self) if GameTooltip.IsForbidden and GameTooltip:IsForbidden() == true then return false end GameTooltip:SetOwner(self, "ANCHOR_LEFT"); return true end
TB:SetScript("OnEnter", function(self)
    if not tipStart(self) then return end
    GameTooltip:AddLine(string.format(ns.Tr("Target %s"), cur.name or "?"), 1, 0.82, 0)
    GameTooltip:AddLine(ns.Tr("Your next stop. Only your click targets them.") .. " " .. ns.Tr(KEY), 1, 1, 1, true)
    GameTooltip:Show()
end)
IB:SetScript("OnEnter", function(self)
    if not (tipStart(self) and cur.item) then return end
    pcall(GameTooltip.SetItemByID, GameTooltip, cur.item)
    GameTooltip:AddLine("Craftify: " .. ns.Tr(WHY[cur.kind] or ""), 1, 0.82, 0, true)
    GameTooltip:AddLine(ns.Tr(KEY), 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
end)
SB:SetScript("OnEnter", function(self)
    if not tipStart(self) then return end
    GameTooltip:AddLine("Craftify", 1, 0.82, 0)
    GameTooltip:AddLine(string.format(ns.Tr("One grey item per click (%s in all). Nothing is sold by itself, nothing is deleted."), ns.Money(cur.worth or 0, true)), 1, 1, 1, true)
    GameTooltip:Show()
end)
for _, b in ipairs({ TB, IB, SB }) do b:SetScript("OnLeave", function() GameTooltip:Hide() end) end
local function bindingNames() -- the Key Bindings lines of Bindings.xml
    _G.BINDING_HEADER_CRAFTIFY = "Craftify"
    _G["BINDING_NAME_CLICK CraftifyTargetButton:LeftButton"] = ns.Tr("Target the quest's next NPC")
    _G["BINDING_NAME_CLICK CraftifyItemButton:LeftButton"] = ns.Tr("Use the next useful item (recipe, writ, crate)")
end
bindingNames()

-- the windows where clicking an item sells, stores, posts or trades it instead of using it: the event's word wins (false
-- once closed), else the window itself (a /reload with it open)
local OPEN = { MERCHANT_SHOW = "merchant", BANKFRAME_OPENED = "bank", MAIL_SHOW = "mail", AUCTION_HOUSE_SHOW = "ah", TRADE_SHOW = "trade" }
local SHUT = { MERCHANT_CLOSED = "merchant", BANKFRAME_CLOSED = "bank", MAIL_CLOSED = "mail", AUCTION_HOUSE_CLOSED = "ah", TRADE_CLOSED = "trade" }
local FRAMES = { merchant = "MerchantFrame", bank = "BankFrame", mail = "MailFrame", ah = "AuctionHouseFrame", trade = "TradeFrame" }
local openNow = {}
local function isOpen(k)
    if openNow[k] ~= nil then return openNow[k] end
    local f = rawget(_G, FRAMES[k])
    return (type(f) == "table" and f.IsShown and f:IsShown()) and true or false
end
-- the item's cooldown swirl (display only, fine in combat); cleared when the numbers are hidden (safe() drops secrets)
local function itemCooldown()
    local gc = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
    local start, dur
    if cur.item and gc then start, dur = safe(gc, cur.item) end
    if type(start) == "number" and type(dur) == "number" and dur > 0 then IB.cd:SetCooldown(start, dur) else IB.cd:Clear() end
end
-- 28: the first grey slot while a vendor is open, else nothing; also run from PreClick, so the click sells what is in that
-- slot right now (never an item that moved in after the last bag update)
local function sellUpdate()
    if InCombatLockdown() then return end
    local list, n, worth = {}, 0, 0
    if isOpen("merchant") then list, n, worth = ns.Greys() end
    local g = list[1]
    local text = g and string.format("/use %d %d", g[1], g[2]) or ""
    if text ~= cur.sell and secureSet(SB, "macrotext", text) then cur.sell = text end
    cur.worth = worth
    SB:SetText(string.format(ns.Tr("Sell greys (%d)"), n))
    local mf = rawget(_G, "MerchantFrame")
    if not (g and type(mf) == "table") then SB:Hide(); return end
    local s, us, r, b = mf:GetEffectiveScale(), UIParent:GetEffectiveScale(), mf:GetRight(), mf:GetBottom()
    SB:ClearAllPoints(); SB:SetSize(130, 22)
    if type(s) == "number" and type(us) == "number" and us > 0 and type(r) == "number" and type(b) == "number" then
        SB:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", r * s / us + 2, b * s / us + 4) -- beside the vendor window, clear of our Buy box under it
    else SB:SetPoint("CENTER", UIParent, "CENTER", 0, -200) end
    SB:Show()
end
SB:SetScript("PreClick", function() ns.Try("sell greys", sellUpdate) end)
-- beside the quest tracker while it is on screen (hidden buttons still answer their key binding)
local function place(b, i)
    local qt = rawget(_G, "CraftifyTracker")
    local l, t = qt and qt:GetLeft(), qt and qt:GetTop()
    local s, us = qt and qt:GetEffectiveScale(), UIParent:GetEffectiveScale()
    local k = (type(s) == "number" and type(us) == "number" and us > 0) and s / us or 1 -- the tracker may be zoomed (corner grip)
    b:ClearAllPoints(); b:SetSize(26, 26)
    if type(l) == "number" and type(t) == "number" then b:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", l * k - 4, t * k - (i - 1) * 30)
    else b:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -364, -260 - (i - 1) * 30) end
end
local function apply()
    queued = false
    if InCombatLockdown() then cur.pending = true; return end -- applied on PLAYER_REGEN_ENABLED
    cur.pending = nil
    if not cur.typed then cur.typed = secureSet(TB, "type", "macro") and secureSet(IB, "type", "item") and secureSet(SB, "type", "macro") end
    if not cur.mark and ns.SetQuestMark then ns.SetQuestMark(TB.icon); cur.mark = true end -- (Nav.lua loads after this file)
    -- 25: the quest's next NPC; paused (U6) = none
    local t = ns.mapTarget
    local name = not (ns.Paused and ns.Paused()) and type(t) == "table" and t.name and ns.NpcLocalName and ns.NpcLocalName(t.name) or nil
    local macro = name and ("/targetexact " .. name) or ""
    if #macro > 255 then name, macro = nil, "" end -- the game's macro limit: never a cut name
    if macro ~= cur.macro and secureSet(TB, "macrotext", macro) then cur.macro, cur.name = macro, name end
    -- 26: none while a vendor, bank, mailbox, auction or trade window is open
    local busy = false
    for k in pairs(FRAMES) do busy = busy or isOpen(k) end
    local id, kind
    if not busy then id, kind = ns.NextItem() end
    if id ~= cur.item then
        IB.cd:Clear() -- the old swirl must not stay on the new item
        if secureSet(IB, "item", id and ("item:" .. id) or nil) then cur.item = id end
        IB.icon:SetTexture(id and safe(C_Item.GetItemIconByID, id) or nil)
    end
    cur.kind = kind
    itemCooldown()
    local qt = rawget(_G, "CraftifyTracker")
    local onScreen = type(qt) == "table" and qt:IsShown() and true or false
    place(TB, 1); place(IB, cur.name and 2 or 1)
    TB:SetShown(onScreen and cur.name ~= nil); IB:SetShown(onScreen and cur.item ~= nil)
    sellUpdate()
end
ns.QuestButtonsApply = apply -- the offline test
function ns.QuestButtonsDirty() -- many changes in one frame: one rebuild
    if queued then return end
    queued = true
    C_Timer.After(0, function() ns.Try("quest buttons", apply) end)
end
local qev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "BAG_UPDATE_DELAYED", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "NEW_RECIPE_LEARNED", "LEARNED_SPELL_IN_TAB",
                     "SKILL_LINES_CHANGED", "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN", "SPELL_UPDATE_COOLDOWN", "BAG_UPDATE_COOLDOWN" }) do pcall(qev.RegisterEvent, qev, e) end
for e in pairs(OPEN) do pcall(qev.RegisterEvent, qev, e) end
for e in pairs(SHUT) do pcall(qev.RegisterEvent, qev, e) end
function ns.QuestButtonsEvent(e)
    -- a window opens: the item comes off at once (no frame in which a key press could sell or store it), again next frame
    if OPEN[e] then openNow[OPEN[e]] = true; apply() elseif SHUT[e] then openNow[SHUT[e]] = false end
    if e == "SPELL_UPDATE_COOLDOWN" or e == "BAG_UPDATE_COOLDOWN" then return itemCooldown() end
    -- the last moment a secure button may change: no selling and no item during a fight (a vendor, bank or mailbox opened in
    -- combat could not take the item off any more, and a key press there would sell or store it); both come back after it
    if e == "PLAYER_REGEN_DISABLED" then
        if secureSet(SB, "macrotext", "") then cur.sell = "" end
        if secureSet(IB, "item", nil) then cur.item = nil; IB.cd:Clear() end
        if not InCombatLockdown() then SB:Hide(); IB:Hide() end
        return
    end
    if e == "PLAYER_LOGIN" then bindingNames() end
    ns.QuestButtonsDirty()
end
qev:SetScript("OnEvent", function(_, e) ns.Try("quest buttons", ns.QuestButtonsEvent, e) end)
ns.On(function() ns.QuestButtonsDirty() end) -- every re-plan: the quest's next stop and step
local qt = rawget(_G, "CraftifyTracker")
if qt then for _, k in ipairs({ "OnShow", "OnHide", "OnDragStop" }) do qt:HookScript(k, function() ns.QuestButtonsDirty() end) end end
