-- Craftify. Copyright (c) 2026 Favoritchannel. License: GPL-2.0-or-later (see LICENSE and NOTICE).
-- Craftify (folder Craftify), the window: docks next to the profession window, the Auction House (shopping) or stands alone
-- (/craftify); a helper next to the profession trainer. WoW's own art (dialog frame, quest highlight, red buttons,
-- coins, item icons from the game). Information only: clicks select recipes, search the auction, or set a map pin.
local ADDON, ns = ...
local safe = ns.safe
local CreateFrame = function(kind, name, parent, template, ...) -- buttons: the theme's pill, label translated
    if kind == "Button" and template == "UIPanelButtonTemplate" then return ns.Translated(ns.MakeButton(parent, name)) end
    return _G.CreateFrame(kind, name, parent, template, ...)
end

local W, TOP_H = 576, 218 -- 1.5x the old 384: room for names and numbers
local MUTED = { 0.68, 0.62, 0.52 }
local LEGACY = { 0.50, 0.72, 1.00 }
local WARN = { 1.00, 0.55, 0.30 }
local DIFF = { red = { 0.85, 0.15, 0.15 }, orange = { 1, 0.50, 0.25 }, yellow = { 1, 1, 0 }, green = { 0.25, 0.75, 0.25 }, grey = { 0.5, 0.5, 0.5 } }
local DIFF_TEXT = { orange = "skill-up every craft", yellow = "skill-up most crafts", green = "skill-up sometimes", grey = "no more skill-ups", red = "can't craft yet" }
local LINE_SPELL = { [356] = 7620, [171] = 2259, [164] = 2018, [333] = 7411, [202] = 4036, [165] = 2108, [197] = 3908, [185] = 2550, [129] = 3273, [186] = 2656 }
local CHECK = "Interface\\RaidFrame\\ReadyCheck-Ready"
local HILITE = "Interface\\QuestFrame\\UI-QuestTitleHighlight"
local MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\media\\"
local BOOK_ICON = "Interface\\Icons\\INV_Misc_Book_11" -- the overview and the picker: a recipe book, not the "?" placeholder

-- ---------- small helpers ----------
local function money(c, size)
    c = math.max(0, math.floor((c or 0) + 0.5))
    local ok, s = pcall(GetCoinTextureString, c, size or 12)
    return ok and s or ns.Money(c)
end
local function itemName(id)
    local it = ns.ITEMS[id]
    if type(id) == "number" and id < 0 and it then return ns.Tr(it[1]) end -- a stand-in ("green gear to disenchant"): our own words
    return ns.ClientItemName(id) -- the client's name first, ours (English) when it has none (Core.lua)
end
local function itemIcon(id)
    if type(id) == "number" and id < 0 then return "Interface\\Icons\\INV_Enchant_Disenchant" end -- the Disenchant icon (by file: Forever's spell id gave a "?")
    return safe(C_Item.GetItemIconByID, id) or 134400
end
local function quality(id)
    local it = ns.ITEMS[id]
    local q = (it and it[5]) or safe(C_Item.GetItemQualityByID, id) or 1
    local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    if c then return c.r, c.g, c.b end
    return 1, 1, 1
end
local function hex(r, g, b) return string.format("|cff%02x%02x%02x", r * 255, g * 255, b * 255) end
local function recipeItem(spell) local r = ns.RECIPES[spell]; return r and r[2] or 0 end
local function recipeName(spell)
    local r = ns.RECIPES[spell]
    if r and r.de then return string.format(ns.Tr("Disenchant (item level %d-%d)"), r.de.lo, r.de.max) end
    if r and r[2] > 0 and (ns.ITEMS[r[2]] or safe(C_Item.GetItemNameByID, r[2])) then return ns.ClientItemName(r[2]) end
    return ns.SpellName(spell) or ("recipe " .. spell)
end
local function have(id) return ns.Have(id) end -- bags + bank (Core.lua): what you can craft with
local function owned(id) return ns.Owned(id) end -- plus the mailbox: what you need not buy
local ownTip = false -- true while our Shopping row fills the tooltip: it adds its own Craftify lines
local function ago(t)
    local d = time() - t
    if d < 90 then return "just now" end
    if d < 5400 then return math.floor(d / 60) .. " min ago" end
    if d < 129600 then return math.floor(d / 3600) .. " h ago" end
    local n = math.floor(d / 86400)
    return n .. (n == 1 and " day ago" or " days ago")
end
local function fs(parent, font, r, g, b)
    local f = ns.Translated(parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight"))
    ns.SkinFont(f, font or "GameFontHighlight")
    if r then f:SetTextColor(r, g, b) end
    f:SetJustifyH("LEFT"); f:SetWordWrap(false)
    return f
end
local function frameArt(f, inset) ns.SkinPanel(f, inset ~= nil) end -- the theme's window (the small trainer helper: no engraving)
local function cardArt(f, r, g, b) ns.SkinCard(f, r and { r, g, b } or nil) end -- a colour = an accent card (NOW, fishing, hints)
local function divider(parent)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetHeight(1)
    t:SetColorTexture(0.85, 0.7, 0.4, 0.35)
    return t
end
local function iconWithBorder(parent, size)
    local b = parent:CreateTexture(nil, "BORDER"); b:SetSize(size + 2, size + 2); b:SetColorTexture(1, 1, 1, 1)
    local t = parent:CreateTexture(nil, "ARTWORK"); t:SetSize(size, size); t:SetPoint("CENTER", b); t:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    return t, b
end
local function setIcon(t, b, id)
    t:SetTexture(itemIcon(id))
    local r, g, bl = quality(id); b:SetColorTexture(r * 0.8, g * 0.8, bl * 0.8, 1)
end
-- our tooltip callbacks see this stand-in as "GameTooltip": AddLine/AddDoubleLine translate, the rest goes to the real
-- tooltip. The game's GameTooltip itself is never written to (that would taint Blizzard code).
local tipProxy = setmetatable({
    AddLine = function(_, t, ...) return GameTooltip:AddLine(ns.Tr(t), ...) end,
    AddDoubleLine = function(_, a, b, ...) return GameTooltip:AddDoubleLine(ns.Tr(a), ns.Tr(b), ...) end,
}, { __index = function(_, k) return function(_, ...) return GameTooltip[k](GameTooltip, ...) end end })
local tipEnv = setmetatable({ GameTooltip = tipProxy }, { __index = _G, __newindex = _G })
local function tip(owner, fn)
    pcall(setfenv, fn, tipEnv)
    owner:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        pcall(fn, self)
        GameTooltip:Show()
    end)
    owner:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- ---------- Auctionator: the route's auction shopping list, as its own shopping list ----------
-- what's still missing from your bags up to the chosen skill; Auctionator searches it at once when the auction is open
function ns.ToAuctionator()
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    local plan = ns.plan
    if not (api and api.CreateShoppingList and api.ConvertToSearchString and plan) then return nil end
    -- this stage only (until your next trainer visit), unless the Shopping tab is on "Whole route"
    local list, upTo = plan.shopping, plan.to
    local q = not (ns.Panel and ns.Panel.shopScope == "all") and ns.BuildQuest and ns.BuildQuest()
    if q and q.steps and q.steps[1] then list, upTo = ns.Shopping(q.buySteps or q.steps, plan.ctx), q.to end
    ns.auctionatorUpTo = upTo
    local terms, more = {}, ns.OrderMore and ns.OrderMore() or {}
    for _, it in ipairs(list) do
        local left = ns.LeftToBuy(it, owned(it.id))
        if it.id > 0 and more[it.id] then left = math.max(left, more[it.id]); more[it.id] = nil end -- an order's top-up rides on the route's row
        local b = it.id < 0 and ns.DEBand(it.id)
        local bp = b and left > 0 and ns.DEBuyPlan(it.id, left, plan.ctx.live, plan.ctx.vendorOnly)
        if bp and bp.items[1] then -- greens to disenchant, from the auction's lots: each item, how many, at most what
            for _, x in ipairs(bp.items) do
                local ok, s = pcall(api.ConvertToSearchString, "Craftify", { searchString = safe(C_Item.GetItemNameByID, x.row.id) or x.row.name, isExact = false, quantity = x.count, maxPrice = x.maxUnit })
                if ok and type(s) == "string" then terms[#terms + 1] = s end
            end
        end
        if b and left > 0 and not (bp and bp.got >= left) then -- not enough lots known yet: the cheapest real items under the cap
            local cap = ns.DECap(it.id, plan.ctx.live, plan.ctx.vendorOnly)
            local inPlan = {}
            for _, x in ipairs(bp and bp.items or {}) do inPlan[x.row.id] = true end
            local added = 0
            for _, row in ipairs(ns.DERows(b, plan.ctx.live, plan.ctx.vendorOnly)) do
                if added >= math.min(left + 6, 30) then break end -- enough to choose from; Auctionator searches each one
                if not inPlan[row.id] then -- no second search for what the buy plan already lists
                    -- not exact: many of these greens carry a random suffix ("... of the Owl")
                    local ok, s = pcall(api.ConvertToSearchString, "Craftify", { searchString = safe(C_Item.GetItemNameByID, row.id) or row.name, isExact = false, maxPrice = cap > 0 and cap or nil })
                    if ok and type(s) == "string" then terms[#terms + 1] = s; added = added + 1 end
                end
            end
        elseif not b and it.source ~= "vendor" and it.source ~= "craft" and it.source ~= "farm" and left > 0 then
            local ok, s = pcall(api.ConvertToSearchString, "Craftify",
                { searchString = safe(C_Item.GetItemNameByID, it.id) or itemName(it.id), isExact = true, quantity = left })
            if ok and type(s) == "string" then terms[#terms + 1] = s end
        end
    end
    for id, k in pairs(more) do -- your orders' materials the route doesn't buy
        local ok, s = pcall(api.ConvertToSearchString, "Craftify", { searchString = safe(C_Item.GetItemNameByID, id) or itemName(id), isExact = true, quantity = k })
        if ok and type(s) == "string" then terms[#terms + 1] = s end
    end
    if ns.TaskAuctionatorTerms then ns.TaskAuctionatorTerms(terms, api) end -- your tasks' materials, each with its cap as maxPrice (Profit.lua)
    local name = "Craftify " .. ns.Tr(ns.LINE_NAMES[plan.line] or "route") -- one list per profession, replaced on each send
    if #terms == 0 then return 0, name end
    if not pcall(api.CreateShoppingList, "Craftify", name, terms) then return nil end
    return #terms, name
end
-- the auction is open: straight to Auctionator's Shopping tab, our list searching (a tab and a search, never a purchase;
-- the same calls as its own MultiSearch API). false: not possible here (AH closed, combat, another Auctionator version)
function ns.OpenAuctionatorList(name)
    local A = Auctionator
    local ahOpen = (AuctionHouseFrame and AuctionHouseFrame:IsShown()) or (AuctionFrame and AuctionFrame:IsShown())
    if InCombatLockdown() or not (ahOpen and AuctionatorTabs_Shopping and A and A.Shopping and A.Shopping.ListManager and A.EventBus and A.Shopping.Tab and A.Shopping.Tab.Events) then return false end
    return (pcall(function()
        AuctionatorTabs_Shopping:Click()
        local list = A.Shopping.ListManager:GetByName(name)
        A.EventBus:RegisterSource(ns.OpenAuctionatorList, "Craftify list"):Fire(ns.OpenAuctionatorList, A.Shopping.Tab.Events.ListSearchRequested, list):UnregisterSource(ns.OpenAuctionatorList)
    end))
end
-- otherwise where to find it: a callout for ~8 s the first 3 times, then the note on the Shopping tab only
function ns.AuctionatorHint(name) -- (ns fields, not locals: UI.lua is at Lua's 200-locals limit)
    CraftifyDB.aucHints = (CraftifyDB.aucHints or 0) + 1
    if CraftifyDB.aucHints > 3 or not GameTooltip then return false end
    GameTooltip:SetOwner(UIParent, "ANCHOR_NONE"); GameTooltip:ClearAllPoints(); GameTooltip:SetPoint("TOP", UIParent, "TOP", 0, -140)
    GameTooltip:AddLine("Craftify")
    GameTooltip:AddLine(string.format(ns.Tr("List \"%s\" sent. At the auction open Auctionator's Shopping tab (bottom of the window), click the list, then Search."), name), 1, 1, 1, true)
    GameTooltip:Show()
    local mine = GameTooltip
    if C_Timer then C_Timer.After(8, function() if mine:GetOwner() == UIParent then mine:Hide() end end) end
    return true
end
local function sendToAuctionator()
    local n, name = ns.ToAuctionator()
    local P0 = "|cffffd100Craftify:|r "
    if not n then print(P0 .. ns.Tr("Auctionator isn't loaded: use the Shopping tab here.")); return end
    if n == 0 then print(P0 .. ns.Tr("Nothing left to buy at the auction for this route.")); return end
    ns.CommitRoute(ns.auctionatorUpTo) -- you buy from this list now: its recipes stay (Core.lua)
    ns.aucSent = name
    if not ns.OpenAuctionatorList(name) then ns.AuctionatorHint(name) end
    local Pn = ns.Panel -- (P is defined further down)
    if Pn and Pn.Render and Pn:IsShown() then Pn.Render() end
    print(P0 .. string.format(ns.Tr("Auctionator shopping list \"%s\": %d items up to %d. It searches them now on its Shopping tab."), name, n, ns.auctionatorUpTo or ns.plan.to))
    local g = ns.VendorGroups(ns.plan.shopping, ns.Faction(), ns.HereZone(), owned)[1]
    if g then
        local names = {}
        for _, it in ipairs(g.items) do names[#names + 1] = itemName(it.id) .. " ×" .. it.count end
        print(P0 .. ns.Tr("Then a vendor: ") .. g.name .. (g.npc ~= 0 and (" (" .. ns.ZoneName(g.zone) .. ")") or "") .. " — " .. table.concat(names, ", "))
    end
    if SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON then pcall(PlaySound, SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) end
end

-- ---------- before crafting a step: what's missing, and what to craft first ----------
-- returns lines to show, and the recipe to craft first (an intermediate like Bolt of Linen Cloth) when one is missing
local function prepFor(st)
    local r = ns.RECIPES[st.spell]
    local regs = r and r[10] or {}
    local byId = {}
    for _, it in ipairs(ns.Shopping({ st }, ns.plan.ctx)) do byId[it.id] = it end
    local mail = CraftifyCharDB.mail and CraftifyCharDB.mail.items or {}
    local out, sub, later, subRow = {}, nil, {}, nil
    for i = 1, #regs, 2 do
        local id = regs[i]
        local miss = regs[i + 1] * math.ceil((st.mean or st.crafts) - 1e-9) - have(id) -- on average: a fail eats the margin
        local it = byId[id]
        if it then miss = math.min(miss, (it.min or it.count) - have(id)) end -- the wand loop: only a starting stock
        if miss > 0 then
            if it and it.source == "craft" and it.spell and ns.RECIPES[it.spell] then
                sub = sub or it.spell
                local sr = ns.RECIPES[it.spell]
                miss = math.max(miss, it.count - have(id)) -- the whole step with its luck margin, as the quest's make row
                local crafts = math.ceil(miss / math.max(1, sr[3]))
                local raw = {}
                for k = 1, #(sr[10] or {}), 2 do
                    raw[#raw + 1] = string.format(ns.Tr("%d %s (in bags %d)"), sr[10][k + 1] * crafts, itemName(sr[10][k]), have(sr[10][k]))
                end
                out[#out + 1] = string.format(ns.Tr("Craft first: %s ×%d from %s"), itemName(id), miss, table.concat(raw, ", "))
                local buy, mk = ns.MakeOrBuy(id, ns.plan.ctx)
                if buy and buy > mk then -- the ready one costs more: say how much the crafting saves
                    out[#out + 1] = string.format(ns.Tr("  or buy %s ready: +%s, %d fewer crafts"), itemName(id), money(math.floor((buy - mk) * miss + 0.5)), crafts)
                end
                local ch = sr[1] == ns.plan.line and ns.Chance(sr, ns.state.skill or 0) or 0 -- its own skill points, already in the step's count
                subRow = subRow or { id = id, n = it.count, at = #out, pts = ch > 0 and math.max(1, math.floor(crafts * ch + 0.5)) or nil }
            elseif ns.InBags(id) >= regs[i + 1] then -- some in the bags: craft now, top up on the way
                local src = it and it.source
                later[#later + 1] = string.format(ns.Tr(src == "vendor" and "%s: the %d you have last ~%d crafts, then buy %d more at a vendor" or "%s: the %d you have last ~%d crafts, then buy %d more at the auction"),
                    itemName(id), have(id), math.floor(have(id) / regs[i + 1]), miss)
            else
                local src = it and it.source
                out[#out + 1] = string.format(ns.Tr(src == "vendor" and "Buy: %s ×%d at a vendor" or "Buy: %s ×%d at the auction"), itemName(id), miss)
                    .. ((mail[id] or 0) > 0 and string.format(ns.Tr("  (in your mail: %d)"), mail[id]) or "")
                local buy, mk, spell = ns.MakeOrBuy(id, ns.plan.ctx)
                if buy and mk < buy * 0.95 then -- the route buys it ready (Fast, or the saving is small): show the cheaper way too
                    local sr, raw = ns.RECIPES[spell], {}
                    for k = 1, #sr[10], 2 do raw[#raw + 1] = itemName(sr[10][k]) end
                    out[#out + 1] = string.format(ns.Tr("  tip: craft it from %s yourself: saves ~%s"), table.concat(raw, ", "), money(math.floor((buy - mk) * miss + 0.5)))
                end
            end
        else -- enough with the bank, but crafting takes from the bags only
            local need = math.min(regs[i + 1] * math.ceil((st.mean or st.crafts) - 1e-9), it and (it.min or it.count) or math.huge)
            local short = need - ns.InBags(id)
            if short > 0 then out[#out + 1] = string.format(ns.Tr("Take from the bank: %s"), itemName(id) .. " ×" .. short) end
        end
    end
    return out, sub, later, subRow
end
ns.PrepFor = prepFor -- the offline test
function ns.SubRowText(s) -- the NOW card's in-between row: the same full number as the quest's make row
    return string.format(ns.Tr("Craft first: %s ×%d"), itemName(s.id), s.n) .. (s.pts and string.format(ns.Tr("  ·  also +%d skill"), s.pts) or "")
end
ns.ItemName = itemName -- Farm.lua's tooltip line

-- tooltip: why the route takes this recipe here (the cheapest gold per skill point at the middle of the step)
-- one craft's money: its materials, what the result sells for and where, the difference
function ns.CraftEcon(spell, ctx)
    local r = ns.RECIPES[spell]
    local cost = ns.RecipeCost(r, ctx) or 0
    local v, where
    if (r[2] or 0) ~= 0 then v, where = ctx.sellWhere(r[2]) end
    local back = (v or 0) * (r[3] or 1)
    return cost, back, back > 0 and where or nil, cost - back
end
local function addWhy(st)
    local cost, back, where, net = ns.CraftEcon(st.spell, ns.plan.ctx)
    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine(ns.Tr("Materials a craft"), money(cost), 1, 1, 1, 1, 1, 1)
    if where then GameTooltip:AddDoubleLine(ns.Tr(where == "ah" and "Sells for (auction)" or "Sells for (vendor)"), money(back), 1, 1, 1, 1, 1, 1)
    else GameTooltip:AddDoubleLine(ns.Tr("Sells for"), ns.Tr("nothing to sell"), 1, 1, 1, 0.7, 0.7, 0.7) end
    if net >= 0 then GameTooltip:AddDoubleLine(ns.Tr("You lose a craft"), money(net), 1, 0.82, 0, 1, 0.5, 0.4)
    else GameTooltip:AddDoubleLine(ns.Tr("You gain a craft"), money(-net), 1, 0.82, 0, 0.5, 1, 0.5) end
    local at = math.max(ns.state.skill or st.from, math.floor((st.from + st.to - 1) / 2))
    local planned = {}
    for _, s in ipairs(ns.plan.steps) do if s.from <= at then planned[s.spell] = true end end
    local alts = ns.Alternatives(ns.plan.line, at, ns.plan.ctx, 3, planned)
    if #alts == 0 then return end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(string.format(ns.Tr("Why this recipe (at %d): %s"), at, ns.Tr(ns.WhyTerm(st, ns.plan, alts))), 1, 0.82, 0, true)
    for _, a in ipairs(alts) do
        local r = ns.RECIPES[a.spell]
        local c = DIFF[ns.Colour(r, at)] or DIFF.grey
        local mine = a.spell == st.spell
        GameTooltip:AddDoubleLine((mine and "> " or "   ") .. recipeName(a.spell)
            .. string.format(ns.Tr("  %d%% a point"), math.floor(a.chance * 100 + 0.5)) .. (a.learn > 0 and ns.Tr(", learn first") or ""),
            money(a.perPoint) .. ns.Tr(" a point"), c[1], c[2], c[3], mine and 0.5 or 1, 1, mine and 0.5 or 1)
    end
    GameTooltip:AddLine(ns.Tr("Gold lost a point = (materials - what selling the craft returns) / chance; learning spread over 5 points."), 0.7, 0.7, 0.7, true)
end

-- ---------- the game windows we work with ----------
local function professionWindow() return _G.ProfessionsFrame or _G.TradeSkillFrame end

-- select a recipe in the game's profession window (like a click in its list). Only from your own click and never in
-- combat: OpenRecipe from a timer was "Craftify has been blocked"
local function recipeShown(spell)
    local pf = _G.ProfessionsFrame
    local form = pf and pf.CraftingPage and pf.CraftingPage.SchematicForm
    local cur = form and form.GetRecipeInfo and safe(form.GetRecipeInfo, form)
    return type(cur) == "table" and cur.recipeID == spell
end
-- the game's answer to OpenRecipe (OPEN_RECIPE_RESPONSE: recipe, skill line, expansion line), kept for the check below
local openAnswer
local oe = CreateFrame("Frame")
oe:RegisterEvent("OPEN_RECIPE_RESPONSE")
oe:SetScript("OnEvent", function(_, _, ...) openAnswer = { ... } end)
-- the game picks the recipe only if its list shows it (Blizzard_ProfessionsCrafting Init), so
-- a search text or a filter there makes the click do nothing. This only reads (never Blizzard's search box, taint rule):
-- not picked -> say why, keep what we saw
function ns.OpenRecipeCheck(spell)
    local pf = _G.ProfessionsFrame
    if not (pf and pf:IsShown()) or recipeShown(spell) then return true end
    local P_ = rawget(_G, "Professions")
    local filtered = P_ and P_.IsUsingDefaultFilters and safe(P_.IsUsingDefaultFilters, true) == false
    local base, child = safe(C_TradeSkillUI.GetBaseProfessionInfo), safe(C_TradeSkillUI.GetChildProfessionInfo)
    CraftifyDB.openDiag = { spell = spell, t = time(), filtered = filtered, answer = openAnswer,
                            base = type(base) == "table" and base.professionID or nil, child = type(child) == "table" and child.professionID or nil }
    local name = ns.SpellName(spell) or "?"
    if filtered then print(ns.CHAT .. string.format(ns.Tr("The profession window's filters hide %s: reset them and click the row again."), name))
    else print(ns.CHAT .. string.format(ns.Tr("The game didn't pick %s in the profession window: clear its search box (or find it in the list) and click the row again."), name)) end
    return false
end
local function selectRecipe(spell)
    local pf = _G.ProfessionsFrame
    if not (pf and pf.CraftingPage and pf:IsShown()) or InCombatLockdown() then return end
    if not safe(C_TradeSkillUI.GetRecipeInfo, spell) or recipeShown(spell) then return end
    -- only the game's own OpenRecipe: selecting in Blizzard's list or typing in its search box from addon code tainted the
    -- recipe form, and your Create click then got "Craftify has been blocked"
    openAnswer = nil
    if C_TradeSkillUI.OpenRecipe then pcall(C_TradeSkillUI.OpenRecipe, spell) end
    if C_Timer then C_Timer.After(0.5, function() ns.Try("open recipe check", ns.OpenRecipeCheck, spell) end) end
end

ns.SelectRecipe = selectRecipe -- after a craft row opened the profession window (ProfOpen.lua)
-- a row (or button) whose click opens a recipe: over a shut profession window, or another profession, the secure cover
-- opens the right one first (ProfOpen.lua). Call after tip(): SetScript drops hooks. spell nil: no cover
local function profCover(f, spell)
    f.profO = spell and { kind = "craft", spell = spell } or nil
    if spell then f:HookScript("OnEnter", function(s) if ns.ProfHover and rawget(s, "profO") then ns.Try("prof hover", ns.ProfHover, s, s.profO) end end) end
end
-- a map pin at a zone's coordinates (zone by name), and open the map there
local zoneIDs
-- the NPC you're heading to: a star over their head as soon as the game shows them to us (name plate, mouse-over or
-- target). A raid-target icon is the only in-world marker an addon may set; ground markers need your own click.
local lookFor
local function tryMark(unit)
    if not lookFor or time() - lookFor.t > 900 or InCombatLockdown() then return end
    if (IsInGroup and IsInGroup()) or (IsInInstance and IsInInstance()) then return end -- never move a group's skull
    if not safe(UnitExists, unit) or not ns.IsNpc(unit, lookFor.name) then return end -- by creature ID (Nav.lua); safe: never a secret
    -- no skull any more: SetRaidTarget from an event (no click) is a protected action on this client and brought
    -- "Craftify has been blocked" near trainers. The green "?" over the name plate (Nav.lua) shows them.
    lookFor = nil
end
local function markScan()
    for _, plate in ipairs(C_NamePlate and safe(C_NamePlate.GetNamePlates) or {}) do
        local u = rawget(plate, "namePlateUnitToken") or (plate.UnitFrame and rawget(plate.UnitFrame, "unit"))
        if u then pcall(tryMark, u) end
    end
end
ns.TryMark = function(unit) if lookFor then pcall(tryMark, unit) end end
ns.LookingFor = function() return lookFor and lookFor.name end -- the offline test

local function redraw() if WorldMapFrame and WorldMapFrame:IsShown() and ns.FishMapRender then ns.FishMapRender() end end
local function pin(zone, x, y, npcName, quiet, why, mapID) -- mapID wins: zone names come localized from the client
    if npcName and npcName ~= "" then
        lookFor = { name = npcName, t = time() }
        if not quiet then print("|cffffd100Craftify:|r " .. string.format(ns.Tr("Map pin: %s (%s)."), npcName, zone or "?")) end
        pcall(markScan)
    end
    if not zoneIDs then
        zoneIDs = {}
        for _, cont in ipairs({ 1414, 1415 }) do
            for _, m in ipairs(safe(C_Map.GetMapChildrenInfo, cont, nil, true) or {}) do zoneIDs[m.name] = zoneIDs[m.name] or m.mapID end
        end
    end
    local id = mapID or (ns.ZONE_MAP and ns.ZONE_MAP[zone]) or zoneIDs[zone]
    if not (id and x and y) then return end
    -- our own quest "?" on the map (FishMap.lua), over their name plate and the arrow (Nav.lua); auto = set by the quest
    ns.mapTarget = { name = npcName, map = id, x = x / 100, y = y / 100, zone = zone, why = why, auto = quiet or nil }
    redraw()
    if ns.NavPlatesRefresh then pcall(ns.NavPlatesRefresh) end
    if ns.QuestButtonsDirty then ns.QuestButtonsDirty() end -- the target button follows the pin (ProfOpen.lua)
    if not quiet and not InCombatLockdown() then pcall(OpenWorldMap, id) end -- the map is a protected panel in combat
end
ns.Pin = pin -- Profit.lua's earn route rows
-- the quest's next place, set by itself (no map popping open, no chat line): the map pin and the skull follow the
-- quest like the game's own quest arrow
local lastAuto -- the NPC the quest last pointed at: a pin you clicked yourself wins until the quest moves on
function ns.AutoTarget(npc, why)
    local t = ns.mapTarget
    if not (npc and npc.name and npc.x) then -- the quest needs no NPC now (crafting): its own old target goes away
        lastAuto = nil
        if t and t.auto then ns.mapTarget = nil; if ns.NavPlatesRefresh then pcall(ns.NavPlatesRefresh) end; redraw(); if ns.QuestButtonsDirty then ns.QuestButtonsDirty() end end
        return
    end
    if InCombatLockdown() then return end
    if t and t.name == npc.name and math.abs(t.x - npc.x / 100) < 0.001 and math.abs(t.y - npc.y / 100) < 0.001 then -- same NPC: keep a right-click hide
        if why and t.why ~= why then t.why = why; redraw() end
        lastAuto = npc.name
        return
    end
    if t and not t.auto and lastAuto == npc.name then return end
    lastAuto = npc.name
    pin(npc.zone, npc.x, npc.y, npc.name, true, why)
end

-- search the auction for an item (fills the game's search box, like typing it)
-- Never Blizzard's own search bar: filling it from addon code tainted the auction's buy flow ("Craftify has been blocked"
-- on Buy Now,). Auctionator's public search runs in its own window; without it, the name goes to chat to type in.
function ns.SearchAuction(name)
    if not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) or not name then return end
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if api and api.MultiSearchExact and pcall(api.MultiSearchExact, "Craftify", { name }) then return end
    print(ns.CHAT .. string.format(ns.Tr("Search the auction for: %s"), name))
end
local function searchAH(id) ns.SearchAuction(safe(C_Item.GetItemNameByID, id) or itemName(id)) end

-- ---------- the panel ----------
local P = CreateFrame("Frame", "CraftifyPanel", UIParent, "BackdropTemplate")
P:SetSize(W, 600); P:SetFrameStrata("MEDIUM"); P:SetToplevel(true); P:SetClampedToScreen(true); P:Hide() -- like the game's windows: a click raises it, bags dragged over it stay on top
P:SetMovable(true); P:EnableMouse(true); P:RegisterForDrag("LeftButton")
P:SetScript("OnDragStart", function(s) if not InCombatLockdown() then s:StartMoving() end end)
P:SetScript("OnDragStop", function(s) -- docked: remember where you put it, relative to that window
    s:StopMovingOrSizing()
    local h = s.host
    CraftifyDB.dock = CraftifyDB.dock or {}
    if s.mode == "alone" then
        local x, y = s:GetCenter()
        local ux, uy = UIParent:GetCenter()
        local us, ps = UIParent:GetEffectiveScale(), s:GetEffectiveScale()
        local k = (type(us) == "number" and type(ps) == "number" and ps > 0) and us / ps or 1 -- zoomed (corner grip): in the panel's own units
        if type(x) == "number" and type(ux) == "number" then CraftifyDB.dock.alone = { x - ux * k, y - uy * k } end
        return
    end
    if not h or not h:GetRight() or not s:GetLeft() then return end
    local ps, hs = s:GetEffectiveScale(), h:GetEffectiveScale()
    local nums = { ps, hs, s:GetLeft(), s:GetTop(), h:GetRight(), h:GetTop() }
    for i = 1, 6 do if type(nums[i]) ~= "number" then return end end
    CraftifyDB.dock = CraftifyDB.dock or {}
    CraftifyDB.dock[s.mode] = { (s:GetLeft() * ps - h:GetRight() * hs) / ps, (s:GetTop() * ps - h:GetTop() * hs) / ps }
    s:ClearAllPoints(); s:SetPoint("TOPLEFT", h, "TOPRIGHT", CraftifyDB.dock[s.mode][1], CraftifyDB.dock[s.mode][2])
end)
frameArt(P)
ns.AddScaleGrip(P, "panel", 0.5) -- Theme.lua: drag the corner to zoom the panel
P.tab, P.mode, P.offset, P.shopScope, P.rareFilter = "route", nil, 0, "next", "useful"

local close = ns.CloseButton(P, 24, 22)
close:SetPoint("TOPRIGHT", -12, -14)
-- the profession window's own open/close sounds, only when you open or close the panel (with a game window
-- the game already plays its sound: no double)
local function panelSound(open)
    local K = SOUNDKIT or {}
    local id = open and (K.UI_PROFESSIONS_WINDOW_OPEN or K.IG_SPELLBOOK_OPEN) or (K.UI_PROFESSIONS_WINDOW_CLOSE or K.IG_SPELLBOOK_CLOSE)
    if id then pcall(PlaySound, id) end
end
close:SetScript("OnClick", function() -- docked: closed only until the profession window closes
    panelSound(false)
    P:Hide()
    if P.mode == "dock" then P.closedNow = true; if P.ShowReopen then P.ShowReopen() end end
end)

-- header: profession portrait with a gold ring, name, skill
P.portrait = P:CreateTexture(nil, "ARTWORK"); P.portrait:SetSize(40, 40); P.portrait:SetPoint("TOPLEFT", 16, -14)
local mask = P:CreateMaskTexture(); mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
mask:SetAllPoints(P.portrait); P.portrait:AddMaskTexture(mask)
local ring = P:CreateTexture(nil, "OVERLAY"); ring:SetTexture(MEDIA .. "ring"); ring:SetSize(52, 52); ring:SetPoint("CENTER", P.portrait)
P.title = fs(P, "GameFontNormalLarge"); P.title:SetPoint("TOPLEFT", P.portrait, "TOPRIGHT", 10, -2)
P.sub = fs(P, "GameFontHighlight"); P.sub:SetPoint("TOPLEFT", P.title, "BOTTOMLEFT", 0, -3)

-- all professions at a glance (and back to the one you were looking at)
P.all = CreateFrame("Button", nil, P, "UIPanelButtonTemplate")
P.all:SetSize(66, 22); P.all:SetPoint("TOPRIGHT", -138, -14); P.all:SetText("All") -- room for the Profit, Workshop and gear buttons

-- the gear: the settings window is Settings.lua (UI.lua is at Lua's 200-locals limit)
P.gear = ns.MakeButton(P); P.gear:SetSize(28, 22); P.gear:SetPoint("TOPRIGHT", -42, -14)
local gearIcon = P.gear:CreateTexture(nil, "ARTWORK"); gearIcon:SetSize(16, 16); gearIcon:SetPoint("CENTER")
gearIcon:SetTexture("Interface\\Icons\\Trade_Engineering"); gearIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
-- the Workshop: who on your realm can craft what (Market.lua)
P.shopBtn = ns.MakeButton(P); P.shopBtn:SetSize(28, 22); P.shopBtn:SetPoint("RIGHT", P.gear, "LEFT", -4, 0)
local shopIcon = P.shopBtn:CreateTexture(nil, "ARTWORK"); shopIcon:SetSize(16, 16); shopIcon:SetPoint("CENTER")
shopIcon:SetTexture("Interface\\Icons\\Trade_BlackSmithing") ; shopIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92) -- hammer and anvil: craftsmen
P.shopBtn:SetScript("OnClick", function() if ns.ShowWorkshop then ns.ShowWorkshop() end end)
tip(P.shopBtn, function() GameTooltip:AddLine("Workshop"); GameTooltip:AddLine("Find who on your realm crafts an item, and offer your own crafts. Off until you turn it on.", 1, 1, 1, true) end)
-- Profit: what to craft for gold now (Profit.lua); a header button, the tab row is full (7 is the limit)
P.profitBtn = ns.MakeButton(P); P.profitBtn:SetSize(28, 22); P.profitBtn:SetPoint("RIGHT", P.shopBtn, "LEFT", -4, 0)
local profitIcon = P.profitBtn:CreateTexture(nil, "ARTWORK"); profitIcon:SetSize(16, 16); profitIcon:SetPoint("CENTER")
profitIcon:SetTexture("Interface\\Icons\\INV_Misc_Coin_02"); profitIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
P.profitBtn:SetScript("OnClick", function() P.tab = P.tab == "profit" and "quest" or "profit"; P.offset = 0; P.overview = false; P.Render() end)
tip(P.profitBtn, function() GameTooltip:AddLine("Profit"); GameTooltip:AddLine("What to craft for gold right now, at today's prices: sell at the auction or to a vendor.", 1, 1, 1, true) end)
tip(P.gear, function() GameTooltip:AddLine("Settings"); GameTooltip:AddLine("Theme, language, selling, fishing map, window, about.", 1, 1, 1, true) end)
P.all:SetScript("OnClick", function() P.overview = not P.overview; P.picked = true; P.offset = 0; P.Render() end) -- your choice wins over the page
tip(P.all, function() GameTooltip:AddLine("Every profession"); GameTooltip:AddLine("What each profession costs to level today, yours and the ones you don't have.", 1, 1, 1, true) end)

-- sell mode switch (top right): auction + vendor, or vendor only
P.sell = CreateFrame("Button", nil, P, "UIPanelButtonTemplate")
P.sell:SetSize(176, 20) -- placed in the money card below
P.sell:SetScript("OnClick", function()
    local m = CraftifyDB.sellMode
    CraftifyDB.sellMode = (m == nil and "vendor") or (m == "vendor" and "ah") or nil -- orders at auction -> vendor -> auction
    ns.PricesChanged()
    ns.Recalc()
end)
tip(P.sell, function()
    GameTooltip:AddLine("What happens to what you craft")
    GameTooltip:AddLine("Auction + vendor: a craft that sells well at the auction counts at a careful auction price (after the 5% cut, 20% below the market, less when few sell a day). Everything else goes to the vendor.", 1, 1, 1, true)
    GameTooltip:AddLine("Vendor only: never count on the auction. Safer, costs more.", 1, 1, 1, true)
    GameTooltip:AddLine("Click to switch.", 0.5, 1, 0.5)
end)

-- skill bar 0..300 with clickable targets at 75 / 150 / 225 / 300 (Legacy point diamonds at 150, 225, 300)
local BAR_W = W - 60 -- the content sits inside the background's rim
P.bar = CreateFrame("StatusBar", nil, P)
P.bar:SetSize(BAR_W, 10); P.bar:SetPoint("TOPLEFT", 30, -82)
P.bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8")
P.bar:SetMinMaxValues(0, 300)
local barBg = P.bar:CreateTexture(nil, "BACKGROUND"); barBg:SetAllPoints(); barBg:SetColorTexture(0, 0, 0, 0.6)
P.goal = P.bar:CreateTexture(nil, "OVERLAY"); P.goal:SetSize(2, 16); P.goal:SetColorTexture(0.3, 0.9, 0.85, 1)
P.goalFill = P.bar:CreateTexture(nil, "ARTWORK"); P.goalFill:SetHeight(10); P.goalFill:SetColorTexture(0.3, 0.9, 0.85, 0.22)
P.marks = {}
for i, cap in ipairs(ns.RANK_CAPS) do
    local b = CreateFrame("Button", nil, P)
    b:SetSize(40, 30); b:SetPoint("BOTTOM", P.bar, "BOTTOMLEFT", BAR_W * cap / 300 - (cap == 300 and 12 or 0), -2)
    b.text = fs(b, "GameFontNormalSmall"); b.text:SetPoint("TOP"); b.text:SetJustifyH("CENTER"); b.text:SetText(cap)
    b:SetHighlightTexture(HILITE, "ADD")
    if cap >= 150 then
        b.dia = b:CreateTexture(nil, "OVERLAY"); b.dia:SetSize(6, 6); b.dia:SetPoint("RIGHT", b.text, "LEFT", -3, 0)
        b.dia:SetColorTexture(LEGACY[1], LEGACY[2], LEGACY[3], 1); b.dia:SetRotation(math.rad(45))
    end
    b:SetScript("OnClick", function() ns.SetTarget(cap) end)
    tip(b, function()
        GameTooltip:AddLine("Plan to " .. cap)
        if cap >= 150 then GameTooltip:AddLine("Reaching " .. cap .. " in a crafting profession gives 1 Legacy point (account-wide). Gathering, cooking and first aid give none.", LEGACY[1], LEGACY[2], LEGACY[3], true) end
        GameTooltip:AddLine("Click to plan up to here. Mouse wheel on the bar: ±5.", 0.5, 1, 0.5, true)
    end)
    P.marks[i] = b
end
P.bar:EnableMouseWheel(true)
P.bar:SetScript("OnMouseWheel", function(_, d) if ns.state.target then ns.SetTarget(ns.state.target + d * 5) end end)

-- money: gold needed now, what comes back, worst case
P.money = CreateFrame("Frame", nil, P, "BackdropTemplate"); cardArt(P.money)
P.money:SetPoint("TOPLEFT", 24, -100); P.money:SetPoint("TOPRIGHT", -24, -100); P.money:SetHeight(86)
P.mLabel = fs(P.money, "GameFontNormalSmall", MUTED[1], MUTED[2], MUTED[3]); P.mLabel:SetPoint("TOPLEFT", 10, -8)
P.mBig = fs(P.money, "GameFontHighlightLarge"); P.mBig:SetPoint("TOPLEFT", 10, -22)
P.mLine = fs(P.money, "GameFontHighlightSmall"); P.mLine:SetPoint("TOPLEFT", 10, -52); P.mLine:SetWidth(W - 230); P.mLine:SetWordWrap(true) -- long RU/UA line: two lines, not a cut tail
P.sell:SetParent(P.money); P.sell:ClearAllPoints(); P.sell:SetPoint("BOTTOMRIGHT", -8, 7)
P.mWarn = CreateFrame("Frame", nil, P.money); P.mWarn:SetSize(18, 18); P.mWarn:SetPoint("TOPRIGHT", -8, -8); P.mWarn:EnableMouse(false)
local warnTex = P.mWarn:CreateTexture(nil, "ARTWORK"); warnTex:SetAllPoints(); warnTex:SetTexture("Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew")
P.safer = CreateFrame("Button", nil, P.money)
P.safer:SetSize(150, 16); P.safer:SetPoint("TOPRIGHT", -30, -8)
P.safer.text = fs(P.safer, "GameFontNormalSmall"); P.safer.text:SetPoint("RIGHT"); P.safer.text:SetJustifyH("RIGHT")
P.safer:SetHighlightTexture(HILITE, "ADD")
P.safer:SetScript("OnClick", function() CraftifyDB.sellMode = "vendor"; ns.PricesChanged(); ns.Recalc() end)
tip(P.safer, function()
    GameTooltip:AddLine("Switch to the vendor-only route")
    GameTooltip:AddLine("Never counts on the auction: less gold up front, a little more lost in the end. You can switch back at the top.", 1, 1, 1, true)
end)
tip(P.money, function()
    local m = ns.plan and ns.plan.money
    if not m then return end
    GameTooltip:AddLine("The money for this plan")
    local gaps = ns.plan and #ns.plan.total.gaps or 0
    if gaps > 0 then GameTooltip:AddLine(gaps .. " points have no usable recipe: the total covers the route up to the first one (see the orange rows on Route).", WARN[1], WARN[2], WARN[3], true) end
    GameTooltip:AddDoubleLine("Net cost (spend minus what comes back)", money(math.max(0, m.net + (m.bags or 0))), 1, 0.82, 0, 1, 1, 1)
    GameTooltip:AddDoubleLine("Gold you need now", money(m.cash), 1, 1, 1, 1, 1, 1)
    if (m.rank or 0) > 0 then GameTooltip:AddDoubleLine("  of it, trainer ranks", money(m.rank), 0.8, 0.8, 0.8, 1, 1, 1) end
    if (m.bags or 0) > 0 then GameTooltip:AddDoubleLine("Already in your bags (not counted)", money(m.bags), 0.5, 1, 0.5, 1, 1, 1) end
    GameTooltip:AddLine("Crafts are a forecast: orange gives a point every craft, yellow not always, so the numbers move as you level.", 0.8, 0.8, 0.8, true)
    GameTooltip:AddDoubleLine("Back by selling the crafts", money(m.back), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine("Net cost if they sell", money(m.net), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine("Worst case (vendor only)", money(m.worst), WARN[1], WARN[2], WARN[3], 1, 1, 1)
    local vo = ns.plan and ns.plan.vendorOnly
    if vo then GameTooltip:AddDoubleLine("Vendor-only route needs", money(vo.cash), 0.6, 1, 0.6, 1, 1, 1) end
    if m.ahShare > 0.5 then GameTooltip:AddLine(string.format("%d%% of the gold comes back only if the crafts sell at the auction. Switch to \"Vendor only\" at the top for a safer plan.", m.ahShare * 100), WARN[1], WARN[2], WARN[3], true) end
end)

-- prices: where they come from, and the button at the Auction House
P.price = fs(P, "GameFontHighlightSmall", MUTED[1], MUTED[2], MUTED[3]); P.price:SetPoint("TOPLEFT", 28, -188); P.price:SetWidth(W - 170); P.price:SetWordWrap(true)
-- a green pulsing dot in front of the price line while a full auction scan runs
P.scanDot = P:CreateTexture(nil, "OVERLAY"); P.scanDot:SetTexture(MEDIA .. "pill"); P.scanDot:SetSize(8, 8); P.scanDot:SetVertexColor(0.4, 1, 0.45, 1)
P.scanDot:SetPoint("RIGHT", P.price, "TOPLEFT", -4, -6); P.scanDot:Hide()
do
    local ag = P.scanDot:CreateAnimationGroup(); ag:SetLooping("BOUNCE")
    local a = ag:CreateAnimation("Alpha"); a:SetFromAlpha(1); a:SetToAlpha(0.2); a:SetDuration(0.6)
    P.scanDot.anim = ag
end
P.check = CreateFrame("Button", nil, P, "UIPanelButtonTemplate")
P.check:SetSize(112, 22); P.check:SetPoint("TOPRIGHT", -26, -187); P.check:SetText("Check prices")
-- at the auction, until this visit's check: the button pulses gold (prices from an earlier visit give a worse plan)
P.check.glow = P.check:CreateTexture(nil, "OVERLAY"); P.check.glow:SetAllPoints(); P.check.glow:SetColorTexture(1, 0.82, 0, 0.45)
P.check.glow:SetBlendMode("ADD"); P.check.glow:Hide()
do
    local ag = P.check.glow:CreateAnimationGroup(); ag:SetLooping("BOUNCE")
    local a = ag:CreateAnimation("Alpha"); a:SetFromAlpha(0.9); a:SetToAlpha(0.1); a:SetDuration(0.7)
    P.check.glow.anim = ag
end
ns.FRESH_SEC = 600 -- a check this recent counts as "this visit"
P.checkedAt = {}   -- [writs / plan] = when you last pressed the button at the auction
P.check:SetScript("OnClick", function()
    if AuctionHouseFrame and AuctionHouseFrame:IsShown() then P.checkedAt[P.tab == "writs" and "writs" or "plan"] = time() end
    if P.tab ~= "writs" then ns.CheckPrices()
    elseif AuctionHouseFrame and AuctionHouseFrame:IsShown() then ns.CheckWritPrices()
    else print(ns.CHAT .. ns.Tr("Open the Auction House, then press Check prices: it looks up today's orders.")) end
end)
tip(P.check, function()
    local n = ns.plan and #ns.plan.shopping or 0
    GameTooltip:AddLine("Check today's auction prices")
    if P.tab == "writs" then GameTooltip:AddLine(ns.Tr("Looks up today's writs and crates, then only the items and materials they ask for. Buys nothing."), 1, 1, 1, true)
    else GameTooltip:AddLine("Searches only the materials and crafts of this plan, one by one. Buys nothing. Then the plan is worked out again with the real prices.", 1, 1, 1, true) end
    if P.check.pulsing then GameTooltip:AddLine(ns.Tr("Not checked on this visit yet: press it first, the plan gets more exact."), 1, 0.82, 0, true) end
end)

-- tabs hanging under the frame, like the game's character window
P.tabs = {}
local TABS = { { "quest", "Quest" }, { "route", "Leveling" }, { "shop", "Shopping" }, { "writs", "Writs" }, { "rep", "Reputation" }, { "rare", "Rare" }, { "costs", "Costs" } }
local TAB_W = (W - 44) / #TABS
for i, t in ipairs(TABS) do
    local b = CreateFrame("Button", nil, P)
    b:SetSize(TAB_W - 3, 28)
    b:SetPoint("BOTTOMLEFT", P, "BOTTOMLEFT", 22 + (i - 1) * TAB_W, 14)
    ns.SkinSeg(b)
    b.text = fs(b, "GameFontNormalSmall"); b.text:SetPoint("CENTER", 0, 0); b.text:SetJustifyH("CENTER"); b.text:SetText(t[2])
    local hl = ns.SoftHighlight(b); hl:SetVertexColor(1, 1, 1, 0.12) -- hovering a tab lights it
    b:SetScript("OnClick", function() P.tab, P.offset, P.shopFocus = t[1], 0, nil; P.Render() end)
    b.key = t[1]; P.tabs[i] = b
end

-- ---------- the list (virtual rows, mouse wheel) ----------
P.list = CreateFrame("Frame", nil, P)
P.list:SetPoint("TOPLEFT", 24, -TOP_H); P.list:SetPoint("BOTTOMRIGHT", -38, 50) -- room for the scroll bar and the tabs
-- motion, light: the panel fades in when it opens, the list when you switch tabs (0.15 s, alpha only: no layout moves)
local function fadeIn(f, from)
    local ag = f:CreateAnimationGroup()
    local a = ag:CreateAnimation("Alpha"); a:SetFromAlpha(from); a:SetToAlpha(1); a:SetDuration(0.15)
    if a.SetSmoothing then a:SetSmoothing("OUT") end
    return ag
end
P.listFade = fadeIn(P.list, 0)
P.openFade = fadeIn(P, 0)
P:HookScript("OnShow", function() P.openFade:Play() end)
P:HookScript("OnHide", function() P.lastItems = nil end) -- the rows' data is rebuilt on the next open anyway
local okSearch, box = pcall(CreateFrame, "EditBox", "CraftifySearch", P, "SearchBoxTemplate")
P.search = okSearch and box or CreateFrame("EditBox", "CraftifySearch", P, "InputBoxTemplate")
P.search:SetSize(W - 64, 20); P.search:SetPoint("TOPLEFT", 30, -TOP_H + 2); P.search:SetAutoFocus(false); P.search:Hide()
if type(P.search.Instructions) == "table" and P.search.Instructions.SetText then ns.Translated(P.search.Instructions); P.search.Instructions:SetText("Search recipes")
else P.search.hint = fs(P.search, "GameFontDisableSmall"); P.search.hint:SetPoint("LEFT", 4, 0); P.search.hint:SetText("Search recipes…") end
local searchText = ""
P.search:HookScript("OnTextChanged", function(self)
    searchText = (self:GetText() or ""):lower(); if P.search.hint then P.search.hint:SetShown(searchText == "") end
    P.offset = 0; P.Render()
end)
P.search:HookScript("OnHide", function(self) self:ClearFocus() end)
P.search:SetScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)
P.search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
P.search:HookScript("OnEditFocusGained", function(self) if InCombatLockdown() then self:ClearFocus() end end)
P.list:EnableMouseWheel(true)
P.list:SetScript("OnMouseWheel", function(_, d) local o = math.max(0, math.min(P.maxOffset or 0, P.offset - d)); if o ~= P.offset then P.offset = o; P.Scroll() end end)
P.scrollHint = fs(P, "GameFontDisableSmall"); P.scrollHint:SetPoint("BOTTOMRIGHT", -34, 42); P.scrollHint:SetJustifyH("RIGHT")
-- scroll bar: a wide track you can click (jumps there) and a thumb you can drag to the end
-- The list scrolls by rows; P.maxOffset is set by the render.
P.maxOffset = 0
P.track = CreateFrame("Button", nil, P, "BackdropTemplate"); P.track:SetWidth(14)
P.track:SetPoint("TOPLEFT", P.list, "TOPRIGHT", 4, 0); P.track:SetPoint("BOTTOMLEFT", P.list, "BOTTOMRIGHT", 4, 0)
P.track:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
P.track:SetBackdropColor(0, 0, 0, 0.55); P.track:SetBackdropBorderColor(0.6, 0.48, 0.25, 0.7)
local function cursorY(f) local _, y = GetCursorPosition(); return y / f:GetEffectiveScale() end
local function setOffset(o)
    o = math.max(0, math.min(P.maxOffset, math.floor(o + 0.5)))
    if o ~= P.offset then P.offset = o; P.Scroll() end
end
P.track:SetScript("OnClick", function(self) -- jump to where you clicked
    local top, h = self:GetTop(), self:GetHeight()
    if top and h and h > 0 then setOffset((top - cursorY(self)) / h * P.maxOffset) end
end)
P.thumb = CreateFrame("Button", nil, P.track); P.thumb:SetWidth(12)
P.thumb.tex = P.thumb:CreateTexture(nil, "ARTWORK"); P.thumb.tex:SetAllPoints(); ns.PillTex(P.thumb.tex)
-- theme colours for the pieces that aren't cards or buttons
table.insert(ns.themeHooks, function(th)
    P.bar:SetStatusBarColor(th.bar[1], th.bar[2], th.bar[3]); barBg:SetColorTexture(th.track[1], th.track[2], th.track[3], math.max(0.35, th.track[4]))
    P.goal:SetColorTexture(th.goal[1], th.goal[2], th.goal[3], 1); P.goalFill:SetColorTexture(th.goal[1], th.goal[2], th.goal[3], 0.25)
    P.track:SetBackdropColor(th.track[1], th.track[2], th.track[3], th.track[4]); P.track:SetBackdropBorderColor(th.edge[1], th.edge[2], th.edge[3], 0.35)
    P.thumb.tex:SetVertexColor(th.thumb[1], th.thumb[2], th.thumb[3], th.thumb[4])
    ns.Gradient(P.bar:GetStatusBarTexture(), { th.bar[1], th.bar[2], th.bar[3], 1 }, 0.6) -- the skill bar: lit on top
    ring:SetVertexColor(th.ring[1], th.ring[2], th.ring[3])
end)
P.thumb.hl = P.thumb:CreateTexture(nil, "HIGHLIGHT"); P.thumb.hl:SetAllPoints(); P.thumb.hl:SetColorTexture(1, 1, 1, 0.25)
local function thumbDrag(self) -- runs only while the thumb is held (it used to run every frame the bar was shown)
    local d = self.drag
    if not d then return end
    local free = (P.track:GetHeight() or 0) - (self:GetHeight() or 0)
    if free <= 0 or P.maxOffset <= 0 then return end
    setOffset(d.off + (d.y - cursorY(self)) / free * P.maxOffset)
end
local function thumbStop(self) self.drag = nil; self:SetScript("OnUpdate", nil) end
P.thumb:SetScript("OnMouseDown", function(self) self.drag = { y = cursorY(self), off = P.offset }; self:SetScript("OnUpdate", thumbDrag) end)
P.thumb:SetScript("OnMouseUp", thumbStop)
P.thumb:SetScript("OnHide", thumbStop)

local pools = {}
P.pools = pools -- the walkthrough (Onboarding.lua) finds the card or button to light up
local function row(kind, make)
    pools[kind] = pools[kind] or { used = 0 }
    local pool = pools[kind]
    pool.used = pool.used + 1
    local f = pool[pool.used]
    if not f then
        f = CreateFrame("Button", nil, P.list, "BackdropTemplate")
        f.hl = ns.SoftHighlight(f)
        f:RegisterForClicks("LeftButtonUp")
        local set = f.SetScript
        f.SetScript = function(self, k, fn) -- remember whether the row is clickable (its highlight follows)
            if k == "OnClick" then self.innerClick = fn end
            return set(self, k, fn)
        end
        make(f)
        pool[pool.used] = f
    end
    f:Show()
    return f
end

local KINDS = {}
ns.KINDS = KINDS -- (the offline tests fill rows directly)
local whereRecipe -- defined with the tab builders
KINDS.done = { h = 22, make = function(f)
    f.check = f:CreateTexture(nil, "ARTWORK"); f.check:SetTexture(CHECK); f.check:SetSize(14, 14); f.check:SetPoint("LEFT", 6, 0)
    f.text = fs(f, "GameFontHighlightSmall", MUTED[1], MUTED[2], MUTED[3]); f.text:SetPoint("LEFT", f.check, "RIGHT", 6, 0)
end, fill = function(f, d) f.text:SetText(d.text); f:SetScript("OnClick", nil) end }

-- difficulty bar under a craft: orange / yellow / green / grey from the recipe's thresholds, a white tick at your skill
-- and a teal tick where the route moves on to the next recipe
local function diffBar(parent, h, labels)
    local b = CreateFrame("Frame", nil, parent); b:SetHeight(h)
    b.bg = b:CreateTexture(nil, "BACKGROUND"); b.bg:SetAllPoints(); b.bg:SetColorTexture(0, 0, 0, 0.55)
    b.seg = {}
    for i = 1, 4 do b.seg[i] = b:CreateTexture(nil, "ARTWORK"); b.seg[i]:SetHeight(h) end
    b.you = b:CreateTexture(nil, "OVERLAY"); b.you:SetSize(2, h + 6); b.you:SetColorTexture(1, 1, 1, 1)
    b.stop = b:CreateTexture(nil, "OVERLAY"); b.stop:SetSize(2, h + 6); b.stop:SetColorTexture(0.3, 0.95, 0.9, 1)
    b.labels = labels and true or false
    if labels then
        b.nums = {}
        for i = 1, 4 do b.nums[i] = fs(b, "GameFontHighlightSmall", 0.86, 0.82, 0.74); b.nums[i]:SetJustifyH("CENTER") end -- brighter: they sat on the card edge, unreadable
        b.stopText = fs(b, "GameFontNormalSmall", 0.3, 0.95, 0.9); b.stopText:SetJustifyH("CENTER")
    end
    return b
end
local function setDiffBar(b, r, skill, stopAt, width)
    b:SetWidth(width)
    local lo, hi = r[4], r[7] + math.max(5, math.floor((r[7] - r[4]) * 0.15))
    local function x(v) return math.max(0, math.min(width, (v - lo) / math.max(1, hi - lo) * width)) end
    local edges, cols = { r[4], r[5], r[6], r[7], hi }, { DIFF.orange, DIFF.yellow, DIFF.green, DIFF.grey }
    for i = 1, 4 do
        local t, a, z = b.seg[i], x(edges[i]), x(edges[i + 1])
        t:ClearAllPoints(); t:SetPoint("LEFT", b, "LEFT", a, 0); t:SetWidth(math.max(1, z - a))
        t:SetColorTexture(cols[i][1], cols[i][2], cols[i][3], 0.9); t:SetShown(z > a)
    end
    b.you:ClearAllPoints(); b.you:SetPoint("CENTER", b, "LEFT", x(skill), 0); b.you:SetShown(skill >= lo and skill <= hi)
    b.stop:ClearAllPoints(); b.stop:SetPoint("CENTER", b, "LEFT", x(stopAt), 0)
    if b.labels then
        local last = -100
        for i = 1, 4 do
            local n, px = b.nums[i], x(edges[i])
            n:SetText(edges[i]); n:ClearAllPoints(); n:SetPoint("TOP", b, "TOPLEFT", px, -(b:GetHeight() + 2))
            n:SetShown(px - last >= 22); if px - last >= 22 then last = px end -- close thresholds: skip the crowded number
        end
        b.stopText:SetText("craft to " .. stopAt); b.stopText:ClearAllPoints(); b.stopText:SetPoint("BOTTOM", b.stop, "TOP", 0, 1)
    end
end

KINDS.now = { h = 176, make = function(f) -- room for the difficulty bar and its numbers inside the card
    cardArt(f, 1, 0.82, 0.3)
    f.badge = fs(f, "GameFontNormalSmall"); f.badge:SetPoint("TOPLEFT", 10, -7)
    f.iconBtn = _G.CreateFrame("Button", nil, f); f.iconBtn:SetSize(38, 38); f.iconBtn:SetPoint("TOPLEFT", 9, -21)
    f.icon, f.iconB = iconWithBorder(f.iconBtn, 36); f.iconB:SetPoint("CENTER")
    local ihl = f.iconBtn:CreateTexture(nil, "HIGHLIGHT"); ihl:SetColorTexture(1, 1, 1, 0.15); ihl:SetAllPoints(f.icon)
    f.name = fs(f, "GameFontNormal"); f.name:SetPoint("TOPLEFT", f.iconB, "TOPRIGHT", 8, -1); f.name:SetWidth(W - 150)
    f.what = fs(f, "GameFontHighlightSmall"); f.what:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -3)
    -- the in-between craft as its own small row under the header
    f.subIcon = f:CreateTexture(nil, "ARTWORK"); f.subIcon:SetSize(13, 13); f.subIcon:SetPoint("TOPLEFT", f.what, "BOTTOMLEFT", 0, -3)
    f.subText = fs(f, "GameFontHighlightSmall", 1, 0.82, 0.3); f.subText:SetPoint("LEFT", f.subIcon, "RIGHT", 4, 0); f.subText:SetWidth(W - 150); f.subText:SetJustifyH("LEFT"); f.subText:SetWordWrap(false)
    f.cost = fs(f, "GameFontHighlightSmall"); f.cost:SetPoint("TOPRIGHT", -10, -24); f.cost:SetJustifyH("RIGHT"); f.cost:SetWordWrap(true) -- 2 lines: spend + net
    f.first = fs(f, "GameFontNormalSmall"); f.first:SetPoint("TOPLEFT", 10, -64); f.first:SetWidth(W - 70)
    f.mats = fs(f, "GameFontHighlightSmall", MUTED[1], MUTED[2], MUTED[3]); f.mats:SetPoint("TOPLEFT", 10, -80); f.mats:SetWidth(W - 70)
    f.tool = fs(f, "GameFontHighlightSmall", MUTED[1], MUTED[2], MUTED[3]); f.tool:SetPoint("TOPLEFT", 10, -96); f.tool:SetWidth(W - 70); f.tool:SetWordWrap(true)
    f.diff = diffBar(f, 6, true); f.diff:SetPoint("TOPLEFT", 14, -142)
end, fill = function(f, d)
    local st, r = d.step, ns.RECIPES[d.step.spell]
    local col = ns.Colour(r, math.max(1, ns.state.skill))
    setDiffBar(f.diff, r, ns.state.skill, st.to, W - 78)
    local atCap = false
    for _, cap in ipairs(ns.RANK_CAPS) do if cap == st.to and cap < 300 then atCap = true end end
    f.badge:SetText("NOW  ·  " .. st.from .. " – " .. st.to .. (atCap and ("  ·  |cffff9a4d" .. ns.Tr("stop here: train the next rank") .. "|r") or ""))
    setIcon(f.icon, f.iconB, r[2] ~= 0 and r[2] or 134400) -- a stand-in (disenchanting) has its own icon
    f.name:SetText(hex(quality(r[2])) .. recipeName(st.spell) .. "|r")
    local c = DIFF[col]
    f.what:SetText((st.slow and string.format("|cffff8c4dslow: ~%d crafts, %s a point|r  ·  ", math.ceil(st.crafts / math.max(1, st.to - st.from)), money(st.cost / math.max(1, st.to - st.from))) or "") .. string.format(r.de and "Disenchant %d  ·  %s%s|r until %d" or "Craft %d  ·  %s%s|r until %d", st.crafts, hex(c[1], c[2], c[3]), col, col == "orange" and r[5] or col == "yellow" and r[6] or r[7])
        .. "  ·  " .. ns.Duration(ns.CraftSeconds(st.spell, st.crafts)))
    f.cost:SetText(money(st.spend) .. "\n|cffa8977aafter selling " .. "|r" .. money(st.cost))
    local tool = ns.Tool(st.spell)
    f.first:SetText(d.first)
    local toolBuy = st.tools and st.tools[1] and (" Not in your bags: " .. itemName(st.tools[1].id) .. " ~" .. money(st.tools[1].price) .. " (counted).") or ""
    local prep, sub, later, subRow = prepFor(st)
    if subRow then table.remove(prep, subRow.at) end -- shown as its own row instead
    f.subText:SetText(subRow and ("1) " .. ns.SubRowText(subRow)) or ""); f.subIcon:SetShown(subRow ~= nil); f.subText:SetShown(subRow ~= nil)
    -- the in-between craft comes first, so it sits first: 1) make it, 2) this step
    f.subIcon:ClearAllPoints(); f.what:ClearAllPoints()
    if subRow then
        f.subIcon:SetTexture(itemIcon(subRow.id)); f.subIcon:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -3)
        f.what:SetPoint("TOPLEFT", f.subIcon, "BOTTOMLEFT", 0, -3); f.what:SetText("2) " .. (f.what:GetText() or ""))
    else f.what:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -3); f.subIcon:SetPoint("TOPLEFT", f.what, "BOTTOMLEFT", 0, -3) end
    local needSlots, freeSlots = ns.SpaceFor(st)
    if needSlots then -- not enough room for everything this step makes
        table.insert(prep, 1, "|cffff5050" .. string.format(ns.Tr("Bags: %d crafts need ~%d slots, %d free: make room (sell what you crafted)"), st.crafts, needSlots, freeSlots) .. "|cffff9a4d")
    end
    f.tool:SetText((#prep > 0 and ("|cffff9a4d" .. ns.Tr("Before crafting: ") .. table.concat(prep, "  ·  ") .. "|r") or "")
        .. ((later and later[1]) and ((#prep > 0 and "\n" or "") .. "|cff9fd0ff" .. ns.Tr("Craft now. ") .. table.concat(later, "  ·  ") .. "|r") or "")
        .. (tool and ((#prep > 0 and "\n" or "") .. "|cffd8c79a" .. tool .. "|r" .. toolBuy) or ""))
    f.mats:SetText(d.mats)
    local whereLines, whereAct, known = ns.RecipeWhere(st.spell)
    local toA = function() return AuctionHouseFrame and AuctionHouseFrame:IsShown() and ns.ExternalSource() == "Auctionator" end
    f:SetScript("OnClick", function()
        if toA() then sendToAuctionator() -- at the auction: everything to buy up to the target, into Auctionator's Shopping
        elseif P.TrainerSelect(st.spell) then -- at the trainer: picked in its list
        elseif sub and known then selectRecipe(sub) -- materials to make first: open that recipe (the bolts before the cape)
        elseif known or not whereAct then selectRecipe(st.spell) else whereAct() end
    end)
    tip(f.iconBtn, function() -- the icon: what the item is
        if r[2] > 0 then GameTooltip:SetItemByID(r[2]) else GameTooltip:AddLine(recipeName(st.spell)) end
    end)
    f.iconBtn:SetScript("OnClick", function() f:GetScript("OnClick")(f, "LeftButton") end)
    tip(f, function() -- the card: where to get the recipe, then the route facts
        GameTooltip:AddLine(recipeName(st.spell), 1, 0.82, 0)
        for _, l in ipairs(whereLines) do GameTooltip:AddLine(l, 1, 1, 1, true) end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(string.format("Orange to %d, yellow to %d, green to %d, grey from %d", r[5], r[6], r[7], r[7]), 1, 1, 1)
        GameTooltip:AddLine(string.format("About %d crafts for %d points (with bad luck up to %d)", st.crafts, st.to - st.from, math.ceil(st.crafts * 1.25)), 1, 1, 1)
        GameTooltip:AddLine("Bar: white = your skill, teal = where the route moves on to the next recipe.", 0.8, 0.8, 0.8, true)
        GameTooltip:AddLine(string.format(ns.Tr("Crafting takes %s (%d x %.0f sec): start Create All and you can step away."),
            ns.Duration(ns.CraftSeconds(st.spell, st.crafts)), st.crafts, ns.CastTime(st.spell)), 0.6, 0.85, 1, true)
        addWhy(st)
        local pw = professionWindow()
        if P.mode == "trainer" and P.trainerIdx and P.trainerIdx[st.spell] then GameTooltip:AddLine("Click: select it in the trainer's list.", 0.5, 1, 0.5)
        elseif sub and known and not toA() then GameTooltip:AddLine(string.format(ns.Tr("Click: open %s in your profession window: craft it first."), recipeName(sub)), 0.5, 1, 0.5, true)
        elseif toA() then
            local q = ns.BuildQuest()
            GameTooltip:AddLine(string.format("Click: everything to buy up to %d goes to Auctionator's Shopping list.", q and q.to or ns.plan.to), 0.5, 1, 0.5, true)
        elseif known then if pw and pw:IsShown() then GameTooltip:AddLine("Click: open it in your profession window.", 0.5, 1, 0.5) end
        elseif whereAct then GameTooltip:AddLine((AuctionHouseFrame and AuctionHouseFrame:IsShown() and r[8] == "i") and "Click: search the recipe at the auction." or "Click: map pin at the nearest place to get it.", 0.5, 1, 0.5) end
        GameTooltip:AddLine("Hover the icon for the item itself.", 0.7, 0.7, 0.7)
    end)
    local cover = not toA() and P.mode ~= "trainer" and known and (sub or st.spell) or nil -- what the click selects
    profCover(f, cover); profCover(f.iconBtn, cover)
end }

KINDS.rank = { h = 24, make = function(f)
    f.text = fs(f, "GameFontNormalSmall"); f.text:SetPoint("CENTER"); f.text:SetJustifyH("CENTER")
    f.l = divider(f); f.l:SetPoint("LEFT", 4, 0); f.l:SetPoint("RIGHT", f.text, "LEFT", -6, 0)
    f.r = divider(f); f.r:SetPoint("RIGHT", -4, 0); f.r:SetPoint("LEFT", f.text, "RIGHT", 6, 0)
end, fill = function(f, d)
    -- who teaches the next rank, nearest first
    local nextCap = ({ [75] = 150, [150] = 225, [225] = 300 })[d.cap]
    local ts = nextCap and ns.NearestTrainers and ns.state.line and ns.NearestTrainers(ns.state.line, nextCap, 3, nil, nextCap) or {}
    f.text:SetText(d.text .. (ts[1] and ("  ·  " .. ts[1][1] .. " (" .. ts[1][3] .. ")") or ""))
    f:SetScript("OnClick", ts[1] and function() pin(ts[1][3], ts[1][4], ts[1][5], ts[1][1]) end or nil)
    tip(f, function()
        GameTooltip:AddLine("Rank up at your profession trainer")
        GameTooltip:AddLine("You can't go past " .. d.cap .. " without the next rank.", 1, 1, 1, true)
        if ts[1] then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Who teaches it, nearest first:", 1, 0.82, 0)
            for _, t in ipairs(ts) do GameTooltip:AddLine(string.format("   %s  ·  %s (%.0f, %.0f)", t[1], t[3], t[4], t[5]), 1, 1, 1) end
            GameTooltip:AddLine("Click: map pin at the first one.", 0.5, 1, 0.5)
        end
    end)
end }

KINDS.step = { h = 36, make = function(f)
    f.stripe = f:CreateTexture(nil, "ARTWORK"); f.stripe:SetPoint("TOPLEFT", 2, -3); f.stripe:SetPoint("BOTTOMLEFT", 2, 3); f.stripe:SetWidth(3)
    f.icon, f.iconB = iconWithBorder(f, 22); f.iconB:SetPoint("LEFT", 10, 0)
    f.range = fs(f, "GameFontHighlightSmall", MUTED[1], MUTED[2], MUTED[3]); f.range:SetPoint("LEFT", f.iconB, "RIGHT", 7, 0); f.range:SetWidth(54)
    f.name = fs(f, "GameFontHighlight"); f.name:SetPoint("LEFT", f.range, "RIGHT", 2, 3); f.name:SetWidth(W - 200)
    f.cost = fs(f, "GameFontHighlightSmall"); f.cost:SetPoint("RIGHT", -6, 0); f.cost:SetJustifyH("RIGHT")
    f.diff = diffBar(f, 3); f.diff:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -3)
end, fill = function(f, d)
    local st, r = d.step, ns.RECIPES[d.step.spell]
    local c = DIFF[ns.Colour(r, math.max(1, st.from))]
    setDiffBar(f.diff, r, ns.state.skill, st.to, 240)
    f.stripe:SetColorTexture(c[1], c[2], c[3], 1)
    setIcon(f.icon, f.iconB, r[2] ~= 0 and r[2] or 134400) -- a stand-in (disenchanting) has its own icon
    f.range:SetText(st.from .. "–" .. st.to)
    local learn = st.learn > 0 and (r[8] == "i" and "  |cffffd27a(buy recipe)|r"
        or ns.state.skill >= r[4] and "  |cff7fd17f(learn now)|r" or ("  |cffffd27a(learn at " .. r[4] .. ")|r")) or ""
    if st.slow then learn = learn .. "  |cffff8c4d(slow)|r" end
    -- the same recipe goes on after a rank cap: say why it shows twice
    for _, cap in ipairs(ns.RANK_CAPS) do if cap == st.from and cap < 300 then learn = learn .. "  |cffa8977a" .. ns.Tr("(after the new rank)") .. "|r" end end
    f.name:SetText(hex(quality(r[2])) .. recipeName(st.spell) .. "|r |cffa8977a×" .. st.crafts .. "|r" .. learn)
    f.cost:SetText(st.afterGap and "|cff888888—|r" or st.cost < 1 and "" or money(st.cost))
    f:SetScript("OnClick", function() if not P.TrainerSelect(st.spell) then selectRecipe(st.spell) end end)
    tip(f, function()
        if r[2] > 0 then GameTooltip:SetItemByID(r[2]) else GameTooltip:AddLine(recipeName(st.spell)) end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Craftify", 1, 0.82, 0)
        if P.mode == "trainer" and P.trainerIdx and P.trainerIdx[st.spell] then GameTooltip:AddLine("Click: select it in the trainer's list.", 0.5, 1, 0.5) end
        GameTooltip:AddLine(string.format("Craft about %d for %d – %d", st.crafts, st.from, st.to), 1, 1, 1)
        GameTooltip:AddDoubleLine("You spend", money(st.spend), 1, 1, 1, 1, 1, 1)
        GameTooltip:AddDoubleLine("Net", money(st.cost), 1, 1, 1, 1, 1, 1)
        local _, where = ns.plan.ctx.sellWhere(r[2])
        GameTooltip:AddLine(where == "ah" and "Sell the crafts at the auction." or "Sell the crafts to a vendor.", 0.8, 0.8, 0.8)
        if st.learn > 0 then GameTooltip:AddLine("First " .. whereRecipe(r, st.spell), 1, 0.82, 0.48, true) end
        local tool = ns.Tool(st.spell)
        if tool then GameTooltip:AddLine(tool, 0.8, 0.8, 0.8, true) end
        if st.slow then GameTooltip:AddLine("Slow: nearly grey, about " .. math.ceil(st.crafts / math.max(1, st.to - st.from)) .. " crafts and " .. money(st.cost / math.max(1, st.to - st.from)) .. " a point, but it's the only way up here."
            .. (CraftifyDB.onlyNow and " With \"Any recipe\" the route is likely cheaper." or ""), 1, 0.55, 0.3, true) end
        if st.tools then for _, t in ipairs(st.tools) do GameTooltip:AddDoubleLine("Tool to get: " .. itemName(t.id), money(t.price), 0.8, 0.8, 0.8, 1, 1, 1) end end
        GameTooltip:AddLine("Stripe = colour when you reach " .. st.from .. ": " .. (DIFF_TEXT[ns.Colour(r, math.max(1, st.from))] or ""), 0.8, 0.8, 0.8, true)
        addWhy(st)
        local pw = professionWindow()
        if pw and pw:IsShown() then GameTooltip:AddLine("Click: open it in your profession window.", 0.5, 1, 0.5) end
    end)
    profCover(f, P.mode ~= "trainer" and st.spell and CraftifyCharDB.known and CraftifyCharDB.known[st.spell] and st.spell or nil) -- a recipe you know
    f:SetAlpha(st.afterGap and 0.45 or 0.9)
end }

KINDS.head = { h = 22, make = function(f)
    f.toggleIcon = f:CreateTexture(nil, "ARTWORK"); f.toggleIcon:SetSize(14, 14); f.toggleIcon:SetPoint("BOTTOMLEFT", 2, 5)
    f.text = fs(f, "GameFontNormal"); f.text:SetPoint("BOTTOMLEFT", 4, 4)
    f.line = divider(f); f.line:SetPoint("BOTTOMLEFT", 2, 1); f.line:SetPoint("BOTTOMRIGHT", -2, 1)
    f.right = CreateFrame("Button", nil, f, "UIPanelButtonTemplate"); f.right:SetSize(54, 18); f.right:SetPoint("BOTTOMRIGHT", -2, 3)
end, fill = function(f, d)
    f.text:SetText(d.text); f:SetScript("OnClick", d.onClick); f:SetScript("OnEnter", nil)
    if d.tipText then tip(f, function() GameTooltip:AddLine(d.tipTitle or d.text); GameTooltip:AddLine(d.tipText, 1, 1, 1, true) end)
    elseif d.item then tip(f, function() pcall(GameTooltip.SetItemByID, GameTooltip, d.item) end) end -- an ordered item: the game's own tooltip
    f.toggleIcon:SetShown(d.open ~= nil)
    f.text:ClearAllPoints(); f.text:SetPoint("BOTTOMLEFT", d.open ~= nil and 20 or 4, 4)
    if d.open ~= nil then f.toggleIcon:SetTexture(d.open and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up") end
    if d.button then f.right:SetWidth(d.buttonW or 54); f.right:SetText(d.button); f.right:SetScript("OnClick", d.onButton); f.right:Show() else f.right:Hide() end
end }

KINDS.hint = { h = 46, make = function(f)
    cardArt(f, 0.3, 0.9, 0.85)
    f.text = fs(f, "GameFontHighlightSmall"); f.text:SetPoint("TOPLEFT", 10, -8); f.text:SetPoint("BOTTOMRIGHT", -10, 6)
    f.text:SetWordWrap(true); f.text:SetJustifyV("TOP")
    f.right = CreateFrame("Button", nil, f, "UIPanelButtonTemplate"); f.right:SetSize(100, 20); f.right:SetPoint("RIGHT", -8, 0)
end, fill = function(f, d) f.text:SetText(d.text); f:SetScript("OnClick", d.onClick); f:SetScript("OnEnter", nil); if d.tip then tip(f, d.tip) end
    -- a real button where the card's click does something big
    if d.button then f.right:SetText(d.button); f.right:SetScript("OnClick", d.onClick); f.right:Show() else f.right:Hide() end
    f.text:SetPoint("BOTTOMRIGHT", d.button and -116 or -10, 6)
    -- a writ order's recipe: over a shut profession window the click opens it first (ProfOpen.lua secure cover)
    profCover(f, d.craftSpell)
end } -- tip: a task's plan / fact details

-- "(for Barbecued Buzzard Wing)": which recipes a bought material is for (a raw item and its dish read alike)
local function forWhat(o, max) -- max 0: only the rank quest's part
    if o.recipe then return "" end
    local bits = {}
    local t = type(o.topUp) == "table" and o.topUp -- the exact amount and what it reaches
    if t then bits[1] = t.target and string.format(ns.Tr("(craft first, then %d more to reach %s, %d)"), t.n, recipeName(t.target), t.to)
        or string.format(ns.Tr("(craft first, then %d more to finish the stage, %d)"), t.n, t.to)
    elseif o.topUp then bits[1] = ns.Tr("(top up: you can craft first)") end
    if o.portion then -- what the purse covers now, and the sale that would cover the rest
        bits[#bits + 1] = (o.portion.n > 0 and string.format(ns.Tr("(you have %s: buy %d now)"), money(o.portion.money), o.portion.n)
            or string.format(ns.Tr("(you have %s)"), money(o.portion.money)))
            .. (o.portion.sell and string.format(ns.Tr(", or sell %s first"), itemName(o.portion.sell)) or "")
    end
    if o.none then -- never "sold out" before your own search proved it; one farm line
        bits[#bits + 1] = ns.Tr(o.none == "sold" and "(sold out at the auction)" or "(none on the auction now: check again later)")
            .. (o.farmAlt and o.farmAlt.name and string.format(ns.Tr(" or farm: %s"), o.farmAlt.name) or "")
    end
    max = max or 2
    local chain = max > 0 and not o.topUp and o.uses and #o.uses == 1 and o.need and ns.ChainText(o.id, o.uses[1], o.need)
    if chain then bits[#bits + 1] = chain -- a big raw number explained
    elseif max > 0 and o.uses and o.uses[1] and not o.topUp then bits[#bits + 1] = string.format(ns.Tr("(for %s)"), ns.UsesText(o.uses, max)) end
    if o.forQuest then bits[#bits + 1] = string.format(ns.Tr("(%d for the quest \"%s\")"), o.questN or 0, o.forQuest) end
    if (o.kind == "ah" or o.kind == "vendor") and (o.id or 0) > 0 then -- where the counted ones are, and what you mailed away
        local bags = ns.InBags(o.id)
        local bank, mail = math.max(0, ns.Have(o.id) - bags), ns.InMail(o.id)
        if bank > 0 then bits[#bits + 1] = string.format(ns.Tr("(+%d in the bank)"), bank) end
        if mail > 0 then bits[#bits + 1] = string.format(ns.Tr("(+%d in the mail)"), mail) end
        local s = not o.done and ns.SentOf and ns.SentOf(o.id)
        if s then
            local ago = ns.Duration(math.max(60, time() - (s.t or 0)))
            bits[#bits + 1] = s.to and string.format(ns.Tr("(mailed %d to %s %s ago)"), s.n or 0, s.to, ago) or string.format(ns.Tr("(mailed %d %s ago)"), s.n or 0, ago)
        end
    end
    return bits[1] and ("  |cffa8977a" .. table.concat(bits, " ") .. "|r") or ""
end
ns.ForWhat = forWhat -- the offline test
-- a raw material bought for an in-between item: "(makes 500 Rough Sharpening Stone, saves ~5g)" against buying them ready.
-- nil when that recipe is a route step of its own (its row says enough) or the plan has no prices
function ns.ChainText(id, spell, need)
    local sr, ctx = ns.RECIPES[spell], ns.plan and ns.plan.ctx
    if not (sr and ctx) then return end
    for _, st in ipairs(ns.plan.steps or {}) do if st.spell == spell then return end end
    local per = 0
    for k = 1, #sr[10], 2 do if sr[10][k] == id then per = sr[10][k + 1] end end
    if per <= 0 then return end
    local made = math.floor(need / per) * math.max(1, sr[3])
    if made < 1 then return end
    local buy, mk = ns.MakeOrBuy(sr[2], ctx)
    if buy and buy > mk then
        return string.format(ns.Tr("(makes %d %s, saves ~%s)"), made, itemName(sr[2]), money(math.floor((buy - mk) * made + 0.5)))
    end
    return string.format(ns.Tr("(makes %d %s)"), made, itemName(sr[2]))
end
function ns.UsesText(uses, max) -- "A, B, …": every consumer, the first two by name (the tooltip lists all with counts)
    if type(uses) ~= "table" then return "" end
    max = max or 2
    local names = {}
    for i = 1, math.min(max, #uses) do names[i] = recipeName(uses[i]) end
    return table.concat(names, ", ") .. (#uses > max and ", …" or "")
end
-- a quest objective: a check box, the item's icon, what to do, a counter; a click does the useful thing
local QTEXT = {
    rank = "Learn the %s rank from %s (%s)", learn = "Learn %s from %s (%s)", mail = "Take from the mail: %s",
    ah = "Buy at the auction: %s", vendor = "Buy from %s (%s): %s", vendorAny = "Buy from a trade supplies vendor: %s",
    pattern = "Learn from your bags: %s", make = "Make %s", craft = "Craft %s until skill %d",
    farmD = "Farm %s: %s (%s, level %d-%d, %d%%)", farmS = "Skin for %s: %s (%s, level %d-%d)", farmN = "Gather %s: %s (%s)",
    farmAny = "Farm %s", bank = "Take from the bank: %s", sellV = "Sell %s to a vendor: ~%s each", sellA = "Sell %s at the auction: ~%s each",
    turnin = "Hand in the chapter: at %d learn the %s rank from %s (%s)",
}
-- where an NPC stands: "Hillsbrad Foothills 62, 20"
local function at(npc)
    if not npc.zone then return ns.Tr("a capital city") end
    local z = ns.ZoneName(npc.zone) -- the client's zone name
    return npc.x and string.format("%s %d, %d", z, math.floor(npc.x + 0.5), math.floor(npc.y + 0.5)) or z
end
-- "Create N, not Create All" when the bags hold more than this row needs
function ns.CreateHint(o)
    if o.done or not o.createN or o.createAll then return "" end
    return "  |cffffd100" .. (o.restFor and string.format(ns.Tr("Create %d — not Create All (the rest is for %s)"), o.createN, recipeName(o.restFor))
        or string.format(ns.Tr("Create %d — not Create All"), o.createN)) .. "|r"
end
-- a recipe the route could only do at a special station (Data_Stations.lua; a last resort, Plan.lua STATION_PENALTY)
local function stationNote(spell)
    local f = spell and ns.STATION and ns.STATION[spell]
    return f and ("  |cffff9f40" .. string.format(ns.Tr("(needs a %s nearby)"), ns.Tr(ns.STATION_NAMES[f] or "?")) .. "|r") or ""
end
local function questText(o, short)
    local npc = o.npc or {}
    if short and o.kind == "rank" then -- the arrow and the minimap pin: which profession
        return string.format(ns.Tr("%s: learn the %s rank"), ns.Tr(ns.LINE_NAMES[ns.plan and ns.plan.line] or "the profession"), ns.Tr(ns.RANK_NAME[o.cap] or "next"))
    end
    if o.skipped then -- the skill came from other recipes: greyed, a neutral mark, no tick
        return o.kind == "learn" and string.format(ns.Tr("%s — not needed"), recipeName(o.spell))
            or string.format(ns.Tr("%s — skipped, %d reached with other recipes"), recipeName(o.spell), o.need or 0)
    end
    if short and o.kind == "learn" then return string.format(ns.Tr("Learn %s"), recipeName(o.spell)) end
    if o.kind == "farm" then
        local b = o.best
        if not b then return string.format(ns.Tr(QTEXT.farmAny), itemName(o.id)) end
        if b.kind == "n" then return string.format(ns.Tr(QTEXT.farmN), itemName(o.id), b.name, b.spot[1]) end
        if b.kind == "s" then return string.format(ns.Tr(QTEXT.farmS), itemName(o.id), b.name, b.spot[1], b.lo, b.hi) end
        return string.format(ns.Tr(QTEXT.farmD), itemName(o.id), b.name, b.spot[1], b.lo, b.hi, math.floor(b.chance + 0.5))
    end
    if o.kind == "bank" then return string.format(ns.Tr(QTEXT.bank), itemName(o.id)) end
    if o.kind == "getpattern" then
        if o.at then return string.format(ns.Tr("%s: you can learn it at skill %d; until then buy it or ask a crafter"), recipeName(o.spell), o.at) end
        return string.format(ns.Tr("Get the recipe for %s: %s"), recipeName(o.spell), whereRecipe(ns.RECIPES[o.spell], o.spell))
    end
    if o.kind == "space" then return string.format(ns.Tr("Make room in your bags: %d crafts need ~%d slots, %d free"), o.crafts, o.need, o.got)
        .. ((o.greys or 0) > 0 and ("  " .. string.format(ns.Tr("%d grey items: Sell greys at a vendor (%s)"), o.greys, ns.Money(o.greyWorth or 0, true))) or "") end
    if o.kind == "collect" then
        local b = o.best
        if b then return string.format(ns.Tr("Keep %s: %s (%s)"), itemName(o.id), b.name, b.spot[1]) end
        return string.format(ns.Tr("Keep %s"), itemName(o.id))
    end
    if o.recipeOpt then return string.format(ns.Tr("%s: not on your route - learn it or sell ~%s"), itemName(o.id), money(o.each or 0)) end
    if o.adv then return ns.SellAdviceText(itemName(o.id), o.adv) end -- the auction clearly pays (SellAdvice.lua)
    if o.surplus then return string.format(ns.Tr("%s: ~%d more than the route needs — sell or keep for later"), itemName(o.id), o.need) end
    if o.keep then return string.format(ns.Tr("%s: %d kept for %d+"), itemName(o.id), o.need, o.keep) end
    if o.unused then
        return string.format(ns.Tr("%s: %d unused — sell"), itemName(o.id), o.need) .. "  |cffa8977a" .. (o.ah and string.format(ns.Tr("~%s each (AH) / %s (vendor)"), money(o.ah), money(o.vendor or 0))
            or string.format(ns.Tr("~%s each (vendor)"), money(o.vendor or 0))) .. "|r"
    end
    if o.kind == "sell" then
        return string.format(ns.Tr(o.where == "ah" and QTEXT.sellA or QTEXT.sellV), itemName(o.id), money(o.each))
            .. ((o.where == "ah" and (o.vendor or 0) > 0) and ("  |cffa8977a" .. string.format(ns.Tr("(a vendor pays %s)"), money(o.vendor)) .. "|r") or "")
    end
    local sp = (o.kind == "rank" or o.kind == "turnin") and o.special
    if sp then -- Cooking/First Aid: a book to buy and read, or a quest (Fixes.lua)
        local txt = sp.kind == "book"
            and string.format(ns.Tr("The %s rank: buy and read the book \"%s\" from %s (%s)"), ns.Tr(ns.RANK_NAME[o.cap] or "next"), sp.what, npc.name or "?", at(npc))
            or string.format(ns.Tr("The %s rank: do the quest \"%s\" for %s (%s)"), ns.Tr(ns.RANK_NAME[o.cap] or "next"), sp.what, npc.name or "?", at(npc))
        return txt .. (o.kind == "turnin" and string.format(ns.Tr(" at skill %d"), o.need) or "")
            .. (o.level and ("  |cffff5050" .. string.format(ns.Tr("(needs level %d)"), o.level) .. "|r") or "")
    end
    if o.kind == "turnin" then
        return string.format(ns.Tr(QTEXT.turnin), o.need, ns.Tr(ns.RANK_NAME[o.cap] or "next"), npc.name or ns.Tr("your profession trainer"), at(npc))
            .. (o.level and ("  |cffff5050" .. string.format(ns.Tr("(needs level %d)"), o.level) .. "|r") or "")
    end
    local who, where = npc.name or ns.Tr("your profession trainer"), at(npc)
    if o.kind == "rank" and o.cap == 75 then return string.format(ns.Tr(QTEXT.learn), ns.Tr(ns.LINE_NAMES[ns.plan.line] or "the profession"), who, where) end
    if o.kind == "rank" then return string.format(ns.Tr(QTEXT.rank), ns.Tr(ns.RANK_NAME[o.cap] or "next"), who, where) end
    local later = (o.kind == "learn" and o.later and not o.at) and ("  |cff9fd0ff" .. string.format(ns.Tr("(for later: %s)"), money(o.cost or 0)) .. "|r") or ""
    if o.kind == "learn" and o.here and not o.at then return string.format(ns.Tr("Learn %s here (%s)"), recipeName(o.spell), who) .. later end
    if o.kind == "learn" then return string.format(ns.Tr(QTEXT.learn), recipeName(o.spell), who, where) .. (o.at and ("  |cffa8977a" .. string.format(ns.Tr("(from skill %d)"), o.at) .. "|r") or "") .. later end
    if o.kind == "mail" then return string.format(ns.Tr(QTEXT.mail), itemName(o.id)) end
    if o.kind == "ah" and o.id < 0 and ns.DEBand(o.id) then
        local b = ns.DEBand(o.id)
        return string.format(ns.Tr("Buy at the auction: any greens of item level %d-%d to disenchant, up to %s each"), b.lo, b.max, money(ns.DECap(o.id, ns.plan.ctx.live, ns.plan.ctx.vendorOnly))) -- the price limit on the line itself
    end
    if o.kind == "ah" then -- with what the next stage needs on the same visit
        local more = o.leaveFrom and string.format(ns.Tr("(buy before you leave: needed at %d-%d)"), o.leaveFrom, o.leaveTo)
            or (o.aheadFrom and o.ahead and o.ahead < o.need) and string.format(ns.Tr("(+%d for skill %d-%d, same trip)"), o.ahead, o.aheadFrom, o.aheadTo or o.aheadFrom)
            or o.aheadFrom and string.format(ns.Tr("(for skill %d-%d, same trip)"), o.aheadFrom, o.aheadTo or o.aheadFrom)
            or o.ahead and string.format(ns.Tr("(+%d for later stages, same trip)"), o.ahead)
        return string.format(ns.Tr(QTEXT.ah), itemName(o.id)) .. (more and (forWhat(o, 0) .. "  |cff9fd0ff" .. more .. "|r") or forWhat(o))
    end
    if o.kind == "target" then return string.format(ns.Tr("Something to enchant: %s (any cheap one, from a vendor or the auction)"), ns.Tr(ns.SLOT_NAMES[o.slot] or "an item")) end
    if o.kind == "vendor" then
        if npc.name then
            local away = npc.zone and npc.zone ~= ns.HereZone() and ("  |cffa8977a" .. ns.Tr("(another zone)") .. "|r") or ""
            if o.forLater then -- bought here, learned from the bags when its stage comes
                away = away .. "  |cff9fd0ff" .. string.format(ns.Tr("(recipe for later: learn it at skill %d)"), (ns.RECIPES[o.forLater] and ns.RECIPES[o.forLater][4]) or o.aheadFrom or 0) .. "|r"
                    .. (o.optional and ("  |cffa8977a" .. ns.Tr("(optional)") .. "|r") or "")
            elseif o.leaveFrom then away = away .. "  |cff9fd0ff" .. string.format(ns.Tr("(buy before you leave: needed at %d-%d)"), o.leaveFrom, o.leaveTo) .. "|r"
            elseif o.aheadFrom and o.ahead and o.ahead < o.need then away = away .. "  |cff9fd0ff" .. string.format(ns.Tr("(+%d for skill %d-%d, same trip)"), o.ahead, o.aheadFrom, o.aheadTo or o.aheadFrom) .. "|r"
            elseif o.aheadFrom then away = away .. "  |cff9fd0ff" .. string.format(ns.Tr("(for skill %d-%d, same trip)"), o.aheadFrom, o.aheadTo or o.aheadFrom) .. "|r"
            elseif o.ahead then away = away .. "  |cff9fd0ff" .. string.format(ns.Tr("(+%d for later stages, same trip)"), o.ahead) .. "|r" end
            return string.format(ns.Tr(QTEXT.vendor), npc.name, at(npc), itemName(o.id)) .. (away == "" and forWhat(o, 1) or (forWhat(o, 0) .. away)) -- a long vendor line: the place first, then the use
        end
        return string.format(ns.Tr(QTEXT.vendorAny), itemName(o.id)) .. forWhat(o)
    end
    if o.kind == "pattern" and o.held then -- a recipe item you hold for a route step
        local note = o.inMail and ns.Tr("(take it from the mail first)") or o.inBank and ns.Tr("(take it from the bank first)")
            or o.at and string.format(ns.Tr("(learn it at skill %d)"), o.at) or nil
        return string.format(ns.Tr("Recipe in your bags: %s - learn it"), itemName(o.id)) .. (note and ("  |cffa8977a" .. note .. "|r") or "")
    end
    if o.kind == "pattern" then -- not bought yet: say so, the buy step above comes first
        local where = ""
        if have(o.id) == 0 then
            local f = o.from
            where = (f and f.name) and string.format(ns.Tr("(buy it first from %s, %s)"), f.name, at(f))
                or o.fromAH and ns.Tr("(buy it first at the auction)") or ns.Tr("(buy it first)")
            where = "  |cffa8977a" .. where .. "|r"
        end
        return string.format(ns.Tr(QTEXT.pattern), itemName(o.id)) .. where
    end
    if o.kind == "make" then
        return string.format(ns.Tr(QTEXT.make), itemName(o.id)) .. stationNote(o.spell) .. forWhat(o) .. (o.ahead and ("  |cffa8977a" .. string.format(ns.Tr("(%d of them for the next stages)"), o.ahead) .. "|r") or "") .. ns.CreateHint(o)
    end
    if ns.RECIPES[o.spell] and ns.RECIPES[o.spell].de then
        if o.need > 20 then return string.format(ns.Tr("Disenchant greens until skill %d (~%d items, not every one a point)"), o.need, o.crafts or 0) end
        return string.format(ns.Tr("Disenchant greens until skill %d: +1 per item below 20"), o.need)
    end
    if o.over then -- the leftovers of a step that ended early
        return string.format(ns.Tr("Keep crafting %s: %d left, ~%d points"), recipeName(o.spell), o.overN or 0, math.max(1, (o.need or 0) - (o.got or 0))) .. ns.CreateHint(o)
    end
    return string.format(ns.Tr(QTEXT.craft), recipeName(o.spell), o.need) .. stationNote(o.spell)
        .. (o.feeds and ("  |cffa8977a" .. string.format(ns.Tr("(makes %d; %d go into %s)"), o.makes or 0, o.feeds, ns.UsesText(o.feedFor)) .. "|r") or "")
        .. (o.buyAt and ("  |cffa8977a" .. string.format(ns.Tr("(buy its materials when you reach %d)"), o.buyAt) .. "|r") or "")
        .. ns.CreateHint(o)
end
ns.QuestText = questText
local function questCount(o)
    if o.kind == "craft" then return string.format(ns.Tr("skill %d/%d"), o.got, o.need) .. (o.crafts and ("  " .. ns.Duration(ns.CraftSeconds(o.spell, o.crafts))) or "") end
    if o.kind == "turnin" then return string.format(ns.Tr("skill %d/%d"), o.got, o.need) end
    if o.kind == "space" then return string.format(ns.Tr("%d free / %d needed"), o.got, o.need) end
    if o.kind == "make" and o.spell then return (o.got or 0) .. " / " .. o.need .. "  " .. ns.Duration(ns.CraftSeconds(o.spell, math.max(0, o.need - (o.got or 0)) / math.max(1, ns.RECIPES[o.spell] and ns.RECIPES[o.spell][3] or 1))) end
    if o.kind == "sell" then return (o.surplus or o.keep or o.unused or o.adv) and "" or ("×" .. o.need) end
    if o.need and o.kind ~= "rank" and o.kind ~= "learn" and o.kind ~= "pattern" then return (o.got or 0) .. " / " .. o.need end
    return ""
end
-- "green gear to disenchant": which real items, at what price now, and what their dust is worth (quest and shopping rows)
local function deLeft(id)
    for _, it in ipairs(ns.plan and ns.plan.shopping or {}) do if it.id == id then return ns.LeftToBuy(it, owned(id)) end end
    return 0
end
function ns.DETooltip(id)
    local b = ns.DEBand and ns.DEBand(id)
    if not (b and ns.plan) then return end
    local left = deLeft(id)
    local bp = left > 0 and ns.DEBuyPlan(id, left, ns.plan.ctx.live, ns.plan.ctx.vendorOnly)
    if bp and bp.items[1] then -- what to buy now, from the lots on the auction
        GameTooltip:AddLine(string.format(ns.Tr("Buy now (%d of %d, ~%s):"), bp.got, left, money(bp.cost)), 1, 0.82, 0, true)
        for _, it in ipairs(bp.items) do
            GameTooltip:AddDoubleLine("   " .. it.count .. " × " .. it.row.name .. " (" .. it.row.ilvl .. ")", string.format(ns.Tr("up to %s"), money(it.maxUnit)), 1, 1, 1, 0.8, 0.8, 0.8)
        end
        if bp.got < left then GameTooltip:AddLine(string.format(ns.Tr("The other %d: any green of these levels up to %s. Check prices at the auction to see more lots."), left - bp.got, money(bp.cap)), 0.7, 0.7, 0.7, true) end
    else
        GameTooltip:AddLine(ns.Tr("Any green armour or weapon of these levels will do. The cheapest now:"), 1, 1, 1, true)
        for i, row in ipairs(ns.DERows(b, ns.plan.ctx.live, ns.plan.ctx.vendorOnly)) do
            if i > 8 then break end
            GameTooltip:AddDoubleLine("   " .. row.name .. " (" .. row.ilvl .. ")", money(row.price) .. (row.live and "" or " *"), 1, 1, 1, 0.8, 0.8, 0.8)
        end
    end
    GameTooltip:AddLine(string.format(ns.Tr("Its dust and essences are worth ~%s an item: you use them on the next steps or sell them. * = an estimate until your first scan."), money(ns.plan.ctx.sellWhere(b.oid) or 0)), 0.7, 0.7, 0.7, true)
    GameTooltip:AddLine(string.format(ns.Tr("Don't pay more than ~%s for one."), money(ns.DECap(id, ns.plan.ctx.live, ns.plan.ctx.vendorOnly))), 1, 0.82, 0, true)

end
local NO_TRAINER = "No trainer of your side is known to teach it yet: open any trainer of this profession."
local function questAct(o)
    local npc = o.npc
    if o.kind == "ah" and o.id < 0 then return function() sendToAuctionator() end end -- greens to disenchant: the cheapest, as a list
    if o.adv then -- sell at the auction: Auctionator's Selling tab, else its price here, else where to go (never a post)
        return function()
            if ns.OpenAuctionatorSelling() then return end
            if AuctionHouseFrame and AuctionHouseFrame:IsShown() then searchAH(o.id) end
            print(ns.CHAT .. ns.Tr("Open the AH – Auctionator – Selling, then post them there."))
        end
    end
    if (o.kind == "ah" or o.kind == "sell") and AuctionHouseFrame and AuctionHouseFrame:IsShown() then return function() searchAH(o.id) end end -- buy it, or see what it sells for
    if o.kind == "ah" and o.id > 0 then -- away from the auction: the Shopping tab, this item first, and how to refresh prices
        return function()
            if not o.done and ns.MerchantFill(o.id, (o.need or 1) - (o.got or 0)) then return end -- a merchant here sells it: the rest goes into the Buy box (ProfOpen.lua)
            P.tab, P.offset, P.shopScope, P.shopFocus = "shop", 0, "next", o.id; P.Render()
        end
    end
    if (o.kind == "farm" or o.kind == "collect") and o.best then -- the map: where they stand, a skull over the first one you see
        return function() ns.farmMapSrc, ns.farmMapItem = o.best.src, o.id; pin(o.best.spot[1], o.best.spot[2], o.best.spot[3], o.best.kind ~= "n" and o.best.name or nil, nil, nil, o.best.spot.map) end
    end
    if (o.kind == "learn" or o.kind == "rank" or o.kind == "turnin") then -- at the trainer: select it; else the trainer on the map
        return function()
            if o.spell and P.TrainerSelect(o.spell) then return end
            if npc and npc.x then pin(npc.zone, npc.x, npc.y, npc.name) else print(ns.CHAT .. ns.Tr(NO_TRAINER)) end
        end
    end
    if o.kind == "vendor" then -- at a merchant that sells it: your click buys the ones still missing (ProfOpen.lua); else the vendor on the map
        return function()
            if not o.done and ns.MerchantFill(o.id, (o.need or 1) - (o.got or 0)) then return end
            if npc and npc.x then pin(npc.zone, npc.x, npc.y, npc.name)
            else P.tab, P.offset, P.shopScope, P.shopFocus = "shop", 0, "next", o.id; P.Render() end -- any vendor: Shopping lists it
        end
    end
    if o.kind == "pattern" and have(o.id) > 0 then -- open the bags: the recipe glows there (right-click it to learn)
        return function() if OpenAllBags then pcall(OpenAllBags) end; if ns.BagsRefresh then ns.BagsRefresh() end end
    end
    if o.kind == "pattern" and o.from and o.from.x then return function() pin(o.from.zone, o.from.x, o.from.y, o.from.name) end end -- not bought: the seller on the map
    if o.kind == "pattern" then return function() P.tab, P.offset, P.shopScope, P.shopFocus = "shop", 0, "next", o.id; P.Render() end end -- the auction, or no seller known: Shopping has its price
    if o.kind == "space" or o.kind == "de" or o.kind == "sell" then return function() if OpenAllBags then pcall(OpenAllBags) end; if ns.BagsRefresh then ns.BagsRefresh() end end end
    if (o.kind == "make" or o.kind == "craft") and o.spell and not (ns.RECIPES[o.spell] and ns.RECIPES[o.spell].de) then return function() selectRecipe(o.spell) end end
end
ns.QuestAct = questAct -- the offline test
-- a quest row's text as shown: "here" relabels in place; "(already had)"; <= 60 letters, the tooltip has the rest
function ns.QRowText(d)
    local o = d.o
    local buyN = not o.done and (o.kind == "vendor" or o.kind == "ah") and (o.id or 0) > 0 and ns.MerchantIndexOf(o.id) and (o.need or 1) - (o.got or 0)
    local full = (o.done and "|cff8a8a8a" or o.isNext and "|cffffd100> |r" or "") .. ((o.hereNow and not o.done) and ("|cff7fd17f" .. ns.Tr("Here:") .. "|r ") or "")
        .. questText(o, d.short) .. ((o.done and d.had) and ("  " .. ns.Tr("(already had)")) or "") .. (o.done and "|r" or "")
        .. ((buyN and buyN > 0) and ("  |cff7fff7f" .. string.format(ns.Tr("(click: put %d in the Buy box)"), buyN) .. "|r") or "")
    local shown, cut = ns.Budget(full)
    if cut and o.createN and not o.createAll and not o.done and not shown:find((ns.CreateHint(o):gsub("^%s+", "")), 1, true) then
        shown = ns.Budget(shown .. "  |cffffd100" .. string.format(ns.Tr("Create %d"), o.createN) .. "|r", ns.ROW_CHARS + 10) -- Create All would eat more: never hidden
    end
    return shown
end
local qDone = {} -- objective key -> done at the last fill: a step that just got done pops its tick once
KINDS.qobj = { h = 28, make = function(f)
    f:RegisterForClicks("LeftButtonUp", "RightButtonUp") -- (after row()'s left-only: this one wins)
    f.box = f:CreateTexture(nil, "ARTWORK"); f.box:SetSize(16, 16); f.box:SetPoint("LEFT", 4, 0)
    f.pop = f.box:CreateAnimationGroup() -- a brief pop of the tick (0.25 s); an alpha flash where Scale lacks From/To
    local s = f.pop:CreateAnimation("Scale")
    if not (s.SetScaleFrom and pcall(s.SetScaleFrom, s, 1.7, 1.7) and pcall(s.SetScaleTo, s, 1, 1)) then
        s = f.pop:CreateAnimation("Alpha"); s:SetFromAlpha(0.2); s:SetToAlpha(1)
    end
    s:SetDuration(0.25); if s.SetSmoothing then s:SetSmoothing("OUT") end
    f.icon, f.iconB = iconWithBorder(f, 20); f.iconB:SetPoint("LEFT", 26, 0)
    f.text = fs(f, "GameFontHighlight"); f.text:SetPoint("LEFT", f.iconB, "RIGHT", 7, 0); f.text:SetWidth(W - 236); f.text:SetJustifyH("LEFT")
    f.text:SetWordWrap(true); if f.text.SetMaxLines then pcall(f.text.SetMaxLines, f.text, 2) end -- long lines wrap, never cut
    f.count = fs(f, "GameFontHighlightSmall"); f.count:SetPoint("RIGHT", -8, 0); f.count:SetJustifyH("RIGHT")
    -- skip an optional step
    f.skip = CreateFrame("Button", nil, f); f.skip:SetSize(18, 18); f.skip:SetPoint("RIGHT", -4, 0)
    f.skip.t = f.skip:CreateTexture(nil, "OVERLAY"); f.skip.t:SetTexture(MEDIA .. "close_x"); f.skip.t:SetSize(10, 10); f.skip.t:SetPoint("CENTER"); f.skip.t:SetVertexColor(MUTED[1], MUTED[2], MUTED[3]) -- a texture: no font can lose it
    f.skip:SetScript("OnEnter", function(b)
        b.t:SetVertexColor(1, 0.4, 0.4)
        GameTooltip:SetOwner(b, "ANCHOR_RIGHT"); GameTooltip:AddLine(ns.Tr("Skip this step"), 1, 0.82, 0)
        GameTooltip:AddLine(ns.Tr("It hides; you keep the items. Bring it back with \"Skipped steps\" under the list."), 1, 1, 1, true); GameTooltip:Show()
    end)
    f.skip:SetScript("OnLeave", function(b) b.t:SetVertexColor(MUTED[1], MUTED[2], MUTED[3]); GameTooltip:Hide() end)
end, fill = function(f, d)
    local o = d.o
    local canSkip = ns.Skippable(o) and not o.done
    f.skip:SetShown(canSkip)
    f.skip:SetScript("OnClick", function() ns.SetSkipped(o, true); P.Render(); if ns.TrackerUpdate then ns.TrackerUpdate() end end)
    f.count:ClearAllPoints(); f.count:SetPoint("RIGHT", canSkip and -24 or -8, 0)
    f.box:SetTexture(o.skipped and "Interface\\Buttons\\UI-MinusButton-Up" or o.done and CHECK or "Interface\\Buttons\\UI-CheckBox-Up")
    local key = ns.QuestKey(o)
    if o.done and qDone[key] == false then f.pop:Stop(); f.pop:Play() end
    qDone[key] = o.done and true or false
    local icon = o.id or (o.spell and ns.RECIPES[o.spell] and ns.RECIPES[o.spell][2]) or nil
    if o.kind == "rank" or o.kind == "turnin" then setIcon(f.icon, f.iconB, nil); f.icon:SetTexture(safe(C_Spell.GetSpellTexture, LINE_SPELL[ns.plan.line]) or 134400)
    elseif o.kind == "target" then setIcon(f.icon, f.iconB, nil); f.icon:SetTexture(ns.SLOT_ICONS[o.slot] or 134400)
    else setIcon(f.icon, f.iconB, icon and icon ~= 0 and icon or 134400) end -- negative: a stand-in with its own icon
    f.text:SetText(ns.QRowText(d))
    f.count:SetText(o.done and "" or questCount(o))
    local cw = f.count:GetStringWidth() or 0 -- the text stops before the count
    local rw = f:GetWidth() -- the row itself: narrower than the panel by the scroll bar
    rw = (type(rw) == "number" and rw > 200) and rw or W
    f.text:SetWidth(math.max(140, rw - 53 - (canSkip and 24 or 8) - (cw > 0 and cw + 12 or 0))) -- text starts at 53 (box + icon), count ends 8 (or the skip button) from the edge
    f:SetAlpha(o.done and 0.6 or 1)
    local act = questAct(o)
    -- right-click a material: farm it yourself <-> buy it at the auction (each material on its own)
    local canSwitch = (o.kind == "farm" or o.kind == "ah") and ns.FARM and ns.FARM[o.id] ~= nil
    f:SetScript("OnClick", function(_, button)
        if button == "RightButton" then
            if canSwitch then
                CraftifyCharDB.matMode = CraftifyCharDB.matMode or {}
                CraftifyCharDB.matMode[o.id] = o.kind == "farm" and "buy" or "farm"
                ns.ResetRoutes(ns.state.line); ns.PricesChanged(); ns.recalcWhy = "switched farm/buy"; ns.Recalc() -- others keep their commitments
            elseif canSkip then
                ns.SetSkipped(o, true); P.Render(); if ns.TrackerUpdate then ns.TrackerUpdate() end
            end
        elseif act then act() end
    end)
    tip(f, function()
        GameTooltip:AddLine(questText(o), 1, 0.82, 0, true)
        if o.kind == "craft" and o.crafts then GameTooltip:AddLine(string.format(ns.Tr("About %d crafts (with a margin for bad luck)."), o.crafts), 1, 1, 1, true) end
        if o.useN and next(o.useN) then -- every consumer this stage, with how many it takes
            GameTooltip:AddLine(ns.Tr("Goes into:"), 1, 0.82, 0)
            for sp, n in pairs(o.useN) do GameTooltip:AddLine(recipeName(sp) .. ": " .. n, 1, 1, 1) end
        end
        if o.uses and #o.uses == 1 and o.need and ns.ChainText(o.id, o.uses[1], o.need) then
            GameTooltip:AddLine(ns.Tr("Bought raw: you craft the in-between item yourself because that is cheaper than buying it ready. The big number is the raw material for all of them."), 0.8, 0.8, 0.8, true)
        end
        if o.kind == "mail" then GameTooltip:AddLine(ns.Tr("Already yours: it doesn't need buying."), 1, 1, 1, true) end
        if o.kind == "target" then
            GameTooltip:AddLine(ns.Tr("Put the enchants on this one item again and again: each new enchant replaces the old one. No need to look for people to enchant. A plain white item from an armour or weapon vendor is the cheapest; your own worn item works too, but its enchant gets replaced."), 1, 1, 1, true)
        end
        if o.kind == "ah" and o.id < 0 then ns.DETooltip(o.id) end
        if o.kind == "ah" and o.id > 0 and ns.DEMatSources and ns.plan and ns.plan.line == 333 then -- a material disenchanting can make
            local src = ns.DEMatSources(o.id, ns.plan.ctx.live, ns.plan.ctx.vendorOnly)
            if src[1] then
                local buyAt = ns.plan.ctx.buy(o.id) or 0
                GameTooltip:AddLine(string.format(ns.Tr("Or disenchant for it (buying: %s each):"), money(buyAt)), 1, 0.82, 0, true)
                for i = 1, math.min(5, #src) do
                    local x = src[i]
                    GameTooltip:AddDoubleLine(string.format("   %s (%d) — %d%% ×%s", x.row.name, x.row.ilvl, math.floor(x.chance * 100 + 0.5), ns.DERange(x.avg)),
                        string.format(ns.Tr("%s, ~%s a unit"), money(x.row.price) .. (x.row.live and "" or " *"), money(x.per)),
                        1, 1, 1, x.per < buyAt and 0.4 or 0.8, x.per < buyAt and 1 or 0.8, x.per < buyAt and 0.45 or 0.8)
                end
            end
        end
        if o.kind == "farm" or o.kind == "collect" then
            local list = ns.FarmSources(o.id)
            if list[1] then GameTooltip:AddLine(ns.Tr("Where to farm it, best first:"), 1, 0.82, 0) end
            for k = 1, math.min(5, #list) do
                local s = list[k]
                local zone = s.spot.map and s.spot[1] or (ns.FarmPlace and (ns.FarmPlace(s.src) or {})[1] or s.spot)[1] -- the client's zone
                GameTooltip:AddDoubleLine("   " .. s.name .. (s.elite == 1 and " (elite)" or ""), string.format("%s  %s%d%%", zone, s.lo > 0 and (s.lo .. "-" .. s.hi .. "  ") or "", math.floor(s.chance + 0.5)), 1, 1, 1, 0.8, 0.8, 0.8)
            end
            if o.best and (o.left or 0) > 0 then
                GameTooltip:AddLine(string.format(ns.Tr("About %d kills (or gathers) for the %d still missing."), math.ceil(o.left * 100 / math.max(1, o.best.chance)), o.left), 1, 1, 1, true)
            end
            if o.ahPrice and (o.left or 0) > 0 then
                GameTooltip:AddLine(string.format(ns.Tr("Short of it? Buy the rest at the auction: %d for ~%s."), o.left, money(o.ahPrice * o.left)), 0.6, 0.85, 1, true)
            end
        end
        if canSwitch then GameTooltip:AddLine(ns.Tr(o.kind == "farm" and "Right-click: buy it at the auction instead." or "Right-click: farm it yourself instead."), 0.6, 0.85, 1, true)
        elseif canSkip then GameTooltip:AddLine(ns.Tr("Right-click or ×: skip this step."), 0.6, 0.85, 1, true) end
        if o.kind == "turnin" and o.level then GameTooltip:AddLine(string.format(ns.Tr("Blocked: the %s rank needs level %d. Crafting past %d gives no skill until then."), ns.Tr(ns.RANK_NAME[o.cap] or "next"), o.level, o.need), 1, 0.4, 0.4, true)
        elseif o.kind == "turnin" and not o.ready then GameTooltip:AddLine(string.format(ns.Tr("Reach %d first, then go to the trainer."), o.need), 1, 1, 1, true) end
        if o.adv then ns.SellAdviceTip(o.adv)
        elseif act then GameTooltip:AddLine(ns.Tr(o.kind == "ah" and o.id < 0 and "Click: send the cheapest to Auctionator's shopping list." or o.kind == "ah" and ((AuctionHouseFrame and AuctionHouseFrame:IsShown()) and "Click: search it at the auction." or "Click: see it in Shopping, with how to refresh its price.") or (o.kind == "make" or o.kind == "craft") and "Click: open it in your profession window." or o.kind == "pattern" and (have(o.id) > 0 and "Click: open your bags; the recipe glows there. Right-click it to learn." or not (o.from and o.from.x) and "Click: see it in Shopping, with how to refresh its price." or "Click: map pin and a skull over them.")
            or (o.kind == "space" or o.kind == "de" or o.kind == "sell") and "Click: open your bags."
            or (o.npc and o.npc.x) and "Click: map pin and a skull over them."
            or (o.kind == "learn" or o.kind == "rank" or o.kind == "turnin") and NO_TRAINER
            or o.kind == "vendor" and "Any trade supplies vendor sells it. Click: see it in Shopping."
            or "Click: map pin and a skull over them."), 0.5, 1, 0.5, true) end
    end)
    profCover(f, (o.kind == "craft" or o.kind == "make") and o.spell or nil) -- a shut profession: the click opens it (ProfOpen.lua)
end }

-- a Profit idea: icon, name with badges, what it pays and where to sell; a click opens the recipe (or, at the
-- auction, searches the item so you see today's price); right-click sends the materials to Auctionator
KINDS.profit = { h = 48, make = function(f) -- two lines under the name: the details ran past the edge in every language (fit check)
    f:RegisterForClicks("LeftButtonUp", "RightButtonUp") -- (after row()'s left-only: this one wins)
    f.icon, f.iconB = iconWithBorder(f, 24); f.iconB:SetPoint("LEFT", 6, 0)
    f.name = fs(f, "GameFontHighlight"); f.name:SetPoint("TOPLEFT", f.iconB, "TOPRIGHT", 8, 2); f.name:SetWidth(W - 190)
    f.sub = fs(f, "GameFontHighlightSmall", MUTED[1], MUTED[2], MUTED[3]); f.sub:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -2); f.sub:SetWidth(W - 110)
    f.sub:SetJustifyH("LEFT"); f.sub:SetWordWrap(true); if f.sub.SetMaxLines then pcall(f.sub.SetMaxLines, f.sub, 2) end
    f.cost = fs(f, "GameFontHighlight"); f.cost:SetPoint("TOPRIGHT", -8, -4); f.cost:SetJustifyH("RIGHT")
end, fill = function(f, d)
    local p = d.p
    setIcon(f.icon, f.iconB, p.id)
    local badge = { safe = "|cff7fd17f" .. ns.Tr("safe") .. "|r", normal = "", risky = "|cffff8c4d" .. ns.Tr("risky") .. "|r" }
    f.name:SetText(hex(quality(p.id)) .. recipeName(p.spell) .. "|r" .. (p.levels and ("  |cff9fd0ff" .. ns.Tr("also levels you") .. "|r") or "")
        .. (badge[p.risk] ~= "" and ("  " .. badge[p.risk]) or ""))
    local where = p.mode == "vendor" and ns.Tr("to a vendor") or ns.Tr("at the auction")
    -- the auction only takes so many a day: income per day at your share of the demand; a vendor takes all: per hour
    local bits = { string.format(ns.Tr("make %d"), p.make), where, p.daily and (p.mine and string.format(ns.Tr("~%s a day (your sales: ~%d a day)"), money(p.daily), p.perDay)
        or string.format(ns.Tr("~%s a day (your ~%d of ~%d sold a day)"), money(p.daily), p.perDay or 1, p.sells))
        or string.format(ns.Tr("~%s an hour"), money(p.perHour)) }
    if p.payback then bits[#bits + 1] = string.format(ns.Tr("learn %s, pays back after %d crafts"), money(p.learn), p.payback)
    elseif p.owned then bits[#bits + 1] = ns.Tr("the pattern is in your bags") end
    if p.stale then bits[#bits + 1] = "|cffff8c4d" .. ns.Tr("old price: check it") .. "|r" end
    f.sub:SetText(table.concat(bits, "  ·  "))
    f.cost:SetText("+" .. money(p.each))
    f:SetAlpha(p.stale and 0.6 or 1)
    f:SetScript("OnClick", function(_, button)
        if button == "RightButton" then ns.TaskMenu(f, p) -- add it to your tasks, or its materials to Auctionator (Profit.lua)
        elseif AuctionHouseFrame and AuctionHouseFrame:IsShown() then searchAH(p.id)
        else selectRecipe(p.spell) end
    end)
    tip(f, function()
        GameTooltip:AddLine(recipeName(p.spell), 1, 0.82, 0)
        GameTooltip:AddDoubleLine(ns.Tr("Materials a craft"), money(p.cost), 1, 1, 1, 1, 1, 1)
        GameTooltip:AddDoubleLine(ns.Tr("Profit a craft"), money(p.each), 1, 1, 1, 0.5, 1, 0.5)
        if p.mode == "ah" then
            GameTooltip:AddLine(ns.Tr("Auction: the lowest listing minus an undercut, after the 5% cut and the deposit you lose on unsold postings. Sell a few a day, not all at once."), 0.8, 0.8, 0.8, true)
            GameTooltip:AddLine(string.format(ns.Tr("Price from: %s"), ns.Tr((p.src == nil or p.src == "snapshot") and "estimate" or p.src)), 0.8, 0.8, 0.8)
        else
            GameTooltip:AddLine(ns.Tr("Vendor: a fixed price, a sure sale. Check the material prices right before you buy."), 0.8, 0.8, 0.8, true)
        end
        if p.matsOld then GameTooltip:AddLine(ns.Tr("Some material prices are estimates (no scan yet): check them at the auction first."), 1, 0.55, 0.3, true) end
        local st = ns.SellThrough and ns.SellThrough(p.id) -- how fast your own listings sold (Ledger.lua)
        if st and st.posted > 0 then GameTooltip:AddLine(ns.SellThroughText(st), 0.6, 0.85, 1, true) end
        GameTooltip:AddLine(ns.Tr("Click: open the recipe (at the auction: see the item's price). Right-click: add it to your tasks, or its materials to Auctionator."), 0.5, 1, 0.5, true)
    end)
    profCover(f, not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) and p.spell or nil)
end }

KINDS.toggle = { h = 26, make = function(f)
    f.a = CreateFrame("Button", nil, f, "UIPanelButtonTemplate"); f.a:SetSize(130, 20); f.a:SetPoint("LEFT", 2, 0)
    f.b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate"); f.b:SetSize(130, 20); f.b:SetPoint("LEFT", f.a, "RIGHT", 4, 0)
    f.c = CreateFrame("Button", nil, f, "UIPanelButtonTemplate"); f.c:SetSize(130, 20); f.c:SetPoint("LEFT", f.b, "RIGHT", 4, 0)
end, fill = function(f, d)
    for i, k in ipairs({ "a", "b", "c" }) do
        local o = d.options[i]
        if o then
            f[k]:SetText((o.key == d.value and "|cffffd100" or "|cffaaaaaa") .. o.label .. "|r")
            if o.key == d.value then f[k]:LockHighlight() else f[k]:UnlockHighlight() end
            f[k]:SetScript("OnClick", function() d.set(o.key) end); f[k]:Show()
            if o.tip then tip(f[k], function() GameTooltip:AddLine(o.label); GameTooltip:AddLine(o.tip, 1, 1, 1, true) end)
            else f[k]:SetScript("OnEnter", nil); f[k]:SetScript("OnLeave", nil) end
        else f[k]:Hide() end
    end
    local a = d.action -- the Purchases tab: To Auctionator, always in sight
    if a and not d.options[3] then
        f.c:ClearAllPoints(); f.c:SetPoint("RIGHT", -2, 0); f.c:SetText("|cffffd100" .. a.label .. "|r"); f.c:UnlockHighlight()
        f.c:SetScript("OnClick", a.onClick); f.c:Show()
        tip(f.c, function() GameTooltip:AddLine(a.label); GameTooltip:AddLine(a.tip, 1, 1, 1, true) end)
    else f.c:ClearAllPoints(); f.c:SetPoint("LEFT", f.b, "RIGHT", 4, 0) end -- (rows are reused: a third option goes back beside the second)
    f:SetScript("OnClick", nil); f:SetScript("OnEnter", nil)
end }

-- how many an order makes: - n + (Shift: 10 at a time)
KINDS.qty = { h = 24, make = function(f)
    f.text = fs(f, "GameFontHighlightSmall"); f.text:SetPoint("LEFT", 36, 0)
    f.minus = CreateFrame("Button", nil, f, "UIPanelButtonTemplate"); f.minus:SetSize(24, 18)
    f.plus = CreateFrame("Button", nil, f, "UIPanelButtonTemplate"); f.plus:SetSize(24, 18)
    f.num = fs(f, "GameFontNormal"); f.num:SetWidth(40); f.num:SetJustifyH("CENTER")
    f.plus:SetPoint("RIGHT", -2, 0); f.num:SetPoint("RIGHT", f.plus, "LEFT", -2, 0); f.minus:SetPoint("RIGHT", f.num, "LEFT", -2, 0)
    f.minus:SetText("-"); f.plus:SetText("+")
end, fill = function(f, d)
    f.text:SetText(ns.Tr("How many to make (Shift: 10 at a time)"))
    f.num:SetText(tostring(d.n))
    local function step(k) return function() d.set(d.n + k * (IsShiftKeyDown and IsShiftKeyDown() and 10 or 1)) end end
    f.minus:SetScript("OnClick", step(-1)); f.plus:SetScript("OnClick", step(1))
    f:SetScript("OnClick", nil)
end }

KINDS.shop = { h = 34, make = function(f)
    f.icon, f.iconB = iconWithBorder(f, 24); f.iconB:SetPoint("LEFT", 6, 0)
    f.name = fs(f, "GameFontHighlight"); f.name:SetPoint("TOPLEFT", f.iconB, "TOPRIGHT", 8, 2); f.name:SetWidth(W - 160)
    f.sub = fs(f, "GameFontHighlightSmall", MUTED[1], MUTED[2], MUTED[3]); f.sub:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -2); f.sub:SetWidth(W - 160)
    f.cost = fs(f, "GameFontHighlightSmall"); f.cost:SetPoint("RIGHT", -6, 0); f.cost:SetJustifyH("RIGHT")
    f.check = f:CreateTexture(nil, "OVERLAY"); f.check:SetTexture(CHECK); f.check:SetSize(14, 14); f.check:SetPoint("RIGHT", f.cost, "LEFT", -4, 0)
end, fill = function(f, d)
    setIcon(f.icon, f.iconB, d.id)
    local got = owned(d.id)
    local left = ns.LeftToBuy(d, got) -- buy up to count, top up only below the average need
    f.name:SetText((d.focus and "|cffffd100> |r" or "") .. hex(quality(d.id)) .. itemName(d.id) .. "|r  |cffa8977a×" .. d.count .. "|r") -- > the one you clicked in the quest
    local alts = left > 0 and ns.AltsHave(d.id) or {}
    local inBags, inMail = have(d.id), ns.InMail(d.id)
    -- the sum shown: need ×N = in bags + in the mail + to buy
    local now = d.stage and math.max(0, d.stage - got) -- whole route: what this stage still needs vs later stages
    f.sub:SetText(d.sub(got, now and 0 or left) -- the split below says what to buy
        .. (now and left > 0 and ((d.stage == 0 and "" or ("  · " .. (now == 0 and ns.Tr("stage: done") or string.format(ns.Tr("stage: %d"), now))))
            .. (left > now and ("  · " .. string.format(ns.Tr("later: %d"), left - now)) or "")) or "")
        .. (left > 0 and inBags > 0 and ("  · " .. ns.Tr("in bags") .. " " .. inBags) or "")
        .. (inMail > 0 and ("  |cff9fd0ff· " .. ns.Tr("in the mail") .. " " .. inMail .. "|r") or "")
        .. (alts[1] and ("  |cff7fd17f· " .. alts[1][1] .. " " .. alts[1][2] .. (alts[2] and " +" or "") .. "|r") or ""))
    f.cost:SetText(left > 0 and d.price > 0 and money(d.price * left) or "")
    f.check:SetShown(left == 0)
    f:SetAlpha(left == 0 and 0.55 or 1)
    if d.id < 0 then f:SetScript("OnClick", function() sendToAuctionator() end) -- greens to disenchant: the cheapest, as a list
    else f:SetScript("OnClick", (AuctionHouseFrame and AuctionHouseFrame:IsShown()) and function() searchAH(d.id) end or nil) end
    tip(f, function()
        if d.id < 0 then
            GameTooltip:AddLine(itemName(d.id), 0.12, 1, 0); ns.DETooltip(d.id)
            GameTooltip:AddLine(ns.Tr("Click: send the cheapest to Auctionator's shopping list."), 0.5, 1, 0.5, true)
            return
        end
        ownTip = true; pcall(GameTooltip.SetItemByID, GameTooltip, d.id); ownTip = false
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(string.format("Craftify: need %d, in your bags and bank %d", d.count, inBags), 1, 0.82, 0)
        if inMail > 0 then GameTooltip:AddLine(string.format(ns.Tr("In your mailbox: %d (counted: take it from the mail)"), inMail), 0.62, 0.82, 1, true) end
        for _, a in ipairs(alts) do GameTooltip:AddDoubleLine(a[1] .. ": mail it over", a[2], 0.5, 1, 0.5, 1, 1, 1) end
        if d.source then GameTooltip:AddLine(d.source, 1, 1, 1, true) end
        if AuctionHouseFrame and AuctionHouseFrame:IsShown() and d.ah then GameTooltip:AddLine("Click: search it at the auction.", 0.5, 1, 0.5) end
    end)
end }

KINDS.vendor = { h = 24, make = function(f)
    f.text = fs(f, "GameFontNormal"); f.text:SetPoint("LEFT", 4, 0); f.text:SetWidth(W - 110)
    f.map = CreateFrame("Button", nil, f, "UIPanelButtonTemplate"); f.map:SetSize(60, 18); f.map:SetPoint("RIGHT", -2, 0); f.map:SetText("Map")
end, fill = function(f, d)
    local g = d.group
    f.text:SetText(g.name .. "  |cffa8977a" .. ns.ZoneName(g.zone) .. (g.x and string.format(" (%.0f, %.0f)", g.x, g.y) or "") .. "|r")
    f.map:SetShown(g.x ~= nil); f.map:SetScript("OnClick", function() pin(g.zone, g.x, g.y, g.npc ~= 0 and g.name or nil) end)
    f:SetScript("OnClick", nil)
    tip(f, function()
        GameTooltip:AddLine(g.name)
        if g.full then GameTooltip:AddLine("Recipes from: " .. g.full, 1, 1, 1, true)
        elseif g.npc == 0 then GameTooltip:AddLine("Trade Supplies and profession supplies vendors in every capital sell these.", 1, 1, 1, true)
        else GameTooltip:AddLine(ns.ZoneName(g.zone) .. (g.x and string.format(" at %.1f, %.1f", g.x, g.y) or ""), 1, 1, 1) end
    end)
end }

KINDS.cost = { h = 26, make = function(f)
    f.range = fs(f, "GameFontHighlight"); f.range:SetPoint("LEFT", 6, 0); f.range:SetWidth(96)
    f.dia = f:CreateTexture(nil, "OVERLAY"); f.dia:SetSize(6, 6); f.dia:SetColorTexture(LEGACY[1], LEGACY[2], LEGACY[3], 1); f.dia:SetRotation(math.rad(45))
    f.cash = fs(f, "GameFontHighlightSmall"); f.cash:SetPoint("RIGHT", -150, 0); f.cash:SetJustifyH("RIGHT")
    f.net = fs(f, "GameFontHighlightSmall"); f.net:SetPoint("RIGHT", -56, 0); f.net:SetJustifyH("RIGHT")
    f.crafts = fs(f, "GameFontHighlightSmall", MUTED[1], MUTED[2], MUTED[3]); f.crafts:SetPoint("RIGHT", -6, 0); f.crafts:SetJustifyH("RIGHT")
end, fill = function(f, d)
    f.range:SetText(d.label)
    f.dia:SetShown(d.legacy); f.dia:ClearAllPoints(); f.dia:SetPoint("LEFT", f.range, "LEFT", f.range:GetStringWidth() + 6, 0)
    f.cash:SetText(d.header and "|cffa8977aGold needed|r" or money(d.cash))
    f.net:SetText(d.header and "|cffa8977aNet|r" or money(d.net))
    f.crafts:SetText(d.header and "Crafts" or d.crafts)
    if d.me then f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8" }); f:SetBackdropColor(0.35, 0.26, 0.1, 0.45) else f:SetBackdrop(nil) end
    f:SetScript("OnClick", d.onClick)
    if d.header then -- what each column means
        tip(f, function()
            GameTooltip:AddDoubleLine("Gold needed", "", 1, 0.82, 0); GameTooltip:AddLine("Gold you need up front: materials and recipes, at today's prices.", 1, 1, 1, true)
            GameTooltip:AddDoubleLine("Net", "", 1, 0.82, 0); GameTooltip:AddLine("What leveling really costs you: gold needed minus what comes back from selling the crafts.", 1, 1, 1, true)
            GameTooltip:AddDoubleLine("Crafts", "", 1, 0.82, 0); GameTooltip:AddLine("How many times you press Create.", 1, 1, 1, true)
        end)
    elseif d.legacy or d.tipText then tip(f, function() GameTooltip:AddLine(d.label); if d.legacy then GameTooltip:AddLine("Ends at a Legacy point (1 per crafting profession at 150, 225 and 300, account-wide).", LEGACY[1], LEGACY[2], LEGACY[3], true) end; if d.tipText then GameTooltip:AddLine(d.tipText, 1, 1, 1, true) end end)
    else f:SetScript("OnEnter", nil) end
end }

KINDS.prof = { h = 36, make = function(f)
    f.icon = f:CreateTexture(nil, "ARTWORK"); f.icon:SetSize(26, 26); f.icon:SetPoint("LEFT", 6, 0)
    f.name = fs(f, "GameFontNormal"); f.name:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 8, 0); f.name:SetWidth(200)
    f.sub = fs(f, "GameFontHighlightSmall", MUTED[1], MUTED[2], MUTED[3]); f.sub:SetPoint("BOTTOMLEFT", f.icon, "BOTTOMRIGHT", 8, 0); f.sub:SetWidth(200)
    f.a = fs(f, "GameFontHighlightSmall"); f.a:SetPoint("RIGHT", -170, 0); f.a:SetJustifyH("RIGHT"); f.a:SetWidth(150)
    f.b = fs(f, "GameFontHighlightSmall"); f.b:SetPoint("RIGHT", -8, 0); f.b:SetJustifyH("RIGHT"); f.b:SetWidth(150)
end, fill = function(f, d)
    f.icon:SetTexture(safe(C_Spell.GetSpellTexture, LINE_SPELL[d.line]) or 134400)
    f.name:SetText(ns.LINE_NAMES[d.line]); f.sub:SetText(d.sub); f.a:SetText(d.a or ""); f.b:SetText(d.b or "")
    if d.me then f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8" }); f:SetBackdropColor(0.35, 0.26, 0.1, 0.35) else f:SetBackdrop(nil) end
    f:SetScript("OnClick", function() P.overview = false; P.picked = true; P.offset = 0; P.tab = "route"; ns.Select(d.line); P.Render() end)
    tip(f, function()
        GameTooltip:AddLine(ns.LINE_NAMES[d.line])
        if d.tipText then GameTooltip:AddLine(d.tipText, 1, 1, 1, true) end
        GameTooltip:AddLine("Click: plan this profession.", 0.5, 1, 0.5)
    end)
end }


KINDS.rare = { h = 46, make = function(f)
    f.icon, f.iconB = iconWithBorder(f, 24); f.iconB:SetPoint("TOPLEFT", 6, -6)
    f.name = fs(f, "GameFontHighlight"); f.name:SetPoint("TOPLEFT", f.iconB, "TOPRIGHT", 8, 1); f.name:SetWidth(W - 150)
    f.how = fs(f, "GameFontHighlightSmall", MUTED[1], MUTED[2], MUTED[3]); f.how:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -3); f.how:SetWidth(W - 70)
    f.how:SetWordWrap(true); f.how:SetMaxLines(2)
    f.right = fs(f, "GameFontHighlightSmall"); f.right:SetPoint("TOPRIGHT", -6, -7); f.right:SetJustifyH("RIGHT")
    f.check = f:CreateTexture(nil, "OVERLAY"); f.check:SetTexture(CHECK); f.check:SetSize(14, 14); f.check:SetPoint("RIGHT", f.right, "LEFT", -4, 0)
end, fill = function(f, d)
    local e = d.entry
    local id = e.item or recipeItem(e.spell)
    setIcon(f.icon, f.iconB, id > 0 and id or recipeItem(e.spell))
    local spec = ns.Specialization(e.spell)
    if spec and ns.plan and ns.plan.ctx.spec and ns.plan.ctx.spec[spec] then spec = nil end
    f.name:SetText(hex(quality(recipeItem(e.spell))) .. recipeName(e.spell) .. "|r  |cffa8977askill " .. e.skill .. "|r" .. (spec and ("  |cffff8c4d" .. spec .. " only|r") or ""))
    f.how:SetText(d.how)
    f.right:SetText(e.profit and e.profit > 0 and ("+" .. money(e.profit) .. "|cffa8977a/craft|r") or "")
    f.check:SetShown(e.known and true or false)
    local dn, door, who = ns.DropDoor(not e.world and e.drops)
    f:SetScript("OnClick", door and function() pin(door[1], door[2], door[3], dn, nil, who) end or nil) -- the dungeon's entrance, its mobs on hover
    tip(f, function()
        if e.item then GameTooltip:SetItemByID(e.item) else GameTooltip:AddLine(recipeName(e.spell)) end
        if door then GameTooltip:AddLine(string.format(ns.Tr("Click: map pin at the entrance of %s."), dn), 0.5, 1, 0.5, true) end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Where to get it", 1, 0.82, 0)
        local favor = false
        for _, l in ipairs(d.lines) do GameTooltip:AddLine(l, 1, 1, 1, true); favor = favor or l:find("Merchant's Favor", 1, true) ~= nil end
        if favor then GameTooltip:AddLine("Merchant's Favor: a currency your supply faction pays for filled Waylaid Crates.", 0.8, 0.8, 0.8, true) end
        if e.profit and e.profit > 0 then GameTooltip:AddLine("Crafting one and selling it at the auction makes about " .. money(e.profit) .. " (an estimate or your check).", 0.6, 1, 0.6, true) end    end)
end }

KINDS.faction = { h = 40, make = function(f)
    cardArt(f, 0.6, 0.48, 0.25)
    f.toggleIcon = f:CreateTexture(nil, "ARTWORK"); f.toggleIcon:SetSize(14, 14); f.toggleIcon:SetPoint("TOPLEFT", 8, -6)
    f.name = fs(f, "GameFontNormal"); f.name:SetPoint("TOPLEFT", 26, -7); f.name:SetWidth(W - 146)
    f.count = fs(f, "GameFontHighlightSmall", MUTED[1], MUTED[2], MUTED[3]); f.count:SetPoint("TOPRIGHT", -10, -8); f.count:SetJustifyH("RIGHT")
    f.bar = CreateFrame("StatusBar", nil, f); f.bar:SetPoint("TOPLEFT", 26, -24); f.bar:SetSize(W - 196, 8)
    f.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    local bg = f.bar:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(0, 0, 0, 0.6)
    f.st = fs(f, "GameFontHighlightSmall"); f.st:SetPoint("LEFT", f.bar, "RIGHT", 8, 0); f.st:SetPoint("RIGHT", -10, 0); f.st:SetJustifyH("RIGHT") -- never past the card
end, fill = function(f, d)
    f.toggleIcon:SetTexture(d.open and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")
    f.name:SetText(d.name)
    f.count:SetText(d.count .. " recipe" .. (d.count > 1 and "s" or ""))
    local c = FACTION_BAR_COLORS and d.st and FACTION_BAR_COLORS[d.st]
    f.bar:SetMinMaxValues(0, d.max or 1); f.bar:SetValue(d.cur or 0)
    if c then f.bar:SetStatusBarColor(c.r, c.g, c.b) else f.bar:SetStatusBarColor(0.3, 0.6, 1) end
    f.st:SetText(d.st and (ns.STANDING_ALL[d.st] or "?") or "Not met yet")
    f:SetScript("OnClick", d.toggle)
    tip(f, function()
        GameTooltip:AddLine(d.name)
        if d.st then GameTooltip:AddLine(string.format("You: %s %d / %d", ns.STANDING_ALL[d.st] or "?", d.cur or 0, d.max or 0), 1, 1, 1) end
        for _, l in ipairs(d.info.how or {}) do GameTooltip:AddLine("• " .. l, 1, 1, 1, true) end
        if d.info.fast then GameTooltip:AddLine("Fastest: " .. d.info.fast, 0.6, 1, 0.6, true) end
        GameTooltip:AddLine("Click: show or hide its recipes.", 0.5, 1, 0.5)
    end)
end }

-- Craftsman's Writs (Forever): get the writ (it drops, or buy it at the auction), craft or buy the item it asks for, bring
-- both to the customer named on the writ; each order only once. Customers and places: learned in game (Collect.lua).
-- an order you hold (its writ is in your bags): what's left to finish it today, with one button per way to do it
KINDS.writtodo = { h = 58, make = function(f)
    cardArt(f, 0.5, 0.86, 0.5)
    f.icon, f.iconB = iconWithBorder(f, 30); f.iconB:SetPoint("TOPLEFT", 10, -10)
    f.name = fs(f, "GameFontNormal"); f.name:SetPoint("TOPLEFT", f.iconB, "TOPRIGHT", 8, 0); f.name:SetWidth(W - 272)
    f.step = fs(f, "GameFontHighlightSmall"); f.step:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -4); f.step:SetWidth(W - 272)
    f.where = fs(f, "GameFontHighlightSmall", MUTED[1], MUTED[2], MUTED[3]); f.where:SetPoint("TOPLEFT", f.step, "BOTTOMLEFT", 0, -3); f.where:SetWidth(W - 272)
    f.find = CreateFrame("Button", nil, f, "UIPanelButtonTemplate"); f.find:SetSize(62, 20); f.find:SetText("Find")
    f.craft = CreateFrame("Button", nil, f, "UIPanelButtonTemplate"); f.craft:SetSize(80, 20); f.craft:SetText("Craft") -- "Undo order" fits
    f.map = CreateFrame("Button", nil, f, "UIPanelButtonTemplate"); f.map:SetSize(62, 20); f.map:SetText("Map")
    f.map:SetPoint("TOPRIGHT", -10, -10); f.craft:SetPoint("RIGHT", f.map, "LEFT", -4, 0); f.find:SetPoint("RIGHT", f.craft, "LEFT", -4, 0)
    f.craft.clickThrough = true -- under the secure cover the cast comes first, then this click orders the writ (ProfOpen.lua)
    f.craft:SetScript("OnEnter", function(s) if rawget(s, "profO") and ns.ProfHover then ns.Try("prof hover", ns.ProfHover, s, s.profO) end end)
end, fill = function(f, d)
    local row = d.row
    local item, need = row.item, row.n
    local got = item > 0 and ns.HaveUnbound(item) or 0
    setIcon(f.icon, f.iconB, item > 0 and item or row.id)
    f.name:SetText((item > 0 and itemName(item) or itemName(row.id)) .. (need > 1 and (" ×" .. need) or "") .. "  |cffa8977a" .. (row.rep and ("+" .. row.rep .. " rep") or row.repEst and ("~+" .. row.repEst .. " rep") or "rep ?") .. "|r")
    local spell = (row.state == "craft" or row.state == "learn") and row.spell
    local r = spell and ns.RECIPES[spell]
    local matsTxt = ""
    if r and got < need then
        local n, g = 0, 0
        for i = 1, #r[10], 2 do n = n + r[10][i + 1] * (need - got); g = g + math.min(have(r[10][i]), r[10][i + 1] * (need - got)) end
        matsTxt = string.format("  ·  materials in bags %d/%d", g, n)
    end
    if got >= need then f.step:SetText("|cff7fd17fItem ready.|r Bring the writ and the item to the customer.")
    elseif row.costSrc == "craft" then f.step:SetText("Craft it (cheapest, ~" .. money(row.cost * (need - got)) .. ")" .. matsTxt)
    else f.step:SetText("Buy it at the auction (~" .. money((row.cost or 0) * (need - got)) .. ")" .. (r and matsTxt or "")) end
    -- where the writ itself is (this list = writs you hold): bags, or the bank to take it from
    local inBags = ns.InBags(row.id) > 0
    f.where:SetText(ns.Tr(inBags and "Writ in your bags" or "Writ in your bank: take it out") .. "  ·  "
        .. ns.Tr(row.place and ("Customer: " .. row.place[1] .. ", " .. (row.place[2] and ns.ZoneName(row.place[2]) or "?")) or "Customer: named on the writ."))
    local atAH = AuctionHouseFrame and AuctionHouseFrame:IsShown()
    f.find:SetShown(got < need and atAH and item > 0); f.find:SetScript("OnClick", function() searchAH(item) end)
    -- Craft also orders it, so its materials go to Purchases (Orders) and it joins the writ quests on top of this tab
    f.craft:SetShown(got < need and spell ~= nil); f.craft:SetText(row.order and "Undo order" or "Craft")
    f.craft:SetScript("OnClick", function() if not row.order then selectRecipe(spell) end; ns.ToggleOrder(row.id) end)
    f.craft.profO = not row.order and row.state == "craft" and spell and { kind = "craft", spell = spell } or nil
    f.map:SetShown(row.place ~= nil and row.place[3] ~= nil); f.map:SetScript("OnClick", function() pin(row.place[2], row.place[3], row.place[4], row.place[1]) end)
    f:SetScript("OnClick", nil)
    tip(f, function()
        GameTooltip:AddLine(row.w.name or itemName(row.id))
        GameTooltip:AddLine(ns.Tr(ns.InBags(row.id) > 0 and "You have the writ in your bags. To finish:" or "Your writ is in the bank: take it out first. Then:"), 1, 0.82, 0)
        GameTooltip:AddLine((got >= need and "|cff7fd17f1. Item: done.|r" or ("1. Item: " .. got .. "/" .. need .. (spell and " (craft it or buy it)" or " (buy it)"))), 1, 1, 1, true)
        GameTooltip:AddLine("2. Bring the writ and the item to the customer" .. (row.place and (": " .. row.place[1] .. ", " .. (row.place[2] and ns.ZoneName(row.place[2]) or "?")) or "") .. ".", 1, 1, 1, true)
        if row.order then GameTooltip:AddLine("Ordered: its materials are in Purchases, under Orders (apart from the route).", 0.5, 1, 0.5, true) end
        GameTooltip:AddLine("Find searches the auction (you press Buy yourself), Craft opens the recipe and puts its materials in Purchases, Map pins the customer.", 0.8, 0.8, 0.8, true)
    end)
end }

-- two icons per order: the writ and the item it asks for, each with its own price tooltip and click
local function iconButton(parent)
    local b = _G.CreateFrame("Button", nil, parent); b:SetSize(28, 28)
    b.icon, b.iconB = iconWithBorder(b, 26); b.iconB:SetPoint("CENTER")
    local hl = b:CreateTexture(nil, "HIGHLIGHT"); hl:SetColorTexture(1, 1, 1, 0.18); hl:SetAllPoints(b.icon)
    return b
end
-- a Waylaid Crate: its icon and the icon of today's cheapest fill (each searches the auction), then name and prices
KINDS.crate = { h = 46, make = function(f)
    cardArt(f, 0.3, 0.9, 0.85)
    f.crateB = iconButton(f); f.crateB:SetPoint("LEFT", 8, 0)
    f.fillB = iconButton(f); f.fillB:SetPoint("LEFT", f.crateB, "RIGHT", 3, 0)
    f.text = fs(f, "GameFontHighlightSmall"); f.text:SetPoint("TOPLEFT", f.fillB, "TOPRIGHT", 8, 6); f.text:SetPoint("BOTTOMRIGHT", -10, 6)
    f.text:SetWordWrap(true); f.text:SetJustifyV("TOP")
end, fill = function(f, d)
    f.text:SetText(d.text); f:SetScript("OnClick", d.onClick); f:SetScript("OnEnter", nil); tip(f, d.tip)
    setIcon(f.crateB.icon, f.crateB.iconB, d.id)
    f.crateB:SetScript("OnClick", function() ns.SearchAuction(d.name) end)
    tip(f.crateB, function()
        pcall(GameTooltip.SetItemByID, GameTooltip, d.id)
        GameTooltip:AddLine(ns.Tr((AuctionHouseFrame and AuctionHouseFrame:IsShown()) and "Click: search it at the auction." or "At the auction: click to search the crate."), 0.5, 1, 0.5, true)
    end)
    local b = d.fill -- the cheapest bundle today (nil until its prices are known)
    f.fillB:SetShown(b ~= nil)
    if b then
        setIcon(f.fillB.icon, f.fillB.iconB, b.id)
        f.fillB:SetScript("OnClick", function() ns.SearchAuction(itemName(b.id)) end)
        tip(f.fillB, function()
            pcall(GameTooltip.SetItemByID, GameTooltip, b.id)
            GameTooltip:AddDoubleLine(string.format(ns.Tr("Cheapest fill today: %d"), b.n), "~" .. money(b.cost), 1, 0.82, 0, 1, 1, 1)
            GameTooltip:AddLine(ns.Tr((AuctionHouseFrame and AuctionHouseFrame:IsShown()) and "Click: search it at the auction." or "At the auction: click to search the item."), 0.5, 1, 0.5, true)
        end)
    end
end }
-- name, state and prices on one line ran into the rep column. Now three lines (name / state /
-- prices) that end before a fixed right column (rep over the total), each cut with "..." rather than overlapping
local WRIT_RIGHT = 78
KINDS.writ = { h = 48, make = function(f)
    f.writB = iconButton(f); f.writB:SetPoint("LEFT", 4, 0)
    f.itemB = iconButton(f); f.itemB:SetPoint("LEFT", f.writB, "RIGHT", 3, 0)
    f.icon, f.iconB = f.itemB.icon, f.itemB.iconB
    f.mine = CreateFrame("Button", nil, f, "UIPanelButtonTemplate"); f.mine:SetSize(92, 18); f.mine:SetPoint("RIGHT", -4, 0)
    f.learn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate"); f.learn:SetSize(92, 18); f.learn:SetPoint("RIGHT", -4, -10); f.learn:SetText("Where to learn")
    f.rep = fs(f, "GameFontNormalSmall"); f.rep:SetPoint("TOPRIGHT", f, "TOPRIGHT", -102, -7); f.rep:SetJustifyH("RIGHT"); f.rep:SetWidth(WRIT_RIGHT); f.rep:SetWordWrap(false)
    f.per = fs(f, "GameFontHighlightSmall"); f.per:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -102, 7); f.per:SetJustifyH("RIGHT"); f.per:SetWidth(WRIT_RIGHT); f.per:SetWordWrap(false)
    local textW = W - 92 - 4 - 6 - WRIT_RIGHT - 8 - 71
    f.name = fs(f, "GameFontHighlight"); f.name:SetPoint("TOPLEFT", f.itemB, "TOPRIGHT", 8, 8); f.name:SetWidth(textW); f.name:SetWordWrap(false)
    f.state = fs(f, "GameFontHighlightSmall"); f.state:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -2); f.state:SetWidth(textW); f.state:SetWordWrap(false)
    f.sub = fs(f, "GameFontHighlightSmall", MUTED[1], MUTED[2], MUTED[3]); f.sub:SetPoint("TOPLEFT", f.state, "BOTTOMLEFT", 0, -2); f.sub:SetWidth(textW); f.sub:SetWordWrap(false)
end, fill = function(f, d)
    local row = d.row
    local item, n = row.item, row.n
    setIcon(f.icon, f.iconB, item > 0 and item or row.id)
    setIcon(f.writB.icon, f.writB.iconB, row.id)
    local atAH0 = AuctionHouseFrame and AuctionHouseFrame:IsShown()
    local spell0 = row.spell
    -- the writ icon: the game's tooltip of the writ + its auction price; click = search it
    f.writB:SetScript("OnClick", function() ns.SearchAuction(ns.WritName(row)) end)
    tip(f.writB, function()
        pcall(GameTooltip.SetItemByID, GameTooltip, row.id)
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine("Writ on the auction" .. (row.writSrc == "auctionator" and " (Auctionator)" or ""), row.writ and money(row.writ) or "not checked", 1, 0.82, 0, 1, 1, 1)
        GameTooltip:AddLine(atAH0 and "Click: search the writ at the auction." or "At the auction: click to search the writ.", 0.5, 1, 0.5)
    end)
    -- the item icon: buy price, craft price, which is cheaper; click = search it, or open its recipe
    local known0 = spell0 and row.state == "craft" and spell0 or nil -- only a recipe you know opens in the profession window
    f.itemB:SetScript("OnClick", function() if atAH0 and item > 0 then searchAH(item) elseif known0 then selectRecipe(known0) end end)
    tip(f.itemB, function()
        if item > 0 then pcall(GameTooltip.SetItemByID, GameTooltip, item) else GameTooltip:AddLine("The item is learned when you see the writ in game.") end
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine("Buy it" .. (n > 1 and (" ×" .. n) or ""), row.buy and money(row.buy * n) or "no price", 1, 0.82, 0, 1, 1, 1)
        if row.craft then GameTooltip:AddDoubleLine("Craft it (materials)", money(row.craft * n), 1, 0.82, 0, 1, 1, 1) end
        if row.costSrc then GameTooltip:AddLine(row.costSrc == "craft" and "Crafting is cheaper." or "Buying is cheaper.", 0.5, 1, 0.5) end
        GameTooltip:AddLine(atAH0 and "Click: search the item at the auction." or known0 and "Click: open the recipe in your profession window." or "At the auction: click to search the item.", 0.5, 1, 0.5)
    end)
    local canCraft = not (atAH0 and item > 0) and row.state == "craft" and spell0 or nil
    profCover(f.itemB, canCraft)
    f.name:SetText((item > 0 and itemName(item) or "?") .. (n > 1 and (" ×" .. n) or ""))
    f.state:SetText(ns.WritStateText(row))
    local writTxt = row.writ and ("writ ~" .. money(row.writ)) or "writ: not checked"
    local itemTxt = row.cost and ((row.costSrc == "craft" and "craft ~" or "item ~") .. money(row.cost * n)) or "item: no price"
    f.sub:SetText(writTxt .. "  ·  " .. itemTxt) -- the customer's zone: in the tooltip
    f.rep:SetText(row.rep and ("+" .. row.rep .. " rep") or row.repEst and ("~+" .. row.repEst .. " rep") or "rep ?")
    f.per:SetText(row.est and ("~" .. money(row.est)) or "")
    local canOrder = spell0 ~= nil and row.state ~= "done" and row.state ~= "ready"
    f.mine:SetShown(canOrder); f.mine:SetText(row.order and "Undo order" or "Craft myself")
    f.mine:SetScript("OnClick", function() ns.ToggleOrder(row.id) end)
    -- a recipe you could learn for this order: who teaches or sells it (a map pin, or the auction search at the auction)
    local whereLines, whereAct
    if spell0 and (row.state == "learn" or row.state == "recipe") then whereLines, whereAct = ns.RecipeWhere(spell0) end
    -- a recipe learned from an item: its auction price, and with no seller known the auction is where to get it
    local rr = spell0 and ns.RECIPES[spell0]
    local patAH = whereLines and rr and rr[8] == "i" and ns.Ctx().auctionPrice(rr[9]) or nil
    -- what the click does, so the tooltips name exactly that: a map pin, the auction search, or the price in chat
    local whereKind = whereAct and ((AuctionHouseFrame and AuctionHouseFrame:IsShown()) and rr and rr[8] == "i" and "search" or "pin") or nil
    if patAH and not whereAct then
        whereKind = "chat"
        whereAct = function() print(ns.CHAT .. string.format(ns.Tr("%s: buy it at the auction, about %s."), itemName(rr[9]), money(patAH))) end
    end
    local WHERE_CLICK = { search = "Click: search it at the auction.", pin = "Click: map pin and a skull over them.", chat = "Click: its auction price in chat." }
    f.learn:SetShown(whereAct ~= nil)
    f.mine:ClearAllPoints(); f.mine:SetPoint("RIGHT", -4, whereAct and 10 or 0)
    f.learn:SetScript("OnClick", function() if whereAct then whereAct() end end)
    tip(f.learn, function()
        GameTooltip:AddLine(ns.Tr("Where to learn"), 1, 0.82, 0)
        for _, l in ipairs(whereLines or {}) do GameTooltip:AddLine(l, 1, 1, 1, true) end
        if patAH then GameTooltip:AddDoubleLine(ns.Tr("The recipe on the auction"), "~" .. money(patAH), 1, 0.82, 0, 1, 1, 1) end
        if whereKind then GameTooltip:AddLine(ns.Tr(WHERE_CLICK[whereKind]), 0.5, 1, 0.5, true) end
    end)
    f:SetAlpha((row.done or row.writ == nil) and 0.55 or 1)
    local atCustomer = row.place and row.place[3]
    f:SetScript("OnClick", function()
        if atAH0 and item > 0 then searchAH(item) -- the item's name finds the item and its writ together
        elseif atCustomer then pin(row.place[2], row.place[3], row.place[4], row.place[1])
        elseif canCraft then selectRecipe(canCraft)
        elseif whereAct then whereAct() end -- a recipe still to learn: where to get it
    end)
    tip(f, function()
        GameTooltip:AddLine(ns.WritName(row))
        GameTooltip:AddLine(ns.WritStateDetail(row), 1, 1, 1, true)
        GameTooltip:AddDoubleLine("Writ on the auction" .. (row.writSrc == "auctionator" and " (Auctionator)" or ""), row.writ and money(row.writ) or "—", 1, 1, 1, 1, 1, 1)
        GameTooltip:AddDoubleLine(row.costSrc == "craft" and "Craft the item (materials)" or "Buy the item", row.cost and money(row.cost * n) or "—", 1, 1, 1, 1, 1, 1)
        if row.est then GameTooltip:AddDoubleLine("Writ + item", money(row.est), 1, 0.82, 0, 1, 0.82, 0) end
        GameTooltip:AddDoubleLine("Reputation", row.rep and ("+" .. row.rep) or row.repEst and string.format(ns.Tr(row.repPublic and "~+%d (the rank's base reward)" or "~+%d (from writs of the same rank you turned in)"), row.repEst) or "? (known after your first hand-in)", 1, 1, 1, 1, 1, 1)
        GameTooltip:AddDoubleLine("Coin pouch", "?", 1, 1, 1, 1, 1, 1)
        GameTooltip:AddLine("Each order only once.", 0.8, 0.8, 0.8, true)
        if row.place then GameTooltip:AddLine("Customer: " .. row.place[1] .. ", " .. (row.place[2] and ns.ZoneName(row.place[2]) or "?"), 1, 1, 1, true)
        else GameTooltip:AddLine("Customer: ? (open the writ once to learn where)", 0.8, 0.8, 0.8, true) end
        if row.order then GameTooltip:AddLine("Ordered: its materials are in Purchases, under Orders (apart from the route).", 0.5, 1, 0.5, true) end
        GameTooltip:AddLine(atAH0 and "Click: search the item at the auction (its writ shows up too)." or atCustomer and "Click: map pin at the customer." or canCraft and "Click: open the recipe in your profession window."
            or whereKind and WHERE_CLICK[whereKind] or "At the auction: click to search the item and its writ.", 0.5, 1, 0.5, true)
    end)
    profCover(f, not atCustomer and canCraft or nil) -- a shut profession: the click opens it (ProfOpen.lua); after tip(), which sets the hover script
end }

KINDS.quest = { h = 30, make = function(f)
    f.q = f:CreateTexture(nil, "ARTWORK"); f.q:SetTexture("Interface\\GossipFrame\\AvailableQuestIcon"); f.q:SetSize(16, 16); f.q:SetPoint("LEFT", 6, 0)
    f.name = fs(f, "GameFontHighlight"); f.name:SetPoint("TOPLEFT", 28, -3); f.name:SetWidth(W - 120)
    f.sub = fs(f, "GameFontHighlightSmall", MUTED[1], MUTED[2], MUTED[3]); f.sub:SetPoint("TOPLEFT", 28, -16); f.sub:SetWidth(W - 120)
    f.rep = fs(f, "GameFontNormalSmall"); f.rep:SetPoint("RIGHT", -6, 0); f.rep:SetJustifyH("RIGHT")
end, fill = function(f, d)
    local q = d.q
    local w = ns.WRITS and ns.WRITS[q[1]]
    local itemAH = w and w[2] > 0 and ns.ITEMS[w[2]] and ns.ITEMS[w[2]][3] or 0
    f.name:SetText(q[2] .. (d.mine and "  |cff7fd17f(your profession)|r" or (itemAH > 0 and ("  |cffa8977a(item on the auction ~" .. money(itemAH) .. ")|r") or "")))
    local zone = (q[6] ~= "" and q[6] ~= "Crafting") and q[6] or "anywhere"
    local place = w and w[4] or nil
    -- who gives the quest and where (Data_Reputation's giver, its spot in NPC_PLACES); a click pins it
    local gv = (q[7] or 0) > 0 and ns.NPC_PLACES and ns.NPC_PLACES[q[7]]
    if not place and gv and gv[3] then place = { gv[1], gv[2], gv[3], gv[4], giver = true, door = gv.door } end
    local atAH = AuctionHouseFrame and AuctionHouseFrame:IsShown()
    if w and w[2] > 0 and w[1] > 0 then
        local where = place and (place[1] .. ", " .. place[2]) or (w[1] > 0 and "customer named on the writ" or zone)
        f.sub:SetText("craft " .. w[3] .. "× " .. itemName(w[2]) .. "  ·  " .. where .. (w[1] > 0 and have(w[1]) > 0 and "  ·  |cff7fd17fwrit in bags|r" or ""))
    else
        f.sub:SetText("level " .. q[4] .. " · " .. (place and place.giver and (place[1] .. ", " .. place[2]) or zone))
    end
    f.rep:SetText("+" .. q[3] .. " rep")
    local canSearch = atAH and w and w[1] > 0
    local canPin = place and place[3]
    f:SetScript("OnClick", (canSearch and function() ns.SearchAuction(q[2]) end) or (canPin and function() pin(place[2], place[3], place[4], place[1], nil, place.door and string.format(ns.Tr("Inside %s: the pin is at its entrance."), place.door)) end) or nil)
    tip(f, function()
        GameTooltip:AddLine(q[2])
        GameTooltip:AddLine("Gives " .. q[3] .. " reputation · level " .. q[4] .. " · " .. zone, 1, 1, 1, true)
        if place and place.giver then
            GameTooltip:AddLine(string.format(ns.Tr("Quest giver: %s, %s (%.0f, %.0f)"), place[1], place[2], place[3], place[4]), 1, 0.82, 0, true)
            if place.door then GameTooltip:AddLine(string.format(ns.Tr("Inside %s: the pin is at its entrance."), place.door), 1, 0.82, 0, true) end
            GameTooltip:AddLine(ns.Tr("Click: map pin at the quest giver."), 0.5, 1, 0.5)
        end
        if w and w[1] > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("How it works:", 1, 0.82, 0)
            GameTooltip:AddLine("1. Get the writ: Sealed Journeyman, Expert and Artisan Writs drop from mobs and chests (open one for a random order), or buy this one at the auction.", 1, 1, 1, true)
            if w[2] > 0 then GameTooltip:AddLine("2. Craft " .. w[3] .. "× " .. itemName(w[2]) .. ".", 1, 1, 1, true) end
            GameTooltip:AddLine("Anyone can do it: buy the item if you can't craft it. Reputation goes to your side's supply faction.", 0.8, 0.8, 0.8, true)
            GameTooltip:AddLine("3. Bring both to the customer named on the writ" .. (place and (": " .. place[1] .. ", " .. place[2] .. (place[3] and string.format(" (%.0f, %.0f)", place[3], place[4]) or "")) or "") .. ". Each order only once; you also get a coin pouch.", 1, 1, 1, true)
        elseif q[2] == "Shipping Label" then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Fill and seal your first Waylaid Crate: the label on its side starts this quest. Hand it in at your side's supply trade hub" .. (place and (": " .. place[1] .. ", " .. place[2]) or "") .. ". Once per character.", 1, 1, 1, true)
        end
        if canSearch then GameTooltip:AddLine("Click: search the writ at the auction.", 0.5, 1, 0.5)
        elseif canPin then GameTooltip:AddLine("Click: map pin at the customer.", 0.5, 1, 0.5)
        elseif w and w[1] > 0 then GameTooltip:AddLine("At the auction: click to search the writ.", 0.5, 1, 0.5) end
    end)
end }

KINDS.empty = { h = 176, make = function(f)
    f.text = fs(f, "GameFontHighlight"); f.text:SetPoint("TOPLEFT", 8, -8); f.text:SetPoint("TOPRIGHT", -8, -8); f.text:SetWordWrap(true); f.text:SetJustifyV("TOP")
    f.btn = {}
    local lines = {}
    for _, line in ipairs(ns.LINES) do lines[#lines + 1] = line end
    lines[#lines + 1] = ns.FISHING
    for i, line in ipairs(lines) do
        local b = CreateFrame("Button", nil, f)
        b:SetSize(36, 36); b:SetPoint("TOPLEFT", 8 + ((i - 1) % 8) * 44, -64 - math.floor((i - 1) / 8) * 54)
        b.t = b:CreateTexture(nil, "ARTWORK"); b.t:SetAllPoints(); b.t:SetTexture(safe(C_Spell.GetSpellTexture, LINE_SPELL[line]) or 134400)
        b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
        b.label = fs(b, "GameFontHighlightSmall"); b.label:SetPoint("TOP", b, "BOTTOM", 0, -2); b.label:SetJustifyH("CENTER")
        b.label:SetText(({ [171] = "Alch", [164] = "Smith", [333] = "Ench", [202] = "Eng", [165] = "Leather", [197] = "Tailor", [185] = "Cook", [129] = "Aid", [186] = "Mine", [356] = "Fish" })[line])
        b:SetScript("OnClick", function() ns.Select(line) end)
        tip(b, function() GameTooltip:AddLine(ns.LINE_NAMES[line]); GameTooltip:AddLine(line == ns.FISHING and "Click: where to fish at your skill, and the route to 300." or "Click: plan this profession.", 0.5, 1, 0.5) end)
        f.btn[i] = b
    end
end, fill = function(f, d)
    f.text:SetText(d.text); f:SetScript("OnClick", nil); f:SetScript("OnEnter", nil)
    for _, b in ipairs(f.btn) do b:SetShown(d.picker and true or false) end
end }

-- ---------- fishing rows ----------
local function openMap(uiMap) if uiMap and not InCombatLockdown() then pcall(OpenWorldMap, uiMap) end end
local function fishList(list, n) -- "icon Name 30%   icon Name 20%"
    local parts = {}
    for k = 1, math.min(#list, n * 2), 2 do
        local id = list[k]
        parts[#parts + 1] = "|T" .. itemIcon(id) .. ":14|t " .. (ns.FISH_NAMES[id] or itemName(id)):gsub("^Raw ", "") .. " |cffa8977a" .. string.format("%.0f%%", list[k + 1] / 10) .. "|r"
    end
    return table.concat(parts, "   ")
end
local function chanceText(c) return (c >= 100 and "|cff7fd17f" or c >= 50 and "|cffffd27a" or "|cffff8c4d") .. c .. "%|r" end

KINDS.fish = { h = 124, make = function(f)
    cardArt(f, 0.3, 0.75, 1)
    f.badge = fs(f, "GameFontNormalSmall"); f.badge:SetPoint("TOPLEFT", 10, -7)
    f.name = fs(f, "GameFontNormalLarge"); f.name:SetPoint("TOPLEFT", 10, -24); f.name:SetWidth(W - 110)
    f.what = fs(f, "GameFontHighlightSmall"); f.what:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -4); f.what:SetWidth(W - 70)
    f.fish = fs(f, "GameFontHighlightSmall"); f.fish:SetPoint("TOPLEFT", f.what, "BOTTOMLEFT", 0, -6); f.fish:SetWidth(W - 70); f.fish:SetWordWrap(true) -- three fish can be wider than the card
    f.note = fs(f, "GameFontHighlightSmall", MUTED[1], MUTED[2], MUTED[3]); f.note:SetPoint("TOPLEFT", f.fish, "BOTTOMLEFT", 0, -6); f.note:SetWidth(W - 70)
    f.map = CreateFrame("Button", nil, f, "UIPanelButtonTemplate"); f.map:SetSize(60, 18); f.map:SetPoint("TOPRIGHT", -8, -24); f.map:SetText("Map")
end, fill = function(f, d)
    local z = d.z.zone
    f.badge:SetText(d.badge)
    f.name:SetText(z[1])
    f.what:SetText("Catch " .. chanceText(d.z.chance) .. "  ·  100% from skill " .. math.max(1, z[5] + 95) .. (z[4] and z[4] ~= ns.Faction() and "  ·  |cffff8c4dthe other side's land|r" or ""))
    f.fish:SetText(#z[6] > 0 and fishList(z[6], 3) or "|cffa8977aNo catch data for this Forever zone yet.|r")
    f.note:SetText(d.note or "")
    f.map:SetScript("OnClick", function() openMap(z[2]) end)
    f:SetScript("OnClick", function() openMap(z[2]) end)
    tip(f, function()
        GameTooltip:AddLine(z[1])
        for k = 1, #z[6], 2 do GameTooltip:AddDoubleLine(ns.FISH_NAMES[z[6][k]] or itemName(z[6][k]), string.format("%.1f%%", z[6][k + 1] / 10), 1, 1, 1, 1, 1, 1) end
        if z.subzones then GameTooltip:AddLine(" "); GameTooltip:AddLine("Some spots here catch other fish (the list shows them when you stand there).", 0.8, 0.8, 0.8, true) end
        GameTooltip:AddLine("Click: open the map. Blue areas = where fish schools spawn, the water worth fishing.", 0.5, 1, 0.5, true)
    end)
end }

KINDS.fstep = { h = 30, make = function(f)
    f.range = fs(f, "GameFontHighlightSmall", MUTED[1], MUTED[2], MUTED[3]); f.range:SetPoint("LEFT", 8, 0); f.range:SetWidth(64)
    f.name = fs(f, "GameFontHighlight"); f.name:SetPoint("LEFT", f.range, "RIGHT", 2, 0); f.name:SetWidth(W - 190)
    f.cost = fs(f, "GameFontHighlightSmall"); f.cost:SetPoint("RIGHT", -6, 0); f.cost:SetJustifyH("RIGHT")
end, fill = function(f, d)
    local st, z = d.step, d.step.zone.zone
    f.range:SetText(st.from .. "–" .. st.to)
    f.name:SetText(z[1] .. "  " .. chanceText(st.zone.chance) .. ((#z[6] > 0) and ("  |cffa8977a" .. (ns.FISH_NAMES[z[6][1]] or ""):gsub("^Raw ", "") .. "|r") or ""))
    f.cost:SetText(st.catches and ("~" .. st.catches .. " fish") or "")
    f:SetScript("OnClick", function() openMap(z[2]) end)
    tip(f, function()
        GameTooltip:AddLine(z[1])
        if st.catches then GameTooltip:AddLine(string.format("About %d fish to go from %d to %d (skill-ups get rarer as you go).", st.catches, st.from, st.to), 1, 1, 1, true) end
        if #z[6] > 0 then GameTooltip:AddLine(fishList(z[6], 3), 1, 1, 1, true) end
        GameTooltip:AddLine("Click: open the map there.", 0.5, 1, 0.5)
    end)
end }

local function fishItems()
    local out = {}
    local skill, max, mod = ns.FishSkill()
    local me = { skill = math.max(1, skill), mod = mod, side = ns.Faction(), cont = ns.FishContinent(), cook = (ns.Skill(185)) }
    if skill == 0 then out[#out + 1] = { kind = "hint", text = "You haven't learned Fishing yet: any fishing trainer teaches it and sells a pole. The route below starts from 1." } end
    local zones = ns.FishZones(me)
    local best = zones[1]
    if best then
        local z = best.zone
        local cookNote = best.cook and ("Your catch here levels Cooking now: " .. recipeName(best.cook) .. ".") or nil
        out[#out + 1] = { kind = "fish", z = best, badge = "FISH HERE NOW  ·  your skill " .. me.skill .. (mod > 0 and (" +" .. mod) or ""),
                          note = cookNote or (z.subzones and "Some spots in this zone catch other fish: stand there and the \"Here in\" line shows them." or nil) }
    end
    -- where you stand now
    local hereId, here = ns.FishZoneByMap(safe(C_Map.GetBestMapForUnit, "player"))
    if here and (not best or hereId ~= best.id) then
        local sub = safe(GetSubZoneText) or ""
        local list, name, need = here[6], here[1], here[5]
        for _, s in ipairs(here.subzones or {}) do -- by area id: the client names the subzone in its own language
            if sub ~= "" and (s[2] == sub or safe(C_Map.GetAreaInfo, s[1]) == sub) then list, name, need = s[4], sub, s[3] end
        end
        local c = ns.FishChance(me.skill + mod, need)
        out[#out + 1] = { kind = "hint", text = "Here in " .. name .. ": catch " .. chanceText(c) .. (c == 0 and (" (needs " .. need .. ")") or "") .. (#list > 0 and ("\n" .. fishList(list, 4)) or "") }
    end
    -- the route
    local route = ns.FishRoute(me)
    if #route > 0 then
        out[#out + 1] = { kind = "head", text = "Route to 300  ·  ~" .. ns.FishCatches(me.skill, 300) .. " fish" }
        for _, r in ipairs(ns.FISH_RANKS) do
            if max > 0 and max <= r.cap and me.skill >= r.cap - 15 then out[#out + 1] = { kind = "hint", text = "|cffffd27aNext rank (cap " .. r.cap .. "):|r " .. r.text } end
        end
        for _, s in ipairs(route) do out[#out + 1] = { kind = "fstep", step = s } end
    end
    if #zones > 1 then
        out[#out + 1] = { kind = "head", text = "Other good spots now" }
        for i = 2, math.min(5, #zones) do out[#out + 1] = { kind = "fstep", step = { from = me.skill, to = route[1] and route[1].to or 300, zone = zones[i] } } end
    end
    -- where to learn, rank-ups, supplies, better poles, quests, Forever extras (NPC places: VMaNGOS spawns)
    local side = ns.Faction()
    local zoneCont = {}
    for _, z in pairs(ns.FISH_ZONES) do zoneCont[z[1]] = z[3] end
    local function nearest(kind, n)
        local list = {}
        for _, p in ipairs(ns.FISH_PLACES or {}) do
            if p[2] == kind and (p[6] == "N" or p[6] == side) then list[#list + 1] = p end
        end
        local here, caps = ns.HereZone(), ns.CAPITALS[side] or {}
        table.sort(list, function(a, b)
            local ha, hb = a[3] == here, b[3] == here -- your zone first, then your capitals, then your continent
            if ha ~= hb then return ha end
            local pa, pb = caps[a[3]] or false, caps[b[3]] or false
            if pa ~= pb then return pa end
            local ca, cb = (a.w or zoneCont[a[3]]) == me.cont, (b.w or zoneCont[b[3]]) == me.cont -- capitals have no fishing zone row
            if ca ~= cb then return ca end
            return a[1] < b[1]
        end)
        local out2 = {}
        for i = 1, math.min(n, #list) do out2[i] = list[i] end
        return out2
    end
    local function placeRow(p) return { kind = "vendor", group = { name = p[1], zone = p[3], x = p[4], y = p[5] } } end
    local function one(kind) for _, p in ipairs(ns.FISH_PLACES or {}) do if p[2] == kind then return p end end end
    out[#out + 1] = { kind = "head", text = "Where to learn" }
    out[#out + 1] = { kind = "hint", text = "Apprentice, and Journeyman from 75 (character level 10): any fishing trainer. The nearest on your side:" }
    for _, p in ipairs(nearest("trainer", 4)) do out[#out + 1] = placeRow(p) end
    local heming, pagle = one("book"), one("pagle")
    out[#out + 1] = { kind = "hint", text = "|cffffd27aExpert (150 to 225):|r buy the book \"Expert Fishing - The Bass and You\" from Old Man Heming in Booty Bay (character level 10)." }
    if heming then out[#out + 1] = placeRow(heming) end
    out[#out + 1] = { kind = "hint", h = 76, text = "|cffffd27aArtisan (225 to 300):|r Nat Pagle's quest \"Nat Pagle, Angler Extreme\" (character level 35): catch a Feralas Ahi (Feralas), a Misty Reed Mahi Mahi (Swamp of Sorrows), a Sar'theris Striker (Desolace) and a Savage Coast Blue Sailfin (Stranglethorn). No skill-ups at 225 until it's done." }
    if pagle then out[#out + 1] = placeRow(pagle) end
    out[#out + 1] = { kind = "head", text = "Poles and lures" }
    out[#out + 1] = { kind = "hint", h = 76, text = "Fishing supply vendors sell the Fishing Pole, the Strong Fishing Pole (+5) and lures for 10 minutes: Shiny Bauble (+25), Nightcrawlers (+50), Bright Baubles (+75), Aquadynamic Fish Attractor (+100). The nearest:" }
    for _, p in ipairs(nearest("supplies", 4)) do out[#out + 1] = placeRow(p) end
    out[#out + 1] = { kind = "hint", h = 76, text = "Better poles: Ravaged Fishing Pole +15 (skill 50, drops from Lord Angler in Dustwallow Marsh), Nat Pagle's Extreme Angler FC-5000 +25 (Horde), Arcanite Fishing Pole +35 (skill 300, a Stranglethorn Fishing Extravaganza prize)." }
    local qs = {}
    for _, q in ipairs(ns.FISH_QUESTS or {}) do
        if q[4] == "N" or q[4] == side then qs[#qs + 1] = q[1] .. " (" .. q[2] .. (q[5] ~= "" and (", " .. q[5]) or "") .. ")" end
    end
    if #qs > 0 then
        out[#out + 1] = { kind = "head", text = "Fishing quests" }
        out[#out + 1] = { kind = "hint", h = 76, text = table.concat(qs, "  ·  ") }
    end
    out[#out + 1] = { kind = "head", text = "Good to know" }
    out[#out + 1] = { kind = "hint", text = "A lure or a better pole adds to your skill for catching (+25 to +100): a harder zone reaches 100% sooner. Skill-ups only come from fish you catch." }
    out[#out + 1] = { kind = "hint", h = 92, text = "Forever extras: a Fishing Rack (skill 140, Blackfathom Deeps) gives an hour-long buff and bloated fish; the Fishing Hut (skill 300, Sunken Temple) has rare fish; the Luremaster Legacy perk gives 25-50% more fish with a lure; fishing food adds +3 to +18 skill; the Stranglethorn Fishing Extravaganza runs every week from Booty Bay." }
    return out
end

-- ---------- content per tab ----------
function whereRecipe(r, spell)
    if r[8] == "t" then -- the nearest trainer who teaches this exact recipe, by name
        local t = spell and ns.NearestTrainers and ns.NearestTrainers(r[1], r[4], 1, spell)[1]
        if t then return "learn it from " .. t[1] .. ", " .. t[3] .. string.format(" (%.0f, %.0f)", t[4], t[5]) .. " — " .. money(r[9]) end
        return "learn it at your profession trainer (" .. money(r[9]) .. ")"
    end
    if r[8] == "i" then
        local price, npc = ns.Vendor(r[9], ns.Faction())
        if price and npc then local p = ns.NPC_PLACES[npc]; return "buy the recipe from " .. p[1] .. ", " .. p[2] .. string.format(" (%.0f, %.0f)", p[3], p[4]) .. " — " .. money(price) end
        local ap = ns.plan.ctx.buy(r[9])
        if ap then return "buy " .. itemName(r[9]) .. " at the auction (~" .. money(ap) .. ")" end
        return "get " .. itemName(r[9]) .. " (see Rare recipes)"
    end
    if r.de then return "a spell in your spellbook, you have it with Enchanting" end
    return "you know it from the start"
end

-- trainers of a profession who can teach a recipe of this skill, nearest first (your zone, then your continent)
-- spell given: only the trainers who teach that exact recipe
-- otherwise the ones whose rank reaches `skill`
-- rankCap: asked for a rank (75 = the profession itself). Forever moved the basics: Jhag teaches Apprentice Enchanting in
-- Orgrimmar, Godan next to him only the higher ranks. So: what a trainer really listed when you opened them wins
-- (CraftifyDB.trainerSaw), and among the rest the lowest tier that still covers the skill goes first.
local function nearestTrainers(line, skill, n, spell, rankCap)
    local side, here, cont = ns.Faction(), ns.HereZone(), ns.FishContinent and ns.FishContinent() or nil
    local zoneCont = {}
    for _, z in pairs(ns.FISH_ZONES or {}) do zoneCont[z[1]] = z[3] end
    -- Cooking and First Aid get their higher ranks from a book and a quest, so a trainer's tier is no recipe ceiling there
    local anyTier = spell and ns.RANK_SPECIAL and ns.RANK_SPECIAL[line] and true or false
    local rt = rankCap and not spell and ns.RANK_TEACHERS and ns.RANK_TEACHERS[line] and ns.RANK_TEACHERS[line][rankCap]
    local function collect(who)
        local list = {}
        for _, t in ipairs(ns.TRAINERS and ns.TRAINERS[line] or {}) do
            local tside = ns.TrainerSide(t)
            local ok = who and who[t[7]] or (not who and (t[2] >= skill or anyTier) and not t.doctor)
            local saw = CraftifyDB.trainerSaw and CraftifyDB.trainerSaw[t[7]]
            if ok and rt then -- Forever's list of who teaches this rank (an Expert trainer may not teach Apprentice)
                local on = false
                for _, npc in ipairs(rt) do if npc == t[7] then on = true; break end end
                ok = on
            end
            -- what a trainer listed when opened only confirms: the window hides recipes the viewer already knows
            if saw and (spell and saw.spells and saw.spells[spell] or not spell and rankCap and saw.ranks and saw.ranks[rankCap]) then ok = true end
            -- a complete list without the recipe excludes the trainer only when this character saw it; a list from
            -- another character may have hidden what that character knew, so it only sorts the trainer later
            if ok and spell and ns.TrainerLacksMine(saw, spell, line) then ok = false end
            if ok and (tside == "N" or tside == side) then list[#list + 1] = t end
        end
        return list
    end
    local who
    if spell and ns.TEACHES and ns.TEACHES[spell] then who = {}; for _, npc in ipairs(ns.TEACHES[spell]) do who[npc] = true end end
    local list = collect(who)
    -- the taught-by list names only the other side's trainers (it was gathered on one side): every trainer of yours whose
    -- tier covers the recipe is the best guess
    if who and #list == 0 then
        local ours = false
        for _, t in ipairs(ns.TRAINERS and ns.TRAINERS[line] or {}) do
            local tside = ns.TrainerSide(t)
            if who[t[7]] and (tside == "N" or tside == side) then ours = true; break end
        end
        if not ours then list = collect(nil) end
    end
    local function has(t) local s = spell and CraftifyDB.trainerSaw and CraftifyDB.trainerSaw[t[7]]; return s and s.spells and s.spells[spell] and true or false end
    local function guessLacks(t) return spell and ns.TrainerLacks(CraftifyDB.trainerSaw and CraftifyDB.trainerSaw[t[7]], spell, line) or false end
    table.sort(list, function(a, b)
        local ha, hb = a[3] == here, b[3] == here
        if ha ~= hb then return ha end
        if has(a) ~= has(b) then return has(a) end -- seen teaching it beats unseen
        local la, lb = guessLacks(a), guessLacks(b)
        if la ~= lb then return lb end -- another character's list without it: maybe hidden because they knew it, so last
        -- a capital of yours (one zeppelin) beats a far zone on your continent (Expert Tailoring from Orgrimmar went
        -- to Winterspring while Josef Gregorian in Undercity teaches it)
        local pa, pb = ns.CAPITALS[side] and ns.CAPITALS[side][a[3]] or false, ns.CAPITALS[side] and ns.CAPITALS[side][b[3]] or false
        if pa ~= pb then return pa end
        local ca, cb = (a.w or zoneCont[a[3]]) == cont, (b.w or zoneCont[b[3]]) == cont
        if ca ~= cb then return ca end
        if a[2] ~= b[2] then return a[2] < b[2] end -- the lowest tier that covers it: the one who teaches the basics
        return a[1] < b[1]
    end)
    local out = {}
    for i = 1, math.min(n, #list) do out[i] = list[i] end
    return out
end
ns.NearestTrainers = nearestTrainers -- the rank row (defined above this) asks it too
function ns.TrainerLacks(saw, spell, line) -- a complete seen list of `line` without `spell` (the window hides only known ones)
    if not (saw and saw.spells and saw.line == line) or saw.spells[spell] or saw.avail == false then return false end
    local r, src = ns.RECIPES[spell], ns.Sources and ns.Sources[spell]
    return saw.unavail == true or (saw.skill or 0) >= math.max(r and r[4] or 0, src and src.r or 0)
end
-- the same, from a list this character saw: the window hid only what you know, and you're asking because you don't
function ns.TrainerLacksMine(saw, spell, line)
    local me = safe(UnitGUID, "player")
    return saw and me and saw.who == me and ns.TrainerLacks(saw, spell, line) or false
end
-- recipes no trainer of yours teaches but a recipe item does: learned from the item from now on, everywhere (route, quest,
-- tooltips say "buy the recipe"), not only in the price. At login and after each trainer visit
function ns.ApplyTrainerGone()
    local side, n = ns.Faction and ns.Faction() or nil, 0
    for spell, item in pairs(ns.RECIPE_ITEM_ALT or {}) do
        local r = ns.RECIPES and ns.RECIPES[spell]
        if r and r[8] == "t" and ns.TrainerGone(spell, r, side) then r[8], r[9], n = "i", item, n + 1 end
    end
    if n > 0 then -- what was built from the old sources is built again, and the route with it
        ns.RecipeItemsReset(); ns.RecipeItemLineReset(); ns.lineItems, ns.recipeItemsOf = nil, {}
        ns.PricesChanged()
        if ns.plan and ns.Recalc then ns.Recalc() end
    end
    return n
end
-- a trainer recipe no trainer of your side teaches: every one of them was seen by you without it (Forever made some
-- classic trainer recipes drops: Troll's Blood Elixir 180). The route must not plan on learning it
function ns.TrainerGone(spell, r, side)
    local saws = CraftifyDB and CraftifyDB.trainerSaw
    if not (saws and r and r[8] == "t" and next(saws)) then return false end
    local teach = ns.TEACHES and ns.TEACHES[spell]
    local listed = teach and teach[1] ~= nil
    local any = false
    for _, t in ipairs(ns.TRAINERS and ns.TRAINERS[r[1]] or {}) do -- no tables here: the planner asks for every trainer recipe
        local his = false
        if listed then for _, npc in ipairs(teach) do if npc == t[7] then his = true; break end end
        else his = t[2] >= r[4] and not t.doctor end
        local ts = his and ns.TrainerSide(t)
        if his and (ts == "N" or not side or ts == side) then
            if not ns.TrainerLacksMine(saws[t[7]], spell, r[1]) then return false end
            any = true
        end
    end
    return any
end
-- how to get a recipe, as tooltip lines, and what a click should do
function ns.RecipeWhere(spell)
    local r = ns.RECIPES[spell]
    local lines, act = {}, nil
    local known = CraftifyCharDB.known and CraftifyCharDB.known[spell]
    if known then
        lines[1] = "|cff7fd17fYou know this recipe.|r"
    elseif r[8] == "t" then
        lines[1] = "Learn it at a " .. (ns.LINE_NAMES[r[1]] or "profession") .. " trainer (" .. money(r[9]) .. ", skill " .. r[4] .. "). Nearest who teach it:"
        local ts = nearestTrainers(r[1], r[4], 3, spell)
        for _, t in ipairs(ts) do lines[#lines + 1] = string.format("   %s  ·  %s (%.0f, %.0f)", t[1], t[3], t[4], t[5]) end
        if ts[1] then act = function() pin(ts[1][3], ts[1][4], ts[1][5], ts[1][1]) end end
    elseif r[8] == "i" then
        lines[1] = "Recipe: " .. itemName(r[9]) .. " — " .. whereRecipe(r)
        local price, npc = ns.Vendor(r[9], ns.Faction())
        local p = npc and ns.NPC_PLACES[npc]
        if AuctionHouseFrame and AuctionHouseFrame:IsShown() then act = function() searchAH(r[9]) end
        elseif p and p[3] then act = function() pin(p[2], p[3], p[4], p[1]) end end
    elseif r[8] == "?" then
        local said = ns.CollectedSource and ns.CollectedSource(spell) -- the game's own text, from your profession window
        lines[1] = said and string.format(ns.Tr("Where from (the game says): %s"), said) or "Source being clarified: it fills in when you open your profession window."
    else
        lines[1] = "You know it from the start."
    end
    return lines, act, known
end

-- skill held at the rank cap with no step before the next rank (mining at 225/225: smelting is grey there): the next
-- rank is the only way on, so it gets its row (and the level it needs) instead of "nothing to do"
local function capRankRow(out)
    local st = ns.state
    if not (st.max > 0 and st.max < 300 and st.skill >= st.max and st.max < (st.target or 300)) then return false end
    local lvl = ({ [75] = 10, [150] = 20, [225] = 35 })[st.max]
    out[#out + 1] = { kind = "rank", text = "Now: train the next rank at your trainer" .. (lvl and (" (level " .. lvl .. ")") or ""), cap = st.max }
    if lvl and (safe(UnitLevel, "player") or 60) < lvl then
        out[#out + 1] = { kind = "hint", h = 46, text = "|cffff5050" .. string.format(ns.Tr("Blocked: the %s rank needs level %d. Crafting past %d gives no skill until then."),
            ns.Tr(ns.RANK_NAME[st.max + 75] or "next"), lvl, st.max) .. "|r" }
    end
    return true
end
ns.CapRankRow = capRankRow -- the offline test

local function routeItems()
    local plan, out = ns.plan, {}
    local purse = safe(GetMoney)
    if type(purse) == "number" and plan.money and purse < plan.money.cash then -- not enough gold for the whole range: where it runs out
        local spent, reach = 0, plan.from
        for _, st in ipairs(plan.steps) do
            if st.afterGap or spent + st.spend > purse then break end
            spent = spent + st.spend; reach = st.to
        end
        out[#out + 1] = { kind = "hint", text = reach <= plan.from and string.format("You carry %s: not enough for the next step yet (the range needs %s).", money(purse), money(plan.money.cash))
            or string.format("You carry %s: enough to reach about %d. The rest needs %s more (or sell some crafts first).", money(purse), reach, money(plan.money.cash - purse)) }
    end
    if ns.state.skill == 0 then out[#out + 1] = { kind = "hint", text = "You haven't learned this profession: any of its trainers in a capital city teaches it (a free profession slot needed, 2 per character)." } end
    local routeSwitch = { kind = "toggle", value = CraftifyDB.onlyNow and "now" or "any",
                      set = function(v) CraftifyDB.onlyNow = (v == "now") or nil; ns.PricesChanged(); ns.Recalc() end,
                      options = { { key = "any", label = "Any recipe", tip = "Use every recipe you can get: trainer, vendors, and recipe items on the auction." },
                                  { key = "now", label = "Only buyable now", tip = "Skip recipe items that only come from the auction or drops: the route uses trainer and vendor recipes only." } } }
    local skill, known = ns.state.skill, CraftifyCharDB.known
    if #plan.steps == 0 then
        out[#out + 1] = routeSwitch
        if capRankRow(out) then return out end
        out[#out + 1] = { kind = "empty", text = #plan.total.gaps > 0 and "No recipe you can get covers this range at today's prices."
            or (ns.Mastered and ns.Mastered()) and "Mastered — see cooldowns in the Quest tab." or "Nothing to do: you're at the target already." }
        return out
    end
    local done, firstDone, lastDone = 0, nil, nil
    local nowShown = false
    for _, st in ipairs(plan.steps) do
        if st.to <= skill then done = done + 1; firstDone = firstDone or st.from; lastDone = st.to end
    end
    if done > 0 then out[#out + 1] = { kind = "done", text = string.format("%d step%s done (%d–%d)", done, done > 1 and "s" or "", firstDone, lastDone) } end
    -- ranks still to train: caps at or above your current maximum (or above your skill when not learned), below the target
    local pending = {}
    for _, cap in ipairs(ns.RANK_CAPS) do
        local limit = ns.state.max > 0 and ns.state.max or 1
        if cap >= limit and cap < ns.state.target then pending[#pending + 1] = cap end
    end
    local nextRank = 1
    local gaps, gi = {}, 1 -- runs of points with no usable recipe: { from, to }
    for _, g in ipairs(plan.total.gaps) do
        local last = gaps[#gaps]
        if last and last[2] == g then last[2] = g + 1 else gaps[#gaps + 1] = { g, g + 1 } end
    end
    local function gapRow(g)
        if plan.line == ns.MINING then -- smelting gives nothing here: these points come from mining nodes
            out[#out + 1] = { kind = "hint", h = 34, text = string.format(ns.Tr("|cffff8c4dMine ore for %d–%d:|r smelting gives no points here. Any ore vein that isn't grey for you counts."), g[1], g[2]) }
            return
        end
        out[#out + 1] = { kind = "hint", h = 34, text = string.format("|cffff8c4dNo usable recipe for %d–%d.|r ", g[1], g[2] - 1)
            .. (CraftifyDB.onlyNow and "Switch the route to \"Any recipe\" below." or "Check Rare recipes for one you can get.") }
    end
    for _, st in ipairs(plan.steps) do
        while gaps[gi] and gaps[gi][1] < st.from do if gaps[gi][2] > skill then gapRow(gaps[gi]) end; gi = gi + 1 end
        if st.to > skill then
            while pending[nextRank] and st.to > pending[nextRank] do
                local cap = pending[nextRank]
                local lvl = ({ [75] = 10, [150] = 20, [225] = 35 })[cap]
                out[#out + 1] = { kind = "rank", text = (skill >= cap and "Now" or ("At " .. cap)) .. ": train the next rank at your trainer" .. (lvl and (" (level " .. lvl .. ")") or ""), cap = cap }
                nextRank = nextRank + 1
            end
            if not nowShown then
                nowShown = true
                local r = ns.RECIPES[st.spell]
                local subSp -- an in-between item made by a recipe you don't know yet: not "Ready"
                for _, it in ipairs(ns.Shopping({ st }, plan.ctx)) do
                    if it.source == "craft" and it.spell and not known[it.spell] and ns.RECIPES[it.spell][8] ~= "s" and have(it.id) < it.count and (not subSp or ns.RECIPES[it.spell][8] == "i") then subSp = it.spell end
                end
                local sr = subSp and ns.RECIPES[subSp]
                local first = (known[st.spell] and sr) and ("|cffffd27a" .. ((sr[8] == "i" and have(sr[9]) > 0) and string.format(ns.Tr("First: learn %s from the recipe in your bags (right-click it)."), recipeName(subSp))
                        or (string.format(ns.Tr("First, for %s: %s"), recipeName(subSp), whereRecipe(sr, subSp)) .. (sr[8] == "i" and ns.Tr(" – learn it") or ""))) .. "|r")
                    or known[st.spell] and "|cff7fd17fReady: you know this recipe.|r"
                    or (r[8] == "i" and have(r[9]) > 0) and "|cffffd27aFirst: learn the recipe in your bags (right-click it).|r"
                    or ("First: " .. whereRecipe(r, st.spell))
                local parts, regs = {}, r[10]
                local needAll, gotAll = 0, 0
                for i = 1, #regs, 2 do
                    parts[#parts + 1] = regs[i + 1] .. "× " .. itemName(regs[i])
                    needAll, gotAll = needAll + regs[i + 1] * st.crafts, gotAll + math.min(have(regs[i]), regs[i + 1] * st.crafts)
                end
                out[#out + 1] = { kind = "now", step = st, first = first,
                                  mats = string.format("In bags %d/%d  ·  each: ", gotAll, needAll) .. table.concat(parts, ", ") }
            else
                out[#out + 1] = { kind = "step", step = st }
            end
        end
    end
    while gaps[gi] do gapRow(gaps[gi]); gi = gi + 1 end
    out[#out + 1] = routeSwitch
    return out
end

local function writItems()
    local out = {}
    local me = ns.WritMe()
    local rows, sum = ns.WritBoard(ns.Ctx(), me)
    if not rows[1] then return { { kind = "empty", text = "No Craftsman's Writ orders are known yet: this tab fills once order data is collected in game." } } end
    ns.WritQuestRows(out, rows) -- first: the writs you hold or ordered, as quests apart from leveling (Writs.lua)
    local atAH = AuctionHouseFrame and AuctionHouseFrame:IsShown()
    if not sum.checked then
        out[#out + 1] = { kind = "hint", text = atAH and "Press Check prices: it looks up every writ, the items they ask for and their materials, then ranks the orders." or "Open the Auction House and press Check prices: then this tab ranks today's orders by gold per reputation." }
    else
        out[#out + 1] = { kind = "hint", text = string.format(ns.Tr("Today: %d of %d writs on the auction · %d handed in. Reputation and pouch: known after your own hand-ins."), sum.onAH, sum.total, sum.done) }
    end
    out[#out + 1] = { kind = "toggle", value = CraftifyDB.writSort or "cheap", set = function(v) CraftifyDB.writSort = v ~= "cheap" and v or nil; P.offset = 0; P.Render() end,
                      options = { { key = "cheap", label = "Cheapest first", tip = ns.Tr("The orders that cost the least gold first (writ + item).") },
                                  { key = "value", label = "Gold per rep", tip = ns.Tr("The least gold for each reputation point first.") },
                                  { key = "rep", label = "Most rep first", tip = ns.Tr("The biggest reputation first, whatever it costs: the fastest way up.") } } }
    local sealed = {}
    for _, s in ipairs(ns.SEALED_WRITS) do
        local p = ns.WritOnAH(s[1])
        if p then sealed[#sealed + 1] = s[2]:gsub("^Sealed ", ""):gsub("'s Writ$", "") .. " ~" .. money(p) end
    end
    if #sealed > 0 then out[#out + 1] = { kind = "hint", text = "Sealed writs (a random order inside): " .. table.concat(sealed, "  ·  ") } end
    -- the orders you already hold: what's left to finish them today
    local mine = {}
    for _, row in ipairs(rows) do if not row.done and have(row.id) > 0 then mine[#mine + 1] = row end end
    if #mine > 0 then
        out[#out + 1] = { kind = "head", text = "Your orders  ·  to finish today", tipTitle = "Your orders",
            tipText = ns.Tr("Writs you hold, in your bags or your bank. Each line says where the writ is and what's left: get the item, then bring both to the customer.") }
        for _, row in ipairs(mine) do out[#out + 1] = { kind = "writtodo", row = row } end
    end
    -- one section per profession: yours open, the others folded (click the head)
    CraftifyDB.writsOpen = CraftifyDB.writsOpen or {}
    for _, g in ipairs(ns.WritGroups(rows, me)) do
        local open = CraftifyDB.writsOpen[g.key]
        if open == nil then open = g.mine end
        local name = g.key > 0 and ns.Tr(ns.LINE_NAMES[g.key] or "?") or ns.Tr("Item not known yet")
        out[#out + 1] = { kind = "head", open = open, text = name .. "  ·  " .. string.format(ns.Tr(g.mine and "%d orders, %d you can do now" or "%d orders, buy the item"), #g.rows, g.craft),
            onClick = function() CraftifyDB.writsOpen[g.key] = not open; P.Render() end }
        if open then for _, row in ipairs(g.rows) do out[#out + 1] = { kind = "writ", row = row } end end
    end
    ns.CrateRows(out)
    return out
end

local function shopItems()
    local plan, out = ns.plan, {}
    out[#out + 1] = { kind = "toggle", value = P.shopScope, set = function(v) P.shopScope = v; P.offset = 0; P.Render() end,
                      options = { { key = "next", label = "This stage" }, { key = "all", label = "Whole route" } },
                      action = (Auctionator and Auctionator.API) and { label = ns.Tr("To Auctionator"), onClick = sendToAuctionator,
                          tip = ns.Tr("Everything left to buy at the auction, your orders included, becomes an Auctionator Shopping list. Away from the auction it waits there; at the auction it searches right away.") } or nil }
    if ns.TaskShopRows then ns.TaskShopRows(out, sendToAuctionator) end -- your tasks' and the earn plan's materials, with their caps (Profit.lua)
    ns.OrderShopRows(out) -- "craft it myself" writ orders, apart from the route (Writs.lua)
    local steps, q = plan.steps, ns.BuildQuest() -- (the toggle only offers "next" and "all": both read the quest)
    if P.shopScope == "next" then -- the quest's stage: everything until your next trainer visit, bought in one go
        steps = q and q.steps and q.steps[1] and (q.buySteps or q.steps) or {} -- (later short / unlearned steps: bought when reached)
        if not steps[1] then for _, st in ipairs(plan.steps) do if st.to > ns.state.skill then steps = { st }; break end end end
    end
    local list = ns.Shopping(steps, plan.ctx)
    if P.shopScope == "next" then -- the rank quest's hand-in items belong to this stage's shopping too
        for _, o in ipairs(q and q.objectives or {}) do
            if o.forQuest then
                local it
                for _, x in ipairs(list) do if x.id == o.id then it = x end end
                if it then it.count, it.min = o.need, (it.min or it.count) + (o.questN or 0)
                else
                    local price, source = plan.ctx.buy(o.id)
                    list[#list + 1] = { id = o.id, count = o.need, min = o.need, price = price or 0, total = (price or 0) * o.need,
                                        source = o.kind == "vendor" and "vendor" or source or "ah" }
                end
            end
        end
    end
    if #list == 0 then out[#out + 1] = { kind = "empty", text = "Nothing to buy." }; return out end
    -- whole route: each row splits this stage from later ones
    local stageNeed
    if P.shopScope == "all" then
        if q and q.steps and q.steps[1] then
            stageNeed = {}
            local done, rest = true, false
            for _, it in ipairs(ns.Shopping(q.buySteps or q.steps, plan.ctx)) do
                if it.source ~= "craft" then stageNeed[it.id] = it.count; if owned(it.id) < it.count then done = false end end
            end
            for _, it in ipairs(list) do if it.source ~= "craft" and ns.LeftToBuy(it, owned(it.id)) > 0 then rest = true end end
            if done and rest then
                out[#out + 1] = { kind = "hint", text = "|cff7fd17f" .. string.format(ns.Tr("Everything for this stage is bought. The rest is for later stages (%d–%d)."), q.to, plan.to) .. "|r" }
            end
        end
    end
    local atAH = AuctionHouseFrame and AuctionHouseFrame:IsShown()
    -- 1. the auction
    local ahLeft, ahRows = 0, {}
    for _, it in ipairs(list) do
        if it.source == "ah" or it.source == "snapshot" or it.source == "external" then
            local s = CraftifyDB.scanned[it.id]
            local src = (it.source == "ah" and s) and ("checked " .. ago(s[2])) or it.source == "external" and (ns.ExternalSource() or "addon") or "estimate (4x vendor price)"
            ahRows[#ahRows + 1] = { kind = "shop", id = it.id, count = it.count, min = it.min, price = it.price, ah = true, stage = stageNeed and (stageNeed[it.id] or 0),
                source = "Auction price " .. money(it.price) .. " each, " .. src .. ".",
                sub = function(got, left) return string.format("~%s each%s%s", money(it.price), it.source ~= "snapshot" and (" · " .. src) or "", left > 0 and got > 0 and (" · buy " .. left) or "") end }
            if ns.LeftToBuy(it, owned(it.id)) > 0 then ahLeft = ahLeft + 1 end
        end
    end
    if P.shopFocus then
        for i, r in ipairs(ahRows) do
            if r.id == P.shopFocus then table.remove(ahRows, i); r.focus = true; table.insert(ahRows, 1, r); break end
        end
        out[#out + 1] = { kind = "hint", text = "|cffffd100" .. ns.Tr(atAH and "At the auction now: click an item to search it. Check prices (or Auctionator's Scan) refreshes every price, and Craftify recalculates the route."
            or "Buy it at the auction: go to the Auction House, then press Check prices (or Auctionator's Scan). Craftify reads today's prices and recalculates the route.") .. "|r" }
    end
    local groups = ns.VendorGroups(list, ns.Faction(), ns.HereZone(), owned) -- the vendor stops: the hint below and part 2
    if #ahRows > 0 then
        local g = groups[1]
        if atAH and ahLeft == 0 and g then
            local names = {}
            for _, it in ipairs(g.items) do names[#names + 1] = itemName(it.id) .. " ×" .. it.count end
            out[#out + 1] = { kind = "hint", text = "|cff7fd17fAuction part done.|r Next: " .. g.name .. (g.npc ~= 0 and (" (" .. ns.ZoneName(g.zone) .. ")") or "") .. " — " .. table.concat(names, ", ") }
        end
        local sum = 0
        for _, r in ipairs(ahRows) do sum = sum + r.price * ns.LeftToBuy(r, owned(r.id)) end
        out[#out + 1] = { kind = "head", text = "At the auction" .. (sum > 0 and ("  ·  " .. money(sum)) or "") } -- To Auctionator lives on the top row only
        if ns.aucSent and ns.ExternalSource() == "Auctionator" then -- where the sent list is
            out[#out + 1] = { kind = "hint", text = "|cff9fd0ff" .. string.format(ns.Tr("List \"%s\" sent. At the auction open Auctionator's Shopping tab (bottom of the window), click the list, then Search."), ns.aucSent) .. "|r" }
        end
        for _, r in ipairs(ahRows) do
            out[#out + 1] = r
            local left = ns.LeftToBuy(r, owned(r.id))
            local src = left > 0 and plan.line == 333 and ns.DEMatSources and ns.DEMatSources(r.id, plan.ctx.live, plan.ctx.vendorOnly)
            local best = src and src[1]
            if best and best.per < r.price * 0.95 then
                local units = best.chance * best.avg
                out[#out + 1] = { kind = "hint", text = "|cff7fd17f" .. ns.Tr("Cheaper by disenchanting") .. ":|r "
                    .. string.format(ns.Tr("%d × %s at up to %s, disenchant them: %d%% for %s ×%s each, ~%s a unit instead of %s. The rest of what they give: sell it or use it."),
                        math.ceil(left / units), best.row.name, money(best.row.price), math.floor(best.chance * 100 + 0.5), itemName(r.id), ns.DERange(best.avg), money(best.per), money(r.price)) }
            end
        end
    end
    -- 2. vendors, grouped by where to go
    if #groups > 0 then
        out[#out + 1] = { kind = "head", text = "From a vendor" }
        for _, g in ipairs(groups) do
            out[#out + 1] = { kind = "vendor", group = g }
            for _, it in ipairs(g.items) do
                local total, mn = it.count, nil
                for _, x in ipairs(list) do if x.id == it.id then total, mn = x.count, x.min end end
                out[#out + 1] = { kind = "shop", id = it.id, count = total, min = mn, price = it.price, stage = stageNeed and (stageNeed[it.id] or 0),
                    source = g.npc == 0 and "Any trade supplies vendor in a capital city." or (g.name .. ", " .. ns.ZoneName(g.zone)),
                    sub = function(got, left)
                        local s = CraftifyDB.scanned[it.id] -- your auction check, for comparison (the vendor wins unless that's 10%+ cheaper)
                        return money(it.price) .. " each" .. (s and s[1] and (" · auction " .. money(s[1])) or "") .. (got > 0 and left > 0 and (" · buy " .. left) or "")
                    end }
            end
        end
    end
    -- 3. things you make on the way
    local made = {}
    for _, it in ipairs(list) do if it.source == "craft" then made[#made + 1] = it end end
    if #made > 0 then
        out[#out + 1] = { kind = "head", text = "Make on the way" }
        for _, it in ipairs(made) do
            out[#out + 1] = { kind = "shop", id = it.id, count = it.count, price = 0, source = "Craft it yourself first (" .. recipeName(it.spell) .. ").",
                sub = function() return "craft it yourself · materials are in the lists above" end }
        end
    end
    local missing = 0
    for _, it in ipairs(list) do if it.source == "none" then missing = missing + 1 end end
    if missing > 0 then out[#out + 1] = { kind = "hint", text = missing .. " material(s) have no price yet: open the Auction House and press Check prices." } end
    return out
end

local STANDING = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" } -- source codes = game reaction ids
local function factionName(id)
    local d = safe(C_Reputation.GetFactionDataByID, id)
    return (d and d.name) or (GetFactionInfoByID and safe(GetFactionInfoByID, id)) or (ns.FACTION_NAMES and ns.FACTION_NAMES[id]) or ("faction " .. id)
end
local function areaName(id) return safe(C_Map.GetAreaInfo, id) or (ns.AREA_NAMES and ns.AREA_NAMES[id]) or ("zone " .. id) end
local function npcName(id) local p = ns.NPC_PLACES[id]; return (p and p[1]) or (ns.NPC_NAMES and ns.NPC_NAMES[id]) or (ns.NPC_NAMES2 and ns.NPC_NAMES2[id]) or "(unknown vendor)" end

local RANK_TEXT = { elite = "elite", ["rare elite"] = "rare elite", boss = "boss", rare = "rare" }
local function dropText(d)
    local lvl = d[4] > 0 and (d[4] == d[5] and (" " .. d[4]) or (" " .. d[4] .. "–" .. d[5])) or ""
    local rank = RANK_TEXT[d[6]] and (RANK_TEXT[d[6]] .. lvl) or ("level" .. lvl)
    local pct = d[7] >= 100 and string.format("%.0f", d[7] / 100) or string.format("%.2g", d[7] / 100)
    return string.format("%s (%s)%s · %s%%", d[2], rank, d[3] ~= "" and (", " .. d[3]) or "", pct)
end

-- how to get a recipe: one short labelled line for the row ("Vendor: X · Drop: Y 2%"), full lines for the tooltip
local function sourceLines(e, plan, dropFirst)
    local lines, parts = {}, {}
    if e.rep then
        local s = (STANDING[e.rep[2]] or "") .. " with " .. factionName(e.rep[1])
        parts[#parts + 1] = "Rep: " .. s; lines[#lines + 1] = "Reputation: " .. s .. " (see the Reputation tab)"
    end
    local vend
    for k, v in ipairs(e.vendors) do
        lines[#lines + 1] = "Vendor: " .. npcName(v[1]) .. ", " .. areaName(v[2])
        if k == 1 then vend = "Vendor: " .. npcName(v[1]) .. " (" .. areaName(v[2]) .. ")" end
    end
    for k, q in ipairs(e.quests) do
        local title = C_QuestLog and safe(C_QuestLog.GetTitleForQuestID, q[1]) or (ns.QUEST_NAMES and ns.QUEST_NAMES[q[1]]) or ("quest " .. q[1])
        lines[#lines + 1] = "Quest: " .. title .. " (" .. areaName(q[2]) .. ")"
        if k == 1 then parts[#parts + 1] = "Quest: " .. title end
    end
    local drop
    if e.drops and not e.world then
        for k, d in ipairs(e.drops) do
            lines[#lines + 1] = "Drops from " .. dropText(d)
            if k == 1 then drop = "Drop: " .. dropText(d) end
        end
    elseif e.world then
        lines[#lines + 1] = "World drop: any mob around the recipe's level can drop it (rare)."
        drop = "World drop (any mob)"
    end
    local fd = e.item and ns.FDROPS and ns.FDROPS[e.item]
    if fd then for _, x in ipairs(fd) do if x[4] >= 50 then lines[#lines + 1] = string.format("Forever loot counts: %s, %.2g%% (%d loots seen)", x[2], x[3], x[4]) end end end
    if dropFirst then
        if drop then table.insert(parts, 1, drop) end
        if vend then parts[#parts + 1] = vend end
    else
        if vend then parts[#parts + 1] = vend end
        if drop then parts[#parts + 1] = drop end
    end
    local ap = e.item and plan.ctx.buy(e.item)
    if ap then
        lines[#lines + 1] = "On the auction ~" .. money(ap) .. "."
        parts[#parts + 1] = "AH ~" .. money(ap)
    end
    if e.kind == "vendor" and #e.vendors > 0 then lines[#lines + 1] = "Limited vendors sell a few at a time and restock slowly." end
    if e.favor then parts[#parts + 1] = e.favor .. " Merchant's Favor"; lines[#lines + 1] = "Also costs " .. e.favor .. " Merchant's Favor." end
    local how = table.concat(parts, " · ")
    local said = e.unclear and ns.CollectedSource and ns.CollectedSource(e.spell)
    if said then
        how = "|cff999999" .. said .. "|r"
        lines[#lines + 1] = string.format(ns.Tr("Where from (the game says): %s"), said)
    elseif e.unclear then
        how = "|cff999999Source being clarified|r"
        lines[#lines + 1] = "Source being clarified: it fills in when you open your profession window."
    elseif e.unavailable then
        how = "|cff999999No known source in Forever yet (maybe not in the game yet)|r"
        lines[#lines + 1] = "The game files have it, but no vendor, drop, quest or auction sale is known."
    end
    return how, lines
end

local function rareItems()
    local plan, out = ns.plan, {}
    out[#out + 1] = { kind = "toggle", value = P.rareFilter, set = function(v) P.rareFilter = v; P.offset = 0; P.Render() end,
                      options = { { key = "useful", label = "Near my skill" }, { key = "drop", label = "Drops" }, { key = "all", label = "All" } } }
    local skill, n = ns.state.skill, 0
    for _, e in ipairs(plan.rare) do
        local q = searchText
        local keep = not e.otherSide and (not e.rep or q ~= "")
        if q ~= "" then keep = keep and recipeName(e.spell):lower():find(q, 1, true) ~= nil end
        if P.rareFilter == "useful" and q == "" then keep = keep and not e.known and not e.unavailable and not e.unclear and e.skill <= skill + 25 and e.skill >= skill - 10
        elseif P.rareFilter == "drop" then keep = keep and (e.drops or e.world) and not e.unavailable end
        if keep then
            n = n + 1
            local how, lines = sourceLines(e, plan, P.rareFilter == "drop")
            out[#out + 1] = { kind = "rare", entry = e, how = how, lines = lines }
        end
    end
    if n == 0 then out[#out + 1] = { kind = "empty", text = searchText ~= "" and ('No recipe matches "' .. searchText .. '".') or P.rareFilter == "useful" and "No rare recipe near your skill. Try \"All\"." or "Nothing here for your side." } end
    return out
end

-- reputation: factions with recipes for this profession, your standing, how to earn it fast, and the recipes
local function standing(id)
    local d = safe(C_Reputation.GetFactionDataByID, id)
    if d and d.reaction then
        local lo, hi, cur = d.currentReactionThreshold or 0, d.nextReactionThreshold or 1, d.currentStanding or 0
        return d.name, d.reaction, cur - lo, math.max(1, hi - lo)
    end
    if GetFactionInfoByID then
        local name, _, st, lo, hi, cur = safe(GetFactionInfoByID, id)
        if name then return name, st, (cur or 0) - (lo or 0), math.max(1, (hi or 1) - (lo or 0)) end
    end
end
-- the Quest tab: the summary of the last finished quest, this quest's card, its objectives, what comes next
local function questSummaryText(s)
    if type(s.spent) ~= "number" or s.spent < 0 then -- an old purse-delta record: no guess, never negative
        return string.format(ns.Tr("|cff7fd17fQuest done: skill %d – %d.|r Spend estimate unavailable (an older record)."), s.from, s.to)
    end
    local diff = (s.estimate or 0) - (s.spent or 0)
    return string.format(ns.Tr("|cff7fd17fQuest done: skill %d – %d.|r Gold out of your purse: %s (the plan said %s)."), s.from, s.to, money(math.max(0, s.spent)), money(s.estimate or 0))
        .. " " .. (math.abs(diff) <= math.max(5000, (s.estimate or 0) * 0.15) and ns.Tr("About as planned.") -- small gaps are noise, not news
            or diff > 0 and string.format(ns.Tr("Saved against the plan: %s."), money(diff)) or string.format(ns.Tr("Over the plan by %s."), money(-diff)))
        .. ((s.owned or 0) > 0 and (" " .. string.format(ns.Tr("Used what you already had: %s."), money(s.owned))) or "")
        .. ((s.sold or 0) > 0 and (" " .. string.format(ns.Tr("This stage: spent %s, sold %s, net %s."), money(math.max(0, s.spent)), money(s.sold), money(math.max(0, s.spent - s.sold)))) or "")
end
ns.QuestSummaryText = questSummaryText -- the offline test
-- a later stage's steps in order: the rank, what to learn, what to buy and where (grouped by place), what to craft
local function stageSteps(f)
    local lines, k = {}, 0
    local function add(t) k = k + 1; lines[#lines + 1] = k .. ". " .. t end
    if f.rankCap then add(string.format(ns.Tr("train the %s rank at %s"), ns.Tr(ns.RANK_NAME[f.rankCap] or "next"), f.rankNpc and (f.rankNpc.name .. " (" .. at(f.rankNpc) .. ")") or "?")) end
    for _, l in ipairs(f.learn or {}) do
        if not l.pattern then add(string.format(ns.Tr("learn %s at %s"), recipeName(l.spell), l.npc and (l.npc.name .. " (" .. at(l.npc) .. ")") or "?")) end
    end
    local list = ns.Shopping(f.steps, ns.plan.ctx)
    for _, g in ipairs(ns.VendorGroups(list, ns.Faction(), ns.HereZone(), owned)) do
        local names = {}
        for _, it in ipairs(g.items) do names[#names + 1] = itemName(it.id) .. " ×" .. it.count end
        local where = g.npc ~= 0 and (g.name .. " (" .. tostring(ns.ZoneName(g.zone)) .. (g.x and string.format(" %d, %d", math.floor(g.x + 0.5), math.floor(g.y + 0.5)) or "") .. ")") or ns.Tr("a trade supplies vendor")
        add(string.format(ns.Tr("buy from %s: %s"), where, table.concat(names, ", ")))
    end
    local ah, farm = {}, {}
    for _, it in ipairs(list) do
        if it.source == "farm" then farm[#farm + 1] = itemName(it.id) .. " ×" .. it.count
        elseif it.source ~= "vendor" and it.source ~= "craft" then ah[#ah + 1] = itemName(it.id) .. " ×" .. it.count end
    end
    if ah[1] then add(string.format(ns.Tr("buy at the auction: %s"), table.concat(ah, ", "))) end
    if farm[1] then add(string.format(ns.Tr("farm: %s"), table.concat(farm, ", "))) end
    for _, l in ipairs(f.learn or {}) do if l.pattern then add(string.format(ns.Tr("learn the recipe from your bags: %s"), recipeName(l.spell))) end end
    for _, st in ipairs(f.steps) do add(string.format(ns.Tr("craft %s until skill %d"), recipeName(st.spell), st.to)) end
    return table.concat(lines, "\n")
end
-- the journey card: what leveling really cost from the skill Craftify first saw, and against the plain plan
local function journeyText(line)
    local j = ns.Journey and ns.Journey(line)
    if not j then return nil end
    local spent = ns.JourneyTotal(j)
    local parts = string.format(ns.Tr("auction %s, vendors %s, trainers %s"), money(j.ah or 0), money(j.vendor or 0), money(j.trainer or 0))
    if not j.done then
        local lt = ns.LedgerText and ns.LedgerText(line)
        return string.format(ns.Tr("Since skill %d (%s): spent %s so far (%s)."), j.from, date("%d.%m", j.t), money(spent), parts) .. (lt and ("\n" .. lt) or "")
    end
    local days = math.max(1, math.floor((j.done - j.t) / 86400 + 0.5))
    local txt = string.format(ns.Tr("Done: from skill %d to 300 in %d days. Spent %s (%s)."), j.from, days, money(spent), parts)
    if j.plain and j.plain > 0 then
        local d = j.plain - spent
        txt = txt .. " " .. string.format(ns.Tr("A plain plan for the same range: ~%s at today's prices."), money(j.plain))
            .. " " .. (d >= 0 and string.format(ns.Tr("You saved ~%s."), money(d)) or string.format(ns.Tr("That's ~%s more than the plain plan."), money(-d)))
    end
    local lt = ns.LedgerText and ns.LedgerText(line)
    return txt .. (lt and ("\n" .. lt) or "")
end
ns.JourneyText = journeyText -- the offline test
-- a fresh route on request: it drops the stage's commitment and starts from the bags
function ns.RecalcAsked()
    local sv = CraftifyCharDB.route and CraftifyCharDB.route[ns.plan and ns.plan.line or 0]
    if sv then sv.committed, sv.spells, sv.first = nil, nil, nil end
    ns.recalcWhy = "you asked"; ns.questCache = nil; ns.Recalc()
end
local function questItems()
    local out = {}
    if ns.TaskRows then ns.TaskRows(out) end -- your own tasks first, leveling or mastered (Profit.lua)
    if ns.WritQuestLink then ns.WritQuestLink(out, function() P.tab, P.offset = "writs", 0; P.Render() end) end -- your writs: one line, their quests in Writs
    local jdone = ns.plan and ns.Journey and ns.Journey(ns.plan.line)
    if jdone and jdone.done then -- the finish line: the real bill first
        out[#out + 1] = { kind = "head", text = "Your leveling, the real bill" }
        out[#out + 1] = { kind = "hint", text = "|cff7fd17f" .. journeyText(ns.plan.line) .. "|r" }
    end
    if not CraftifyDB.glossaryHidden then -- the words a first-time crafter doesn't know
        out[#out + 1] = { kind = "head", text = "New to professions? The words", button = "Hide", buttonW = 70,
            onButton = function() CraftifyDB.glossaryHidden = true; P.Render() end }
        out[#out + 1] = { kind = "hint", text = ns.Tr("Trainer: the NPC who teaches recipes and ranks. Recipe (pattern, plans): a craft you learn. Rank: every 75 points you train the next rank, or skill stops. Recipe colour: orange always gives a point, yellow usually, green rarely, grey never. Disenchanting: breaking a green item into enchanting materials (Enchanting only). Auction: buy materials from players in a capital. \"Real cost\" = what you buy minus what you sell back.") }
    end
    local last = CraftifyCharDB.questLast
    local q = ns.BuildQuest()
    if last and last.line == ns.plan.line and time() - (last.t or 0) < 3600 and (not q or math.abs(q.from - last.to) <= 1) then
        out[#out + 1] = { kind = "hint", h = 58, text = questSummaryText(last) }
    end
    if not q then
        if ns.state.max == 0 and ns.plan and ns.PrimarySlotsFull(ns.plan.line) then
            out[#out + 1] = { kind = "hint", h = 46, text = "|cffff5050" .. ns.Tr("Both primary profession slots are taken: unlearn one of them first to learn this one.") .. "|r" }
            return out
        end
        local gap = ns.plan and ns.plan.total.gaps[1] and ns.plan.total.gaps[1] <= ns.plan.from
        local m = not gap and ns.Mastered and ns.Mastered() -- the target reached: the cooldowns are the page (Cooldowns.lua)
        if m then ns.MasteredRows(out, m); return out end
        local first = ns.plan and ns.plan.steps[1]
        if ns.plan and ns.plan.line == ns.MINING and (gap or (first and first.from > ns.state.skill)) then
            if capRankRow(out) then return out end
            local g, to = ns.plan.total.gaps, first and first.from - 1 or ns.state.skill
            if gap then to = g[1]; for i = 2, #g do if g[i] == to + 1 then to = g[i] else break end end end
            if ns.state.max > 0 then to = math.min(to, ns.state.max - 1) end -- mining stops at the rank cap too
            out[#out + 1] = { kind = "empty", text = string.format(ns.Tr("Smelting gives no points at your skill. Mine ore veins up to %d, then smelting takes over again."), to + 1) }
            return out
        end
        out[#out + 1] = { kind = "empty", text = gap and "No usable recipe from your skill at today's prices: see Leveling (try \"Any recipe\" or Rare recipes)."
            or "Nothing to do: the route is done." }
        return out
    end
    ns.QuestTrack(q)
    if q.blocked then -- the next rank needs a character level you don't have yet: crafting past the cap gives nothing
        out[#out + 1] = { kind = "hint", h = 46, text = "|cffff5050" .. string.format(ns.Tr("Blocked: the %s rank needs level %d. Crafting past %d gives no skill until then."),
            ns.Tr(ns.RANK_NAME[q.blocked.cap] or "next"), q.blocked.level, q.blocked.at) .. "|r" }
    end
    local skills = math.max(0, q.to - q.from)
    local ch = q.chapter
    if ch then
        out[#out + 1] = { kind = "head", text = string.format(ns.Tr("Chapter \"%s\": %d - %d"), ns.Tr(ns.RANK_NAME[ch.to] or ""), ch.from, ch.to)
            .. (CraftifyCharDB.farm and ("  ·  " .. ns.Tr("own farm")) or ""),
            button = "Recalculate", buttonW = 100, onButton = function() ns.RecalcAsked() end } -- by hand, any time
    end
    -- a quest card like the game's: what this stage is about (its recipes), progress, reward
    local names = {}
    for _, st in ipairs(q.steps or {}) do
        local nm = recipeName(st.spell)
        if #names < 2 and nm ~= names[#names] then names[#names + 1] = nm end
    end
    out[#out + 1] = { kind = "hint", h = 72, text = (names[1] and ("|cffffffff" .. table.concat(names, " + ") .. "|r\n") or "")
        .. (q.stageN and ("|cffffd100" .. string.format(ns.Tr("Stage %d"), q.stageN) .. "|r  ·  ") or "") -- numbers fixed at the breakpoint
        .. string.format(ns.Tr("|cffffd100Quest: skill %d – %d|r  ·  %d of %d done. Top to bottom: this city first, then crafting."),
        math.max(1, q.from), q.to, q.total - q.open, q.total)
        .. "\n" .. string.format(ns.Tr("Reward: +%d skill. Gold to spend ~%s"), skills, money(q.estimate))
        .. ((q.ownedValue or 0) > 0 and string.format(ns.Tr(" (already yours: %s)"), money(q.ownedValue)) or "") }
    if ns.Paused() then
        out[#out + 1] = { kind = "hint", text = "|cffffd100" .. ns.Tr("Paused: no arrow, messages or new commitments.") .. "|r  |cff9fd0ff" .. ns.Tr("Click: resume.") .. "|r",
            onClick = function() ns.SetPaused(false) end }
    end
    local pu = CraftifyCharDB.purse -- why the first plan chose Balanced (until you pick a mode yourself)
    if type(pu) == "table" and pu.mode == "balanced" and pu.line == q.line and not CraftifyDB.modeChosen and ns.RouteMode() == "balanced" then
        out[#out + 1] = { kind = "hint", text = "|cffa8977a" .. string.format(ns.Tr("Balanced: your gold covers about %d%% of the fast route"), pu.pct or 0) .. "|r" }
    end
    local hs = ns.HintSlot and ns.HintSlot(q) -- one optional hint at a time (Quest.lua)
    if hs then out[#out + 1] = { kind = "hint", text = "|cff9fd0ff" .. hs.text .. "|r", hintKey = hs.key } end
    local fixed, fixedFrom = nil, nil
    if ns.CommitLeft then fixed, fixedFrom = ns.CommitLeft() end
    if fixed then -- why the list doesn't change while you buy and craft (Core.lua: per stage, no time limit)
        out[#out + 1] = { kind = "hint", text = "|cff9fd0ff" .. string.format(ns.Tr("Route fixed for this stage (%d-%d)"), fixedFrom or q.from, fixed) .. "|r  "
                              .. ns.Tr("Click: recalculate the route from what you have."), button = ns.Tr("Recalculate"),
                          onClick = function() ns.RecalcAsked() end } -- offered, never forced
    end
    if ns.plan and ns.plan.line == 333 and ns.plan.noDE then -- what disenchanting saves on the whole route
        local m, w = ns.plan.money, ns.plan.noDE
        local saves = w.net - (m.net - (m.rank or 0) + (m.bags or 0) + (m.farm or 0)) -- both before ranks, bags and own farm
        if saves > 0 then
            out[#out + 1] = { kind = "hint", text = "|cff7fd17f" .. ns.Tr("Disenchanting on the route") .. ":|r "
                .. string.format(ns.Tr("saves ~%s on the way to %d. The plan above already counts it."), money(saves), ns.plan.to) }
        end
    end
    if ns.plan.line == 333 and CraftifyDB.enchantBtn == true then -- the secure button next to Enchant (a setting, off by default)
        out[#out + 1] = { kind = "hint", text = "|cff9fd0ff" .. ns.Tr("Enchanting the same item for skill: use \"Enchant, no question\" above the Create button. Click: enchant; click again: Yes to replace.") .. "|r" }
        ns.Try("enchant button", ns.EnchantButtonUpdate)
    end
    if q.rankTrip then -- at the cap, the rank's trainer elsewhere: shop here, then the trip
        out[#out + 1] = { kind = "hint", text = "|cffffd100" .. string.format(ns.Tr("First buy everything here, then travel to %s (%s) to learn %s and craft there"),
            q.rankTrip.npc.name or "?", at(q.rankTrip.npc), ns.Tr(ns.RANK_NAME[q.rankTrip.cap] or "next")) .. "|r" }
    elseif q.trip then -- errands in a far zone: shop here, one trip through the zones, craft there, come back
        local zs = {}
        for i, z in ipairs(q.trip.zones) do zs[i] = ns.ZoneName(z) end
        out[#out + 1] = { kind = "hint", text = "|cffffd100" .. string.format(ns.Tr("First buy everything here, then one trip: %s. Learn and craft there, then back to %s"),
            table.concat(zs, " > "), ns.ZoneName(q.trip.back)) .. "|r" .. (q.trip.sec and (" · " .. ns.TripCard(q.trip)) or "") }
    end
    if (q.fastExtra or 0) >= 100 then -- Fast mode: what the speed costs against Budget (Quest.lua)
        out[#out + 1] = { kind = "hint", text = "|cffa8977a" .. string.format(ns.Tr("Fast: ~+%s vs Budget for this stage"), money(q.fastExtra)) .. "|r" }
    end
    local doneAt = 0 -- (the Done fold goes here, between the card and the work, filled after the loop)
    local rec = type(CraftifyCharDB.quest) == "table" and CraftifyCharDB.quest[q.line]
    local stamps = type(rec) == "table" and type(rec.doneAt) == "table" and rec.doneAt or {}
    local folded, grace, now = {}, false, time()
    for i, o in ipairs(q.objectives) do -- done rows past the 8 s grace leave their place for the fold; sales and keeps never
        local t = o.done and not o.keep and o.kind ~= "sell" and o.kind ~= "collect" and stamps[ns.QuestKey(o)]
        if t and (t == 0 or now - t >= ns.DONE_GRACE) then folded[#folded + 1] = { o = o, t = t, i = i } elseif t then grace = true end
    end
    if grace and not rawget(P, "graceTimer") and C_Timer and C_Timer.After then -- a row in its grace: one redraw when it ends
        P.graceTimer = true
        C_Timer.After(ns.DONE_GRACE + 0.1, function() P.graceTimer = nil; if P:IsShown() and P.tab == "quest" then P.Render() end end)
    end
    local isFolded = {}
    for _, d in ipairs(folded) do isFolded[d.o] = true end
    doneAt = #out + 1
    local cap, nMain, moreAt, hidden = ns.ROW_MAX - math.min(3, #folded), 0, nil, 0 -- <= 12 visible rows (optional sections folded)
    out[#out + 1] = { kind = "head", text = "Objectives", button = CraftifyCharDB.track and "Untrack" or "Track", buttonW = 80,
        onButton = function() CraftifyCharDB.track = not CraftifyCharDB.track; P.Render(); if ns.TrackerUpdate then ns.TrackerUpdate() end end,
        tipTitle = "Track", tipText = "Track: the quest's open objectives in a small list on your screen, like the game's quest tracker." }
    local onWay, waiting = false, {}
    for _, o in ipairs(q.objectives) do if o.kind == "mail" or o.kind == "bank" then waiting[o.id] = true end end
    local groups, headed = ns.LearnGroups(q), {}
    if CraftifyCharDB.track == nil then CraftifyCharDB.track = true end -- the tracker on after your first look
    local nSell, sellHead, kept = 0, false, {} -- kept: rows held for later steps, their own section
    for _, o in ipairs(q.objectives) do if o.kind == "sell" then if o.keep then kept[#kept + 1] = o else nSell = nSell + 1 end end end
    local sellOpen = P.sellOpen; if sellOpen == nil then sellOpen = q.bagsShort and true or false end
    for _, o in ipairs(q.objectives) do
        if o.keep then -- (listed under "Kept for later steps" below)
        elseif o.kind == "sell" and not sellHead then -- an optional sales section at the very bottom, folded by default
            sellHead = true
            out[#out + 1] = { kind = "head", text = string.format(ns.Tr("Optional: sell leftovers (%d)"), nSell) .. (q.bagsShort and ns.Tr(" — frees bag slots") or "")
                    .. ((q.ahGain or 0) > 0 and string.format(ns.Tr(" — auction is worth +%s for these"), money(q.ahGain)) or ""),
                button = sellOpen and "Hide" or "Show", onButton = function() P.sellOpen = not sellOpen; P.Render() end }
        end
        if o.kind == "collect" and not onWay then
            onWay = true
            out[#out + 1] = { kind = "head", text = "Collect on the way: for the next stages", tipTitle = "Collect on the way",
                tipText = "Leveling your character too? Keep these when they drop and put them in the bank: the next stages use them. Monsters that drop them carry a bag icon. Buy the rest later if you're short." }
        end
        local g = groups[o]
        local show = not isFolded[o] and not ((o.kind == "ah" or o.kind == "vendor") and o.done and waiting[o.id]) and (o.kind ~= "sell" or sellOpen)
        if show and o.kind ~= "sell" and not o.keep then
            nMain = nMain + 1
            if nMain > cap and not rawget(P, "rowsAll") then show, hidden, moreAt = false, hidden + 1, moreAt or #out + 1 end
        end
        if g and not headed[g] and show then
            headed[g] = true
            out[#out + 1] = { kind = "head", text = string.format(ns.Tr("At %s (%s): learn %d"), g.npc.name, at(g.npc), #g) }
        end
        if show then
            local plain = ns.Budget(questText(o, g ~= nil)):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            out[#out + 1] = { kind = "qobj", o = o, short = g ~= nil, h = ns.PlainLen(plain) > 62 and 40 or nil }
        end
    end
    if hidden > 0 or (rawget(P, "rowsAll") and nMain > cap) then -- the rest of the work behind one row
        table.insert(out, moreAt or #out + 1, { kind = "head", text = rawget(P, "rowsAll") and string.format(ns.Tr("All %d rows"), nMain) or string.format(ns.Tr("%d more rows"), hidden),
            button = rawget(P, "rowsAll") and "Hide" or "Show all", buttonW = 80, onButton = function() P.rowsAll = not rawget(P, "rowsAll"); P.Render() end })
    end
    if folded[1] then -- "Done (N)": the last 3, "+K earlier", Show all
        table.sort(folded, function(a, b) if a.t ~= b.t then return a.t > b.t end return a.i < b.i end)
        local n, rows = #folded, {}
        rows[1] = { kind = "head", text = string.format(ns.Tr("Done (%d)"), n) .. ((n > 3 and not rawget(P, "doneAll")) and ("  ·  " .. string.format(ns.Tr("+%d earlier"), n - 3)) or ""),
            button = n > 3 and (rawget(P, "doneAll") and "Hide" or "Show all") or nil, buttonW = 80, onButton = function() P.doneAll = not rawget(P, "doneAll"); P.Render() end }
        for k, d in ipairs(folded) do if k <= 3 or rawget(P, "doneAll") then rows[#rows + 1] = { kind = "qobj", o = d.o, had = d.t == 0 } end end
        for k = #rows, 1, -1 do table.insert(out, doneAt, rows[k]) end
    end
    if kept[1] then -- held for later steps: folded, no "sell"; short of bag room it says what holds the slots
        local slots, from = 0, math.huge
        for _, o in ipairs(kept) do slots = slots + (ns.SlotsFor and ns.SlotsFor(o.id, o.need) or 1); from = math.min(from, o.keep) end
        out[#out + 1] = { kind = "head", text = string.format(ns.Tr("Kept for later steps (%d)"), #kept)
            .. (q.bagsShort and string.format(ns.Tr(" — bags almost full: %d slots hold mats for %d+"), slots, from) or ""),
            button = P.keepOpen and "Hide" or "Show", onButton = function() P.keepOpen = not P.keepOpen; P.Render() end }
        for _, o in ipairs(P.keepOpen and kept or {}) do out[#out + 1] = { kind = "qobj", o = o } end
    end
    if (q.skipped or 0) > 0 then
        out[#out + 1] = { kind = "hint", text = "|cff9fd0ff" .. string.format(ns.Tr("Skipped steps: %d (click: bring them back)"), q.skipped) .. "|r",
            onClick = function() ns.SetSkipped(nil); P.Render(); if ns.TrackerUpdate then ns.TrackerUpdate() end end }
    end
    if ns.CooldownQuestRows then ns.CooldownQuestRows(out, q) end -- optional cooldown unlocks, under the work (Cooldowns.lua)
    local n = q.next
    if n then
        local who = n.npc and (n.npc.name .. " (" .. at(n.npc) .. ")") or "?"
        local deb = n.kind == "de" and ns.RECIPES[n.spell].de
        out[#out + 1] = { kind = "hint", h = 40, text = deb and string.format(ns.Tr("Next quest: from skill %d disenchant greens of item level %d-%d (they need that skill)."), n.at, deb.lo, deb.max)
            or n.kind == "rank"
            and (string.format(ns.Tr("Next quest: from skill %d train the %s rank from %s."), n.at, ns.Tr(ns.RANK_NAME[n.cap] or "next"), who)
                .. (n.level and (" |cffff5050" .. string.format(ns.Tr("(needs level %d)"), n.level) .. "|r") or ""))
            or string.format(ns.Tr("Next quest: from skill %d learn %s from %s."), n.at, recipeName(n.spell), who),
            onClick = q.future and q.future[1] and function() P.openStage = P.openStage ~= q.future[1].from and q.future[1].from or nil; P.Render() end }
    end
    -- Enchanting: disenchant greens from your bags for skill (Forever: a point each up to 20, rarer to 60)
    local deStep = false
    for _, s in ipairs(q.steps or {}) do if ns.RECIPES[s.spell].de then deStep = true end end
    if deStep then
        out[#out + 1] = { kind = "hint", text = "|cff7fd17f" .. ns.Tr("How to disenchant") .. ":|r "
            .. ns.Tr("any green (uncommon) armour or weapon will do: on the auction look in Armour or Weapons, quality Uncommon, item level as in the quest (it is in the item's tooltip). Your own greens count too, bound ones as well. Cast Disenchant from your spellbook, then click the item in your bags.") }
        out[#out + 1] = { kind = "hint", text = "|cff7fd17f" .. ns.Tr("Good to know") .. ":|r "
            .. ns.Tr("the auction's level filter is the level needed to wear it, about 5 below the item level: for items of level 5-20 set 1-15. Nothing under the price limit? Skip it: after Check prices the route switches to crafting if that is cheaper. The dust the route needs stays; the quest tells you which leftovers to sell. Disenchant the wands you make instead of selling them.") }
    end
    if ns.plan and ns.plan.line == 333 and ns.DisenchantCandidates and not deStep then
        local skill = ns.state.skill or 0
        local cands = skill < 60 and ns.DisenchantCandidates(skill) or {}
        if cands[1] then
            local names = {}
            for i = 1, math.min(3, #cands) do names[i] = cands[i].name end
            out[#out + 1] = { kind = "hint", text = "|cff7fd17f" .. ns.Tr("Disenchant first") .. ":|r "
                .. string.format(ns.Tr("%d green items in your bags give ~%d skill for free (%s). Below 20 every disenchant is a point; the dust and essences go into the next steps."),
                    #cands, math.floor(ns.DisenchantPoints(skill, #cands) + 0.5), table.concat(names, ", ") .. (#cands > 3 and ", ..." or "")) }
        end
    end
    -- free skill from what you already have (spare stock, beyond this stage): a hint with a click to the recipe
    for _, u in ipairs(q.useStock or {}) do
        out[#out + 1] = { kind = "hint", h = 34, text = "|cff7fd17f" .. ns.Tr("Use what you have") .. ":|r " .. string.format(ns.Tr("%s: %d crafts from your own stock, ~%d skill for free"), recipeName(u.spell), u.crafts, u.points),
            onClick = function() selectRecipe(u.spell) end, craftSpell = u.spell }
    end
    -- the stages after this one: what each teaches and needs, to farm or put aside ahead
    if q.future and q.future[1] then
        out[#out + 1] = { kind = "head", text = "Further along the route", tipTitle = "Further along the route",
            tipText = "The next stages: what you'll learn and what they need. Farm or buy ahead if you like; what you already have is counted." }
        for _, f in ipairs(q.future) do
            local parts = { string.format(ns.Tr("|cffffd100Skill %d - %d|r"), f.from, f.to) }
            if f.rankCap then parts[#parts + 1] = string.format(ns.Tr("rank \"%s\" from %s"), ns.Tr(ns.RANK_NAME[f.rankCap] or "next"), f.rankNpc and (f.rankNpc.name .. " (" .. ns.ZoneName(f.rankNpc.zone) .. ")") or "?") end
            for _, l in ipairs(f.learn) do
                parts[#parts + 1] = l.pattern and string.format(ns.Tr("recipe: %s"), recipeName(l.spell))
                    or string.format(ns.Tr("learn %s from %s"), recipeName(l.spell), l.npc and l.npc.name or "?")
            end
            local mats = {}
            table.sort(f.mats, function(a, b) return a.count > b.count end)
            for k = 1, math.min(4, #f.mats) do
                local m = f.mats[k]
                mats[#mats + 1] = itemName(m.id) .. " " .. m.count .. (m.own > 0 and (" (" .. string.format(ns.Tr("have %d"), math.min(m.own, m.count)) .. ")") or "")
                    .. (m.farm and (" |cff7fd17f" .. ns.Tr("farm") .. "|r") or "")
            end
            if #f.mats > 4 then mats[#mats + 1] = "+" .. (#f.mats - 4) end
            local txt = table.concat(parts, "  ·  ") .. (mats[1] and ("\n|cffa8977a" .. ns.Tr("Needs: ") .. "|r" .. table.concat(mats, ", ")) or "")
            local open = P.openStage == f.from
            out[#out + 1] = { kind = "hint", h = 50, text = txt .. "  |cff9fd0ff" .. ns.Tr(open and "(click: hide the steps)" or "(click: the steps)") .. "|r",
                onClick = function() P.openStage = (P.openStage ~= f.from) and f.from or nil; P.Render() end }
            if open then out[#out + 1] = { kind = "hint", text = stageSteps(f) } end
        end
    end
    return out
end
ns.QuestItems = questItems -- the offline test (the text budget)
-- the Profit page: prices' age + the best pick on top, then ready / learn-to-earn / old-price sections
function ns.ProfitToAuctionator(p) -- the idea's materials for "make N" into Auctionator's Shopping list
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if not (api and api.CreateShoppingList and api.ConvertToSearchString) then print("|cffffd100Craftify:|r " .. ns.Tr("Auctionator isn't loaded: use the Shopping tab here.")); return end
    local r = ns.RECIPES[p.spell]
    local terms = {}
    local crafts = math.ceil(p.make / math.max(1, p.yield))
    for k = 1, #r[10], 2 do
        local id, n = r[10][k], r[10][k + 1] * crafts
        if not ns.Vendor(id, ns.Faction()) then
            local ok, s = pcall(api.ConvertToSearchString, "Craftify", { searchString = safe(C_Item.GetItemNameByID, id) or itemName(id), isExact = true, quantity = n })
            if ok and type(s) == "string" then terms[#terms + 1] = s end
        end
    end
    if terms[1] and pcall(api.CreateShoppingList, "Craftify", "Craftify Profit", terms) then
        print("|cffffd100Craftify:|r " .. string.format(ns.Tr("Auctionator shopping list \"%s\": %d items up to %d. It searches them now on its Shopping tab."), "Craftify Profit", #terms, p.make))
    end
end
local function profitItems()
    local out, line = {}, ns.plan and ns.plan.line or ns.state.line
    if not line then out[#out + 1] = { kind = "empty", text = "Pick a profession first." }; return out end
    local ideas = ns.ProfitIdeas(line, ns.state.skill or 1)
    local age = ns.ProfitPriceAge()
    local fresh = {}
    for _, p in ipairs(ideas) do if not p.stale and not p.learn then fresh[#fresh + 1] = p end end
    local best = fresh[1]
    local top = string.format(ns.Tr("|cffffd100Profit · %s|r  ·  prices: %s"), ns.Tr(ns.LINE_NAMES[line] or ""), age and ago(age) or ns.Tr("none checked yet"))
    local arbTop = ns.ProfitArbHeader and ns.ProfitArbHeader(line, ns.state.skill or 1, best) -- buy on the AH, sell to a vendor (Profit.lua)
    if arbTop then top = top .. "\n" .. arbTop
    elseif best then
        top = top .. "\n" .. (best.daily and string.format(ns.Tr("Best now: %s, make %d, +%s a craft, ~%s a day (%s)."), recipeName(best.spell), best.make, money(best.each), money(best.daily),
            ns.Tr("at the auction")) or string.format(ns.Tr("Best now: %s, make %d, +%s a craft, ~%s an hour (%s)."), recipeName(best.spell), best.make, money(best.each), money(best.perHour),
            ns.Tr("to a vendor")))
    else
        top = top .. "\n" .. ns.Tr("Nothing clearly profitable at fresh prices. Check prices at the Auction House (or run Auctionator's scan); vendor-safe ideas show below when they exist.")
    end
    out[#out + 1] = { kind = "hint", h = 50, text = top }
    local sections = {
        { "Ready to craft", function(p) return not p.stale and not p.learn end },
        { "Learn to earn", function(p) return not p.stale and p.learn end },
        { "Old prices: check them first", function(p) return p.stale end },
    }
    for _, sec in ipairs(sections) do
        local n = 0
        for _, p in ipairs(ideas) do
            if sec[2](p) and n < 8 then
                if n == 0 then out[#out + 1] = { kind = "head", text = sec[1] } end
                n = n + 1
                out[#out + 1] = { kind = "profit", p = p }
            end
        end
    end
    if ns.ArbitrageRows then ns.ArbitrageRows(out, line, ns.state.skill or 1) end
    if #ideas == 0 then out[#out + 1] = { kind = "empty", text = "No profitable crafts at today's prices for this profession." } end
    return out
end
ns.STANDING_ALL = STANDING
P.repOpen, P.questsOpen = {}, {}
local oursCache = {}
local function repItems()
    local plan, out = ns.plan, {}
    local groups, order = {}, {}
    for _, e in ipairs(plan.rare) do
        if e.rep and not e.otherSide and (searchText == "" or recipeName(e.spell):lower():find(searchText, 1, true)) then
            local id = e.rep[1]
            if not groups[id] then groups[id] = {}; order[#order + 1] = id end
            table.insert(groups[id], e)
        end
    end
    if #order == 0 then out[1] = { kind = "empty", text = searchText ~= "" and "Nothing matches your search." or "No reputation recipes for this profession on your side." }; return out end
    table.sort(order, function(a, b) return #groups[a] > #groups[b] end)
    if next(P.repOpen) == nil then P.repOpen[order[1]] = true end
    local mine = ns.Faction()
    for _, id in ipairs(order) do
        local info = ns.FACTIONS and ns.FACTIONS[id] or {}
        if not (info.side and info.side ~= mine and not (mine == "H" and info.horde)) then -- WoW's Lua 5.1 has no goto
        local real = (mine == "H" and info.horde) or id -- the Horde earns the twin faction (same recipes)
        local name, st, cur, max = standing(real)
        name = name or (ns.FACTION_NAMES and ns.FACTION_NAMES[real]) or info.name or factionName(id)
        local open = P.repOpen[id]
        out[#out + 1] = { kind = "faction", id = id, name = name, st = st, cur = cur, max = max, count = #groups[id], open = open,
                          toggle = function() P.repOpen[id] = not P.repOpen[id] or nil; P.Render() end, info = info }
        if open then
            if info.locked then out[#out + 1] = { kind = "hint", text = "|cffff7f50Not available yet:|r " .. info.locked } end
            local vend = (mine == "H" and info.vendorH) or info.vendor
            if info.fast or vend then
                local short = info.fast and (info.fast:match("^(.-[%.;])%s") or info.fast)
                if short then
                    local text = "|cffffd100Fastest:|r " .. short
                    out[#out + 1] = { kind = "hint", text = text, h = 22 + 13 * math.ceil(#short / 58) }
                end
                local pinInfo = (mine == "H" and info.pinH) or info.pin
                if vend then
                    out[#out + 1] = { kind = "vendor", group = { npc = -1, name = pinInfo and pinInfo[1] or (vend:match("^(.-)%s*,") or vend:match("^(.-)%s+—") or vend),
                        zone = pinInfo and pinInfo[2] or "", x = pinInfo and pinInfo[3], y = pinInfo and pinInfo[4], full = vend } }
                end
            end
            local mine, quests = ns.Faction(), {}
            if not oursCache[plan.line] then
                local t = {}
                for _, r in pairs(ns.RECIPES) do if r[1] == plan.line and r[2] > 0 and ns.ITEMS[r[2]] then t[ns.ITEMS[r[2]][1]] = true end end
                oursCache[plan.line] = t
            end
            local ours = oursCache[plan.line]
            for _, q in ipairs(ns.REP_QUESTS and (ns.REP_QUESTS[real] or ns.REP_QUESTS[id]) or {}) do
                if q[5] == "N" or q[5] == mine then quests[#quests + 1] = q end
            end
            -- work orders ("Craftsman's Writ: <item>") for things your profession makes come first
            local function mineWrit(q) local item = q[2]:match("^Craftsman's Writ: (.+)$"); return item and ours[item] and 1 or 0 end
            table.sort(quests, function(a, b)
                if mineWrit(a) ~= mineWrit(b) then return mineWrit(a) > mineWrit(b) end
                if a[3] ~= b[3] then return a[3] > b[3] end
                return a[1] < b[1]
            end)
            if #quests > 0 then
                out[#out + 1] = { kind = "head", text = "Quests (+reputation)" }
                local showAll = P.questsOpen[id]
                for k = 1, showAll and #quests or math.min(5, #quests) do out[#out + 1] = { kind = "quest", q = quests[k], mine = mineWrit(quests[k]) == 1 } end
                if #quests > 5 then
                    out[#out + 1] = { kind = "head", text = showAll and "Show fewer quests" or ("Show " .. (#quests - 5) .. " more quests"), open = showAll and true or false,
                                      onClick = function() P.questsOpen[id] = not showAll or nil; P.Render() end }
                end
            elseif not info.fast then
                out[#out + 1] = { kind = "hint", text = "No quests give this reputation; it comes from killing its enemies or turning in items." }
            end
            out[#out + 1] = { kind = "head", text = "Recipes" }
            table.sort(groups[id], function(a, b) if a.rep[2] ~= b.rep[2] then return a.rep[2] < b.rep[2] end return a.skill < b.skill end)
            for _, e in ipairs(groups[id]) do
                local need = e.rep[2]
                local ok = st and st >= need
                local how = (ok and "|cff7fd17f" or "|cffff7f50") .. (STANDING[need] or "?") .. "|r needed"
                local _, lines = sourceLines(e, plan)
                if e.favor then how = how .. " · " .. e.favor .. " Merchant's Favor" end
                if e.vendors[1] then how = how .. " · " .. npcName(e.vendors[1][1]) .. ", " .. areaName(e.vendors[1][2]) end
                out[#out + 1] = { kind = "rare", entry = e, how = how, lines = lines }
            end
        end
        end
    end
    if #out == 0 then out[1] = { kind = "empty", text = "No reputation recipes for this profession on your side." } end
    return out
end

local legacyCache
P.legacyOpen = {}
local SINGLE = { [1] = 75, [75] = 150, [150] = 225, [225] = 300 }
local function costItems()
    local plan, out = ns.plan, {}
    local jj = ns.Journey and ns.Journey(plan.line)
    local jt = jj and (jj.done or ns.JourneyTotal(jj) > 0 or (jj.soldVendor or 0) + (jj.soldAH or 0) > 0) and journeyText(plan.line) -- nothing yet: no line
    if jt then
        out[#out + 1] = { kind = "head", text = "Your leveling, the real bill" }
        out[#out + 1] = { kind = "hint", h = 50, text = "|cff9fd0ff" .. jt .. "|r" }
    end
    out[#out + 1] = { kind = "head", text = ns.Tr(ns.LINE_NAMES[plan.line]) .. ": what leveling costs today" }
    out[#out + 1] = { kind = "cost", header = true, label = "Range" }
    local m = plan.money
    out[#out + 1] = { kind = "cost", label = plan.from .. "–" .. plan.to .. " (you)", cash = m.cash, net = m.net, crafts = plan.total.crafts, me = true,
                      legacy = plan.to == 150 or plan.to == 225 or plan.to == 300 }
    local totalRow
    for _, rw in ipairs(plan.costs) do
        local single, total = SINGLE[rw.from] == rw.to, rw.from == 1 and rw.to == 300
        if (single or total) and not (rw.from == plan.from and rw.to == plan.to) then
            local to = rw.to
            local tipText = "From scratch, as a new character would (only starting recipes known). Click: plan up to " .. to .. "."
            if rw.noDE and rw.noDE > rw.cost then -- Enchanting: what disenchanting saves on this range
                tipText = ns.Tr(tipText) .. "\n" .. string.format(ns.Tr("With disenchanting greens from the auction. Without it: %s net (%s to spend)."), money(rw.noDE), money(rw.noDECash or 0))
            end
            local row = { kind = "cost", label = total and "1–300 total" or (rw.from .. "–" .. to), cash = rw.spend, net = rw.cost, crafts = rw.crafts,
                          legacy = to == 150 or to == 225 or to == 300, onClick = function() ns.SetTarget(to) end, tipText = tipText }
            if total then totalRow = row else out[#out + 1] = row end
        end
    end
    if totalRow then out[#out + 1] = totalRow end
    local gd = plan.costs.plain
    local mine = totalRow and totalRow.net
    if gd and mine then -- the same 1-300 by the plain plan (no Craftify), priced today the same way
        local diff = gd.net - mine
        out[#out + 1] = { kind = "hint", text = "|cff7fd17f" .. ns.Tr("Compared with a plain plan") .. ":|r "
            .. string.format(ns.Tr("1-300 by a plain plan at today's prices (the newest trainer recipe each time, every material bought): ~%s. Craftify: ~%s."), money(math.max(0, gd.net)), money(math.max(0, mine)))
            .. (diff > 0 and string.format(ns.Tr(" You save %s."), money(diff)) or "")
            .. (gd.unknown > 0 and string.format(ns.Tr(" %d points of the plain plan can't be priced."), gd.unknown) or "") }
    end
    if plan.line == 333 then -- what disenchanting saves, range by range
        local parts = {}
        for _, rw in ipairs(plan.costs) do
            if (SINGLE[rw.from] == rw.to or (rw.from == 1 and rw.to == 300)) and rw.noDE and rw.noDE > rw.cost then
                parts[#parts + 1] = string.format("%d–%d: %s", rw.from, rw.to, money(rw.noDE - rw.cost))
            end
        end
        if parts[1] then
            out[#out + 1] = { kind = "hint", text = "|cff7fd17f" .. ns.Tr("Disenchanting saves") .. ":|r " .. table.concat(parts, "  ·  ")
                .. "  " .. ns.Tr("(the costs above already count it: buying cheap greens, disenchanting them, using or selling the dust)") }
        end
    end
    legacyCache = legacyCache or {}
    local ctx -- a tier is planned only when you open it (7 professions x 3 tiers cost ~200 ms in one frame)
    for i, rg in ipairs({ { 1, 150 }, { 150, 225 }, { 225, 300 } }) do
        local tier = legacyCache[i] or { from = rg[1], to = rg[2] }
        legacyCache[i] = tier
        if P.legacyOpen[rg[2]] and not tier.rows then
            ctx = ctx or ns.Memo(ns.Ctx(true))
            local rows = {}
            for _, line in ipairs(ns.LINES) do
                if line ~= 185 and line ~= 129 then
                    local steps = ns.LevelPlan(line, rg[1], rg[2], ctx)
                    local mm = ns.AddRanks(ns.PlanMoney(steps, ctx), line, rg[1] == 1 and 0 or rg[1], rg[2])
                    rows[#rows + 1] = { line = line, cash = mm.cash, net = mm.net, worst = mm.worst }
                end
            end
            table.sort(rows, function(x, y) return x.worst < y.worst end)
            tier.rows = rows
        end
    end
    for _, tier in ipairs(legacyCache) do
        local open = P.legacyOpen[tier.to]
        out[#out + 1] = { kind = "head", text = string.format("Cheapest Legacy point at skill %d (%d–%d)", tier.to, tier.from, tier.to), open = open and true or false,
                          tipTitle = "Legacy points", tipText = "Reaching 150, 225 and 300 in a crafting profession gives 1 Legacy point each, for your whole account. These are the professions where that step costs least today. Click to show them.",
                          onClick = function() P.legacyOpen[tier.to] = not open or nil; P.Render() end }
        if open then
            for k = 1, math.min(3, #(tier.rows or {})) do
                local l = tier.rows[k]
                out[#out + 1] = { kind = "cost", label = ns.LINE_NAMES[l.line], cash = l.cash, net = l.net, crafts = "", legacy = true,
                                  onClick = function() ns.Select(l.line) end,
                                  tipText = "Worst case " .. money(l.worst) .. " if nothing sells at the auction. A new profession needs a free profession slot (2 per character). Click: plan it." }
            end
        end
    end
    return out
end
-- all professions at a glance: yours (to the next rank and to 300 from your skill), the others from scratch
local overviewCache, warming -- warming: the login warm-up plans only your own professions (the others when the page opens)
local function overviewItems()
    local skills, key = {}, ""
    local sks = {}
    for _, line in ipairs(ns.LINES) do
        local s, mx = ns.Skill(line)
        skills[line], sks[line] = s, s .. "/" .. tostring(mx)
        key = key .. sks[line] .. ","
    end
    local fishSkill = ns.FishSkill()
    -- prices in the key too (or a scan would never refresh it): the newest saved auction check + the price version
    local stamp = 0
    for _, sc in pairs(CraftifyDB.scanned or {}) do if type(sc) == "table" and (sc[2] or 0) > stamp then stamp = sc[2] end end
    local pkey = stamp .. ":" .. tostring(ns.pricesVersion) .. ":" .. tostring(CraftifyDB.sellMode)
    key = key .. fishSkill .. pkey
    if not overviewCache or overviewCache.key ~= key or overviewCache.pending then
        local mine, others = {}, {}
        local ctx, fresh = ns.Memo(ns.Ctx()), ns.Memo(ns.Ctx(true)) -- memo: one recipe costed once per call, not once per pass of the planner
        -- only the profession whose skill moved is planned again, not all eight on every skill-up
        local rowOf = overviewCache and overviewCache.pkey == pkey and overviewCache.rowOf or {}
        -- one new plan per call (each takes ~60 ms): the first open planned all nine at once and froze the game for a
        -- second. The rest show "…" and follow frame by frame (the caller re-renders); the login warm-up fills them early
        local budget, pending, pendingMine = 1, false, false
        for _, line in ipairs(ns.LINES) do
            local s = skills[line]
            local kept = rowOf[line] and rowOf[line].s == sks[line] and rowOf[line].row
            if kept then
                if s > 0 then mine[#mine + 1] = kept else others[#others + 1] = kept end
            elseif budget <= 0 or (warming and s == 0) then
                pending, pendingMine = true, pendingMine or s > 0
                local wait = { kind = "prof", line = line, me = s > 0 or nil, a = "…", sort = s > 0 and -s or math.huge,
                               sub = s > 0 and string.format("Skill %d / %d", s, (select(2, ns.Skill(line)))) or "not learned  ·  1–300" }
                if s > 0 then mine[#mine + 1] = wait else others[#others + 1] = wait end
            elseif s > 0 then
                budget = budget - 1
                local cap = ns.DefaultTarget(s)
                local mx = select(2, ns.Skill(line))
                local toRank = s < 300 and ns.AddRanks(ns.PlanMoney((ns.LevelPlan(line, s, cap, ctx)), ctx), line, mx, cap) or nil
                local toMax = cap >= 300 and toRank or s < 300 and ns.AddRanks(ns.PlanMoney((ns.LevelPlan(line, s, 300, ctx)), ctx), line, mx, 300) or nil -- the same plan when the next cap is 300
                mine[#mine + 1] = { kind = "prof", line = line, me = true, sub = string.format("Skill %d / %d", s, mx),
                    a = toRank and (string.format("to %d: ", cap) .. money(math.max(0, toRank.net))) or "300 · done",
                    b = toMax and cap < 300 and ("to 300: " .. money(math.max(0, toMax.net))) or nil,
                    tipText = toMax and ("Net cost at today's prices (spend minus what selling the crafts brings back). To 300 you spend " .. money(toMax.cash) .. ".") or nil, sort = -s }
            else
                budget = budget - 1
                local m = ns.AddRanks(ns.PlanMoney((ns.LevelPlan(line, 1, 300, fresh)), fresh), line, 0, 300)
                others[#others + 1] = { kind = "prof", line = line, sub = "not learned  ·  1–300", a = "net " .. money(math.max(0, m.net)), b = "spend " .. money(m.cash),
                    tipText = "Need now " .. money(m.cash) .. " (materials and recipes). Back from selling the crafts ~" .. money(m.back) .. ". After selling it costs you " .. money(m.net) .. ". From scratch, as a new character would; a new profession needs a free slot (2 per character).", sort = m.cash }
            end
            local row = s > 0 and mine[#mine] or others[#others]
            if row.a ~= "…" then rowOf[line] = { s = sks[line], row = row } end
        end
        table.sort(mine, function(x, y) return x.sort < y.sort end)
        table.sort(others, function(x, y) return x.sort < y.sort end)
        local fish = { kind = "prof", line = ns.FISHING, me = fishSkill > 0, sub = fishSkill > 0 and string.format("Skill %d", fishSkill) or "not learned",
                       a = "~" .. ns.FishCatches(math.max(1, fishSkill), 300) .. " fish to 300", b = "free", tipText = "Costs nothing but time: the Fishing page shows where to fish." }
        overviewCache = { key = key, pkey = pkey, rowOf = rowOf, mine = mine, others = others, fish = fish, pending = pending or nil, pendingMine = pendingMine or nil }
        if pending and C_Timer then C_Timer.After(0, function() if P:IsShown() and P.overview then P.Render() end end) end
    end
    local c, out = overviewCache, {}
    out[#out + 1] = { kind = "head", text = "Your professions  ·  today's prices" }
    for _, r in ipairs(c.mine) do out[#out + 1] = r end
    out[#out + 1] = c.fish
    if ns.CooldownOverview then ns.Try("cooldowns", ns.CooldownOverview, out) end -- every character's cooldowns (Cooldowns.lua)
    if #c.others > 0 then
        out[#out + 1] = { kind = "head", text = "Not learned  ·  1–300 from scratch" }
        for _, r in ipairs(c.others) do out[#out + 1] = r end
    end
    out[#out + 1] = { kind = "hint", text = "Click a profession (or open its window) to see its route. Gold = what you need up front; net = after selling the crafts." }
    return out
end
ns.OverviewItems = overviewItems -- the offline test
do
    local pricesChanged = ns.PricesChanged
    ns.PricesChanged = function() legacyCache = nil; overviewCache = nil; pricesChanged() end
end
-- after login, out of combat and with the panel shut, the overview is planned one profession a second: the first open
-- then finds it ready instead of planning it on the spot
local function warmOverview()
    if P:IsShown() then return end -- open: its own renders plan the rest frame by frame
    if InCombatLockdown() then return C_Timer.After(5, warmOverview) end
    warming = true
    local ok = ns.Try("overview warm-up", overviewItems) -- a plan that throws must not retry every second
    warming = false
    if ok and overviewCache and overviewCache.pendingMine then C_Timer.After(1, warmOverview) end
end
do
    local w = CreateFrame("Frame")
    w:RegisterEvent("PLAYER_ENTERING_WORLD")
    w:SetScript("OnEvent", function(self) self:UnregisterAllEvents(); if C_Timer then C_Timer.After(8, warmOverview) end end)
end

-- ---------- render ----------
local renderNow, layoutRows
function P.Render()
    local ok, err = pcall(renderNow)
    if not ok then ns.LogError("ui", err) end
end
-- the offset changed and nothing else: lay the same rows out again (the wheel, the scroll bar)
function P.Scroll()
    if not (P:IsShown() and rawget(P, "lastItems") and rawget(P, "listTop")) then return P.Render() end
    local ok, err = pcall(layoutRows, P.lastItems)
    if not ok then ns.LogError("ui", err) end
end
function renderNow()
    if not P:IsShown() then return end
    local st, plan = ns.state, ns.plan
    for i, b in ipairs(P.tabs) do
        local on = b.key == P.tab
        ns.PaintSeg(b, on)
        -- the Reputation label went blank now and then (cause not found offline): put it back, and keep what we saw
        local cur = b.text:GetText()
        if cur == nil or cur == "" then
            if not CraftifyDB.tabBlank then
                local w = b.text.GetStringWidth and b.text:GetStringWidth()
                CraftifyDB.tabBlank = { t = time(), tab = b.key, lang = ns.Lang(), font = ns.FontKey and ns.FontKey(), text = tostring(cur), w = w, shown = b.text:IsShown(), alpha = b.text:GetAlpha() }
            end
            b.text:SetText(TABS[i][2])
        end
    end
    local items
    -- the Professions book open and no recipe window: the overview of all professions
    -- unless you picked a profession from it yourself
    local book, pf = _G.ProfessionsBookFrame, _G.ProfessionsFrame
    local cp = pf and rawget(pf, "CraftingPage")
    if cp and type(cp.IsShown) ~= "function" then cp = nil end
    local recipeView = pf and pf:IsShown() and (not cp or cp:IsShown()) -- Forever: one window, the recipe page or the list of professions
    if P.mode == "dock" and P.host == pf and cp then
        if P.lastView ~= recipeView then P.lastView = recipeView; P.picked = false end -- the page changed: the window decides again
        if not rawget(P, "picked") then P.overview = not recipeView end
    elseif not rawget(P, "picked") and (P.mode == "book" or (book and book:IsShown() and not recipeView)) then P.overview = true end
    ns.SetPanelArt(P, not P.overview and st.line or nil)
    P.all:SetText(P.overview and (ns.LINE_NAMES[st.line] and "Back" or "All") or "All")
    if P.overview then
        P.portrait:SetTexture(BOOK_ICON); P.title:SetText("Professions"); P.sub:SetText("What leveling costs today")
        P.money:Hide(); P.bar:Hide(); P.sell:Hide(); P.check:Hide(); P.price:SetText("")
        for _, b in ipairs(P.tabs) do b:Hide() end
        for _, mk in ipairs(P.marks) do mk:Hide() end
        items = overviewItems()
    elseif st.line == ns.FISHING then
        local skill, max, mod = ns.FishSkill()
        P.portrait:SetTexture(safe(C_Spell.GetSpellTexture, 7620) or 136245); P.title:SetText("Fishing")
        P.sub:SetText(skill > 0 and string.format("Skill %d / %d", skill, max) .. (mod > 0 and string.format("  (+%d)", mod) or "") or "Not learned · planning from 1")
        P.money:Show(); P.bar:Show(); P.sell:Hide(); P.check:Hide(); P.mWarn:Hide(); P.safer:Hide()
        for _, b in ipairs(P.tabs) do b:Hide() end
        for _, mk in ipairs(P.marks) do mk:Show() end
        P.bar:SetValue(skill)
        P.goal:ClearAllPoints(); P.goal:SetPoint("CENTER", P.bar, "LEFT", BAR_W * st.target / 300, 0)
        P.goalFill:ClearAllPoints(); P.goalFill:SetPoint("LEFT", P.bar, "LEFT", BAR_W * skill / 300, 0)
        P.goalFill:SetWidth(math.max(1, BAR_W * (st.target - skill) / 300))
        local s = math.max(1, skill)
        local toRank, toMax = ns.FishCatches(s, math.max(s, st.target)), ns.FishCatches(s, 300)
        P.mLabel:SetText(string.format("FISH TO CATCH  ·  %d – %d", s, st.target))
        P.mBig:SetText("~" .. toRank .. " fish")
        P.mLine:SetText(skill >= 300 and "300 · done" or string.format("~%d to 300  ·  about %.0f h at 2 fish a minute", toMax, toMax / 120))
        P.price:SetText("Catch data: classic world database + Forever zone skills.")
        items = fishItems()
        items[#items + 1] = { kind = "head", text = "Other professions", button = "Pick", onButton = function() st.line = nil; ns.plan = nil; P.offset = 0; P.Render() end }
    elseif not plan then
        P.portrait:SetTexture(MEDIA .. "craftify_icon"); P.title:SetText("Craftify"); P.sub:SetText("Pick a profession to plan")
        P.money:Hide(); P.bar:Hide(); P.price:SetText(""); P.check:Hide(); P.sell:Hide()
        for _, b in ipairs(P.tabs) do b:Hide() end
        for _, mk in ipairs(P.marks) do mk:Hide() end
        items = { { kind = "empty", picker = true, text = "Open a profession window, or pick a profession below to see the cheapest way to level it at today's prices." } }
    else
        P.money:Show(); P.bar:Show(); P.sell:Show()
        for _, b in ipairs(P.tabs) do b:Show() end
        for _, mk in ipairs(P.marks) do mk:Show() end
        P.portrait:SetTexture(safe(C_Spell.GetSpellTexture, LINE_SPELL[plan.line]) or 134400)
        P.title:SetText(ns.LINE_NAMES[plan.line])
        P.sub:SetText(st.skill > 0 and string.format("Skill %d / %d", st.skill, st.max) or "Not learned · planning from 1")
        P.sell:SetText(ns.Tr(CraftifyDB.sellMode == "vendor" and "Sell: vendor only" or CraftifyDB.sellMode == "ah" and "Sell: auction + vendor" or "Sell: vendor, orders at AH"))
        P.bar:SetValue(st.skill)
        P.goal:ClearAllPoints(); P.goal:SetPoint("CENTER", P.bar, "LEFT", BAR_W * st.target / 300, 0)
        P.goalFill:ClearAllPoints(); P.goalFill:SetPoint("LEFT", P.bar, "LEFT", BAR_W * st.skill / 300, 0)
        P.goalFill:SetWidth(math.max(1, BAR_W * (st.target - st.skill) / 300))
        for i, cap in ipairs(ns.RANK_CAPS) do P.marks[i].text:SetTextColor(cap == st.target and 0.3 or 0.8, cap == st.target and 0.95 or 0.72, cap == st.target and 0.9 or 0.5) end
        local m = plan.money
        -- the headline is what leveling this range really costs; spend and the
        -- money coming back go on the line below
        P.mLabel:SetText(string.format("NET COST  ·  %d – %d", plan.from, plan.total.reach or plan.to) .. ((plan.total.reach or plan.to) < plan.to and "  (then no recipe)" or ""))
        local total = m.net + (m.bags or 0) -- the whole range, what's already in your bags included: buying doesn't shrink it
        P.mBig:SetText((total >= 0 and money(total, 16) or ("+" .. money(-total, 16) .. " profit")) .. (#plan.total.gaps > 0 and "+" or ""))
        local secs = 0
        for _, s in ipairs(plan.steps) do if not s.afterGap then secs = secs + ns.CraftSeconds(s.spell, s.crafts) end end
        P.mLine:SetText("spend ~" .. money(m.cash) .. "  ·  ~" .. money(m.back) .. " back by selling  ·  " .. plan.total.crafts .. " crafts (" .. ns.Duration(secs) .. ")"
            .. ((m.bags or 0) > 0 and ("  ·  already yours " .. money(m.bags)) or ""))
        P.mWarn:SetShown(m.ahShare > 0.5 or #plan.total.gaps > 0)
        if #plan.total.gaps > 0 then warnTex:SetVertexColor(1, 0.45, 0.2) else warnTex:SetVertexColor(1, 1, 1) end
        local vo = plan.vendorOnly
        P.safer:SetShown(vo ~= nil and vo.cash < m.cash * 0.8)
        if vo then P.safer.text:SetText("Safer: " .. money(vo.cash) .. " ›") end
        local scan = ns.scan
        local busyScan = scan.running or ns.auctionatorScanning
        P.scanDot:SetShown(busyScan and true or false)
        if busyScan and P.scanDot.anim and not P.scanDot.anim:IsPlaying() then P.scanDot.anim:Play() end
        if scan.running then P.price:SetText(string.format("|cff7fd17fChecking the auction %d/%d…|r", scan.done, scan.total) .. ((scan.fromA or 0) > 0 and string.format("  |cffa8977a(%d from Auctionator's scan)|r", scan.fromA) or ""))
        elseif ns.auctionatorScanning then P.price:SetText("|cff7fd17fAuctionator is scanning the auction…|r Craftify picks the prices up when it's done.")
        elseif CraftifyDB.auctionatorAt and (not plan.priceAge or CraftifyDB.auctionatorAt >= plan.priceAge - 5) then P.price:SetText("Prices: Auctionator's scan, " .. ago(CraftifyDB.auctionatorAt))
        elseif plan.priceAge then P.price:SetText("Prices: your auction check, " .. ago(plan.priceAge))
        elseif ns.ExternalSource() then P.price:SetText("Prices: " .. ns.ExternalSource() .. ". For today's, run Auctionator's Scan auction house: Craftify picks them up by itself.")
        else -- cold start: no auction price bundled, estimates until the first scan
            P.price:SetText("|cffff8c4dPrices: estimated at 4x the vendor price until your first scan. " .. ((AuctionHouseFrame and AuctionHouseFrame:IsShown()) and "Press Check prices." or "Check today's at the Auction House.")) end
        local atAH = AuctionHouseFrame and AuctionHouseFrame:IsShown()
        P.check:SetShown((atAH or P.tab == "writs") and true or false); P.check:SetEnabled(not scan.running)
        do -- pulse: at the auction, nothing running, no check of this tab's prices in the last minutes (yours or Auctionator's)
            local now, mine = time(), P.checkedAt[P.tab == "writs" and "writs" or "plan"]
            local fresh = (mine and now - mine < ns.FRESH_SEC) or (CraftifyDB.auctionatorAt and now - CraftifyDB.auctionatorAt < ns.FRESH_SEC)
            local pulse = atAH and not busyScan and not fresh and true or false
            if pulse ~= P.check.pulsing then
                P.check.pulsing = pulse
                P.check.glow:SetShown(pulse)
                if pulse then P.check.glow.anim:Play() else P.check.glow.anim:Stop() end
            end
        end
        local build = ({ profit = profitItems, quest = questItems, route = routeItems, shop = shopItems, rep = repItems,
                         writs = writItems, rare = rareItems })[P.tab] or costItems
        -- a crash while building a tab shows its message instead of a blank panel, and is kept for the next look
        local ok, res = pcall(build)
        if ok and (P.tab == "quest" or P.tab == "route") and ns.RouteBanner then ns.Try("banner", ns.RouteBanner, res) end -- the route banner (RouteChange.lua)
        if ok then items = res else
            ns.LogError("render " .. tostring(P.tab), res); CraftifyDB.lastRenderError = { tostring(res), time(), P.tab }
            items = { { kind = "empty", text = "Craftify error on this tab (please send a screenshot): " .. tostring(res) } }
        end
    end
    local searching = (P.tab == "rare" or P.tab == "rep") and plan ~= nil
    P.search:SetShown(searching)
    local bottom = P.tabs[1]:IsShown() and 48 or 14 -- no tabs (overview, fishing, picker): the list takes their room
    -- Writs and Reputation don't need the skill bar and the gold card: only the price line, the list moves up
    local compact = plan ~= nil and not P.overview and st.line ~= ns.FISHING and (P.tab == "writs" or P.tab == "rep" or P.tab == "quest" or P.tab == "profit")
    P.bar:SetShown(not compact and P.bar:IsShown()); P.money:SetShown(not compact and P.money:IsShown())
    for _, mk in ipairs(P.marks) do mk:SetShown(not compact and mk:IsShown()) end
    local top = ((P.overview or (not plan and st.line ~= ns.FISHING)) and 72) or (compact and 98) or TOP_H
    if P.top ~= top then
        P.top = top
        P.price:ClearAllPoints(); P.price:SetPoint("TOPLEFT", 28, -(top - 30))
        P.check:ClearAllPoints(); P.check:SetPoint("TOPRIGHT", -26, -(top - 31))
        P.search:ClearAllPoints(); P.search:SetPoint("TOPLEFT", 30, -top + 2)
    end
    if P.searching ~= searching or P.listBottom ~= bottom or P.listTop ~= top then
        P.searching, P.listBottom, P.listTop = searching, bottom, top
        P.list:ClearAllPoints(); P.list:SetPoint("TOPLEFT", 24, -(top + (searching and 24 or 0))); P.list:SetPoint("BOTTOMRIGHT", -38, bottom + 2)
        P.scrollHint:ClearAllPoints(); P.scrollHint:SetPoint("BOTTOMRIGHT", -34, bottom - 6)
    end
    -- hint cards grow with their text
    if not rawget(P, "measure") then
        P.measure = fs(P, "GameFontHighlightSmall"); P.measure:SetWordWrap(true); P.measure:SetAlpha(0)
        P.measure:SetPoint("TOPLEFT", UIParent, "BOTTOMRIGHT", 100, -100) -- off screen, measuring only
    end
    local lw = P.list:GetWidth()
    lw = (type(lw) == "number" and lw > 200) and lw or (W - 62)
    P.measure:SetWidth(lw - 20) -- the card's text: 10 px in from each side
    for _, d in ipairs(items) do
        if d.kind == "hint" and d.text and not d.measured then
            P.measure:SetText(ns.Tr(d.text))
            local th = P.measure:GetStringHeight()
            local min = d.h or KINDS.hint.h
            if type(th) == "number" and th + 16 > min then d.h = math.ceil(th + 16) end
            d.measured = true
        end
    end
    P.lastItems = items -- scrolling re-lays these out without building the tab again
    local view = P.overview and "overview" or P.tab
    if rawget(P, "lastView2") ~= view then -- a new tab: the list fades in (cheap: one alpha animation on the list frame)
        if rawget(P, "lastView2") ~= nil then P.listFade:Stop(); P.listFade:Play() end
        P.lastView2 = view
    end
    layoutRows(items)
end
function layoutRows(items)
    if ns.ProfOverlayHide then ns.ProfOverlayHide(true) end -- the secure cover never outlives its row
    local top, bottom = P.listTop, P.listBottom
    -- lay out from the offset until the list is full
    local avail = P:GetHeight() - top - bottom - (P.searching and 24 or 0)
    for _, pool in pairs(pools) do pool.was, pool.used = pool.used, 0 end -- rows are reused in place; leftovers hide below
    local fit, acc = 0, 0
    for k = #items, 1, -1 do
        local d = items[k]; acc = acc + (d.h or KINDS[d.kind].h) + 3
        if acc > avail then break end
        fit = fit + 1
    end
    P.offset = math.max(0, math.min(P.offset, #items - fit))
    local y, shown = 0, 0
    P.lastRows = {} -- what was drawn, in order (the offline dump reads it)
    for i = P.offset + 1, #items do
        local d = items[i]
        local K = KINDS[d.kind]
        local h = d.h or K.h
        if y + h > avail and shown > 0 then break end
        local f = row(d.kind, K.make)
        f:ClearAllPoints(); f:SetPoint("TOPLEFT", P.list, "TOPLEFT", 0, -y); f:SetPoint("RIGHT", P.list, "RIGHT", 0, 0); f:SetHeight(h)
        f:SetAlpha(1)
        local ok, err = pcall(K.fill, f, d)
        if not ok then ns.LogError("ui", err) end
        f.hl:SetShown(rawget(f, "innerClick") ~= nil)
        P.lastRows[#P.lastRows + 1] = { kind = d.kind, frame = f, d = d }
        y, shown = y + h + 3, shown + 1
    end
    for _, pool in pairs(pools) do for i = pool.used + 1, pool.was or 0 do pool[i]:Hide() end end
    local hidden = #items - P.offset - shown
    P.scrollHint:SetText(hidden > 0 and string.format("%d more below", hidden) or "")
    local scrolls = P.offset > 0 or hidden > 0
    P.maxOffset = math.max(0, #items - fit)
    P.track:SetShown(scrolls); P.thumb:SetShown(scrolls)
    if scrolls then
        local total, th = #items, P.track:GetHeight()
        local size = math.max(30, th * shown / total)
        P.thumb:ClearAllPoints(); P.thumb:SetHeight(size)
        P.thumb:SetPoint("TOP", P.track, "TOP", 0, -(th - size) * P.offset / math.max(1, P.maxOffset))
    end
end
ns.On(function() P.Render() end)

-- ---------- where the panel lives ----------
local function dockTo(frame, mode, tab)
    P.mode, P.host = mode, frame
    local at = CraftifyDB.dock and CraftifyDB.dock[mode]
    P:ClearAllPoints() -- default clears the profession window's side tabs (they stick out ~36 px)
    P:SetPoint("TOPLEFT", frame, "TOPRIGHT", at and at[1] or (mode == "dock" and 40 or 2), at and at[2] or 0)
    P:SetHeight(math.max(560, math.min(700, frame:GetHeight())))
    -- not enough room right of the window: shrink a little (the screen edge would push it back over the side tabs)
    local screenR, hostR = safe(UIParent.GetRight, UIParent), safe(frame.GetRight, frame)
    local room = type(screenR) == "number" and type(hostR) == "number" and screenR - hostR - (at and at[1] or 40) or W
    local u = ns.UserScale("panel") -- your zoom (corner grip) counts in the room it needs
    local fit = (room > 0 and room < W * u) and math.max(0.8, room / (W * u)) or 1
    P.baseScale = fit; P:SetScale(fit * u)
    if tab then P.tab = tab; P.offset = 0 end
    P:Show(); P.Render()
end

function ns.ShowAlone(keepFishing)
    if not P:IsShown() then panelSound(true) end -- opened by you (/craftpath, the addon drawer)
    P.mode = "alone"; P.baseScale = 1; P:SetScale(ns.UserScale("panel"))
    local at = CraftifyDB.dock and CraftifyDB.dock.alone
    P:ClearAllPoints(); P:SetPoint("CENTER", UIParent, "CENTER", at and at[1] or 200, at and at[2] or 0); P:SetHeight(600)
    if not keepFishing then P.overview, P.picked = true, false end -- /craftpath opens "Every profession"; a click picks one
    P:Show(); P.Render()
end

-- a small tab on the profession window to bring the panel back after closing it
local reopen = CreateFrame("Button", "CraftifyReopen", UIParent, "UIPanelButtonTemplate")
reopen:SetSize(90, 22); reopen:SetText("Craftify"); reopen:Hide()
reopen:SetScript("OnClick", function()
    panelSound(true)
    P.closedNow = false
    local pf = professionWindow()
    if pf and pf:IsShown() then dockTo(pf, "dock") end
    reopen:Hide()
end)

local hooked = {}
local function hookWindow(frame, onShow, onHide)
    if not frame or hooked[frame] then return end
    hooked[frame] = true
    frame:HookScript("OnShow", function() pcall(onShow, frame) end)
    frame:HookScript("OnHide", function() pcall(onHide, frame) end)
    if frame:IsShown() then pcall(onShow, frame) end
end

local function bookShow(book)
    if InCombatLockdown() or P.closedNow or CraftifyDB.autoProf == false then return end -- Settings: not by itself
    local pf = _G.ProfessionsFrame
    if pf and pf:IsShown() then return end -- a recipe window is open: it wins
    P.overview, P.picked = true, false; P.offset = 0
    dockTo(book, "book")
end
local function bookHide() P.picked = false; if P.mode == "book" then P:Hide(); P.overview = false end end
-- the book may be opened by the game's toggle before our OnShow hook exists: catch the toggle too
if hooksecurefunc then
    pcall(hooksecurefunc, "ToggleProfessionsBook", ns.Guard("hook book", function()
        local book = _G.ProfessionsBookFrame
        if book and book:IsShown() then pcall(bookShow, book) end
    end))
end
local function profShow(pf)
    if InCombatLockdown() then return end
    if P.tab == "writs" then P.tab = "route" end -- back from the auction: the profession window opens on Leveling
    if pf ~= _G.ProfessionsFrame then -- not the recipe window (Forever can hand us the book here): the overview
        if P.closedNow or CraftifyDB.autoProf == false then return end
        P.overview, P.picked = true, false; P.offset = 0
        dockTo(pf, "book"); return
    end
    P.overview = false
    ns.MarkListStart()
    if P.closedNow or CraftifyDB.autoProf == false then P.ShowReopen(); return end -- Settings "Opens by itself": only the button
    dockTo(pf, "dock")
end
function P.ShowReopen()
    local pf = professionWindow()
    if not pf or not pf:IsShown() then return end
    reopen:ClearAllPoints(); reopen:SetPoint("TOPLEFT", pf, "TOPRIGHT", 40, -30); reopen:Show()
end
local function profHide() P.closedNow = false; reopen:Hide(); ns.MarkListStop(); if P.mode == "dock" then P:Hide() end end
-- at the Auction House the panel waits for its button, like Auctionator
-- the house pill in the chosen theme
local ahButton = ns.MakeButton(UIParent, "CraftifyAHButton")
ahButton:SetSize(104, 24); ahButton:SetFrameStrata("HIGH"); ahButton:Hide()
do
    local logo = ahButton:CreateTexture(nil, "OVERLAY"); logo:SetSize(16, 16); logo:SetPoint("LEFT", 6, 0)
    logo:SetTexture(MEDIA .. "craftify_icon")
    ahButton.text:ClearAllPoints(); ahButton.text:SetPoint("LEFT", logo, "RIGHT", 4, 0); ahButton.text:SetPoint("RIGHT", -6, 0)
    ahButton:SetText("Craftify")
end
ahButton:SetScript("OnClick", function(_, how)
    local f = AuctionHouseFrame
    local byYou = how ~= "auto" -- opened with the auction window: the auction already made its sound
    if P:IsShown() and P.mode == "ah" then if byYou then panelSound(false) end; P:Hide()
    elseif f and f:IsShown() and not InCombatLockdown() then
        if byYou then panelSound(true) end
        -- the auction: your last crafting profession on Shopping, never Fishing; none yet = all professions
        if (not ns.plan or ns.state.line == ns.FISHING) and CraftifyCharDB.lastLine then ns.Select(CraftifyCharDB.lastLine) end
        P.overview = ns.plan == nil; P.picked = not P.overview
        dockTo(f, "ah", "writs") -- the auction: today's orders; no profession yet = all professions
    end
end)
tip(ahButton, function()
    GameTooltip:AddLine("Craftify")
    GameTooltip:AddLine("Your shopping list for the route and Check prices. Click again to hide.", 1, 1, 1, true)
    GameTooltip:AddLine("Drag: move the button.", 0.5, 1, 0.5)
end)
local function ahShow(f)
    -- above the AH's top-right corner; where you dragged it wins.
    -- Settings > Reset window clears CraftifyDB.dock, and with it this spot
    local at = CraftifyDB.dock and CraftifyDB.dock.ahButton
    ahButton:ClearAllPoints(); ahButton:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", at and at[1] or -4, at and at[2] or 2); ahButton:Show()
    if CraftifyDB.autoAH ~= false and not (P:IsShown() and P.mode == "ah") and not InCombatLockdown() then pcall(ahButton:GetScript("OnClick"), ahButton, "auto") end -- open on Writs, quietly
end
ahButton:SetMovable(true); ahButton:SetClampedToScreen(true); ahButton:RegisterForDrag("LeftButton")
ahButton:SetScript("OnDragStart", function(b) b:StartMoving() end)
ahButton:SetScript("OnDragStop", function(b)
    b:StopMovingOrSizing()
    local f = AuctionHouseFrame
    if not f then return end
    local v = { b:GetRight(), b:GetBottom(), f:GetRight(), f:GetTop(), b:GetEffectiveScale(), f:GetEffectiveScale() }
    for i = 1, 6 do if type(v[i]) ~= "number" then return end end
    CraftifyDB.dock = CraftifyDB.dock or {} -- from the AH's top-right corner, in the button's own units
    local at = { (v[1] * v[5] - v[3] * v[6]) / v[5], (v[2] * v[5] - v[4] * v[6]) / v[5] }
    CraftifyDB.dock.ahButton = at
    b:ClearAllPoints(); b:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", at[1], at[2]) -- stays with the AH when it moves
end)
local function ahHide()
    ahButton:Hide()
    if P.mode ~= "ah" then return end
    local pf = professionWindow()
    if pf and pf:IsShown() and not P.closedNow then profShow(pf) else P:Hide() end
end

-- outline the NOW recipe in the game's recipe list (checked twice a second while the window is open)
do -- (a block: its locals don't count against the file's 200)
local listMarks = setmetatable({}, { __mode = "k" }) -- our textures, never fields on Blizzard's rows
local markWant
local function markRecipeRow(fr) -- one function for every tick (no closure per tick)
    local data = fr.GetElementData and fr:GetElementData()
    local d = data and data.GetData and data:GetData()
    local id = d and d.recipeInfo and d.recipeInfo.recipeID
    local m = listMarks[fr]
    if not m then
        m = fr:CreateTexture(nil, "OVERLAY"); m:SetTexture(HILITE); m:SetBlendMode("ADD")
        m:SetAllPoints(); m:SetVertexColor(1, 0.8, 0.3, 0.9)
        listMarks[fr] = m
    end
    m:SetShown(markWant ~= nil and id == markWant)
end
local function markList()
    local pf = _G.ProfessionsFrame
    local list = pf and pf:IsShown() and pf.CraftingPage and pf.CraftingPage.RecipeList
    local box = list and list.ScrollBox
    if not (box and box.ForEachFrame) then return end
    markWant = nil
    if ns.plan then for _, st in ipairs(ns.plan.steps) do if st.to > ns.state.skill then markWant = st.spell; break end end end
    box:ForEachFrame(markRecipeRow)
end
local markTicker
function ns.MarkListStart()
    if markTicker then return end
    markTicker = C_Timer.NewTicker(0.5, function()
        local pf = _G.ProfessionsFrame
        if pf and pf:IsShown() and not InCombatLockdown() then pcall(markList) end
    end)
end
function ns.MarkListStop() if markTicker then markTicker:Cancel(); markTicker = nil end end
end

-- ---------- the quest tracker on your screen (like the game's quest tracker): the open objectives ----------
local QT = CreateFrame("Button", "CraftifyTracker", UIParent)
QT:SetSize(280, 40); QT:SetMovable(true); QT:SetClampedToScreen(true); QT:RegisterForDrag("LeftButton"); QT:Hide()
QT:SetScript("OnDragStart", function(self) if not InCombatLockdown() then self:StartMoving() end end)
QT:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local x, y = self:GetLeft(), self:GetTop()
    if x and y then CraftifyDB.trackerPos = { x, y } end
end)
QT.title = fs(QT, "GameFontNormal"); QT.title:SetPoint("TOPLEFT", 0, 0); QT.title:SetWidth(280); QT.title:SetJustifyH("LEFT")
QT.body = fs(QT, "GameFontHighlightSmall"); QT.body:SetPoint("TOPLEFT", QT.title, "BOTTOMLEFT", 6, -4); QT.body:SetWidth(274)
QT.body:SetJustifyH("LEFT"); QT.body:SetWordWrap(true); QT.body:SetSpacing(3)
QT:RegisterForClicks("LeftButtonUp", "RightButtonUp")
QT:SetScript("OnClick", function(_, button)
    if button == "RightButton" then ns.SetPaused(not ns.Paused()); return end -- pause / resume
    P.tab = "quest"; P.overview, P.picked = false, true; ns.ShowAlone(true)
end)
tip(QT, function() GameTooltip:AddLine("Craftify"); GameTooltip:AddLine("Click: open the quest. Right-click: pause or resume. Drag: move it.", 1, 1, 1) end)
-- the title folds the list like the game's quest tracker: click = collapse / expand, remembered
QT.fold = CreateFrame("Button", nil, QT); QT.fold:SetPoint("TOPLEFT", QT.title, "TOPLEFT", 0, 2); QT.fold:SetPoint("BOTTOMRIGHT", QT.title, "BOTTOMRIGHT", 0, -2)
QT.fold:RegisterForDrag("LeftButton")
QT.fold:SetScript("OnDragStart", function() if not InCombatLockdown() then QT:StartMoving() end end)
QT.fold:SetScript("OnDragStop", function() QT:GetScript("OnDragStop")(QT) end)
QT.fold:SetScript("OnClick", function() CraftifyDB.trackerCollapsed = not CraftifyDB.trackerCollapsed or nil; ns.TrackerUpdate() end)
tip(QT.fold, function() GameTooltip:AddLine("Craftify"); GameTooltip:AddLine("Click: fold or unfold the list. Drag: move it.", 1, 1, 1) end)
ns.AddScaleGrip(QT, "tracker", 0) -- Theme.lua: the corner shows on hover, drag it to zoom the tracker
function ns.TrackerUpdate()
    local q = CraftifyCharDB and CraftifyCharDB.track and ns.plan and ns.BuildQuest()
    -- the target reached (Alchemy 300/300): the tracker carries the cooldowns instead (Cooldowns.lua)
    local m = (not q or q.open == 0) and CraftifyCharDB and CraftifyCharDB.track and ns.Mastered and ns.Mastered()
    local lines = m and ns.MasteredTrackerLines(m) or {}
    local writs = {} -- your writs as small daily quests, under the leveling lines (Writs.lua)
    if CraftifyCharDB and CraftifyCharDB.track and ns.WritTrackerLines then ns.WritTrackerLines(writs) end
    local fold = CraftifyDB and CraftifyDB.trackerCollapsed and "|cffa8977a[+]|r " or "|cffa8977a[-]|r "
    if m then
        if not lines[1] and not writs[1] then QT:Hide(); return end
        QT.title:SetText(fold .. string.format(ns.Tr("%s: mastered"), ns.Tr(ns.LINE_NAMES[m.line] or "Quest")))
    elseif not q or q.open == 0 then
        if not writs[1] then QT:Hide(); return end
        QT.title:SetText(fold .. ns.Tr("Writs"))
    else
    ns.QuestTrack(q)
    QT.title:SetText(fold .. string.format(ns.Tr("%s: skill %d – %d"), ns.Tr(ns.LINE_NAMES[q.line] or "Quest"), q.from, q.to)
        .. string.format(" · %d/%d", q.total - q.open, q.total) -- like the game's "7/12"
        .. (ns.Paused() and ("  |cffa8977a" .. ns.Tr("(paused)") .. "|r") or ""))
    local groups, used = ns.LearnGroups(q), {}
    local function line(o) -- learning at one NPC: one line with all of it
        local g = groups[o]
        if g then used[g] = true; return string.format(ns.Tr("Learn at %s (%s): %s"), g.npc.name, at(g.npc), g.list) end
        local c = questCount(o)
        return questText(o) .. (c ~= "" and ("  |cffffd100" .. c .. "|r") or "")
    end
    if q.nextObj then lines[1] = "|cffffd100" .. ns.Tr("Now: ") .. "|r" .. line(q.nextObj) end -- the one thing to do now, first and in gold
    for _, o in ipairs(q.objectives) do
        if not o.done and not o.isNext and o.kind ~= "collect" and o.kind ~= "sell" and (#lines < 5 or o.kind == "rank") and not (groups[o] and used[groups[o]]) then -- the rank always shows
            lines[#lines + 1] = "- " .. line(o)
        end
    end
    if q.open > #lines then lines[#lines + 1] = "|cffa8977a" .. string.format(ns.Tr("+%d more in the quest"), q.open - #lines) .. "|r" end
    end
    if ns.TaskTrackerLines then ns.TaskTrackerLines(lines) end -- your tasks on top (Profit.lua)
    for _, l in ipairs(writs) do lines[#lines + 1] = l end
    QT.body:SetText(table.concat(lines, "\n")); QT.body:SetShown(not CraftifyDB.trackerCollapsed)
    QT:SetHeight(QT.title:GetStringHeight() + (CraftifyDB.trackerCollapsed and 0 or QT.body:GetStringHeight() + 8))
    QT:ClearAllPoints()
    local pos = CraftifyDB.trackerPos
    if pos then QT:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", pos[1], pos[2]) else QT:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -80, -260) end
    QT:Show()
end
-- a finished quest: what it cost, in the chat as well, with the game's quest-complete sound
function ns.OnQuestDone(s)
    print("|cffffd100Craftify:|r " .. questSummaryText(s))
    if SOUNDKIT and SOUNDKIT.IG_QUEST_LIST_COMPLETE then pcall(PlaySound, SOUNDKIT.IG_QUEST_LIST_COMPLETE) end
end
-- learning at one NPC, grouped: groups[objective] = { npc =, list = "Expert rank, Bolt of Silk Cloth", objectives... }
function ns.LearnGroups(q)
    local by, out = {}, {}
    for _, o in ipairs(q.objectives) do
        if (o.kind == "learn" or o.kind == "rank") and not o.done and not o.at and o.npc and o.npc.name then -- (o.at: not learnable yet, sits by its craft)
            local g = by[o.npc.name] or { npc = o.npc, names = {} }
            by[o.npc.name] = g
            g[#g + 1] = o
            g.names[#g.names + 1] = o.kind == "rank" and string.format(ns.Tr("the %s rank"), ns.Tr(ns.RANK_NAME[o.cap] or "next")) or recipeName(o.spell)
        end
    end
    for _, g in pairs(by) do
        if #g >= 2 then g.list = table.concat(g.names, ", "); for _, o in ipairs(g) do out[o] = g end end
    end
    return out
end
do -- (a block: its locals don't count against the file's 200)
-- like a quest objective: a done objective shows in the middle of the screen; the next place gets the map pin and
-- the skull by itself
local lastOpen
local function plainText(o, short) return (questText(o, short):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
-- learned: they leave the list, so they're done - only when really learned (a re-plan also drops them)
local function learnedNow(o)
    if o.kind == "rank" then return (ns.state.max or 0) >= (o.cap or 999) end
    if o.kind == "learn" or o.kind == "pattern" or o.kind == "getpattern" then return o.spell and CraftifyCharDB.known and CraftifyCharDB.known[o.spell] end
end
-- the counter of a real quest: "Craft Rough Copper Bomb: 57/62", "Linen Cloth: 3/5" (nil: no counter to show)
local function progressText(o)
    if o.kind == "craft" then return string.format(ns.Tr("Craft %s: %d/%d"), recipeName(o.spell), o.got, o.need) end
    if o.id and o.id > 0 and o.got and o.need and o.kind ~= "collect" and o.kind ~= "sell" then return itemName(o.id) .. ": " .. o.got .. "/" .. o.need end
end
-- a burst (a stack bought, several re-plans) is one message per objective: the last value wins after 0.3 s
local pending, flushing = {}, false
local function flush()
    flushing = false
    local list = pending; pending = {}
    for _, k in ipairs(list) do if UIErrorsFrame then pcall(UIErrorsFrame.AddMessage, UIErrorsFrame, list[k], 1, 0.82, 0) end end
end
local function say(key, text)
    if not pending[key] then pending[#pending + 1] = key end
    pending[key] = text
    if flushing then return end
    if C_Timer and C_Timer.After then flushing = true; C_Timer.After(0.3, flush) else flush() end
end
function ns.QuestFeedback(q)
    if not q then return end
    local open, got = {}, {}
    for _, o in ipairs(q.objectives) do
        if not o.done and o.kind ~= "collect" and o.kind ~= "sell" then open[ns.QuestKey(o)] = o end
        got[ns.QuestKey(o) .. ":" .. tostring(o.need)] = o.got
    end
    local paused = ns.Paused and ns.Paused() -- live counts only, no centre messages or arrow
    if lastOpen and lastOpen.line == q.line and CraftifyDB.questMsgs ~= false and not paused then
        local shown, now = 0, {}
        for _, o in ipairs(q.objectives) do
            local k = ns.QuestKey(o)
            now[k] = true
            local before, txt = lastOpen.got[k .. ":" .. tostring(o.need)], progressText(o)
            -- craft rows share the skill counter: only the recipe just
            -- cast speaks, else the row being worked; later steps never
            if o.kind == "craft" and not (o.spell == ns.lastCast or (not ns.lastCast and o.isNext)) then txt = nil end
            if txt and before and o.got > before and lastOpen.set[k] and shown < 3 then shown = shown + 1; say("p" .. k, txt) end -- only up, only open ones
            if o.done and lastOpen.set[k] and shown < 3 then
                shown = shown + 1
                say("d" .. k, plainText(o) .. ns.Tr(" - done"))
            end
        end
        for k, old in pairs(lastOpen.set) do
            if not now[k] and shown < 3 and learnedNow(old) then
                shown = shown + 1
                say("d" .. k, plainText(old, true) .. ns.Tr(" - done"))
            end
        end
    end
    lastOpen = { line = q.line, set = open, got = got }
    local o, why = q.nextObj, nil
    if o and o.npc then
        local g = ns.LearnGroups(q)[o]
        why = g and string.format(ns.Tr("Learn: %s"), g.list) or (o.kind == "vendor" and string.format(ns.Tr("Buy: %s"), itemName(o.id))) or plainText(o, true)
    end
    if paused then pcall(ns.AutoTarget, nil)
    elseif not (ns.TaskTarget and ns.TaskTarget()) then pcall(ns.AutoTarget, o and o.npc, why) end -- your task's NPC first (Profit.lua)
end
end
ns.On(function() -- every re-plan (skill, bags, prices, learned recipes)
    pcall(ns.TrackerUpdate)
    if ns.plan and ns.BuildQuest then pcall(function() ns.QuestFeedback(ns.BuildQuest()) end) end
    if ns.plan and ns.FarmNeedUpdate then -- monsters to mark: tooltips, name plates (farming or buying)
        pcall(function() ns.FarmNeedUpdate(ns.BuildQuest()); ns.FarmPlatesRefresh() end)
    else ns.farmNeed = {}; if ns.FarmPlatesRefresh then pcall(ns.FarmPlatesRefresh) end end -- the bag marks go when switching to Fishing
    redraw() -- the map's orange farm areas follow the quest
    if ns.BagsRefresh then pcall(ns.BagsRefresh) end -- the "keep it" marks in the bags
end)

-- ---------- at the mailbox: which letters to open NOW ----------
-- Only what the next step still needs, oldest letters first, as far as the free bag slots go; the rest waits in the mail
-- for the next steps. Information only: Craftify never takes mail, it outlines the letters to open.
local MB = CreateFrame("Frame", "CraftifyMail", UIParent, "BackdropTemplate")
MB:SetSize(300, 100); MB:SetFrameStrata("HIGH"); frameArt(MB, 20); MB:Hide()
MB.title = fs(MB, "GameFontNormal"); MB.title:SetPoint("TOPLEFT", 16, -14); MB.title:SetWidth(268); MB.title:SetJustifyH("LEFT")
MB.body = fs(MB, "GameFontHighlightSmall"); MB.body:SetPoint("TOPLEFT", MB.title, "BOTTOMLEFT", 0, -6); MB.body:SetWidth(268)
MB.body:SetJustifyH("LEFT"); MB.body:SetWordWrap(true)
MB.glows = {}

local function freeSlots()
    local n = 0
    local f = C_Container and C_Container.GetContainerNumFreeSlots or GetContainerNumFreeSlots
    for bag = 0, 5 do n = n + (f and safe(f, bag) or 0) end
    return n
end
local function stackOf(id) return select(8, safe(C_Item.GetItemInfo, id)) or 20 end

-- pure: which letters to open. letters = { { index, days, cod, items = { { id, count } } } }; need[id] = how many still missing
-- returns picks { index = true }, plan rows { { id, letter, count } }, slots used, what didn't fit { [id] = count }
function ns.MailPicks(letters, need, slots, stack)
    local order = {}
    for _, l in ipairs(letters) do order[#order + 1] = l end
    table.sort(order, function(a, b) return a.days < b.days end) -- the ones that expire first
    local left, picks, rows, used, short = {}, {}, {}, 0, {}
    for id, n in pairs(need) do left[id] = n end
    for _, l in ipairs(order) do
        local useful, cost = false, 0
        for _, it in ipairs(l.items) do
            if (left[it[1]] or 0) > 0 then useful = true end
            cost = cost + math.ceil(it[2] / (stack(it[1]) or 20))
        end
        if useful and (l.cod or 0) == 0 then
            if used + cost <= slots then
                picks[l.index], used = true, used + cost
                for _, it in ipairs(l.items) do
                    if (left[it[1]] or 0) > 0 then rows[#rows + 1] = { it[1], l.index, it[2] }; left[it[1]] = left[it[1]] - it[2] end
                end
            else
                for _, it in ipairs(l.items) do if (left[it[1]] or 0) > 0 then short[it[1]] = left[it[1]] end end
            end
        end
    end
    return picks, rows, used, short
end

local function mailUpdate()
    for _, g in pairs(MB.glows) do g:Hide() end
    if not (MailFrame and MailFrame:IsShown()) or InCombatLockdown() then MB:Hide(); return end
    if (not ns.plan or ns.state.line == ns.FISHING) and CraftifyCharDB.lastLine then ns.Select(CraftifyCharDB.lastLine) end
    local plan = ns.plan
    local step
    for _, st in ipairs(plan and plan.steps or {}) do if st.to > ns.state.skill and not st.afterGap then step = st; break end end
    if not step then MB:Hide(); return end
    -- what the next step still needs, down to raw materials, minus bags and bank
    local need, any = {}, false
    for _, it in ipairs(ns.Shopping({ step }, plan.ctx)) do
        local miss = ns.LeftToBuy(it, have(it.id))
        if miss > 0 and it.source ~= "craft" then need[it.id] = miss; any = true end
    end
    local letters, onRoute, all = {}, {}, {}
    local route = {}
    for _, it in ipairs(plan.shopping) do route[it.id] = true end
    for i = 1, safe(GetInboxNumItems) or 0 do
        local _, _, _, _, _, cod, days, itemCount = safe(GetInboxHeaderInfo, i)
        if (itemCount or 0) > 0 then
            local l = { index = i, days = days or 30, cod = cod or 0, items = {} }
            for a = 1, (ATTACHMENTS_MAX_RECEIVE or 16) do
                local _, id, _, count = safe(GetInboxItem, i, a)
                if id then
                    l.items[#l.items + 1] = { id, count or 1 }; all[id] = (all[id] or 0) + (count or 1)
                    if route[id] then onRoute[id] = (onRoute[id] or 0) + (count or 1) end
                end
            end
            if #l.items > 0 then letters[#letters + 1] = l end
        end
    end
    CraftifyCharDB.mail = { t = time(), items = all } -- remembered: the NOW card says "in your mail" away from the mailbox
    if not next(onRoute) then MB:Hide(); return end -- nothing for your route in the mail
    local slots = freeSlots()
    local picks, rows, used, short = ns.MailPicks(letters, need, slots, stackOf)
    MB.title:SetText(string.format(ns.Tr("Mail: open now for %s ×%d"), recipeName(step.spell), step.crafts))
    local lines = {}
    local per = 7 -- letters per inbox page
    for _, row in ipairs(rows) do
        lines[#lines + 1] = string.format(ns.Tr("|cff7fd17f•|r %s ×%d  |cffa8977a(letter %d, page %d)|r"), itemName(row[1]), row[3], (row[2] - 1) % per + 1, math.floor((row[2] - 1) / per) + 1)
    end
    if #rows == 0 then
        lines[#lines + 1] = ns.Tr(any and "Nothing here for this step yet." or "|cff7fd17fYou have everything for this step.|r")
        for _, l in ipairs((prepFor(step))) do lines[#lines + 1] = "|cffff9a4d•|r " .. l end -- what to do instead
    end
    for id, n in pairs(short) do lines[#lines + 1] = string.format(ns.Tr("|cffff8c4dBags full: %s ×%d waits. Craft first, then come back.|r"), itemName(id), n) end
    local later = 0
    for id, n in pairs(onRoute) do later = later + n end
    for _, row in ipairs(rows) do later = later - row[3] end
    if later > 0 then lines[#lines + 1] = string.format(ns.Tr("Leave the rest (%d items) in the mail for the next steps: letters keep 30 days."), later) end
    for _, l in ipairs(letters) do
        if l.days < 3 then for _, it in ipairs(l.items) do if route[it[1]] then
            lines[#lines + 1] = string.format(ns.Tr("|cffff5050%s ×%d expires in %d days: take it soon.|r"), itemName(it[1]), it[2], math.floor(l.days)); break
        end end end
    end
    lines[#lines + 1] = string.format(ns.Tr("|cffa8977aFree bag slots %d, these letters take %d.|r"), slots, used)
    MB.body:SetText(table.concat(lines, "\n"))
    MB:SetHeight(MB.body:GetStringHeight() + 44)
    MB:ClearAllPoints(); MB:SetPoint("TOPLEFT", MailFrame, "TOPRIGHT", 4, 0); MB:Show()
    -- outline the letters to open on the inbox page you're looking at
    local page = (InboxFrame and rawget(InboxFrame, "pageNum")) or 1
    for k = 1, per do
        local btn = _G["MailItem" .. k .. "Button"]
        local g = MB.glows[k]
        if btn and picks[(page - 1) * per + k] then
            if not g then
                g = CreateFrame("Frame", nil, MB); g:EnableMouse(false); g:SetFrameStrata("DIALOG")
                local t = g:CreateTexture(nil, "OVERLAY"); t:SetTexture("Interface\\Buttons\\CheckButtonHilight"); t:SetBlendMode("ADD")
                t:SetVertexColor(0.4, 1, 0.45, 1); t:SetAllPoints(); MB.glows[k] = g
            end
            g:ClearAllPoints(); g:SetPoint("TOPLEFT", btn, "TOPLEFT", -3, 3); g:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 3, -3); g:Show()
        end
    end
end
local mailPending = false
local function mailSoon()
    if mailPending then return end
    mailPending = true
    C_Timer.After(0.3, function() mailPending = false; pcall(mailUpdate) end)
end
ns.MailUpdate = mailUpdate
if hooksecurefunc then pcall(hooksecurefunc, "InboxFrame_Update", ns.Guard("hook inbox", mailSoon)) end -- turning inbox pages

-- ---------- at a profession trainer: our panel on Leveling, docked to the trainer ----------
-- names compared without colour codes, case or curly apostrophes (the trainer and our data may differ there)
local function norm(s) if type(s) ~= "string" then return "\0" end return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("\226\128\153", "'"):lower()) end
local nameToSpell
local function spellByName(name, want)
    for spell in pairs(want or {}) do -- the route's recipes first, with names asked fresh (a cached map can miss a name)
        local r = ns.RECIPES[spell]
        local n1, n2 = safe(C_Spell.GetSpellName, spell), r and r[2] > 0 and (safe(C_Item.GetItemNameByID, r[2]) or (ns.ITEMS[r[2]] and ns.ITEMS[r[2]][1]))
        if (n1 and norm(n1) == name) or (n2 and norm(n2) == name) then return spell end
    end
    if not nameToSpell then
        nameToSpell = {}
        for spell, r in pairs(ns.RECIPES) do
            local n = safe(C_Spell.GetSpellName, spell)
            if n then nameToSpell[norm(n)] = nameToSpell[norm(n)] or spell end
            if r[2] > 0 and ns.ITEMS[r[2]] then local k = norm(ns.ITEMS[r[2]][1]); nameToSpell[k] = nameToSpell[k] or spell end
        end
    end
    return nameToSpell[name]
end

-- which profession this trainer teaches (most of its list), and where each route recipe sits in its list
local function trainerUpdate(opening)
    if InCombatLockdown() or not (ClassTrainerFrame and ClassTrainerFrame:IsShown()) then return end
    local n = safe(GetNumTrainerServices) or 0
    local names, votes, dump = {}, {}, {}
    P.rankNames = {} -- cap -> this trainer's row name for that rank (marks the row by name, found by requirement)
    for i = 1, n do
        local name, sub, category = safe(GetTrainerServiceInfo, i)
        if type(name) == "string" and category ~= "header" then
            local spell = spellByName(norm(name))
            local line = spell and ns.RECIPES[spell][1]
            if line then votes[line] = (votes[line] or 0) + 1 end
            names[i] = norm(name)
            local cap = ns.TrainerRankCap and ns.TrainerRankCap(i, spell ~= nil)
            if cap then P.rankNames[cap] = names[i] end
            dump[#dump + 1] = name .. " | " .. tostring(sub) .. " | " .. tostring(category) .. " | " .. tostring(spell)
        end
    end
    CraftifyDB.trainerDump = dump -- what the game listed, for "/craftpath trainer"
    local best, bestN = nil, 0 -- the profession: most of the list's votes
    for line, c in pairs(votes) do if c > bestN then best, bestN = line, c end end
    local npc = ns.NpcID and ns.NpcID("npc")
    if npc and next(names) then -- what this trainer really teaches (Forever differs from the classic data): spells and ranks
        local saw = { spells = {}, ranks = {}, t = time() }
        for _, nm in pairs(names) do
            local sp = spellByName(nm)
            if sp then saw.spells[sp] = true end
        end
        for cap in pairs(P.rankNames) do saw.ranks[cap] = true end
        do -- for the per-recipe check (ns.TrainerLacks): which profession, your skill then, the window's filters
            saw.line, saw.skill = best, best and ns.Skill(best) or nil
            saw.who = safe(UnitGUID, "player") -- whose list: the window hides what THEY know (ns.TrainerLacksMine)
            local f = GetTrainerServiceTypeFilter
            if f then local a, u = safe(f, "available"), safe(f, "unavailable"); saw.avail, saw.unavail = (a == true or a == 1), (u == true or u == 1) end
        end
        CraftifyDB.trainerSaw = CraftifyDB.trainerSaw or {}
        CraftifyDB.trainerSaw[npc] = saw
        ns.openTrainer = npc -- Quest.lua: a recipe this open list has is learned HERE
        ns.Try("trainer gone", ns.ApplyTrainerGone) -- a recipe nobody of yours teaches: its recipe item from now on
        ns.questCache = nil -- the quest may send you to someone else now
        if ns.Changed then ns.Changed() end -- the tracker row and the arrow follow at once (they only redrew on a re-plan)
    end
    if not best then return end -- not a profession trainer
    if ns.state.line ~= best then ns.Select(best) end
    local want = {}
    for _, st in ipairs(ns.plan and ns.plan.steps or {}) do want[st.spell] = true end
    P.trainerIdx = {}
    for i, nm in pairs(names) do local spell = spellByName(nm, want); if spell then P.trainerIdx[spell] = i end end
    if (opening and CraftifyDB.autoTrainer ~= false) or (P.mode == "trainer" and P:IsShown()) then
        P.overview, P.picked = false, true
        dockTo(ClassTrainerFrame, "trainer", opening and (ns.BuildQuest and ns.BuildQuest() and "quest" or "route") or nil)
    end
end
-- the trainer's list: a green glow and our "?" on each row the quest says to learn here. The list's layout differs
-- between clients, so this reads the visible rows' text instead of the frame's internals; our textures sit in a weak
-- table, never on Blizzard's buttons. Display only: it never selects or trains.
do -- (a block: its locals don't count against the file's 200)
local trainerMarks = setmetatable({}, { __mode = "k" })
local function questLearns()
    local want, rankWord = {}, nil
    local q = ns.plan and ns.BuildQuest and ns.BuildQuest()
    for _, o in ipairs(q and q.objectives or {}) do
        if not o.done and o.kind == "learn" and o.spell then want[o.spell] = true end
        -- the rank row: the name this trainer gave the service that raises to o.cap (by requirement, any client language);
        -- the English rank word only when the trainer list wasn't read yet
        if not o.done and o.kind == "rank" and o.cap then rankWord = (P.rankNames and P.rankNames[o.cap]) or norm(ns.RANK_NAME[o.cap] or "") end
    end
    return want, rankWord
end
local function markRow(b, on)
    local m = trainerMarks[b]
    if on and not m then
        m = CreateFrame("Frame", nil, b); m:SetAllPoints(); m:SetFrameLevel(b:GetFrameLevel() + 3)
        m.glow = m:CreateTexture(nil, "OVERLAY"); m.glow:SetAllPoints(); m.glow:SetColorTexture(0.25, 1, 0.35, 0.16)
        m.edge = m:CreateTexture(nil, "OVERLAY"); m.edge:SetPoint("TOPLEFT"); m.edge:SetPoint("BOTTOMLEFT"); m.edge:SetWidth(3); m.edge:SetColorTexture(0.3, 1, 0.4, 0.9)
        m.mark = m:CreateTexture(nil, "OVERLAY", nil, 7); m.mark:SetSize(18, 18); m.mark:SetPoint("RIGHT", -2, 0)
        if ns.SetQuestMark then ns.SetQuestMark(m.mark) end
        if m.EnableMouse then m:EnableMouse(false) end -- clicks go to the row
        trainerMarks[b] = m
    end
    if m then m:SetShown(on and true or false) end
end
local function rowText(b)
    for _, r in ipairs({ b:GetRegions() }) do
        if r.GetObjectType and r:GetObjectType() == "FontString" then
            local t = r:GetText()
            if type(t) == "string" and t ~= "" then return t end -- the first text of a row is its name
        end
    end
end
local function scanRows(f, want, rankWord, depth, seen)
    for _, c in ipairs({ f:GetChildren() }) do
        if c:IsShown() and not seen[c] then
            seen[c] = true
            if c.GetObjectType and c:GetObjectType() == "Button" then
                local t = rowText(c)
                local spell = t and spellByName(norm(t), want)
                local hit = (spell and want[spell]) or (rankWord and rankWord ~= "" and t and norm(t):find(rankWord, 1, true) == 1)
                markRow(c, hit)
            end
            if depth < 7 then scanRows(c, want, rankWord, depth + 1, seen) end
        end
    end
end
function ns.TrainerMarks()
    if not (ClassTrainerFrame and ClassTrainerFrame:IsShown()) then return end
    local want, rankWord = questLearns()
    for b in pairs(trainerMarks) do trainerMarks[b]:Hide() end
    if next(want) or rankWord then scanRows(ClassTrainerFrame, want, rankWord, 0, {}) end
end
local markTick = 0
local marker = CreateFrame("Frame")
marker:SetScript("OnUpdate", function(self, el) -- 4 times a second while the trainer is open: rows scroll and get reused
    markTick = markTick + el
    if markTick < 0.25 then return end
    markTick = 0
    local tr, mr = ClassTrainerFrame and ClassTrainerFrame:IsShown(), MerchantFrame and MerchantFrame:IsShown()
    if tr then ns.Try("trainer marks", ns.TrainerMarks) end
    if mr then ns.Try("merchant marks", ns.MerchantMarks) end -- pages turn: re-read the visible slots; errors go to the log, not into a silent pcall
    if not (tr or mr) then self:Hide() end -- asleep until a trainer or a merchant opens again
end)
pcall(marker.RegisterEvent, marker, "TRAINER_SHOW"); pcall(marker.RegisterEvent, marker, "MERCHANT_SHOW")
marker:SetScript("OnEvent", function(self) markTick = 0.25; self:Show() end)
ns.TrainerMarkFor = function(b) return trainerMarks[b] end -- the offline test
end

-- the merchant's goods: the same glow and "?" on each item the quest says to buy from a vendor.
-- Reads the item buttons' merchant index (works with bigger merchant windows that add slots); display only, never buys.
do -- (a block: its locals don't count against the file's 200)
local merchantMarks = setmetatable({}, { __mode = "k" })
-- what to buy, by item id: { n = how many still, o = the objective (its "for:") }. Every open buy of this stage (the plan
-- may price it at the auction, the vendor can still sell it) and the later stages' buys too: one trip
local function questBuys()
    local want = {}
    local q = ns.plan and ns.BuildQuest and ns.BuildQuest()
    for _, o in ipairs(q and q.objectives or {}) do
        if not o.done and (o.kind == "vendor" or o.kind == "ah" or o.kind == "make" or o.kind == "getpattern") and o.id and o.id > 0 then -- make: a limited vendor's few save crafting
            want[o.id] = { n = math.max(1, (o.need or 1) - (o.got or 0)), o = o }
        end
    end
    for _, it in ipairs(ns.plan and ns.plan.shopping or {}) do
        local left = it.source ~= "craft" and it.id > 0 and not want[it.id] and ns.LeftToBuy(it, ns.Owned(it.id)) or 0
        if left > 0 then want[it.id] = { n = left } end
    end
    return want
end
ns.QuestBuys = questBuys -- the bulk-buy box's prefill (ProfOpen.lua)
-- the merchant item's tooltip line: "Craftify: need 16  (for: Crude Scope)"; nil = not on the route
-- the merchant item's id: GetMerchantItemID where the client has it, else from the item link
function ns.MerchantItemID(index)
    local id = GetMerchantItemID and safe(GetMerchantItemID, index)
    if not id and GetMerchantItemLink then local link = safe(GetMerchantItemLink, index); id = link and tonumber(link:match("item:(%d+)")) end
    return id
end
function ns.MerchantTip(index)
    local id = ns.MerchantItemID(index)
    local w = id and questBuys()[id]
    return w and (string.format(ns.Tr("Craftify: need %d"), w.n) .. (w.o and forWhat(w.o) or "")) or nil
end
if GameTooltip and GameTooltip.SetMerchantItem then
    pcall(hooksecurefunc, GameTooltip, "SetMerchantItem", ns.Guard("hook merchant tip", function(tt, index)
        local t = ns.MerchantTip(index)
        if t then tt:AddLine(t, 0.3, 1, 0.4, true); tt:Show() end
    end))
end
local function markSlot(slot, on)
    local m = merchantMarks[slot]
    if on and not m then
        m = CreateFrame("Frame", nil, slot); m:SetAllPoints(); m:SetFrameLevel(slot:GetFrameLevel() + 3)
        m.glow = m:CreateTexture(nil, "OVERLAY"); m.glow:SetAllPoints(); m.glow:SetColorTexture(0.25, 1, 0.35, 0.16)
        m.edge = m:CreateTexture(nil, "OVERLAY"); m.edge:SetPoint("TOPLEFT"); m.edge:SetPoint("BOTTOMLEFT"); m.edge:SetWidth(3); m.edge:SetColorTexture(0.3, 1, 0.4, 0.9)
        m.mark = m:CreateTexture(nil, "OVERLAY", nil, 7); m.mark:SetSize(16, 16); m.mark:SetPoint("TOPRIGHT", -2, -2)
        if ns.SetQuestMark then ns.SetQuestMark(m.mark) end
        if m.EnableMouse then m:EnableMouse(false) end -- clicks go to the item
        merchantMarks[slot] = m
    end
    if m then m:SetShown(on and true or false) end
end
function ns.MerchantMarks()
    if not (MerchantFrame and MerchantFrame:IsShown()) then return end
    local want = questBuys()
    for slot in pairs(merchantMarks) do merchantMarks[slot]:Hide() end
    if not next(want) or (MerchantFrame.selectedTab and MerchantFrame.selectedTab ~= 1) then return end -- the Buyback tab: nothing to mark
    for i = 1, 40 do
        local slot, btn = _G["MerchantItem" .. i], _G["MerchantItem" .. i .. "ItemButton"]
        if not slot then break end
        local idx = btn and btn.GetID and btn:GetID() -- the merchant index the game gives the button; unset: from the page
        if not (idx and idx > 0) and MerchantFrame.page then idx = (MerchantFrame.page - 1) * (MERCHANT_ITEMS_PER_PAGE or 10) + i end
        local id = slot:IsShown() and idx and idx > 0 and ns.MerchantItemID(idx)
        markSlot(slot, id and want[id])
    end
end
ns.MerchantMarkFor = function(slot) return merchantMarks[slot] end -- the offline test
end

-- a route recipe clicked at the trainer: select it in the trainer's list (you press Train yourself)
function P.TrainerSelect(spell)
    local i = P.mode == "trainer" and P:IsShown() and P.trainerIdx and P.trainerIdx[spell]
    if not i then return false end
    pcall(SelectTrainerService, i)
    if ClassTrainerFrame_Update then pcall(ClassTrainerFrame_Update) end
    return true
end

function ns.PerfCommand(off)
    if not CraftifyDB.perf and not off then
        CraftifyDB.perf, CraftifyDB.perfLog = true, {}
        print(ns.CHAT .. string.format(ns.Tr("perf: on. Anything Craftify does that takes over %d ms is noted. Play as usual (log in, open the auction and a profession), then type /craftify perf again."), ns.PERF_MS))
        return
    end
    local by, list = {}, {}
    for _, e in ipairs(CraftifyDB.perfLog or {}) do
        local b = by[e[1]]
        if not b then b = { e[1], 0, 0 }; by[e[1]] = b; list[#list + 1] = b end
        b[2], b[3] = b[2] + 1, math.max(b[3], e[2])
    end
    table.sort(list, function(a, b) return a[3] > b[3] end)
    if not list[1] then print(ns.CHAT .. string.format(ns.Tr("perf: nothing took over %d ms."), ns.PERF_MS)) end
    for i = 1, math.min(10, #list) do print(ns.CHAT .. string.format(ns.Tr("perf: %s: %d times, the slowest %d ms"), list[i][1], list[i][2], list[i][3])) end
    if off then CraftifyDB.perf, CraftifyDB.perfLog = nil, nil; print(ns.CHAT .. ns.Tr("perf: off.")) end
end

-- ---------- events ----------
local trainerPending, trainerOpening = false, false
local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "ADDON_LOADED", "TRADE_SKILL_SHOW", "AUCTION_HOUSE_SHOW", "TRAINER_SHOW", "TRAINER_UPDATE", "TRAINER_CLOSED",
                     "BAG_UPDATE_DELAYED", "PLAYER_REGEN_DISABLED", "MAIL_SHOW", "MAIL_INBOX_UPDATE", "MAIL_CLOSED",
                     "NAME_PLATE_UNIT_ADDED", "UPDATE_MOUSEOVER_UNIT", "PLAYER_TARGET_CHANGED", "PLAYER_REGEN_ENABLED" }) do pcall(ev.RegisterEvent, ev, e) end
-- The game loads its profession window the first time you open it: it may not exist yet when TRADE_SKILL_SHOW fires
--. Hook it the moment it loads, and keep trying for 3 s.
local function hookProfessions(tries)
    local pf = professionWindow()
    if pf then
        local fresh = not hooked[pf]
        hookWindow(pf, profShow, profHide) -- shows the panel if the window is already up
        local cp = rawget(pf, "CraftingPage")
        if cp and not hooked[cp] then -- switching between the list of professions and a recipe page redraws the panel
            hooked[cp] = true
            cp:HookScript("OnShow", function() if P:IsShown() then P.Render() end end)
            cp:HookScript("OnHide", function() if P:IsShown() then P.Render() end end)
        end
        if not fresh and pf:IsShown() and not P:IsShown() and not P.closedNow then pcall(profShow, pf) end
    elseif (tries or 0) < 10 then
        C_Timer.After(0.3, function() hookProfessions((tries or 0) + 1) end)
    end
end
-- Enchanting practice. A setting, off by default. The game lets only
-- its own UI answer that popup, so Craftify adds a secure button: YOUR click presses the profession window's Enchant; the
-- replace popup comes a moment later (from the server), and your next click on the same button answers Yes. No repeating,
-- no timer; it refuses when any other popup is open, and clicks a popup button only if that button exists.
do -- (a block: its locals don't count against the file's 200)
local REPLACE = { REPLACE_ENCHANT = true, REPLACE_TRADESKILL_ENCHANT = true }
function ns.EnchantMacro()
    local replaceAt, other
    for i = 1, (STATICPOPUP_NUMDIALOGS or 4) do
        local f = _G["StaticPopup" .. i]
        if f and f:IsShown() then if REPLACE[f.which] then replaceAt = replaceAt or i else other = true end end
    end
    if other then return "" end -- another question is on screen: never answer it
    if replaceAt then return _G["StaticPopup" .. replaceAt .. "Button1"] and ("/click StaticPopup" .. replaceAt .. "Button1") or "" end -- the replace question is up
    return "/run local p=ProfessionsFrame local b=p and p.CraftingPage and p.CraftingPage.CreateButton if b and b:IsEnabled() then b:Click() end"
end
local enchantBtn, enchantHooked
function ns.EnchantButtonUpdate()
    if InCombatLockdown() then return end
    local pf = rawget(_G, "ProfessionsFrame")
    local cb = pf and pf.CraftingPage and pf.CraftingPage.CreateButton
    local all = pf and pf.CraftingPage and pf.CraftingPage.CreateAllButton
    -- only for enchants: an ordinary craft (Mote of Magic) has "Create All" there
    local on = cb and pf:IsShown() and ns.state.line == 333 and not (all and all:IsShown()) and CraftifyDB.enchantBtn == true -- a setting, off by default
    if all and not enchantHooked then
        enchantHooked = true
        all:HookScript("OnShow", function() ns.Try("enchant button", ns.EnchantButtonUpdate) end)
        all:HookScript("OnHide", function() ns.Try("enchant button", ns.EnchantButtonUpdate) end)
    end
    if on and not enchantBtn then
        enchantBtn = CreateFrame("Button", "CraftifyEnchantButton", UIParent, "SecureActionButtonTemplate,UIPanelButtonTemplate")
        enchantBtn:SetSize(170, 22); enchantBtn:SetText(ns.Tr("Enchant, no question"))
        enchantBtn:SetAttribute("type", "macro")
        -- one registration, the way action buttons fire (both down and up would fire the macro twice)
        local down = C_CVar and C_CVar.GetCVarBool and safe(C_CVar.GetCVarBool, "ActionButtonUseKeyDown")
        if down == nil and GetCVarBool then down = safe(GetCVarBool, "ActionButtonUseKeyDown") end
        enchantBtn:RegisterForClicks(down and "AnyDown" or "AnyUp")
        enchantBtn:SetScript("PreClick", function(self)
            if InCombatLockdown() then return end
            local m = ns.EnchantMacro()
            if m == "" then print("|cff9fd0ffCraftify:|r " .. ns.Tr("another question is open: answer it first.")) end
            self:SetAttribute("macrotext", m)
        end)
        tip(enchantBtn, function()
            GameTooltip:AddLine(ns.Tr("Enchant, no question"), 1, 0.82, 0)
            GameTooltip:AddLine(ns.Tr("Click: Enchant. When the game asks to replace the enchant, click again: Yes. Same item over and over for skill, no mouse travel. Never answers any other question."), 1, 1, 1, true)
        end)
        if pf.HookScript then pf:HookScript("OnHide", function() if not InCombatLockdown() and enchantBtn then enchantBtn:Hide() end end) end
    end
    if enchantBtn then
        -- above Create, never on top of Create All. Placed by screen position on UIParent: a secure button parented or
        -- anchored to the profession window makes that window protected, and Blizzard's own moves of it got blocked
        local s, us, r, t = cb:GetEffectiveScale(), UIParent:GetEffectiveScale(), cb:GetRight(), cb:GetTop()
        if on and type(r) == "number" and type(t) == "number" and us and us > 0 then
            enchantBtn:ClearAllPoints(); enchantBtn:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMLEFT", r * s / us, t * s / us + 4)
            enchantBtn:SetFrameStrata("DIALOG"); enchantBtn:Show()
        else enchantBtn:Hide() end
    end
end
end
ev:SetScript("OnEvent", function(...) ns.Try("ui event", ns.UIOnEvent, ...) end) -- errors logged
ns.UIOnEvent = (function(_, e, a1, a2)
    if e == "PLAYER_REGEN_ENABLED" or e == "TRADE_SKILL_SHOW" then C_Timer.After(0.3, function() ns.Try("enchant button", ns.EnchantButtonUpdate) end) end
    if e == "PLAYER_REGEN_ENABLED" then return end
    if e == "PLAYER_LOGIN" then
        if not CraftifyDB.welcomed then
            CraftifyDB.welcomed = true
            if not (ns.GuideFresh and ns.GuideFresh()) then print(ns.CHAT .. ns.Tr("open a profession window (or type /craftify) to see the cheapest way to level it at today's prices.")) end -- a fresh install gets the guide instead (Onboarding.lua)
        end
        ns.RefreshLang() -- labels made before the saved language was known
        ns.ApplyTheme() -- the saved theme
        if professionWindow() then hookProfessions(10) end
        if _G.ProfessionsBookFrame then hookWindow(_G.ProfessionsBookFrame, bookShow, bookHide) end
    elseif e == "ADDON_LOADED" then
        if a1 == "Blizzard_Professions" or a1 == "Blizzard_TradeSkillUI" then hookProfessions(10) end
        if a1 == "Blizzard_ProfessionsBook" and _G.ProfessionsBookFrame then hookWindow(_G.ProfessionsBookFrame, bookShow, bookHide) end
    elseif e == "TRADE_SKILL_SHOW" then
        C_Timer.After(0.3, function() hookProfessions(0) end)
    elseif e == "AUCTION_HOUSE_SHOW" then
        hookWindow(AuctionHouseFrame, ahShow, ahHide)
    elseif e == "TRAINER_SHOW" or e == "TRAINER_UPDATE" then
        trainerOpening = trainerOpening or e == "TRAINER_SHOW"
        if not trainerPending then
            trainerPending = true
            C_Timer.After(0.2, function() local o = trainerOpening; trainerPending, trainerOpening = false, false; pcall(trainerUpdate, o) end)
        end
    elseif e == "TRAINER_CLOSED" then
        if P.mode == "trainer" then P:Hide() end
        if ns.openTrainer then ns.openTrainer, ns.questCache = nil, nil; ns.Changed() end -- "here" ends; trainerSaw keeps him preferred
    elseif e == "NAME_PLATE_UNIT_ADDED" then ns.TryMark(a1) -- the NPC you're heading to: a star over their head
    elseif e == "UPDATE_MOUSEOVER_UNIT" then ns.TryMark("mouseover")
    elseif e == "PLAYER_TARGET_CHANGED" then ns.TryMark("target")
    elseif e == "MAIL_SHOW" or e == "MAIL_INBOX_UPDATE" then
        mailSoon()
    elseif e == "MAIL_CLOSED" then
        MB:Hide(); for _, g in pairs(MB.glows) do g:Hide() end
    elseif e == "BAG_UPDATE_DELAYED" then
        if MB:IsShown() then mailSoon() end -- took a letter: what's left to open
        -- bought or crafted something: re-plan (gold needed now drops by what you bought; the route keeps its recipes), once the bags settle
        if P:IsShown() then -- one re-plan for the whole burst (the craft's skill-up and recipe list join the same one)
            if ns.plan and ns.state.line and ns.state.line ~= ns.FISHING then ns.ReplanSoon("bags changed") else P.Render() end
        end
    elseif e == "PLAYER_REGEN_DISABLED" then
        P.search:ClearFocus() -- never hold the keyboard in a fight
        if P.mode == "alone" then P:Hide() end
    end
end)

-- /craftify fit: the offline check measures PT Sans and Philosopher only; this measures every visible Craftify
-- text with the font and language you use, on every tab, and lists the ones the game cut ("...") or that overflow
function ns.FitCheck()
    if InCombatLockdown() then print(ns.CHAT .. ns.Tr("not in combat.")); return end
    local bad, seen = {}, {}
    local function walk(f, where)
        if not f or seen[f] or not (f.IsVisible and f:IsVisible()) then return end
        seen[f] = true
        for _, r in ipairs({ f:GetRegions() }) do
            if r.GetObjectType and r:GetObjectType() == "FontString" and r:IsVisible() then
                local t = r:GetText()
                if type(t) == "string" and t ~= "" and not ns.Secret(t) then
                    local cut = r.IsTruncated and r:IsTruncated()
                    if not cut and r.GetUnboundedStringWidth and r.CanWordWrap and not r:CanWordWrap() then
                        local w = r:GetWidth() or 0
                        cut = w > 0 and r:GetUnboundedStringWidth() > w + 1
                    end
                    if cut and not seen[t] then seen[t] = true; bad[#bad + 1] = where .. ": " .. t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("\n", " ") end
                end
            end
        end
        for _, c in ipairs({ f:GetChildren() }) do walk(c, where) end
    end
    local wasShown, tab = P:IsShown(), P.tab
    if not wasShown then ns.ShowAlone(true) end
    for _, t in ipairs({ "quest", "route", "shop", "writs", "rep", "rare", "costs", "profit" }) do
        P.tab, P.offset = t, 0; pcall(P.Render); walk(P, t)
    end
    P.tab = tab; pcall(P.Render)
    for _, name in ipairs({ "CraftifySettings", "CraftifyReport", "CraftifyAchievements", "CraftifyTracker", "CraftifyCDToast", "CraftifyWorkshop" }) do walk(_G[name], (name:gsub("^Craftify", ""))) end
    if not wasShown then P:Hide() end
    local font = ns.FontKey and ns.FontKey() or "?"
    if not bad[1] then print(ns.CHAT .. string.format(ns.Tr("fit: all texts fit (font %s, language %s)."), font, ns.Lang())); return 0 end
    print(ns.CHAT .. string.format(ns.Tr("fit: %d texts cut (font %s, language %s):"), #bad, font, ns.Lang()))
    for i = 1, math.min(#bad, 25) do print("  " .. bad[i]) end
    if #bad > 25 then print("  +" .. (#bad - 25)) end
    return #bad
end

SLASH_CRAFTIFY1, SLASH_CRAFTIFY2, SLASH_CRAFTIFY3 = "/craftify", "/craftpath", "/cpath"
SlashCmdList.CRAFTIFY = function(msg)
    msg = (msg or ""):lower()
    if msg == "fit" then ns.FitCheck(); return end
    if msg == "about" then print(ns.CHAT .. "Craftify " .. tostring(ns.VERSION) .. ". " .. ns.COPYRIGHT); return end
    if msg == "fish" then ns.Select(ns.FISHING); P.overview = false; P.picked = true; ns.ShowAlone(true); return end
    -- developer commands, not in the About line: "dev trainer" (what the last trainer listed and how it was
    -- read), "dev log", "dev log clear", "dev mark3d"
    if msg == "dev trainer" then
        for _, l in ipairs(CraftifyDB.trainerDump or { "no trainer opened yet" }) do print(ns.CHAT .. l) end
        return
    end
    if msg == "auctionator" then sendToAuctionator(); return end
    if msg == "pause" or msg == "resume" then -- per character
        ns.SetPaused(msg == "pause")
        print(ns.CHAT .. ns.Tr(msg == "pause" and "paused: no arrow, messages or new commitments. /craftify resume to go on." or "resumed."))
        return
    end
    if msg:find("^since") then ns.TaskSince(msg:match("^since%s*(.*)")); return end -- the task audits' start time (Profit.lua)
    if msg == "dev log" then ns.LogSummary(); return end
    if msg == "workshop" or msg == "market" then if ns.ShowWorkshop then ns.ShowWorkshop() end; return end
    if msg == "dev log clear" then CraftifyDB.log = {}; print(ns.CHAT .. ns.Tr("log cleared.")); return end
    if msg == "dev mark3d" then if ns.Probe3D then ns.Probe3D() end; return end
    if msg == "dev collect on" or msg == "dev collect off" then -- the full collector for the data pipeline (Collect.lua)
        CraftifyDB.devCollect = msg == "dev collect on" or nil
        print(ns.CHAT .. ns.Tr(CraftifyDB.devCollect and "developer collection: on (every recipe, trainer service, vendor good and flight path is saved)." or "developer collection: off (only what Craftify reads back is saved)."))
        return
    end
    if msg == "dev items" then ns.SweepItems(); return end -- the game's vendor prices for every item (Collect.lua)
    -- /craftify perf: on (records anything over ns.PERF_MS), again: what was slow, grouped; "perf off" stops it
    if msg == "perf" or msg == "perf off" then ns.PerfCommand(msg == "perf off"); return end
    if msg == "fishmap" then
        CraftifyDB.fishMap = (CraftifyDB.fishMap ~= true) or nil -- always on <-> only while Fishing is picked
        print(ns.CHAT .. ns.Tr(CraftifyDB.fishMap and "fishing map shown." or "fishing map hidden."))
        if ns.FishMapRender then ns.FishMapRender() end
        return
    end
    if P:IsShown() and P.mode == "alone" then panelSound(false); P:Hide() else ns.ShowAlone() end
end
Craftify_Toggle = function() SlashCmdList.CRAFTIFY() end -- the addon drawer by the minimap

-- any item tooltip (bags, bank, AH, chat links): one Craftify line when your route needs it. Prices stay with
-- Auctionator, we don't repeat them. shortcut: only after the profession was opened this session (no plan before).
function ns.RouteTip(tt, id)
    local plan = ns.plan
    if ownTip or not id or not plan or not plan.shopping then return end
    for _, it in ipairs(plan.shopping) do
        if it.id == id then
            local got = have(id)
            tt:AddLine(ns.Tr(string.format("Craftify (to %d): need %d, in your bags and bank %d", plan.to, it.count, got)), 1, 0.82, 0)
            local where
            if got >= it.count then where = "|cff7fd17fYou have enough.|r"
            elseif it.source == "craft" then where = "Craft it yourself first: " .. recipeName(it.spell)
            elseif it.source == "vendor" then
                for _, g in ipairs(ns.VendorGroups(plan.shopping, ns.Faction(), ns.HereZone(), owned)) do
                    for _, x in ipairs(g.items) do
                        if x.id == id then where = "Vendor: " .. (g.npc == 0 and "any trade supplies vendor in a capital city" or (g.name .. ", " .. ns.ZoneName(g.zone))) end
                    end
                end
                where = where or "Vendor"
            elseif it.source == "none" then where = "No price yet: Check prices at the auction."
            else where = "Auction, ~" .. money(it.price) .. " each" end
            tt:AddLine(ns.Tr(where), 1, 1, 1, true)
            local lineName = ns.Tr(ns.LINE_NAMES[plan.line] or "the profession")
            if got > it.count then tt:AddLine(string.format(ns.Tr("Keep %d for %s; the rest you can sell"), it.count, lineName), 1, 0.65, 0.3, true)
            elseif got > 0 then -- looted leather must not go to the vendor by mistake
                tt:AddLine(string.format(ns.Tr("Don't sell (profession icon in your bags): needed to level %s in the next steps"), lineName), 1, 0.45, 0.3, true)
            end
            if got < it.count then
                for _, a in ipairs(ns.AltsHave(id)) do tt:AddDoubleLine(ns.Tr(a[1] .. ": mail it over"), a[2], 0.5, 1, 0.5, 1, 1, 1) end
            end
            return
        end
    end
end
-- a fish: the zones where you catch it most
function ns.FishTip(tt, id)
    local where = id and ns.FISH_NAMES[id] and ns.FishWhere(id)
    if not where then return end
    local parts = {}
    for i = 1, math.min(3, #where) do parts[#parts + 1] = ns.FISH_ZONES[where[i][1]][1] .. string.format(" %.0f%%", where[i][2] / 10) end
    tt:AddLine(ns.Tr("Craftify fishing: ") .. table.concat(parts, ", "), 0.55, 0.8, 1, true)
end
-- an English client's tooltip font has no Cyrillic: only the lines we
-- added, and only when that font can't draw them, get Craftify's font; each gets its own font back when the tooltip clears
local tipFixed, noCyr = {}, {}
local function tipFont(tt, from)
    local name = ns.CYR_LANGS[ns.Lang()] and tt.GetName and tt:GetName()
    local n = tonumber((safe(tt.NumLines, tt)))
    if type(name) ~= "string" or not n then return end
    for i = from, n do
        for _, side in ipairs({ "Left", "Right" }) do
            local fs = _G[name .. "Text" .. side .. i]
            local file, size, flags
            if fs then file, size, flags = fs:GetFont() end -- ("fs and fs:GetFont()" would keep the file only)
            if file and file ~= ns.FONT.body and type(size) == "number" and size > 0 then -- (a line with no size yet can't take a font)
                if noCyr[file] == nil then noCyr[file] = ns.FontMissing(file, ns.LANG_LETTERS[ns.Lang()]) ~= nil end
                if noCyr[file] then tipFixed[fs] = { file, size, flags }; fs:SetFont(ns.FONT.body, size, flags) end
            end
        end
    end
end
ns.TipFont = tipFont -- the offline test
function ns.TipFontReset()
    for fs, f in pairs(tipFixed) do fs:SetFont(f[1], f[2], f[3]) end
    tipFixed = {}
end
for _, t in ipairs({ GameTooltip, ItemRefTooltip }) do if t and t.HookScript then t:HookScript("OnTooltipCleared", ns.TipFontReset) end end
local function itemTips(tt, id, data)
    if ns.Secret(id) then return end -- hidden item data (Forever instances): nothing to add
    local from = (tonumber((safe(tt.NumLines, tt))) or 0) + 1
    ns.Try("tip route", ns.RouteTip, tt, id); ns.Try("tip fish", ns.FishTip, tt, id); if ns.DisenchantTip then ns.Try("tip de", ns.DisenchantTip, tt, id) end; if ns.SellTip then ns.Try("tip sell", ns.SellTip, tt, id) end; ns.Try("tip price", ns.PriceTip, tt, id)
    if not ownTip then ns.Try("tip seen", ns.SeenTip, tt, data or { id = id }); ns.Try("tip crate", ns.CrateTip, tt, id) end -- writs and crates learned as you see them (Collect.lua, Writs.lua)
    ns.Try("tip font", tipFont, tt, from)
end
if TooltipDataProcessor and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt, data)
        if tt == GameTooltip or tt == ItemRefTooltip then itemTips(tt, data and data.id, data) end
    end)
else
    GameTooltip:HookScript("OnTooltipSetItem", function(tt)
        local ok, _, link = pcall(tt.GetItem, tt)
        itemTips(tt, ok and type(link) == "string" and not ns.Secret(link) and tonumber(link:match("item:(%d+)")))
    end)
end

-- ---------- bags: a small profession icon on every route material ----------
-- Display only, on the game's own bags.
function ns.RouteNeed(id) -- how many the route uses (0 = not a route material)
    local plan = ns.plan
    if not (id and plan and plan.shopping) then return 0 end
    for _, it in ipairs(plan.shopping) do if it.id == id then return it.count or 0 end end
    return 0
end
do -- (a block: its locals don't count against the file's 200)
local function lineIcon() return ns.plan and safe(C_Spell.GetSpellTexture, LINE_SPELL[ns.plan.line]) or 134400 end
local keepTex = setmetatable({}, { __mode = "k" }) -- our icons, kept off Blizzard's button tables
local glowTex = setmetatable({}, { __mode = "k" })
-- recipes the quest says to learn from your bags: they glow
local ptl = {} -- one answer per frame: bag widgets ask once per item button (each ask re-counted the bags)
function ns.PatternsToLearn()
    local now = GetTime()
    if ptl.set and ptl.t == now and ptl.qc == ns.questCache and ptl.bq == ns.BuildQuest and ptl.qc ~= nil then return ptl.set end
    local set, q = {}, ns.plan and ns.BuildQuest and ns.BuildQuest()
    ptl.set, ptl.t, ptl.qc, ptl.bq = set, now, ns.questCache, ns.BuildQuest
    for _, o in ipairs(q and q.objectives or {}) do if o.kind == "pattern" and not o.done and o.id then set[o.id] = true end end
    return set
end
local function markButton(b, bag, slot, learn)
    local id = C_Container and safe(C_Container.GetContainerItemID, bag, slot)
    local rn = ns.RouteNeed(id)
    local need = rn > 0
    local t = keepTex[b]
    if need and not t then t = b:CreateTexture(nil, "OVERLAY", nil, 7); t:SetSize(14, 14); t:SetPoint("TOPLEFT", 2, -2); keepTex[b] = t end
    if t then t:SetShown(need); if need then t:SetTexture(lineIcon()); t:SetAlpha(have(id) >= rn and 0.45 or 1) end end -- dim: enough already
    local on, g = id and learn and learn[id], glowTex[b]
    if on and not g then g = b:CreateTexture(nil, "OVERLAY", nil, 6); g:SetAllPoints(); g:SetColorTexture(1, 0.82, 0.2, 0.35); glowTex[b] = g end
    if g then g:SetShown(on and true or false) end
end
local function markFrame(frame)
    if not (frame and frame.IsShown and frame:IsShown()) then return end
    local learn = ns.PatternsToLearn()
    if frame.EnumerateValidItems then
        for _, b in frame:EnumerateValidItems() do markButton(b, b:GetBagID(), b:GetID(), learn) end
    else
        local name = frame:GetName()
        for i = 1, rawget(frame, "size") or 0 do local b = name and _G[name .. "Item" .. i]; if b then markButton(b, frame:GetID(), b:GetID(), learn) end end
    end
end
local function bagFrames() local out = { rawget(_G, "ContainerFrameCombinedBags") }; for i = 1, 13 do out[#out + 1] = rawget(_G, "ContainerFrame" .. i) end; return out end
function ns.BagsRefresh()
    for _, f in ipairs(bagFrames()) do pcall(markFrame, f) end
end
if hooksecurefunc then
    pcall(hooksecurefunc, "ContainerFrame_Update", function(f) pcall(markFrame, f) end) -- classic bags
    for _, f in ipairs(bagFrames()) do
        if type(f.UpdateItems) == "function" then pcall(hooksecurefunc, f, "UpdateItems", function(s) pcall(markFrame, s) end) end -- newer bags
    end
end
end

ns.ShopItems = shopItems -- the offline test
ns.Panel = P -- the offline test looks at it
