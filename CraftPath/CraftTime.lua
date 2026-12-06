-- Crafting time per profession and character (the author 12-05): only the time really spent casting that profession's recipes,
-- from the cast events (START -> SUCCEEDED; a failed or interrupted cast doesn't count, nor travel, idling or the gap
-- between the crafts of a "Create All" batch, which fires START/SUCCEEDED per item). Plus crafts and skill points
-- gained, split by stage. CraftPathCharDB.craftTime[line] = { sec, n, ups, stages = { { from, to, sec, n, ups,
-- spend0, sold0, t } ... } }; mirrored account-wide with the money in CraftPathDB.ledger (Ledger.lua).
local _, ns = ...
local safe = ns.safe
local MAX_CAST = 60 -- a cast longer than this is a lost event (a /reload mid-cast), not a craft
local casting -- the recipe being cast: { guid, spell, line, t0 }

function ns.CraftTimeOf(line, create)
    if not (CraftPathCharDB and line) then return nil end
    local all = CraftPathCharDB.craftTime
    if not all and not create then return nil end
    all = all or {}
    CraftPathCharDB.craftTime = all
    local ct = all[line]
    if not ct and create then ct = { sec = 0, n = 0, ups = 0, stages = {} }; all[line] = ct end
    return ct
end
-- the row of the stage you're in (the quest's from-to); a new stage starts a row that remembers the money so far
function ns.CraftStageRow(line)
    local ct = ns.CraftTimeOf(line, true)
    local q = type(CraftPathCharDB.quest) == "table" and CraftPathCharDB.quest[line]
    local from, to = q and q.from or ns.Skill(line), q and q.to or ns.Skill(line)
    local row = ct.stages[#ct.stages]
    if not row or row.from ~= from then
        local spent, sold = ns.LedgerOf(ns.Journey(line))
        row = { from = from, to = to, sec = 0, n = 0, ups = 0, spend0 = spent, sold0 = sold, t = time() }
        ct.stages[#ct.stages + 1] = row
        if #ct.stages > 20 then table.remove(ct.stages, 1) end
    end
    if to > (row.to or 0) then row.to = to end
    return row, ct
end
-- route v2 step 27: this session (the login or /reload): each profession's crafting time, crafts, points (from crafts) and
-- money as they were at PLAYER_LOGIN; a profession first seen later starts from zero. Played time = GetTime since then
-- (shortcut: idle and AFK minutes count as played; pause on PLAYER_FLAGS_CHANGED if the author wants active time only)
local session = { base = {} }
local function sessionNow(line)
    local ct = ns.CraftTimeOf(line)
    local j = type(CraftPathCharDB.journey) == "table" and CraftPathCharDB.journey[line] or nil -- never created by a look
    local spent, sold = ns.LedgerOf(j)
    return { sec = ct and ct.sec or 0, n = ct and ct.n or 0, ups = ct and ct.ups or 0, spent = spent or 0, sold = sold or 0 }
end
function ns.SessionStart()
    if not CraftPathCharDB then return end
    session.t, session.base = safe(GetTime) or 0, {}
    for _, k in ipairs({ "craftTime", "journey" }) do
        for line in pairs(type(CraftPathCharDB[k]) == "table" and CraftPathCharDB[k] or {}) do session.base[line] = sessionNow(line) end
    end
end
-- { min, sec, n, ups, net } of the session for a profession (net = spent - sold), nil before the login snapshot
function ns.SessionOf(line)
    if not (line and session.t and CraftPathCharDB) then return nil end
    local b, now = session.base[line] or { sec = 0, n = 0, ups = 0, spent = 0, sold = 0 }, sessionNow(line)
    return { min = math.max(0, (safe(GetTime) or 0) - session.t) / 60, sec = now.sec - b.sec, n = now.n - b.n, ups = now.ups - b.ups,
             net = (now.spent - b.spent) - (now.sold - b.sold) }
end
local function add(line, sec, n, ups)
    local row, ct = ns.CraftStageRow(line)
    ct.sec, ct.n, ct.ups = ct.sec + sec, ct.n + n, ct.ups + ups
    row.sec, row.n, row.ups = row.sec + sec, row.n + n, row.ups + ups
    if ns.LedgerMirror then ns.LedgerMirror(line) end
end

-- the cast events (unit, castGUID, spellID); only the player's casts of a known recipe
function ns.CraftCastEvent(e, unit, guid, spell)
    if ns.Secret(unit, guid, spell) or unit ~= "player" then return end
    local now = safe(GetTime) or 0
    if e == "UNIT_SPELLCAST_START" then
        local r = spell and ns.RECIPES[spell]
        casting = r and r[1] ~= ns.FISHING and { guid = guid, spell = spell, line = r[1], t0 = now } or nil
    elseif e == "UNIT_SPELLCAST_SUCCEEDED" then
        local c = casting
        if c and (c.guid == guid or c.spell == spell) then
            casting = nil
            local dt = now - c.t0
            if dt > 0 and dt <= MAX_CAST then add(c.line, dt, 0, 0) end
        end
    elseif e == "UNIT_SPELLCAST_FAILED" or e == "UNIT_SPELLCAST_INTERRUPTED" then
        if casting and (casting.guid == guid or casting.spell == spell) then casting = nil end
    end
end
local ev = CreateFrame("Frame")
for _, e in ipairs({ "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED" }) do
    if ev.RegisterUnitEvent then pcall(ev.RegisterUnitEvent, ev, e, "player") else pcall(ev.RegisterEvent, ev, e) end
end
pcall(ev.RegisterEvent, ev, "PLAYER_LOGIN")
ev:SetScript("OnEvent", function(_, e, ...)
    if e == "PLAYER_LOGIN" then return ns.Try("session", ns.SessionStart) end
    ns.Try("craft time", ns.CraftCastEvent, e, ...)
end)

-- crafts and skill points: Core.lua logs every craft with the skill before / after
local origLog = ns.Log
ns.Log = function(e, ...)
    origLog(e, ...)
    if type(e) == "table" and e.k == "craft" and e.line and CraftPathCharDB then
        ns.Try("craft time", add, e.line, 0, 1, math.max(0, (e.after or 0) - (e.before or 0)))
    end
end
