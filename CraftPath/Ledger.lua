-- The money summary per profession (the author): "Spent 12g 40s · Sold 3g 10s · Net 9g 30s" under the header, on the Costs tab and
-- in the stage summary. Spend is the journey ledger (Core.lua, booked only once the purse really dropped); income is new:
-- vendor sales of items a profession makes (while a merchant is open) and auction sales (the mail's "Auction successful"
-- money, by the invoice's item). Per character in CraftPathCharDB.journey, mirrored account-wide in CraftPathDB.ledger.
-- Information only: it reads what you do, it never sells or takes mail.
local _, ns = ...
local safe = ns.safe

local function charKey() return (safe(UnitName, "player") or "?") .. "-" .. (safe(GetRealmName) or "?") end

-- income booked only when the purse really went up, in one burst with the buys (Core.lua ns.MoneyConfirm, QA L2: selling
-- crafts and buying thread in one merchant visit cancelled out)
function ns.IncomeConfirm(line, kind, cap, id)
    ns.MoneyConfirm(1, line, kind, cap, id, nil, nil, function(l, k, c, i) ns.JourneyIncome(l, k, c, i) end)
end
function ns.JourneyIncome(line, kind, copper, id)
    local j = ns.Journey(line, true)
    if not j or j.done or not copper or copper <= 0 then return end
    j[kind] = (j[kind] or 0) + copper
    ns.Log({ k = "income", line = line, kind = kind, c = copper, id = id })
    local rec = type(CraftPathCharDB.quest) == "table" and CraftPathCharDB.quest[line]
    if rec and rec.spent then rec.sold = (rec.sold or 0) + copper end -- this stage's sales
    ns.LedgerMirror(line)
    if ns.LedgerUpdate then ns.LedgerUpdate() end
end
function ns.LedgerOf(j)
    local spent = j and ns.JourneyTotal(j) or 0
    local sold = j and ((j.soldVendor or 0) + (j.soldAH or 0)) or 0
    return spent, sold, spent - sold
end
function ns.LedgerMirror(line)
    if not CraftPathDB then return end
    local all = CraftPathDB.ledger or {}
    CraftPathDB.ledger = all
    local me = all[charKey()] or {}
    all[charKey()] = me
    local spent, sold = ns.LedgerOf(ns.Journey(line))
    local ct = ns.CraftTimeOf and ns.CraftTimeOf(line) -- crafting time (CraftTime.lua), for the report's all-characters total
    me[line] = { spent = spent, sold = sold, sec = ct and ct.sec, n = ct and ct.n, ups = ct and ct.ups }
end
-- "Spent X — sold Y (vendor A + auction B) — net Z" (the author); short = without the split, when one line can't hold it
function ns.LedgerText(line, short)
    local j = ns.Journey(line)
    local spent, sold, net = ns.LedgerOf(j)
    if spent == 0 and sold == 0 then return nil end
    local M = function(c) return ns.Money(c, true) end
    local netS = net >= 0 and M(net) or ("+" .. M(-net))
    if short then return string.format(ns.Tr("Spent %s — sold %s — net %s"), M(spent), M(sold), netS) end
    return string.format(ns.Tr("Spent %s — sold %s (vendor %s + auction %s) — net %s"), M(spent), M(sold), M(j.soldVendor or 0), M(j.soldAH or 0), netS)
end

-- one-time backfill (the author: sold dynamite before Ledger.lua was loaded, the header said "sold 0c"): the quest log's sell rows
-- that shrank or went away, before this profession's first booked sale, at the vendor price, marked as an estimate.
-- The log is account-wide: only entries within this character's journey (its start time and skill range) count.
function ns.LedgerBackfill(line)
    local j = ns.Journey(line)
    if not j or j.backfilled or j.done or not (CraftPathDB and type(CraftPathDB.log) == "table") then return end
    j.backfilled = true
    local L, cut = CraftPathDB.log, math.huge
    for _, e in ipairs(L) do if (e.k == "income" or e.k == "incomeEst") and e.line == line then cut = e.t or 0; break end end -- never twice: the Ledger's own records win
    local sk, last, sold = ns.Skill(line), {}, {}
    for _, e in ipairs(L) do
        if (e.t or 0) >= cut then break end
        if e.k == "quest" and e.line == line and (e.t or 0) >= (j.t or 0) and (e.skill or 0) >= (j.from or 1) and (e.skill or 0) <= sk then
            for id, n in (e.add or ""):gmatch("sell:(%d+)=(%d+)") do last[id] = tonumber(n) end
            for id, a, b in (e.chg or ""):gmatch("sell:(%d+):(%d+)>(%d+)") do
                a, b = tonumber(a), tonumber(b)
                if b < a then sold[id] = (sold[id] or 0) + a - b end
                last[id] = b
            end
            for id in (e.gone or ""):gmatch("sell:(%d+)") do sold[id] = (sold[id] or 0) + (last[id] or 0); last[id] = nil end
        end
    end
    local est = 0
    for id, n in pairs(sold) do
        id = tonumber(id)
        local each = ns.ITEMS and ns.ITEMS[id] and ns.ITEMS[id][2]
        if not each or each <= 0 then each = select(11, safe(GetItemInfo, id)) end
        if type(each) == "number" and each > 0 then est = est + each * n end
    end
    if est > 0 then
        j.soldVendor, j.soldEst = (j.soldVendor or 0) + est, (j.soldEst or 0) + est
        ns.Log({ k = "incomeEst", line = line, c = est, source = "log estimate" })
        ns.LedgerMirror(line)
    end
end

-- auctions you post: the deposit is spend for the item's profession (kept when it expires or is cancelled; a sale's money
-- comes back through the invoice, deposit included), and the listing waits in CraftPathCharDB.posted until it sells,
-- comes back by mail, or 48 h pass
local POST_TTL = 48 * 3600
local function posted()
    CraftPathCharDB.posted = type(CraftPathCharDB.posted) == "table" and CraftPathCharDB.posted or {}
    local P, now, keep = CraftPathCharDB.posted, time(), {}
    for _, p in ipairs(P) do if now - (p.t or 0) < POST_TTL then keep[#keep + 1] = p end end
    CraftPathCharDB.posted = keep
    return keep
end
function ns.LedgerOnPost(id, count, price, deposit)
    local line = id and ns.ProductLine(id)
    if not (line and ns.Journey(line)) then return end
    if type(deposit) == "number" and deposit > 0 then ns.SpendConfirm(line, "deposit", deposit, id, count) end
    local P = posted()
    P[#P + 1] = { id = id, n = count or 1, price = price or 0, t = time(), line = line }
    if ns.LedgerUpdate then ns.LedgerUpdate() end
end
local function unpost(id) -- the first listing of that item is over (sold, expired or cancelled)
    local P = posted()
    for i, p in ipairs(P) do if p.id == id then table.remove(P, i); return true end end
end
function ns.LedgerPostedOf(id) -- units of this item on the auction now (the sell advice counts them in the demand)
    local n = 0
    for _, p in ipairs(posted()) do if p.id == id then n = n + (p.n or 1) end end
    return n
end
function ns.LedgerPending(line) -- items on the auction now and what they'd bring
    local n, c = 0, 0
    for _, p in ipairs(posted()) do if p.line == line then n, c = n + p.n, c + p.price end end
    return n, c
end
local function subjectItem(subject, fmt) -- "Auction expired: %s" -> the item name
    if type(subject) ~= "string" or type(fmt) ~= "string" then return nil end
    local pat = "^" .. fmt:gsub("([%^%$%(%)%.%[%]%*%+%-%?])", "%%%1"):gsub("%%s", "(.+)") .. "$"
    return subject:match(pat)
end
local function onMailBack(index) -- an expired or cancelled auction's letter: the listing is over
    if not GetInboxHeaderInfo then return end
    local subject = select(4, safe(GetInboxHeaderInfo, index))
    local name = subjectItem(subject, AUCTION_EXPIRED_MAIL_SUBJECT or "Auction expired: %s") or subjectItem(subject, AUCTION_REMOVED_MAIL_SUBJECT or "Auction cancelled: %s")
    local id = name and ns.ProductByName(name)
    if id and unpost(id) and ns.LedgerUpdate then ns.LedgerUpdate() end
end
ns.LedgerOnMailBack = onMailBack -- the offline test

-- which profession makes an item (its products), and the client's names of those items (auction invoices carry names)
local productLine, byName, byNameAt, byNameFull
function ns.ProductLine(id)
    if not productLine then
        productLine = {}
        for _, r in pairs(ns.RECIPES or {}) do if r[2] and r[2] > 0 and not productLine[r[2]] then productLine[r[2]] = r[1] end end
    end
    return productLine[id]
end
-- the client's names of the products; items the client hadn't cached got our English name, so a miss rebuilds the table
-- (at most every 30 s) once some names may have arrived (QA 12-05: a RU invoice for an uncached item never matched)
function ns.ProductByName(name)
    if type(name) ~= "string" then return nil end
    local now = safe(GetTime) or 0
    if not byName or (not byName[name] and not byNameFull and now - (byNameAt or 0) >= 30) then
        byName, byNameAt, byNameFull = {}, now, true
        ns.ProductLine(0)
        for id in pairs(productLine) do
            local n = C_Item and C_Item.GetItemNameByID and safe(C_Item.GetItemNameByID, id)
            if not n then byNameFull = false; n = ns.ITEMS and ns.ITEMS[id] and ns.ITEMS[id][1] end
            if n then byName[n] = id end
        end
    end
    return byName[name]
end

-- a vendor sale: the bag slot used while a merchant window is open, an item one of your leveled professions makes.
-- The hook runs after the call, when the client may already have emptied the slot (QA 12-05: "Sold 0" after selling crafts):
-- the bags as they were before, read at MERCHANT_SHOW and after every bag change while the merchant is open, come first.
local bagCache = {}
local function readSlot(bag, slot)
    local info = C_Container and C_Container.GetContainerItemInfo and safe(C_Container.GetContainerItemInfo, bag, slot)
    if type(info) == "table" and info.itemID then return { info.itemID, info.stackCount or 1 } end
end
function ns.LedgerSnapBags()
    bagCache = {}
    local nslots = C_Container and C_Container.GetContainerNumSlots
    if not nslots then return end
    for bag = 0, 4 do for slot = 1, safe(nslots, bag) or 0 do bagCache[bag * 100 + slot] = readSlot(bag, slot) end end
end
local function onUse(bag, slot)
    if not (MerchantFrame and MerchantFrame:IsShown()) then return end
    local key = (tonumber(bag) or -1) * 100 + (tonumber(slot) or 0)
    local was = bagCache[key] or readSlot(bag, slot)
    bagCache[key] = nil -- booked once: a second click on the emptied slot sells nothing
    local id, count = was and was[1], was and was[2]
    local line = id and ns.ProductLine(id)
    if not (line and ns.Journey(line)) then return end -- only professions Craftify follows on this character
    local each = ns.ITEMS and ns.ITEMS[id] and ns.ITEMS[id][2]
    if not each or each <= 0 then each = select(11, safe(GetItemInfo, id)) end
    if type(each) == "number" and each > 0 then ns.IncomeConfirm(line, "soldVendor", each * (count or 1), id) end
end
ns.LedgerOnUse = onUse -- the offline test
-- an auction sale: money taken from an "Auction successful" letter (its invoice names the item)
local function onTakeMoney(index)
    if not (GetInboxHeaderInfo and GetInboxInvoiceInfo) then return end
    local money = select(5, safe(GetInboxHeaderInfo, index))
    local kind, itemName = safe(GetInboxInvoiceInfo, index)
    if kind ~= "seller" or type(money) ~= "number" or money <= 0 then return end
    local id = ns.ProductByName(itemName)
    local line = id and ns.ProductLine(id)
    if id then unpost(id) end -- the listing sold
    if line and ns.Journey(line) then ns.IncomeConfirm(line, "soldAH", money, id) end
end
ns.LedgerOnTakeMoney = onTakeMoney -- the offline test
-- posting: the retail-style C_AuctionHouse (PostItem / PostCommodity) or the old PostAuction, whichever this client has.
-- The deposit is read right after the call (the item is still locked in the bag); the purse drop confirms it (MoneyConfirm)
local function onPostCA(commodity, loc, duration, quantity, a, b)
    local id = loc and C_Item and C_Item.GetItemID and safe(C_Item.GetItemID, loc)
    if not id then return end
    local dep = commodity and safe(C_AuctionHouse.CalculateCommodityDeposit, id, duration, quantity)
        or (not commodity and safe(C_AuctionHouse.CalculateItemDeposit, loc, duration, quantity))
    local price = commodity and (a or 0) * (quantity or 1) or (b or a or 0) -- commodity: unit price; item: bid, buyout
    ns.LedgerOnPost(id, quantity or 1, price, dep)
end
local function onPostOld(minBid, buyout, runTime, stackSize, numStacks)
    local id = GetAuctionSellItemInfo and select(10, safe(GetAuctionSellItemInfo))
    if not id then return end
    local n = (stackSize or 1) * (numStacks or 1)
    local dep = CalcAuctionDeposit and safe(CalcAuctionDeposit, runTime, stackSize, numStacks) or (GetAuctionDeposit and safe(GetAuctionDeposit, runTime, minBid, buyout, stackSize, numStacks))
    ns.LedgerOnPost(id, n, (buyout or minBid or 0) * (numStacks or 1), dep)
end
if hooksecurefunc then
    if C_Container and C_Container.UseContainerItem then pcall(hooksecurefunc, C_Container, "UseContainerItem", ns.Guard("hook sell", onUse))
    elseif UseContainerItem then pcall(hooksecurefunc, "UseContainerItem", ns.Guard("hook sell", onUse)) end
    if TakeInboxMoney then pcall(hooksecurefunc, "TakeInboxMoney", ns.Guard("hook mail money", onTakeMoney)) end
    if AutoLootMailItem then pcall(hooksecurefunc, "AutoLootMailItem", ns.Guard("hook mail loot", function(i) onMailBack(i); onTakeMoney(i) end)) end
    if TakeInboxItem then pcall(hooksecurefunc, "TakeInboxItem", ns.Guard("hook mail item", onMailBack)) end
    if C_AuctionHouse and C_AuctionHouse.PostCommodity then pcall(hooksecurefunc, C_AuctionHouse, "PostCommodity", ns.Guard("hook post", function(...) onPostCA(true, ...) end)) end
    if C_AuctionHouse and C_AuctionHouse.PostItem then pcall(hooksecurefunc, C_AuctionHouse, "PostItem", ns.Guard("hook post", function(...) onPostCA(false, ...) end)) end
    if PostAuction then pcall(hooksecurefunc, "PostAuction", ns.Guard("hook post", onPostOld)) end
end
ns.LedgerOnPostCA, ns.LedgerOnPostOld = onPostCA, onPostOld -- the offline test
do
    local bev = CreateFrame("Frame")
    for _, e in ipairs({ "MERCHANT_SHOW", "BAG_UPDATE_DELAYED" }) do pcall(bev.RegisterEvent, bev, e) end
    bev:SetScript("OnEvent", ns.Guard("ledger bags", function(_, e)
        if e == "MERCHANT_SHOW" or (MerchantFrame and MerchantFrame:IsShown()) then ns.LedgerSnapBags() end
    end))
end

-- the header line under "Engineering 126 / 150", with the breakdown and every character's totals in its tooltip
local P = ns.Panel
local box = CreateFrame("Frame", nil, P); box:SetSize(420, 14); box:SetPoint("LEFT", P.sub, "RIGHT", 14, -1); box:EnableMouse(true) -- on the skill line: under it, it sat on the bar's 75/150/225 labels (the author)
local txt = ns.Translated(box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")); ns.SkinFont(txt, "GameFontDisableSmall")
txt:SetPoint("LEFT"); txt:SetJustifyH("LEFT"); txt:SetWordWrap(false); txt:SetWidth(420) -- room for the vendor + auction split (the author); the tooltip has the details
P.ledger = txt
function ns.LedgerUpdate()
    local line = ns.plan and not P.overview and ns.plan.line
    if line then ns.LedgerBackfill(line) end
    local t = line and ns.LedgerText(line)
    box:SetShown(t ~= nil)
    if t then
        txt:SetText(t)
        if (txt:GetStringWidth() or 0) > 460 then txt:SetText(ns.LedgerText(line, true)) end -- one line; the split is in the tooltip
    end
end
ns.On(function() ns.Try("ledger", ns.LedgerUpdate) end)
box:SetScript("OnEnter", function(self)
    local line = ns.plan and ns.plan.line
    local j = line and ns.Journey(line)
    if not j then return end
    local M = function(c) return ns.Money(c or 0, true) end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
    GameTooltip:AddLine(ns.Tr(ns.LINE_NAMES[line] or "") .. ": " .. ns.Tr("money so far"), 1, 0.82, 0)
    GameTooltip:AddDoubleLine(ns.Tr("Auction"), M(j.ah), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine(ns.Tr("Vendors"), M(j.vendor), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine(ns.Tr("Trainers"), M(j.trainer), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine(ns.Tr("Recipes bought"), M(j.recipe), 1, 1, 1, 1, 1, 1)
    if (j.deposit or 0) > 0 then GameTooltip:AddDoubleLine(ns.Tr("Auction deposits"), M(j.deposit), 1, 1, 1, 1, 1, 1) end
    GameTooltip:AddDoubleLine(ns.Tr("Sold to vendors"), "-" .. M(j.soldVendor), 0.5, 0.9, 0.5, 0.5, 0.9, 0.5)
    if (j.soldEst or 0) > 0 then GameTooltip:AddLine(ns.Tr("(includes estimate from the log)"), 0.6, 0.6, 0.6) end
    GameTooltip:AddDoubleLine(ns.Tr("Sold at the auction"), "-" .. M(j.soldAH), 0.5, 0.9, 0.5, 0.5, 0.9, 0.5)
    local pn, pc = ns.LedgerPending(line)
    if pn > 0 then GameTooltip:AddLine(string.format(ns.Tr("On the auction now: %d items (~%s)"), pn, M(pc)), 0.6, 0.8, 1) end
    local tS, tD = 0, 0
    for _, chars in pairs(CraftPathDB.ledger or {}) do local x = chars[line]; if x then tS, tD = tS + (x.spent or 0), tD + (x.sold or 0) end end
    if tS > 0 or tD > 0 then GameTooltip:AddDoubleLine(ns.Tr("All your characters"), M(tS) .. " / " .. M(tD), 0.7, 0.7, 0.7, 0.7, 0.7, 0.7) end
    GameTooltip:Show()
end)
box:SetScript("OnLeave", function() GameTooltip:Hide() end)
