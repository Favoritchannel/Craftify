-- CraftPath "Profit" (the author): what to craft for gold right now, from today's prices. Two ways to sell:
--   auction - the lowest listing minus an undercut, after the 5% cut and the deposit you lose on unsold postings,
--             capped by a realistic share of the daily sales; ranked only on fresh prices (your check or Auctionator
--             within a day); snapshot prices are shown grey, never ranked;
--   vendor  - the fixed vendor price: the safe one; shown only when it clearly pays (>= 10% of the materials, >= 5c).
-- Recipes you know, and ones you could learn now (with how many crafts pay the fee back). Information only.
-- Rules from the council's economist (2026-12-03), see notes/craftpath_plan.md.
local _, ns = ...
local safe = ns.safe

local CUT, UNDERCUT, FRESH_DAY = 0.05, 0.01, 86400

-- the product's sale price at the auction and how fresh it is: own check (lowest lot for 1) or Auctionator, else the
-- snapshot (stale)
local function salePrice(id)
    local s = CraftPathDB.scanned[id]
    if type(s) == "table" and s[1] and time() - (s[2] or 0) <= FRESH_DAY then return s[1], true, s[3] == "a" and "Auctionator" or "check" end
    if ns.AuctionatorRecent then
        local a = ns.AuctionatorRecent(id)
        if a then return a, true, "Auctionator" end
    end
    local it = ns.ITEMS[id]
    if it and it[3] > 0 then return it[3], false, "snapshot" end
end

-- your share of the daily sales: the economist's middle share; our data has no listed stock to pick 25% or 5% (QA)
local SHARE = 0.10

-- every profit idea for a profession line: { spell, id, yield, cost, mode "ah"/"vendor", each (net per craft),
-- perHour, perDay, sells (a day, upper bound), fresh, risk "safe"/"normal"/"risky", learn (fee or nil), payback,
-- levels (gives skill now), matsOld (a material priced from the snapshot) }
local cache -- the tab re-renders on every scroll: build once per profession, skill, prices and known recipes (QA)
function ns.ProfitIdeas(line, skill, ctx)
    local nKnown = 0
    for _ in pairs(CraftPathCharDB.known or {}) do nKnown = nKnown + 1 end
    local key = table.concat({ line, skill, ns.ProfitPriceAge() or 0, nKnown, CraftPathDB.sellMode or "", ns.pricesVersion or 0 }, ":")
    if not ctx and cache and cache.key == key and time() - cache.t < 60 then return cache.out end
    local out = ns.ProfitIdeasNow(line, skill, ctx)
    if not ctx then cache = { key = key, out = out, t = time() } end
    return out
end
function ns.ProfitIdeasNow(line, skill, ctx)
    ctx = ctx or ns.Memo(ns.Ctx()) -- our own throwaway ctx: prices memoized for this one pass
    local known = CraftPathCharDB.known or {}
    local out = {}
    for _, spell in ipairs(ns.LineSpells(line)) do
        local r = ns.RECIPES[spell]
        if r[2] and r[2] > 0 and r[4] <= math.max(1, skill) then
            local isKnown = known[spell] or r[8] == "s"
            local fee = not isKnown and ns.LearnCost(spell, r, ctx) or nil
            if isKnown or fee then
                local cost, parts, missing = ns.RecipeCost(r, ctx)
                if not missing and cost > 0 then
                    local yield = math.max(1, r[3] or 1)
                    local matsOld = false
                    local sure = true -- "safe" only when every material has a sure price: a vendor or your own check
                    for _, p in ipairs(parts) do
                        if p.source == "snapshot" then matsOld = true end
                        if p.source ~= "vendor" and p.source ~= "ah" then sure = false end
                    end
                    local cast = ns.CastTime and ns.CastTime(spell) or 3
                    local it = ns.ITEMS[r[2]] or {}
                    local bind = select(14, safe(C_Item.GetItemInfo, r[2]))
                    if bind == nil and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, r[2]) end -- not cached yet: next time
                    local bop = bind == 1
                    local best
                    -- vendor: guaranteed
                    local vend = (it[2] or 0) * yield
                    local vProfit = vend * 0.9 - cost -- a 10% margin for the walk and price moves
                    if vend > 0 and vProfit >= math.max(cost * 0.10, 5) then
                        best = { mode = "vendor", each = vend - cost, risk = sure and "safe" or "normal" }
                    end
                    -- auction: fresh prices only, a real market, not bind-on-pickup
                    local price, fresh, src = salePrice(r[2])
                    local sold = it[4] or 0
                    if price and not bop and sold >= ns.SELL_MIN_SOLD then
                        local net = price * (1 - UNDERCUT) * (1 - CUT) * yield
                        local depositLoss = (it[2] or 0) * 0.30 * yield -- a 24 h deposit lost about once per sale (middle share)
                        local aProfit = net - cost - depositLoss
                        local perDay = math.max(1, math.floor(sold * SHARE + 0.5))
                        local risky = sold < 10 or matsOld or bind == nil
                        if aProfit > 0 and (not best or aProfit > best.each) and fresh then
                            best = { mode = "ah", each = aProfit, risk = risky and "risky" or "normal", src = src, perDay = perDay }
                        elseif aProfit > 0 and not fresh and not best then
                            best = { mode = "ah", each = aProfit, risk = "risky", stale = true, src = src, perDay = perDay }
                        end
                    end
                    if best then
                        best.spell, best.id, best.yield, best.cost, best.matsOld = spell, r[2], yield, cost, matsOld
                        best.perHour = best.each * 3600 / (cast + 0.5)
                        best.sells = sold
                        best.learn = fee
                        best.owned = fee and fee <= 1 or nil -- the pattern is in your bags (LearnCost says 1c)
                        best.payback = fee and fee > 1 and math.ceil(fee / math.max(1, best.each)) or nil
                        best.levels = ns.Chance(r, skill) > 0
                        best.make = best.mode == "ah" and math.min(40, (best.perDay or 1) * 2) or 20
                        best.batch = best.each * best.make -- what the suggested run earns: the auction only sells so many a day (QA)
                        -- sustainable income (the author: "~90g/h" for a charge that sells ~55 a day was a lie): at the auction your share of
                        -- the daily demand per day; a vendor buys without limit, so per hour stays honest there
                        best.daily = best.mode == "ah" and best.each * (best.perDay or 1) / yield or nil
                        best.value = best.daily or best.perHour
                        out[#out + 1] = best
                    end
                end
            end
        end
    end
    -- fresh first, known before learnable, then sustainable income (auction: a day of your share of demand; vendor: an hour)
    local rank = { safe = 0, normal = 1, risky = 2 }
    table.sort(out, function(a, b)
        if (a.stale and 1 or 0) ~= (b.stale and 1 or 0) then return not a.stale end
        if (a.learn and 1 or 0) ~= (b.learn and 1 or 0) then return not a.learn end
        if a.value ~= b.value then return a.value > b.value end
        if a.spell ~= b.spell then return a.spell < b.spell end
        return rank[a.risk] < rank[b.risk]
    end)
    return out
end

-- the newest price behind the ideas (for the "Prices: ... ago" line)
function ns.ProfitPriceAge()
    local newest = 0
    for _, s in pairs(CraftPathDB.scanned or {}) do if type(s) == "table" and (s[2] or 0) > newest then newest = s[2] end end
    return newest > 0 and newest or nil
end
