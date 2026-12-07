-- Craftify. Copyright (c) 2026 Favoritchannel. License: GPL-2.0-or-later (see LICENSE and NOTICE).
-- Craftify: sell leftovers at the auction when it clearly pays, even with "Selling: vendor only" (that setting is about
-- planning). the player: Elixir of Giant Growth to a vendor for 50c while the auction pays ~7s. Information only: Craftify never
-- posts an auction; a click opens Auctionator's Selling tab, nothing more.
local _, ns = ...

ns.AH_UNDERCUT = 1     -- copper under the lowest listing
ns.AH_HOURS = 24       -- the listing the deposit is estimated for
ns.AH_SHARE = 0.10     -- your share of the daily sales (Profit.lua's middle share)
ns.AH_DAYS = 2         -- post at most this many days of your share at once

-- the deposit for one unit: 15% of the vendor price per 12 h (24 h = 30%, as Profit.lua counts it)
-- shortcut: the classic-era rate from the vendor price; the posting window's own figure is booked by Ledger.lua
function ns.AHDeposit(vendor, hours)
    if type(vendor) ~= "number" or vendor <= 0 then return 0 end
    return math.floor(vendor * 0.15 * (hours or ns.AH_HOURS) / 12)
end

-- pure: lowest listing, vendor price, market sales a day, how many you hold, how many you already posted (Ledger),
-- mineDay = your own measured sales a day (Ledger.lua SellThrough, enough sales) in place of a share of the market's
-- -> nil, or { each (net a unit), vendor, lowest, deposit, sold, post (now), rest (to a vendor), gain, measured }
function ns.AHSellCalc(lowest, vendor, sold, count, pending, mineDay)
    vendor, sold, count, pending = vendor or 0, sold or 0, count or 0, pending or 0
    if type(lowest) ~= "number" or lowest <= ns.AH_UNDERCUT or count <= 0 then return nil end
    local deposit = ns.AHDeposit(vendor)
    local each = math.floor((lowest - ns.AH_UNDERCUT) * (1 - ns.CUT)) - deposit
    if each < math.max(2 * vendor, vendor + 50) then return nil end -- the gap is too small to bother
    if sold < ns.SELL_MIN_SOLD and not mineDay then return nil end -- no real market: one sale a week
    local mine = math.max(1, math.floor((mineDay or sold * ns.AH_SHARE) + 0.5))
    local post = math.min(count, ns.AH_DAYS * mine - pending) -- what you already listed eats the same demand
    if post < 1 then return nil end
    return { each = each, vendor = vendor, lowest = lowest, deposit = deposit, sold = sold, mine = mine, post = post,
             rest = count - post, gain = (each - vendor) * post, pending = pending, measured = mineDay ~= nil }
end

-- an item in your bags with the plan's prices
function ns.SellAdvice(id, count, ctx)
    ctx = ctx or (ns.plan and ns.plan.ctx)
    if not (ctx and type(id) == "number" and id > 0 and ctx.auctionPrice) then return nil end
    local st = ns.SellThrough and ns.SellThrough(id)
    return ns.AHSellCalc(ctx.auctionPrice(id), ctx.vendorSell(id), ctx.soldPerDay and ctx.soldPerDay(id) or 0, count,
        ns.LedgerPostedOf and ns.LedgerPostedOf(id) or 0, st and st.enough and st.perDay or nil)
end

function ns.SellAdviceText(name, a)
    if a.measured then
        return string.format(ns.Tr("Sell %s at the auction: ~%s each (vendor %s) — post %d of %d now, your sales ~%d a day"),
            name, ns.Money(a.each), ns.Money(a.vendor), a.post, a.post + a.rest, a.mine) .. (a.rest > 0 and ns.Tr("; the rest to a vendor") or "")
    end
    return string.format(ns.Tr("Sell %s at the auction: ~%s each (vendor %s) — post %d of %d now, ~%d sell a day"),
        name, ns.Money(a.each), ns.Money(a.vendor), a.post, a.post + a.rest, a.sold)
        .. (a.rest > 0 and ns.Tr("; the rest to a vendor") or "")
end

-- tooltip lines: how the price was worked out, and what a click does
function ns.SellAdviceTip(a, tt)
    tt = tt or GameTooltip
    tt:AddLine(string.format(ns.Tr("Lowest listing %s - 1c, after the 5%% cut and a %s deposit: ~%s each. Auction is worth +%s for these."),
        ns.Money(a.lowest), ns.Money(a.deposit), ns.Money(a.each), ns.Money(a.gain)), 1, 1, 1, true)
    if (a.pending or 0) > 0 then tt:AddLine(string.format(ns.Tr("%d already on the auction: counted in the daily demand."), a.pending), 0.8, 0.8, 0.8, true) end
    tt:AddLine(ns.Tr("Click: open Auctionator's Selling tab (Craftify never posts for you)."), 0.5, 1, 0.5, true)
end

-- the item tooltip: a product (or this profession's material) in your bags that the route doesn't need
function ns.SellTip(tt, id)
    local plan = ns.plan
    if not (plan and id and C_Item and C_Item.GetItemCount) or (ns.RouteNeed and ns.RouteNeed(id) > 0) then return end
    if not ((ns.ProductLine and ns.ProductLine(id)) or (ns.reagentsOf and ns.reagentsOf[plan.line] and ns.reagentsOf[plan.line][id])) then return end
    local n = ns.InBags(id)
    local a = n > 0 and ns.SellAdvice(id, n, plan.ctx)
    if not a then return end
    tt:AddLine("Craftify: " .. string.format(ns.Tr("auction ~%s each (vendor %s): post %d of %d, ~%d sell a day"), ns.Money(a.each), ns.Money(a.vendor), a.post, n, a.sold), 0.4, 1, 0.5, true)
end

-- the AH window with Auctionator: its Selling tab (a tab switch like OpenAuctionatorList, never a post). false: not here
function ns.OpenAuctionatorSelling()
    local ahOpen = (AuctionHouseFrame and AuctionHouseFrame:IsShown()) or (AuctionFrame and AuctionFrame:IsShown())
    if InCombatLockdown() or not (ahOpen and AuctionatorTabs_Selling and AuctionatorTabs_Selling.Click) then return false end
    return (pcall(AuctionatorTabs_Selling.Click, AuctionatorTabs_Selling))
end
