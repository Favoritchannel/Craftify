-- Craftify first-login guide (the author: "settings first, then pick up his professions, then teach him the rest"). A fresh
-- install (no CraftPathDB.welcomed, no .onboarded) gets it a few seconds after login; /craftify tour replays it for anyone.
-- Step 1 opens the settings with a welcome card, step 2 lists your professions and ticks each crafting one once its
-- recipes are read, step 3 walks the panel: one callout per tab or control, a glow on it. Esc closes it and keeps the
-- page (CraftPathDB.tour); Done or Skip set CraftPathDB.onboarded. Nothing opens in combat. Own file and own strings.
local _, ns = ...
local P, safe = ns.Panel, ns.safe
local W, GAP = 380, 16
local READY = "|TInterface\\RaidFrame\\ReadyCheck-Ready:14:14|t"
local WAIT = "|TInterface\\RaidFrame\\ReadyCheck-Waiting:14:14|t"

-- the guide's texts in Locale.lua's row format { English, Russian, Ukrainian, "x" }; anything not here goes through ns.Tr
local ROWS = {
    { "Step %d of 3", "Шаг %d из 3", "Крок %d з 3", "x" }, { "Your professions", "Ваши профессии", "Ваші професії", "x" },
    { "Tour", "Обзор", "Огляд", "x" }, { "Next", "Далее", "Далі", "x" }, { "Back", "Назад", "Назад", "x" },
    { "Skip tour", "Пропустить", "Пропустити", "x" }, { "Done", "Готово", "Готово", "x" },
    { "Welcome to Craftify", "Добро пожаловать в Craftify", "Ласкаво просимо до Craftify", "x" },
    { "Craftify shows the cheapest way to level your professions at today's prices: what to buy, what to learn and what to craft next.",
      "Craftify показывает самую дешёвую прокачку профессий по сегодняшним ценам: что купить, что выучить и что крафтить дальше.",
      "Craftify показує найдешевшу прокачку професій за сьогоднішніми цінами: що купити, що вивчити і що крафтити далі.", "x" },
    { "Check these first in the settings:", "Сначала проверьте в настройках:", "Спершу перевірте в налаштуваннях:", "x" },
    { "– Language: English, Russian or Ukrainian.", "– Язык: английский, русский или украинский.", "– Мова: англійська, російська або українська.", "x" },
    { "– Route: Budget spends the least gold, Fast saves trips and time, Balanced sits in between.",
      "– Маршрут: Бюджетно — меньше всего золота, Быстро — меньше поездок и времени, Баланс — посередине.",
      "– Маршрут: Бюджетно — найменше золота, Швидко — менше поїздок і часу, Баланс — посередині.", "x" },
    { "– Announce: Guild is on, so your milestones and epic recipes go to guild chat. Untick it to stay quiet.",
      "– Объявления: Гильдия включена — ваши рубежи и эпические рецепты пишутся в чат гильдии. Снимите галочку, чтобы молчать.",
      "– Оголошення: Гільдія увімкнена — ваші рубежі та епічні рецепти пишуться в чат гільдії. Зніміть позначку, щоб мовчати.", "x" },
    { "– Minimap button: one click opens Craftify.", "– Кнопка у миникарты: один клик открывает Craftify.", "– Кнопка біля мінікарти: один клік відкриває Craftify.", "x" },
    { "– Master Chef: your Legacy talent rank for extra dishes. Auto reads it from the game.",
      "– Шеф-повар: ранг таланта Legacy на лишние блюда. Авто берёт его из игры.",
      "– Шеф-кухар: ранг таланту Legacy на додаткові страви. Авто бере його з гри.", "x" },
    { "The gear button on the panel opens the settings again any time.", "Кнопка-шестерёнка на панели снова откроет настройки в любой момент.",
      "Кнопка-шестірня на панелі знову відкриє налаштування будь-коли.", "x" },
    { "Craftify reads your professions and the recipes you know. Open each crafting profession's window once and it ticks here.",
      "Craftify читает ваши профессии и известные рецепты. Откройте окно каждой ремесленной профессии один раз — здесь появится галочка.",
      "Craftify читає ваші професії та відомі рецепти. Відкрийте вікно кожної ремісничої професії один раз — тут з'явиться позначка.", "x" },
    { "%d recipes read", "прочитано рецептов: %d", "прочитано рецептів: %d", "x" },
    { "open its window once", "откройте её окно один раз", "відкрийте її вікно один раз", "x" },
    { "gathering", "сбор", "збирання", "x" },
    { "No professions yet. Learn one at a trainer: Craftify plans from skill 1 too.", "Профессий пока нет. Выучите любую у тренера: Craftify строит план и с навыка 1.",
      "Професій поки немає. Вивчіть будь-яку в тренера: Craftify будує план і з навички 1.", "x" },
    { "What to do right now, in order: buy, learn, craft. The arrow on your screen and the green \"?\" on the map and minimap lead you to the trainer or vendor.",
      "Что делать прямо сейчас, по порядку: купить, выучить, скрафтить. Стрелка на экране и зелёный \"?\" на карте и миникарте ведут к тренеру или торговцу.",
      "Що робити просто зараз, по черзі: купити, вивчити, скрафтити. Стрілка на екрані та зелений \"?\" на мапі й мінікарті ведуть до тренера чи торговця.", "x" },
    { "The whole route to your target, stage by stage: which recipe to craft from which skill, and what each stage costs.",
      "Весь маршрут до цели по этапам: какой рецепт крафтить с какого навыка и сколько стоит каждый этап.",
      "Увесь маршрут до мети за етапами: який рецепт крафтити з якої навички і скільки коштує кожен етап.", "x" },
    { "Everything the route needs and where to get it: vendor, auction or your own crafts. With Auctionator, \"To Auctionator\" turns the list into its shopping list.",
      "Всё, что нужно маршруту, и где это взять: торговец, аукцион или свой крафт. С Auctionator кнопка \"В Auctionator\" превращает список в его список покупок.",
      "Усе, що потрібно маршруту, і де це взяти: торговець, аукціон або власний крафт. З Auctionator кнопка \"В Auctionator\" перетворює список на його список покупок.", "x" },
    { "Craftsman's Writs: today's orders, ranked by gold per reputation point once prices are checked at the auction.",
      "Заказы ремесленников: сегодняшние заказы, отсортированные по золоту за очко репутации, после проверки цен на аукционе.",
      "Замовлення ремісників: сьогоднішні замовлення, відсортовані за золотом за очко репутації, після перевірки цін на аукціоні.", "x" },
    { "Factions that sell recipes for this profession: your standing and the recipes each one unlocks.",
      "Фракции, которые продают рецепты этой профессии: ваша репутация и рецепты, которые каждая открывает.",
      "Фракції, що продають рецепти цієї професії: ваша репутація і рецепти, які кожна відкриває.", "x" },
    { "Rare recipes most players never find: where they drop and who sells them. \"Near my skill\" shows the ones worth hunting now.",
      "Редкие рецепты, которые мало кто находит: где падают и кто продаёт. \"Рядом с навыком\" — те, за которыми стоит идти сейчас.",
      "Рідкісні рецепти, які мало хто знаходить: де падають і хто продає. \"Біля навички\" — ті, по які варто йти зараз.", "x" },
    { "What each range costs today, from 1 to 300, and where a crafting profession earns a Legacy point.",
      "Сколько стоит каждый отрезок сегодня, от 1 до 300, и где ремесленная профессия даёт очко Legacy.",
      "Скільки коштує кожен відрізок сьогодні, від 1 до 300, і де реміснича професія дає очко Legacy.", "x" },
    { "Today's prices", "Цены на сегодня", "Ціни на сьогодні", "x" },
    { "At the Auction House press \"Check prices\": it looks up only what your plan needs and buys nothing. With Auctionator, its full scan is enough: Craftify picks the prices up by itself.",
      "На аукционе нажмите \"Проверить цены\": ищется только то, что нужно плану, ничего не покупается. С Auctionator достаточно его полного сканирования: Craftify сам подхватит цены.",
      "На аукціоні натисніть \"Перевірити ціни\": шукається лише те, що потрібно плану, нічого не купується. З Auctionator досить його повного сканування: Craftify сам підхопить ціни.", "x" },
    { "Tracker", "Трекер", "Трекер", "x" },
    { "The tracker on your screen lists the open steps of the quest. Click it to open the quest, click its title to fold it, drag to move it. Track on the Quest tab turns it on or off.",
      "Трекер на экране показывает открытые шаги задания. Клик открывает задание, клик по заголовку сворачивает, перетаскивание двигает. Кнопка \"Следить\" на вкладке Задание включает и выключает его.",
      "Трекер на екрані показує відкриті кроки завдання. Клік відкриває завдання, клік по заголовку згортає, перетягування рухає. Кнопка \"Стежити\" на вкладці Завдання вмикає й вимикає його.", "x" },
    { "Left-click opens or closes Craftify, right-click opens the settings, drag moves it around the minimap.",
      "Левый клик открывает и закрывает Craftify, правый — настройки, перетаскивание двигает кнопку вокруг миникарты.",
      "Лівий клік відкриває й закриває Craftify, правий — налаштування, перетягування рухає кнопку навколо мінікарти.", "x" },
    { "The \"i\" opens the profession report: crafting time, money spent and earned, cost per point and plan vs actual.",
      "Значок \"i\" открывает отчёт по профессии: время крафта, потрачено и заработано, цена очка и план против факта.",
      "Значок \"i\" відкриває звіт з професії: час крафту, витрачено й зароблено, ціна очка і план проти факту.", "x" },
    { "The medal opens your achievements: badges for profession milestones, counted across all your characters.",
      "Медаль открывает достижения: награды за рубежи в профессиях, по всем вашим персонажам.",
      "Медаль відкриває досягнення: нагороди за рубежі у професіях, за всіма вашими персонажами.", "x" },
    { "You're all set", "Всё готово", "Усе готово", "x" },
    { "Open a profession window and Craftify docks next to it. /craftify opens it any time, /craftify tour shows this guide again.",
      "Откройте окно профессии — Craftify встанет рядом. /craftify открывает его в любой момент, /craftify tour снова покажет это руководство.",
      "Відкрийте вікно професії — Craftify стане поруч. /craftify відкриває його будь-коли, /craftify tour знову покаже цей посібник.", "x" },
    { "guide skipped. Type /craftify tour to see it any time.", "руководство пропущено. /craftify tour покажет его в любой момент.", "посібник пропущено. /craftify tour покаже його будь-коли.", "x" },
    { "guide paused. Type /craftify tour to continue.", "руководство на паузе. /craftify tour продолжит.", "посібник на паузі. /craftify tour продовжить.", "x" },
}
local byEn = {}
for _, r in ipairs(ROWS) do byEn[r[1]] = r end
local function T(s)
    local lang, r = ns.Lang(), byEn[s]
    if lang == "en" then return s end
    if not r then return ns.Tr(s) end
    return ns.CyrSafe(r[lang == "ru" and 2 or 3])
end

local G = { i = 1, ROWS = ROWS }
ns.Guide = G -- the offline test

-- ---------- the card: the theme's popup look (like Settings), title 19 px, text 14 px ----------
local card = CreateFrame("Frame", "CraftPathGuide", UIParent)
card:SetSize(W, 220); card:SetFrameStrata("FULLSCREEN_DIALOG"); card:SetToplevel(true); card:SetClampedToScreen(true)
card:EnableMouse(true); card:SetMovable(true); card:RegisterForDrag("LeftButton"); card:Hide()
card:SetScript("OnDragStart", card.StartMoving); card:SetScript("OnDragStop", card.StopMovingOrSizing)
ns.SkinPanel(card, true, true)
if UISpecialFrames then table.insert(UISpecialFrames, "CraftPathGuide") end -- Esc closes it (the page is kept)
local function text(font, size)
    local f = card:CreateFontString(nil, "OVERLAY", font)
    ns.SkinFont(f, font); f:SetJustifyH("LEFT"); f:SetWidth(W - 32); f:SetWordWrap(true)
    if size then ns.SetOwnFont(f, "body", size) end
    return f
end
card.label = text("GameFontNormalSmall"); card.label:SetPoint("TOPLEFT", 16, -14)
card.title = text("GameFontNormalLarge"); card.title:SetPoint("TOPLEFT", card.label, "BOTTOMLEFT", 0, -4)
card.body = text("GameFontHighlight", 14); card.body:SetPoint("TOPLEFT", card.title, "BOTTOMLEFT", 0, -8); card.body:SetSpacing(3)
local function button(w, onClick)
    local b = ns.MakeButton(card); b:SetSize(w, 22)
    b:SetScript("OnClick", function() ns.Try("guide", onClick) end)
    return b
end
card.next = button(104, function() G.Go(1) end); card.next:SetPoint("BOTTOMRIGHT", -14, 14)
card.back = button(90, function() G.Go(-1) end); card.back:SetPoint("RIGHT", card.next, "LEFT", -8, 0)
card.skip = button(110, function() G.Finish(false) end); card.skip:SetPoint("BOTTOMLEFT", 14, 14)
G.card = card

-- the glow on the target: a rounded edge in the theme's ring colour plus a soft halo, pulsing; clicks go through it
local glow = CreateFrame("Frame", nil, UIParent); glow:SetFrameStrata("FULLSCREEN"); glow:Hide()
ns.RoundBox(glow)
local halo = CreateFrame("Frame", nil, glow); halo:SetPoint("TOPLEFT", -4, 4); halo:SetPoint("BOTTOMRIGHT", 4, -4)
ns.RoundBox(halo)
do
    local ag = glow:CreateAnimationGroup(); ag:SetLooping("BOUNCE")
    local a = ag:CreateAnimation("Alpha"); a:SetFromAlpha(1); a:SetToAlpha(0.45); a:SetDuration(0.8)
    glow.pulse = ag
end
local function paintGlow()
    local c = ns.Theme().ring
    glow.rbFill:SetVertexColor(c[1], c[2], c[3], 0.06); glow.rbEdge:SetVertexColor(c[1], c[2], c[3], 1)
    halo.rbFill:SetVertexColor(c[1], c[2], c[3], 0); halo.rbEdge:SetVertexColor(c[1], c[2], c[3], 0.45)
end
paintGlow(); table.insert(ns.themeHooks, paintGlow)
glow:SetScript("OnUpdate", function(self) if not (G.target and G.target:IsVisible()) then self:Hide() end end) -- its target closed (Settings ×): no ring around nothing
G.glow = glow
local function glowOn(t)
    local w, h = t:GetWidth(), t:GetHeight() -- small icons get a 34 px ring (the rounded corners need the room)
    local px = (type(w) == "number" and w < 24) and (34 - w) / 2 or 5
    local py = (type(h) == "number" and h < 24) and (34 - h) / 2 or 5
    glow:ClearAllPoints(); glow:SetPoint("TOPLEFT", t, "TOPLEFT", -px, py); glow:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", px, -py)
    glow:Show(); glow.pulse:Play()
end

-- ---------- what each page opens ----------
local function craftLine() -- the profession the tour shows: the last one you looked at, else your first crafting one
    local last = CraftPathCharDB.lastLine
    if last and ns.LINE_NAMES[last] and last ~= ns.FISHING then return last end
    for _, p in ipairs(G.Profs()) do if p.craft then return p.line end end
    return 185 -- no crafting profession yet: Cooking (anyone can learn it), so every tab has something to show
end
local function openPanel(tab)
    if not ns.plan or ns.state.line == ns.FISHING then ns.Select(craftLine()) end
    P.overview, P.picked, P.offset = false, true, 0
    if tab then P.tab = tab end
    if P:IsShown() then P.Render() else ns.ShowAlone(true) end
end
local function openSettings()
    if not P:IsShown() then ns.ShowAlone() end
    P.settings:Show()
end

-- your professions now: crafting ones count the recipes Craftify has read (CraftPathCharDB.known), gathering ones are listed
function G.Profs()
    local out, slots = {}, { safe(GetProfessions) }
    for i = 1, 6 do
        if slots[i] then
            local name, icon, skill, max, _, _, line = safe(GetProfessionInfo, slots[i])
            if line then
                local craft = ns.LINE_NAMES[line] ~= nil and line ~= ns.FISHING
                local n = 0
                if craft then for id in pairs(CraftPathCharDB.known or {}) do local r = ns.RECIPES[id]; if r and r[1] == line then n = n + 1 end end end
                out[#out + 1] = { line = line, name = craft and ns.Tr(ns.LINE_NAMES[line]) or name or "?", icon = icon, skill = skill or 0, max = max or 0, craft = craft, read = n }
            end
        end
    end
    return out
end
local function profsBody()
    local lines, list = { T("Craftify reads your professions and the recipes you know. Open each crafting profession's window once and it ticks here."), "" }, G.Profs()
    if not list[1] then lines[#lines + 1] = T("No professions yet. Learn one at a trainer: Craftify plans from skill 1 too.") end
    for _, p in ipairs(list) do
        local mark, note
        if not p.craft then mark, note = "|T" .. tostring(p.icon or 134400) .. ":14:14|t", "|cffa8977a" .. T("gathering") .. "|r"
        elseif p.read > 0 then mark, note = READY, "|cff7fd17f" .. string.format(T("%d recipes read"), p.read) .. "|r"
        else mark, note = WAIT, "|cffffd100" .. T("open its window once") .. "|r" end
        lines[#lines + 1] = string.format("%s %s  %d/%d — %s", mark, p.name, p.skill, p.max, note)
    end
    return table.concat(lines, "\n")
end

local function inPanel() return P end
local function tab(i) return function() return P.tabs[i] end end
local PAGES = {
    { step = 1, title = "Welcome to Craftify", enter = openSettings, target = function() return P.settings end, around = inPanel,
      body = { "Craftify shows the cheapest way to level your professions at today's prices: what to buy, what to learn and what to craft next.", "",
               "Check these first in the settings:", "– Language: English, Russian or Ukrainian.",
               "– Route: Budget spends the least gold, Fast saves trips and time, Balanced sits in between.",
               "– Announce: Guild is on, so your milestones and epic recipes go to guild chat. Untick it to stay quiet.",
               "– Minimap button: one click opens Craftify.", "– Master Chef: your Legacy talent rank for extra dishes. Auto reads it from the game.", "",
               "The gear button on the panel opens the settings again any time." } },
    { step = 2, title = "Your professions", body = profsBody, spot = { "TOP", 0, -90 } },
    { step = 3, title = "Quest", tab = "quest", target = tab(1), around = inPanel, body = "What to do right now, in order: buy, learn, craft. The arrow on your screen and the green \"?\" on the map and minimap lead you to the trainer or vendor." },
    { step = 3, title = "Leveling", tab = "route", target = tab(2), around = inPanel, body = "The whole route to your target, stage by stage: which recipe to craft from which skill, and what each stage costs." },
    { step = 3, title = "Shopping", tab = "shop", target = tab(3), around = inPanel, body = "Everything the route needs and where to get it: vendor, auction or your own crafts. With Auctionator, \"To Auctionator\" turns the list into its shopping list." },
    { step = 3, title = "Writs", tab = "writs", target = tab(4), around = inPanel, body = "Craftsman's Writs: today's orders, ranked by gold per reputation point once prices are checked at the auction." },
    { step = 3, title = "Reputation", tab = "rep", target = tab(5), around = inPanel, body = "Factions that sell recipes for this profession: your standing and the recipes each one unlocks." },
    { step = 3, title = "Rare", tab = "rare", target = tab(6), around = inPanel, body = "Rare recipes most players never find: where they drop and who sells them. \"Near my skill\" shows the ones worth hunting now." },
    { step = 3, title = "Costs", tab = "costs", target = tab(7), around = inPanel, body = "What each range costs today, from 1 to 300, and where a crafting profession earns a Legacy point." },
    { step = 3, title = "Today's prices", tab = "shop", target = function() return P.check:IsVisible() and P.check or P.price end, around = inPanel, -- the button shows at the auction only: else the price line
      body = "At the Auction House press \"Check prices\": it looks up only what your plan needs and buys nothing. With Auctionator, its full scan is enough: Craftify picks the prices up by itself." },
    { step = 3, title = "Tracker", tab = "quest", target = function() if ns.TrackerUpdate then ns.TrackerUpdate() end; return _G.CraftPathTracker end,
      body = "The tracker on your screen lists the open steps of the quest. Click it to open the quest, click its title to fold it, drag to move it. Track on the Quest tab turns it on or off." },
    { step = 3, title = "Minimap button", target = function() return ns.MinimapButton end, body = "Left-click opens or closes Craftify, right-click opens the settings, drag moves it around the minimap." },
    { step = 3, title = "Profession report", target = function() return P.reportBtn end, around = inPanel, body = "The \"i\" opens the profession report: crafting time, money spent and earned, cost per point and plan vs actual." },
    { step = 3, title = "Achievements", target = function() return P.achBtn end, around = inPanel, body = "The medal opens your achievements: badges for profession milestones, counted across all your characters." },
    { step = 3, title = "You're all set", body = "Open a profession window and Craftify docks next to it. /craftify opens it any time, /craftify tour shows this guide again." },
}
G.PAGES = PAGES
local STEP_NAMES = { "Settings", "Your professions", "Tour" }

-- ---------- showing a page ----------
function G.Render() -- the texts (again on a language change or when your recipes are read)
    local pg = PAGES[G.i]
    card.label:SetText(string.format(T("Step %d of 3"), pg.step) .. ": " .. T(STEP_NAMES[pg.step]) .. (pg.step == 3 and string.format("  (%d/%d)", G.i - 2, #PAGES - 2) or ""))
    card.title:SetText(T(pg.title))
    local body = pg.body
    if type(body) == "function" then body = body()
    elseif type(body) == "table" then local t = {}; for k, s in ipairs(body) do t[k] = T(s) end; body = table.concat(t, "\n")
    else body = T(body) end
    card.body:SetText(body)
    card.back:SetShown(G.i > 1); card.back:SetText(T("Back"))
    card.next:SetText(T(G.i == #PAGES and "Done" or "Next")); card.skip:SetText(T("Skip tour"))
    local function sh(f, d) local h = f:GetStringHeight(); return (type(h) == "number" and h > 0) and h or d end -- a long RU title may wrap
    card:SetHeight(14 + sh(card.label, 14) + 4 + sh(card.title, 22) + 8 + sh(card.body, 80) + 16 + 22 + 14)
end
local function box(f) -- left, right and centre height in UIParent units; nil before the frame is laid out
    local l, r, b, t = f:GetLeft(), f:GetRight(), f:GetBottom(), f:GetTop()
    if type(l) ~= "number" or type(r) ~= "number" or type(b) ~= "number" or type(t) ~= "number" then return end
    local es, us = f:GetEffectiveScale(), UIParent:GetEffectiveScale()
    local k = (type(es) == "number" and type(us) == "number" and us > 0) and es / us or 1
    return l * k, r * k, (b + t) / 2 * k
end
-- the card beside the target, outside the panel it sits in (left, else right), level with it; no room or no target: centred
function G.Place(retry)
    local pg = PAGES[G.i]
    card:ClearAllPoints()
    if G.target then glowOn(G.target) else glow:Hide() end
    local al, ar, ty, _
    if G.target then al, ar = box(G.around); _, _, ty = box(G.target) end
    local sw = UIParent:GetWidth()
    if ty and al and al > W + GAP + 8 then card:SetPoint("RIGHT", UIParent, "BOTTOMLEFT", al - GAP, ty)
    elseif ty and ar and type(sw) == "number" and sw - ar > W + GAP + 8 then card:SetPoint("LEFT", UIParent, "BOTTOMLEFT", ar + GAP, ty)
    elseif pg.spot then card:SetPoint(pg.spot[1], UIParent, pg.spot[1], pg.spot[2], pg.spot[3])
    else card:SetPoint("CENTER", UIParent, "CENTER", 0, 60) end
    if retry and G.target and not ty then -- the target was just shown and has no size yet: once more on the next frame
        C_Timer.After(0, function() if card:IsShown() and PAGES[G.i] == pg then ns.Try("guide", G.Place) end end)
    end
end
function G.Show()
    if not G.active then return end
    if InCombatLockdown() then G.paused = true; return end -- never open frames in combat: PLAYER_REGEN_ENABLED comes back here
    G.paused = nil
    local pg = PAGES[G.i]
    CraftPathDB.tour = { i = G.i }
    local enter = pg.enter or (pg.step == 3 and openPanel)
    if enter then ns.Try("guide enter", enter, pg.tab) end -- a failed open still shows the card (centred, no glow)
    local t = pg.target and pg.target()
    G.target = (t and t:IsVisible()) and t or nil
    G.around = G.target and (pg.around and pg.around() or G.target) or nil
    G.Render(); card:Show(); G.Place(true)
end
local function hideQuiet() G.quiet = true; card:Hide(); G.quiet = nil; glow:Hide() end
function G.Start() -- /craftify tour, or the fresh install: from the page Esc left it on, else from the start
    local t = CraftPathDB.tour
    G.i = (t and PAGES[t.i or 0]) and t.i or 1
    G.active, G.pending = true, nil
    G.Show()
end
function G.Go(d)
    if d > 0 and G.i == #PAGES then return G.Finish(true) end
    if G.i == 1 then P.settings:Hide() end
    G.i = math.max(1, math.min(#PAGES, G.i + d))
    G.Show()
end
function G.Finish(done)
    CraftPathDB.onboarded, CraftPathDB.tour = true, nil
    G.active, G.paused, G.pending = false, nil, nil
    hideQuiet()
    if not done then print(ns.CHAT .. T("guide skipped. Type /craftify tour to see it any time.")) end
end
card:SetScript("OnHide", function(self)
    if self:IsShown() then return end -- the whole UI was hidden (Alt+Z): card and glow come back with it
    glow:Hide()
    if G.quiet or not G.active then return end
    G.active = false -- Esc: closed, CraftPathDB.tour keeps the page
    print(ns.CHAT .. T("guide paused. Type /craftify tour to continue."))
end)

-- the hook UI.lua calls at the first login (instead of its one-line welcome); false = not a fresh install
function ns.GuideFresh()
    if CraftPathDB.onboarded ~= nil then return false end
    G.pending = true
    C_Timer.After(4, function() if G.pending then ns.Try("guide", G.Start) end end) -- a few seconds after login: the world first
    return true
end
local slash = SlashCmdList.CRAFTPATH
SlashCmdList.CRAFTPATH = function(msg)
    if type(msg) == "string" and msg:lower():match("^%s*tour%s*$") then ns.Try("guide", G.Start); return end
    return slash(msg)
end
-- combat: hide it at once, show the same page after; your recipes read or the language changed: new texts
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_REGEN_DISABLED"); ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:SetScript("OnEvent", function(_, e) ns.Try("guide", function()
    if not G.active then return end
    if e == "PLAYER_REGEN_DISABLED" then if card:IsShown() then G.paused = true; hideQuiet() end
    elseif G.paused then G.Show() end
end) end)
ns.On(function() if G.active and card:IsShown() then G.Render() end end)
