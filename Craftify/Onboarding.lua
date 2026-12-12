-- Craftify. Copyright (c) 2026 Favoritchannel. License: GPL-2.0-or-later (see LICENSE and NOTICE).
-- Craftify first-login guide. A fresh
-- install (no CraftifyDB.welcomed, no .onboarded) gets it a few seconds after login; /craftify tour replays it for anyone.
-- Step 1 opens the settings with a welcome card, step 2 lists your professions and ticks each crafting one once its
-- recipes are read, step 3 walks the panel: one callout per tab or control, a glow on it. Esc closes it and keeps the
-- page (CraftifyDB.tour); Done or Skip set CraftifyDB.onboarded. Nothing opens in combat. Own file and own strings.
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
    { "– Language: English, Russian, Ukrainian, German, French, Spanish or Portuguese.", "– Язык: английский, русский, украинский, немецкий, французский, испанский или португальский.", "– Мова: англійська, російська, українська, німецька, французька, іспанська або португальська.", "x" },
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
    { "What to do right now, in order: buy, learn, craft. The arrow on your screen and the violet \"?\" on the map and minimap lead you to the trainer or vendor.",
      "Что делать прямо сейчас, по порядку: купить, выучить, скрафтить. Стрелка на экране и фиолетовый \"?\" на карте и миникарте ведут к тренеру или торговцу.",
      "Що робити просто зараз, по черзі: купити, вивчити, скрафтити. Стрілка на екрані та фіолетовий \"?\" на мапі й мінікарті ведуть до тренера чи торговця.", "x" },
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
    { "Walkthrough: %s", "Пошагово: %s", "Покроково: %s", "x" },
    { "Skip step", "Пропустить шаг", "Пропустити крок", "x" },
    { "Stop", "Стоп", "Стоп", "x" },
    { "Walk me through", "Провести меня", "Провести мене", "x" },
    { "walkthrough stopped. Type /craftify practice to start it again.", "пошаговый гайд остановлен. /craftify practice запустит его снова.", "покроковий гайд зупинено. /craftify practice запустить його знову.", "x" },
    { "Pick a profession", "Выберите профессию", "Оберіть професію", "x" },
    { "Which profession do you want to level now? Craftify walks you through its first steps: you press the buttons yourself, the one to press glows.", "Какую профессию хотите качать сейчас? Craftify проведёт вас по первым шагам: кнопки нажимаете вы сами, нужная подсвечивается.", "Яку професію хочете качати зараз? Craftify проведе вас першими кроками: кнопки натискаєте ви самі, потрібна підсвічується.", "x" },
    { "No crafting profession yet. Learn one at a trainer, then type /craftify practice.", "Ремесленной профессии пока нет. Выучите её у тренера и наберите /craftify practice.", "Ремісничої професії поки немає. Вивчіть її в тренера і наберіть /craftify practice.", "x" },
    { "Open its window", "Откройте её окно", "Відкрийте її вікно", "x" },
    { "Open %s from your spellbook once. Craftify reads the recipes you know from it.", "Откройте %s из книги заклинаний один раз. Craftify прочитает оттуда известные вам рецепты.", "Відкрийте %s з книги заклинань один раз. Craftify прочитає звідти відомі вам рецепти.", "x" },
    { "Open Craftify", "Откройте Craftify", "Відкрийте Craftify", "x" },
    { "Click the Craftify button at the minimap (or type /craftify), then the Quest tab.", "Нажмите кнопку Craftify у миникарты (или наберите /craftify), затем вкладку \"Задание\".", "Натисніть кнопку Craftify біля мінікарти (або наберіть /craftify), потім вкладку \"Завдання\".", "x" },
    { "Your next step", "Ваш следующий шаг", "Ваш наступний крок", "x" },
    { "The big card on top is the one thing to do now: buy, learn or craft. The arrow on your screen and the violet \"?\" on the map lead you there. Steps tick by themselves.", "Большая карточка сверху — то, что делать прямо сейчас: купить, выучить или скрафтить. Стрелка на экране и фиолетовый \"?\" на карте ведут туда. Шаги отмечаются сами.", "Велика картка вгорі — те, що робити просто зараз: купити, вивчити чи скрафтити. Стрілка на екрані та фіолетовий \"?\" на мапі ведуть туди. Кроки відмічаються самі.", "x" },
    { "Go to the auction house", "Идите на аукцион", "Ідіть на аукціон", "x" },
    { "Talk to an auctioneer in any capital. Craftify opens next to the auction window by itself.", "Поговорите с аукционистом в любой столице. Craftify сам откроется рядом с окном аукциона.", "Поговоріть з аукціоністом у будь-якій столиці. Craftify сам відкриється поруч з вікном аукціону.", "x" },
    { "Check today's prices", "Проверьте сегодняшние цены", "Перевірте сьогоднішні ціни", "x" },
    { "On the Shopping tab press \"Check prices\": it looks up only what your plan needs and buys nothing. Then the plan is worked out again with real prices.", "На вкладке \"Покупки\" нажмите \"Проверить цены\": ищется только то, что нужно плану, ничего не покупается. Потом план пересчитается по настоящим ценам.", "На вкладці \"Покупки\" натисніть \"Перевірити ціни\": шукається лише те, що потрібно плану, нічого не купується. Потім план перерахується за справжніми цінами.", "x" },
    { "Buy the first material", "Купите первый материал", "Купіть перший матеріал", "x" },
    { "Click the first line on Shopping: the auction searches it. Buy it with the auction's own Buy button: Craftify never buys for you.", "Нажмите первую строку в \"Покупках\": аукцион найдёт этот товар. Купите его кнопкой \"Купить\" самого аукциона — Craftify никогда не покупает за вас.", "Натисніть перший рядок у \"Покупках\": аукціон знайде цей товар. Купіть його кнопкою \"Купити\" самого аукціону — Craftify ніколи не купує за вас.", "x" },
    { "Learn the recipe", "Выучите рецепт", "Вивчіть рецепт", "x" },
    { "When the card says Learn, the arrow leads you to the trainer. Learn it there and the step ticks.", "Когда на карточке написано \"Выучить\", стрелка ведёт к тренеру. Выучите рецепт там — шаг отметится.", "Коли на картці написано \"Вивчити\", стрілка веде до тренера. Вивчіть рецепт там — крок відмітиться.", "x" },
    { "Craft", "Скрафтите", "Скрафтіть", "x" },
    { "Open %s and click the recipe on Craftify's card: the window jumps to it. Press Create (Create All for the whole step). Every skill point ticks the quest.", "Откройте %s и нажмите рецепт на карточке Craftify — окно перейдёт к нему. Нажмите \"Создать\" (\"Создать все\" — на весь шаг). Каждое очко навыка отмечается в задании.", "Відкрийте %s і натисніть рецепт на картці Craftify — вікно перейде до нього. Натисніть \"Створити\" (\"Створити все\" — на весь крок). Кожне очко навички відмічається в завданні.", "x" },
    { "Orders: the Writs tab", "Заказы: вкладка \"Заказы\"", "Замовлення: вкладка \"Замовлення\"", "x" },
    { "Craftsman's Writs are daily orders: get the item, bring it with the writ to the customer, earn reputation and coin. Open the Writs tab.", "Заказы ремесленников — ежедневные поручения: достаньте предмет, отнесите его вместе с заказом заказчику и получите репутацию и монеты. Откройте вкладку \"Заказы\".", "Замовлення ремісників — щоденні доручення: дістаньте предмет, віднесіть його разом із замовленням замовнику й отримайте репутацію та монети. Відкрийте вкладку \"Замовлення\".", "x" },
    { "Check today's orders", "Проверьте сегодняшние заказы", "Перевірте сьогоднішні замовлення", "x" },
    { "At the auction press \"Check prices\" on the Writs tab: it finds today's writs and prices them. The best gold per reputation point comes first.", "На аукционе нажмите \"Проверить цены\" на вкладке \"Заказы\": найдутся сегодняшние заказы с ценами. Выгоднее всего по золоту за очко репутации — сверху.", "На аукціоні натисніть \"Перевірити ціни\" на вкладці \"Замовлення\": знайдуться сьогоднішні замовлення з цінами. Найвигідніші за золотом на очко репутації — вгорі.", "x" },
    { "Find the order", "Найдите заказ", "Знайдіть замовлення", "x" },
    { "Click the writ icon on the top order: the auction searches that writ. Buy it with the auction's Buy button if it pays.", "Нажмите значок заказа в верхней строке: аукцион найдёт этот заказ. Купите его кнопкой \"Купить\" аукциона, если он окупается.", "Натисніть значок замовлення у верхньому рядку: аукціон знайде це замовлення. Купіть його кнопкою \"Купити\" аукціону, якщо воно окупається.", "x" },
    { "Craft it myself", "Скрафтите сами", "Скрафтіть самі", "x" },
    { "\"Craft myself\" puts the order's materials on Shopping (under Orders) and adds a small quest for it on the Quest tab. Press it, then follow that quest.", "\"Скрафчу сам\" добавит материалы заказа в \"Покупки\" (раздел \"Заказы\") и маленькое задание на вкладку \"Задание\". Нажмите и выполняйте это задание.", "\"Скрафчу сам\" додасть матеріали замовлення в \"Покупки\" (розділ \"Замовлення\") і маленьке завдання на вкладку \"Завдання\". Натисніть і виконуйте це завдання.", "x" },
    { "You know the loop", "Теперь вы знаете цикл", "Тепер ви знаєте цикл", "x" },
    { "Check prices, buy, learn, craft, and orders on the side. Craftify works the plan out again after every point. /craftify practice runs this walkthrough again.", "Проверить цены, купить, выучить, скрафтить — и заказы между делом. Craftify пересчитывает план после каждого очка. /craftify practice снова запустит этот гайд.", "Перевірити ціни, купити, вивчити, скрафтити — і замовлення між справою. Craftify перераховує план після кожного очка. /craftify practice знову запустить цей гайд.", "x" },
}
local byEn = {}
for _, r in ipairs(ROWS) do byEn[r[1]] = r end
local function T(s)
    local lang, r = ns.Lang(), byEn[s]
    if lang == "en" then return s end
    if not r then return ns.Tr(s) end
    if lang == "ru" or lang == "ua" then return ns.CyrSafe(r[lang == "ru" and 2 or 3]) end
    local x = ns.LOCALE_EXTRA and ns.LOCALE_EXTRA[lang]
    return x and x[s] or s -- DE/FR/ES/PT from Locale_<lang>.lua, else English
end

local G = { i = 1, ROWS = ROWS }
ns.Guide = G -- the offline test

-- ---------- the card: the theme's popup look (like Settings), title 19 px, text 14 px ----------
local card = CreateFrame("Frame", "CraftifyGuide", UIParent)
card:SetSize(W, 220); card:SetFrameStrata("FULLSCREEN_DIALOG"); card:SetToplevel(true); card:SetClampedToScreen(true)
card:EnableMouse(true); card:SetMovable(true); card:RegisterForDrag("LeftButton"); card:Hide()
card:SetScript("OnDragStart", card.StartMoving); card:SetScript("OnDragStop", card.StopMovingOrSizing)
ns.SkinPanel(card, true, true)
if UISpecialFrames then table.insert(UISpecialFrames, "CraftifyGuide") end -- Esc closes it (the page is kept)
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
card.skip = button(130, function() if G.pages == G.PAGES and G.i == #G.pages then G.Finish(true); G.Practice() else G.Finish(false) end end); card.skip:SetPoint("BOTTOMLEFT", 14, 14)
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
    local last = CraftifyCharDB.lastLine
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

local function knownOf(line) -- recipes of that profession Craftify has read
    local n = 0
    for id in pairs(CraftifyCharDB.known or {}) do local r = ns.RECIPES[id]; if r and r[1] == line then n = n + 1 end end
    return n
end
-- your professions now: crafting ones count the recipes Craftify has read (CraftifyCharDB.known), gathering ones are listed
function G.Profs()
    local out, slots = {}, { safe(GetProfessions) }
    for i = 1, 6 do
        if slots[i] then
            local name, icon, skill, max, _, _, line = safe(GetProfessionInfo, slots[i])
            if line then
                local craft = ns.LINE_NAMES[line] ~= nil and line ~= ns.FISHING and line ~= ns.MINING -- mining stays a gathering line here
                local n = craft and knownOf(line) or 0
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
               "Check these first in the settings:", "– Language: English, Russian, Ukrainian, German, French, Spanish or Portuguese.",
               "– Route: Budget spends the least gold, Fast saves trips and time, Balanced sits in between.",
               "– Announce: Guild is on, so your milestones and epic recipes go to guild chat. Untick it to stay quiet.",
               "– Minimap button: one click opens Craftify.", "– Master Chef: your Legacy talent rank for extra dishes. Auto reads it from the game.", "",
               "The gear button on the panel opens the settings again any time." } },
    { step = 2, title = "Your professions", body = profsBody, spot = { "TOP", 0, -90 } },
    { step = 3, title = "Quest", tab = "quest", target = tab(1), around = inPanel, body = "What to do right now, in order: buy, learn, craft. The arrow on your screen and the violet \"?\" on the map and minimap lead you to the trainer or vendor." },
    { step = 3, title = "Leveling", tab = "route", target = tab(2), around = inPanel, body = "The whole route to your target, stage by stage: which recipe to craft from which skill, and what each stage costs." },
    { step = 3, title = "Shopping", tab = "shop", target = tab(3), around = inPanel, body = "Everything the route needs and where to get it: vendor, auction or your own crafts. With Auctionator, \"To Auctionator\" turns the list into its shopping list." },
    { step = 3, title = "Writs", tab = "writs", target = tab(4), around = inPanel, body = "Craftsman's Writs: today's orders, ranked by gold per reputation point once prices are checked at the auction." },
    { step = 3, title = "Reputation", tab = "rep", target = tab(5), around = inPanel, body = "Factions that sell recipes for this profession: your standing and the recipes each one unlocks." },
    { step = 3, title = "Rare", tab = "rare", target = tab(6), around = inPanel, body = "Rare recipes most players never find: where they drop and who sells them. \"Near my skill\" shows the ones worth hunting now." },
    { step = 3, title = "Costs", tab = "costs", target = tab(7), around = inPanel, body = "What each range costs today, from 1 to 300, and where a crafting profession earns a Legacy point." },
    { step = 3, title = "Today's prices", tab = "shop", target = function() return P.check:IsVisible() and P.check or P.price end, around = inPanel, -- the button shows at the auction only: else the price line
      body = "At the Auction House press \"Check prices\": it looks up only what your plan needs and buys nothing. With Auctionator, its full scan is enough: Craftify picks the prices up by itself." },
    { step = 3, title = "Tracker", tab = "quest", target = function() if ns.TrackerUpdate then ns.TrackerUpdate() end; return _G.CraftifyTracker end,
      body = "The tracker on your screen lists the open steps of the quest. Click it to open the quest, click its title to fold it, drag to move it. Track on the Quest tab turns it on or off." },
    { step = 3, title = "Minimap button", target = function() return ns.MinimapButton end, body = "Left-click opens or closes Craftify, right-click opens the settings, drag moves it around the minimap." },
    { step = 3, title = "Profession report", target = function() return P.reportBtn end, around = inPanel, body = "The \"i\" opens the profession report: crafting time, money spent and earned, cost per point and plan vs actual." },
    { step = 3, title = "Achievements", target = function() return P.achBtn end, around = inPanel, body = "The medal opens your achievements: badges for profession milestones, counted across all your characters." },
    { step = 3, title = "You're all set", body = "Open a profession window and Craftify docks next to it. /craftify opens it any time, /craftify tour shows this guide again." },
}
G.PAGES, G.pages = PAGES, PAGES
local STEP_NAMES = { "Settings", "Your professions", "Tour" }

-- ---------- the walkthrough: one profession you pick, live steps you do yourself, the thing to press pulsing.
-- A step ticks when the game shows it done (a window opens, a button was pressed, an item lands in your bags, a skill
-- point); "Skip step" for anything you already know. /craftify practice, or "Walk me through" on the tour's last page. ----------
local pressed = {} -- what the walkthrough saw you press, set by the wrapped functions below
for name, flag in pairs({ CheckPrices = "check", CheckWritPrices = "writcheck", SearchAuction = "search", ToggleOrder = "order" }) do
    local f = ns[name]
    if f then ns[name] = function(...) pressed[flag] = true; return f(...) end end
end
local snap = {} -- counts taken when a step starts: bags, recipes, skill
local function atAH() return AuctionHouseFrame ~= nil and AuctionHouseFrame:IsShown() end
local function panelOn(tab) return P:IsShown() and not P.overview and ns.state.line == G.line and (not tab or P.tab == tab) end
local function firstRow(kind, part) -- the first card of a kind on the list, or one of its buttons; nil when it isn't on screen
    local pool = P.pools and P.pools[kind]
    local f = pool and pool.used > 0 and pool[1]
    f = f and part and f[part] or f
    return f and f:IsVisible() and f or nil
end
local function tabOr(i, other) return P:IsShown() and P.tabs[i] or other end
local function knownN() return knownOf(G.line) end
local function firstBuy() -- the first auction material of the plan
    for _, it in ipairs(ns.plan and ns.plan.line == G.line and ns.plan.shopping or {}) do
        if it.id > 0 and it.source == "ah" and (it.count or 0) > 0 then return it.id end
    end
end
local function learnOpen()
    local ok, q = pcall(ns.BuildQuest)
    for _, o in ipairs(ok and q and q.objectives or {}) do if o.kind == "learn" and not o.done then return true end end
end
local function count(id) return safe(GetItemCount, id) or 0 end
local function profName() return G.line and ns.LINE_NAMES[G.line] and ns.Tr(ns.LINE_NAMES[G.line]) or "?" end
local function noWrits() return not firstRow("writ") end
local function ahTarget(tab, i) -- at the auction: the AH button, then that tab, then its "Check prices"
    return function()
        if not atAH() then return end
        if not P:IsShown() then return _G.CraftifyAHButton end
        return P.tab == tab and P.check or P.tabs[i]
    end
end
local PRACTICE = {
    { title = "Pick a profession", pick = true,
      body = function()
          local n = 0
          for _, p in ipairs(G.Profs()) do if p.craft then n = n + 1 end end
          return T(n > 0 and "Which profession do you want to level now? Craftify walks you through its first steps: you press the buttons yourself, the one to press glows."
              or "No crafting profession yet. Learn one at a trainer, then type /craftify practice.")
      end },
    { title = "Open its window", body = function() return string.format(T("Open %s from your spellbook once. Craftify reads the recipes you know from it."), profName()) end,
      done = function() return knownN() > 0 end },
    { title = "Open Craftify", body = "Click the Craftify button at the minimap (or type /craftify), then the Quest tab.",
      target = function() return tabOr(1, ns.MinimapButton) end, done = function() return panelOn("quest") end },
    { title = "Your next step", body = "The big card on top is the one thing to do now: buy, learn or craft. The arrow on your screen and the violet \"?\" on the map lead you there. Steps tick by themselves.",
      target = function() return panelOn("quest") and firstRow("now") end },
    { title = "Go to the auction house", body = "Talk to an auctioneer in any capital. Craftify opens next to the auction window by itself.", done = atAH },
    { title = "Check today's prices", body = "On the Shopping tab press \"Check prices\": it looks up only what your plan needs and buys nothing. Then the plan is worked out again with real prices.",
      target = ahTarget("shop", 3),
      start = function() pressed.check = nil end, done = function() return pressed.check and not (ns.scan and ns.scan.running) end },
    { title = "Buy the first material", body = "Click the first line on Shopping: the auction searches it. Buy it with the auction's own Buy button: Craftify never buys for you.",
      target = function() if atAH() then return panelOn("shop") and firstRow("shop") or tabOr(3) end end,
      start = function() snap.item = firstBuy(); snap.have = snap.item and count(snap.item) or 0 end,
      done = function() return snap.item and count(snap.item) > snap.have end, skip = function() return not firstBuy() end },
    { title = "Learn the recipe", body = "When the card says Learn, the arrow leads you to the trainer. Learn it there and the step ticks.",
      target = function() return panelOn("quest") and firstRow("now") or nil end,
      start = function() snap.known = knownN() end, done = function() return knownN() > snap.known end, skip = function() return not learnOpen() end },
    { title = "Craft", body = function() return string.format(T("Open %s and click the recipe on Craftify's card: the window jumps to it. Press Create (Create All for the whole step). Every skill point ticks the quest."), profName()) end,
      target = function() return panelOn("quest") and firstRow("now") or tabOr(1) end,
      start = function() snap.skill = ns.state.line == G.line and ns.state.skill or 0 end,
      done = function() return ns.state.line == G.line and (ns.state.skill or 0) > snap.skill end },
    { title = "Orders: the Writs tab", body = "Craftsman's Writs are daily orders: get the item, bring it with the writ to the customer, earn reputation and coin. Open the Writs tab.",
      target = function() return tabOr(4, ns.MinimapButton) end, done = function() return panelOn("writs") end },
    { title = "Check today's orders", body = "At the auction press \"Check prices\" on the Writs tab: it finds today's writs and prices them. The best gold per reputation point comes first.",
      target = ahTarget("writs", 4),
      start = function() pressed.writcheck = nil end, done = function() return pressed.writcheck and not ns.sweep and not (ns.scan and ns.scan.running) end },
    { title = "Find the order", body = "Click the writ icon on the top order: the auction searches that writ. Buy it with the auction's Buy button if it pays.",
      target = function() return atAH() and panelOn("writs") and firstRow("writ", "writB") or nil end,
      start = function() pressed.search = nil end, done = function() return pressed.search end, skip = noWrits },
    { title = "Craft it myself", body = "\"Craft myself\" puts the order's materials on Shopping (under Orders) and adds a small quest for it on the Quest tab. Press it, then follow that quest.",
      target = function() return panelOn("writs") and firstRow("writ", "mine") or nil end,
      start = function() pressed.order = nil end, done = function() return pressed.order end, skip = noWrits },
    { title = "You know the loop", body = "Check prices, buy, learn, craft, and orders on the side. Craftify works the plan out again after every point. /craftify practice runs this walkthrough again." },
}
G.PRACTICE = PRACTICE
-- the profession buttons on the first page: your crafting professions with their skill
card.picks = {}
for i = 1, 4 do
    local b = ns.MakeButton(card); b:SetSize(W - 32, 24); b:Hide()
    b:SetPoint("BOTTOMLEFT", 16, 14 + 22 + 10 + (4 - i) * 28)
    b:SetScript("OnClick", function(self) ns.Try("practice", function()
        G.line = self.line; CraftifyCharDB.lastLine = self.line
        if ns.Select then ns.Select(self.line) end
        G.Go(1)
    end) end)
    card.picks[i] = b
end
local function practicing() return G.pages == PRACTICE end

-- ---------- showing a page ----------
function G.Render() -- the texts (again on a language change or when your recipes are read)
    local pg = G.pages[G.i]
    if practicing() then
        card.label:SetText(string.format(T("Walkthrough: %s"), G.line and profName() or "…") .. string.format("  (%d/%d)", G.i, #G.pages))
    else
        card.label:SetText(string.format(T("Step %d of 3"), pg.step) .. ": " .. T(STEP_NAMES[pg.step]) .. (pg.step == 3 and string.format("  (%d/%d)", G.i - 2, #G.pages - 2) or ""))
    end
    card.title:SetText(T(pg.title))
    local body = pg.body
    if type(body) == "function" then body = body()
    elseif type(body) == "table" then local t = {}; for k, s in ipairs(body) do t[k] = T(s) end; body = table.concat(t, "\n")
    else body = T(body) end
    card.body:SetText(body)
    local last = G.i == #G.pages
    card.back:SetShown(G.i > 1); card.back:SetText(T("Back"))
    card.next:SetShown(not pg.pick)
    card.next:SetText(T(last and "Done" or (practicing() and pg.done) and "Skip step" or "Next"))
    card.skip:SetText(T(practicing() and "Stop" or last and "Walk me through" or "Skip tour"))
    card.skip:SetShown(not (practicing() and last))
    for b, min in pairs({ [card.next] = 104, [card.skip] = 90, [card.back] = 90 }) do -- "Schritt überspringen" is wider than 104
        local w = b.text and b.text:GetStringWidth()
        b:SetWidth(math.max(min, (type(w) == "number" and w or 0) + 24))
    end
    local picks = {}
    if pg.pick then for _, p in ipairs(G.Profs()) do if p.craft and #picks < #card.picks then picks[#picks + 1] = p end end end
    for i, b in ipairs(card.picks) do
        local p = picks[i]
        b:SetShown(p ~= nil)
        if p then
            b.line = p.line; b:SetText(string.format("%s  %d/%d", p.name, p.skill, p.max))
            b:ClearAllPoints(); b:SetPoint("BOTTOMLEFT", 16, 14 + 22 + 10 + (#picks - i) * 28)
        end
    end
    local function sh(f, d) local h = f:GetStringHeight(); return (type(h) == "number" and h > 0) and h or d end -- a long RU title may wrap
    card:SetHeight(14 + sh(card.label, 14) + 4 + sh(card.title, 22) + 8 + sh(card.body, 80) + 16 + #picks * 28 + 22 + 14)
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
    local pg = G.pages[G.i]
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
        C_Timer.After(0, function() if card:IsShown() and G.pages[G.i] == pg then ns.Try("guide", G.Place) end end)
    end
end
local function aim(pg) -- the page's target if it's on screen; the walkthrough's sit in the panel unless they are outside it
    local t = pg.target and pg.target()
    G.target = (t and t:IsVisible()) and t or nil
    if not G.target then G.around = nil
    elseif pg.around then G.around = pg.around()
    elseif practicing() and G.target ~= ns.MinimapButton and G.target ~= _G.CraftifyAHButton then G.around = P
    else G.around = G.target end
end
function G.Show()
    if not G.active then return end
    if InCombatLockdown() then G.paused = true; return end -- never open frames in combat: PLAYER_REGEN_ENABLED comes back here
    G.paused = nil
    local pg = G.pages[G.i]
    if practicing() then CraftifyDB.practice = { i = G.i, line = G.line }
    else
        CraftifyDB.tour = { i = G.i }
        local enter = pg.enter or (pg.step == 3 and openPanel)
        if enter then ns.Try("guide enter", enter, pg.tab) end -- a failed open still shows the card (centred, no glow)
    end
    aim(pg)
    G.Render(); card:Show(); G.Place(true)
end
-- the walkthrough's heartbeat (twice a second while its card shows): a step done moves on, a target that came or went moves the glow
function G.Poll()
    if not (G.active and practicing() and card:IsShown()) then return end
    local pg = G.pages[G.i]
    if pg.done and pg.done() then return G.Go(1) end
    local was = G.target
    aim(pg)
    if G.target ~= was then G.Place(true) end
end
do
    local acc = 0
    card:SetScript("OnUpdate", function(_, dt) acc = acc + (dt or 0); if acc >= 0.5 then acc = 0; ns.Try("practice", G.Poll) end end)
end
local function hideQuiet() G.quiet = true; card:Hide(); G.quiet = nil; glow:Hide() end
local function enterPage(d) -- moving by d; walkthrough steps that don't apply (nothing to learn, no writs) pass by themselves
    G.i = math.max(1, math.min(#G.pages, G.i + d))
    while practicing() and d > 0 and G.i < #G.pages and G.pages[G.i].skip and G.pages[G.i].skip() do G.i = G.i + 1 end
    local pg = G.pages[G.i]
    if practicing() and pg.start then pg.start() end
end
function G.Start() -- /craftify tour, or the fresh install: from the page Esc left it on, else from the start
    if practicing() and G.active then hideQuiet() end
    G.pages = PAGES
    local t = CraftifyDB.tour
    G.i = (t and G.pages[t.i or 0]) and t.i or 1
    G.active, G.pending = true, nil
    G.Show()
end
function G.Practice() -- /craftify practice: the page and profession Esc left it on, else the profession pick
    if G.active then hideQuiet(); if not practicing() then CraftifyDB.onboarded, CraftifyDB.tour = true, nil end end
    G.pages = PRACTICE
    local t = CraftifyDB.practice
    if t and PRACTICE[t.i or 0] and t.line and ns.LINE_NAMES[t.line] then G.i, G.line = t.i, t.line else G.i, G.line = 1, nil end
    if G.line and ns.Select and ns.state.line ~= G.line then ns.Select(G.line) end
    local pg = G.pages[G.i]
    if pg.start then pg.start() end
    G.active, G.pending = true, nil
    G.Show()
end
function G.Go(d)
    if d > 0 and G.i == #G.pages then return G.Finish(true) end
    if G.i == 1 and not practicing() then P.settings:Hide() end
    enterPage(d)
    G.Show()
end
function G.Finish(done)
    if practicing() then
        CraftifyDB.practice = nil
        G.active, G.paused, G.pending = false, nil, nil
        hideQuiet(); G.pages = PAGES
        if not done then print(ns.CHAT .. T("walkthrough stopped. Type /craftify practice to start it again.")) end
        return
    end
    CraftifyDB.onboarded, CraftifyDB.tour = true, nil
    G.active, G.paused, G.pending = false, nil, nil
    hideQuiet()
    if not done then print(ns.CHAT .. T("guide skipped. Type /craftify tour to see it any time.")) end
end
card:SetScript("OnHide", function(self)
    if self:IsShown() then return end -- the whole UI was hidden (Alt+Z): card and glow come back with it
    glow:Hide()
    if G.quiet or not G.active then return end
    if practicing() then -- Esc closes the auction or the bags too: the walkthrough stays (its Stop button ends it)
        C_Timer.After(0, function() if G.active and practicing() and not InCombatLockdown() then card:Show() end end)
        return
    end
    G.active = false -- Esc: closed, CraftifyDB.tour keeps the page
    print(ns.CHAT .. T("guide paused. Type /craftify tour to continue."))
end)

-- the hook UI.lua calls at the first login (instead of its one-line welcome); false = not a fresh install
function ns.GuideFresh()
    if CraftifyDB.onboarded ~= nil then return false end
    G.pending = true
    C_Timer.After(4, function() if G.pending then ns.Try("guide", G.Start) end end) -- a few seconds after login: the world first
    return true
end
local slash = SlashCmdList.CRAFTIFY
SlashCmdList.CRAFTIFY = function(msg)
    if type(msg) == "string" and msg:lower():match("^%s*tour%s*$") then ns.Try("guide", G.Start); return end
    if type(msg) == "string" and msg:lower():match("^%s*practice%s*$") then ns.Try("practice", G.Practice); return end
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
