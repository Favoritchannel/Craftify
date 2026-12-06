-- Craftify announcements (the author): profession milestones, ranks learned and recipes for epic (or rare) items go to the
-- guild (on by default), party or raid (opt-in). Never SAY, YELL or chat channels. One message a minute at most;
-- what comes in between is merged. Text in your addon language, or always English (setting).
local _, ns = ...
local safe = ns.safe

ns.ANNOUNCE_GAP = 60 -- seconds between two messages
local queue, lastSent, waiting = {}, nil, false

function ns.AnnounceSettings()
    local a = CraftPathDB and CraftPathDB.announce
    if type(a) ~= "table" then a = { guild = true, party = false, raid = false, minQ = 4, english = false }; if CraftPathDB then CraftPathDB.announce = a end end
    return a
end
local function tr(s) return ns.AnnounceSettings().english and s or ns.Tr(s) end

local function channels()
    local a, out = ns.AnnounceSettings(), {}
    if a.guild and safe(IsInGuild) then out[#out + 1] = "GUILD" end
    if a.raid and safe(IsInRaid) then out[#out + 1] = "RAID"
    elseif a.party and safe(IsInGroup) and not safe(IsInRaid) then out[#out + 1] = "PARTY" end
    return out
end

-- chat sent by addon code during combat, in an instance or in the client's chat lockdown is a blocked action on this
-- engine (another addon's automatic party line was "blocked" in the author's error log): wait until it is free
function ns.ChatLocked()
    return (InCombatLockdown and InCombatLockdown()) or (IsInInstance and safe(IsInInstance)) and true
        or (C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and safe(C_ChatInfo.InChatMessagingLockdown)) and true or false
end
local function flush()
    waiting = false
    if #queue == 0 then return end
    if ns.ChatLocked() then waiting = true; C_Timer.After(ns.ANNOUNCE_GAP, flush); return end -- kept, sent once it's free
    local now = safe(GetTime) or 0
    if lastSent and now - lastSent < ns.ANNOUNCE_GAP then -- too soon: wait for the minute, keep merging
        waiting = true
        C_Timer.After(ns.ANNOUNCE_GAP - (now - lastSent), flush)
        return
    end
    local head = "[Craftify] " .. (safe(UnitName, "player") or "?") .. ": "
    local msg, n = head .. queue[1], 1
    while queue[n + 1] and #msg + 2 + #queue[n + 1] <= 255 do msg = msg .. "; " .. queue[n + 1]; n = n + 1 end -- whole parts only: a link is never cut
    for _ = 1, n do table.remove(queue, 1) end
    local sent = false
    for _, ch in ipairs(channels()) do if pcall(SendChatMessage, msg, ch) then sent = true end end
    lastSent = now
    if #queue > 0 then waiting = true; C_Timer.After(ns.ANNOUNCE_GAP, flush) end -- the rest next minute
    return sent
end
ns.AnnounceFlush = flush -- the offline test

function ns.Announce(text)
    if not text or #channels() == 0 or (ns.Paused and ns.Paused()) then return end -- U6: paused = no announcements
    queue[#queue + 1] = text
    if not waiting then waiting = true; C_Timer.After(1, flush) end -- a burst (rank + milestone) becomes one message
end

-- a profession's skill and cap moved: milestone 75/150/225/300 reached, or a new rank learned (cap raised)
local MILESTONE = { [75] = true, [150] = true, [225] = true, [300] = true }
function ns.AnnounceSkill(line, oldSkill, skill, oldMax, max)
    local name = tr(ns.LINE_NAMES and ns.LINE_NAMES[line] or "")
    if name == "" then return end
    if oldSkill and skill > oldSkill then
        -- only a fresh crossing speaks: a stale reading (no skill event for a while, then a jump) must not brag late (the author: 150 at 152)
        for m in pairs(MILESTONE) do if oldSkill < m and skill >= m and skill - m <= 1 then ns.Announce(string.format("%s %d!", name, m)) end end
    end
    if oldMax and max > oldMax and ns.RANK_NAME and ns.RANK_NAME[max] then
        ns.Announce(string.format(tr("learned the %s rank: %s, up to %d!"), tr(ns.RANK_NAME[max]), name, max)) -- the cap, not the skill (the author read "225" as his skill)
    end
end

-- a recipe learned whose product is epic (or rare, setting): with real links, so others can see the tooltip and ask
local pendingRecipe = {}
function ns.AnnounceRecipe(spell)
    local r = ns.RECIPES and ns.RECIPES[spell]
    local item = r and r[2]
    if not item or item <= 0 then return end
    local _, link, q = safe(GetItemInfo, item)
    if not q and C_Item and C_Item.GetItemQualityByID then q = safe(C_Item.GetItemQualityByID, item) end
    if not link then -- not cached yet: ask, and come back once (no endless retry)
        if not pendingRecipe[spell] and Item and Item.CreateFromItemID then
            pendingRecipe[spell] = true
            local it = safe(Item.CreateFromItemID, Item, item)
            if it and it.ContinueOnItemLoad then pcall(it.ContinueOnItemLoad, it, function() ns.AnnounceRecipe(spell) end) end
        end
        return
    end
    if (q or 0) < (ns.AnnounceSettings().minQ or 4) then return end
    local spellLink = (C_Spell and C_Spell.GetSpellLink and safe(C_Spell.GetSpellLink, spell)) or (GetSpellLink and safe(GetSpellLink, spell))
        or (ns.SpellName and ns.SpellName(spell)) or link
    ns.Announce(string.format(tr("learned %s — can now craft %s!"), spellLink, link))
end

-- events: skills of every crafting profession are remembered so only real changes speak (the first look is silent)
local seen = {}
local function skills(e)
    for _, line in ipairs(ns.LINES or {}) do
        local sk, mx = ns.Skill(line)
        local was = seen[line]
        if was and sk > 0 and e ~= "PLAYER_LOGIN" then ns.Try("announce", ns.AnnounceSkill, line, was[1], sk, was[2], mx) end
        if sk > 0 then seen[line] = { sk, mx } end
    end
end
-- one recipe, one brag: NEW_RECIPE_LEARNED and the system line can both report the same learn
local recent = {}
function ns.AnnounceLearned(spell)
    if not (spell and ns.RECIPES and ns.RECIPES[spell]) then return end
    local now = safe(GetTime) or 0
    if recent[spell] and now - recent[spell] < 30 then return end
    recent[spell] = now
    ns.AnnounceRecipe(spell)
end
-- NEW_RECIPE_LEARNED may not fire on this client: the game's own line "You have learned how to create a new item: %s."
-- (the global ERR_LEARN_RECIPE_S, in the client's language) carries the recipe as a spell link or a plain name
local learnPat, byName
function ns.LearnedFromSystem(msg)
    if not learnPat and type(ERR_LEARN_RECIPE_S) == "string" then
        learnPat = "^" .. ERR_LEARN_RECIPE_S:gsub("[%^%$%(%)%.%[%]%*%+%-%?]", "%%%0"):gsub("%%%d?%$?s", "(.+)") .. "$"
    end
    local what = learnPat and type(msg) == "string" and not ns.Secret(msg) and msg:match(learnPat) -- chat text is secret in instances
    if not what then return end
    local id = tonumber(what:match("|H%a+:(%d+)"))
    if not id then -- a plain name: the client's spell names of our recipes, built once
        if not byName then
            byName = {}
            for s in pairs(ns.RECIPES or {}) do local n = ns.SpellName(s); if n then byName[n] = byName[n] or s end end
        end
        id = byName[(what:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("^%[", ""):gsub("%]$", ""))]
    end
    return id
end
local ev = CreateFrame("Frame")
for _, e in ipairs({ "SKILL_LINES_CHANGED", "CHAT_MSG_SKILL", "TRADE_SKILL_UPDATE", "NEW_RECIPE_LEARNED", "CHAT_MSG_SYSTEM", "PLAYER_LOGIN" }) do pcall(ev.RegisterEvent, ev, e) end
ev:SetScript("OnEvent", function(_, e, a1)
    if not CraftPathDB then return end
    if (e == "NEW_RECIPE_LEARNED" or e == "CHAT_MSG_SYSTEM") and ns.Secret(a1) then return end
    if e == "NEW_RECIPE_LEARNED" then ns.Try("announce", ns.AnnounceLearned, a1)
    elseif e == "CHAT_MSG_SYSTEM" then ns.Try("announce", function() ns.AnnounceLearned(ns.LearnedFromSystem(a1)) end)
    else ns.Try("announce", skills, e) end
end)
