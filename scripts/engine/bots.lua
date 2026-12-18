-- Боты (просьба FiNN 18.12.2026: играть одному, не пересаживаясь).
--
-- Бот занимает свободное место: у него класс, рука, ресурсы — всё как у
-- человека, и модуль ведёт его теми же путями, что и людей:
--   * в свой ход бот «вытаскивает» карты из руки (Play.start), жмёт кнопки на
--     картах (Fx.button), «Претензию», Менялу, «Ход окончен» (Turn.finish);
--   * на любое окно вопроса (UIx.ask) бот отвечает сам — с задержкой, чтобы
--     люди успевали видеть, что происходит. Окно бота не видит никто.
-- Правил бот не обходит: всё, что он делает, проверяет движок.
--
-- Характеры (из ИИ-симуляций проекта): у каждого свои веса — насколько он
-- агрессивен, верен трону, любит законы и экономику, помнит обиды.
-- Боты честные: чужие руки, Влияние и Богатство (кроме открытого Богатства
-- Победителя) они не видят и оценивают «на глаз».
-- Почему бот выбрал цель — пишется только в полный лог («[бот] …»).
--
-- Чего боты не умеют: читать текст законов и требований «Услуги» (законы
-- пишут из своего списка, голосуют по тому, кто автор), играть «Вето» и
-- карты голосования, «Крайнюю меру» и «Привилегию» (они ручные).
Bots = {}

Bots.ARCH = {
  {id = "ambitious",   name = "Честолюбец",  aggr = 0.4, loyal = 0.2, law = 0.3, econ = 0.5, grudge = 0.5,
   say = {claim = "Трон ждёт достойного. То есть меня.", seat = "Я же говорил.", hit = "Ничего личного — вы просто стоите на пути."}},
  {id = "schemer",     name = "Интриган",    aggr = 0.9, loyal = 0.1, law = 0.4, econ = 0.3, grudge = 0.6,
   say = {claim = "Все нити сходятся ко мне.", seat = "Корону надевают тихо.", hit = "Слухи сами себя не распустят."}},
  {id = "avenger",     name = "Мститель",    aggr = 0.6, loyal = 0.2, law = 0.2, econ = 0.3, grudge = 1.5,
   say = {claim = "Теперь вы ответите за всё.", seat = "Я ничего не забыл.", hit = "Я помню, кто начал первым."}},
  {id = "merchant",    name = "Торгаш",      aggr = 0.3, loyal = 0.5, law = 0.3, econ = 1.0, grudge = 0.4,
   say = {claim = "Трон — это просто очень дорогой стул.", seat = "Беру с наценкой.", hit = "Это не нападение, это сделка."}},
  {id = "legalist",    name = "Законник",    aggr = 0.3, loyal = 0.8, law = 1.0, econ = 0.4, grudge = 0.4,
   say = {claim = "По закону трон положен мне.", seat = "Отныне — порядок.", hit = "Всё строго по букве закона."}},
  {id = "opportunist", name = "Оппортунист", aggr = 0.5, loyal = 0.6, law = 0.4, econ = 0.5, grudge = 0.6,
   say = {claim = "Удачный момент, не находите?", seat = "Ветер переменился.", hit = "Падающего — подтолкни."}},
}
Bots.arch = {}
for _, a in ipairs(Bots.ARCH) do Bots.arch[a.id] = a end

-- Законы, которые пишут боты. Модуль законы не исполняет — следят люди,
-- поэтому законы простые и проверяемые.
local LAWS = {
  throne = {
    "Налог на корону: в начале своего хода каждый игрок, кроме Победителя, платит Победителю 1 Богатства (если есть).",
    "Милость трона: в начале своего хода Победитель получает +1 Склонности своего сословия.",
    "Тишина при дворе: карты «Давления» против Победителя стоят на 1 Влияния дороже.",
    "Запрет смуты: кто объявляет претензию на занятый трон, сначала платит 3 Влияния в банк.",
    "Указ о верности: присягнувшие по Клятве получают +1 Влияния в начале своего хода.",
    "Право сильного: Победитель может раз за свой ход взять 1 карту из сброса.",
  },
  council = {
    "Хлебный указ: игрок с наименьшей Склонностью народа получает +1 народа в начале своего хода.",
    "Свобода слова: карты «Давления» нельзя класть на игрока, у которого уже лежат две чужие постоянные карты.",
    "Право бедняка: игрок, у которого меньше 3 карт на руке, в начале хода берёт ещё 1 карту.",
    "Ограничение власти: Победитель платит 1 Влияния в банк за каждый свой закон сверх второго в начале своего хода.",
  },
  demand = "Отдай мне 3 Богатства (передай жетонами на моё поле).",
}

---------------------------------------------------------------------------
-- Кто бот
---------------------------------------------------------------------------

function Bots.is(color)
  return S and S.bots ~= nil and color ~= nil and S.bots[color] ~= nil
end

function Bots.any()
  return S and S.bots ~= nil and next(S.bots) ~= nil
end

local function B(color) return S.bots and S.bots[color] end
local function A(color)
  local b = B(color)
  return Bots.arch[b and b.arch or "ambitious"] or Bots.ARCH[1]
end

-- Ненастоящий «игрок» для функций модуля, которым нужен player
local function fake(color)
  return {color = color, host = false, seated = false, steam_name = Seats.name(color),
          broadcast = function() end, print = function() end}
end
Bots.fake = fake

-- Скорость ботов (FiNN 18.12: «так быстро всё разыгрывают, что не успеваю»).
-- S.bot_speed: 0 — медленно (по умолчанию), 2 — обычно, 1 — быстро.
Bots.SPEEDS = {
  {id = 0, name = "медленно", answer = 1.6, action = 3.0, start = 2.5, finish = 2.0},
  {id = 2, name = "обычно",   answer = 0.9, action = 1.5, start = 1.2, finish = 0.8},
  {id = 1, name = "быстро",   answer = 0.25, action = 0.4, start = 0.5, finish = 0.2},
}
local function pace(kind)
  local id = Util.int(S.bot_speed)
  for _, sp in ipairs(Bots.SPEEDS) do
    if sp.id == id then return sp[kind] end
  end
  return Bots.SPEEDS[1][kind]
end
Bots.pace = pace
local function delay() return pace("answer") end

local function think(color, text)
  if Log.private then Log.private("[бот] " .. Seats.name(color) .. ": " .. text) end
end

local function say(color, key)
  local b = B(color)
  if not b or S.bots_quiet then return end
  local line = A(color).say[key]
  if not line then return end
  b.said = b.said or {}
  local k = key .. ":" .. Util.int(S.round)
  if b.said[k] then return end
  b.said[k] = true
  local rgb = stringColorToRGB and stringColorToRGB(color) or {0.9, 0.85, 0.7}
  printToAll(Seats.name(color) .. ": «" .. line .. "»", rgb)
end

---------------------------------------------------------------------------
-- Что бот знает о других (честно: только открытое)
---------------------------------------------------------------------------

local function clsRes(color)
  local p = S.players[color]
  return p and p.class and Data.class[p.class] and Data.class[p.class].resource
end
Bots.clsRes = clsRes

-- Ресурс другого игрока глазами бота
local function seen(me, other, rid)
  if me == other or Res.visibleToAll(other, rid) then return Res.get(other, rid) end
  -- скрытое — «на глаз»: старт, время и сферы этого ресурса
  local n = 0
  for _, o in ipairs(Play.spheresOf(other)) do
    local c = Data.card[o.getGMNotes()]
    local r = c and Data.resourceByName(c.resource)
    if r and r.id == rid then n = n + 1 end
  end
  local start = Util.int(Data.rules.start_each) + (rid == clsRes(other) and Util.int(Data.rules.start_class_bonus) or 0)
  return start + math.floor(Util.int(S.round) * 0.5) + 2 * n
end

-- Насколько игрок близок к трону (глазами бота)
local function progress(me, other)
  local rid = clsRes(other)
  return rid and seen(me, other, rid) or 0
end

local function others(color)
  local out = {}
  for _, c in ipairs(S.order) do if c ~= color then table.insert(out, c) end end
  return out
end

-- Обиды: кто бил бота его же картами (S.bots[цвет].grudge[обидчик])
function Bots.hurt(color, delta)
  if not Bots.is(color) or Util.int(delta) >= 0 then return end
  local op = Bots.op
  local by = op and op.ctx and op.ctx.me
  if not by or by == color or not S.players[by] then return end
  local b = B(color)
  b.grudge = b.grudge or {}
  b.grudge[by] = Util.int(b.grudge[by]) + 1
end

local function grudge(me, other)
  local b = B(me)
  return b and b.grudge and Util.int(b.grudge[other]) or 0
end

-- Союзник ли игрок (поддерживаю ли я его): Победитель для верных, за кого присягнул
local function loyalTo(me, other)
  if other ~= S.winner or not other then return false end
  if War.sworn(me) then return true end
  local a = A(me)
  return a.loyal >= 0.5 and grudge(me, other) < 3
end

-- Главная цель бота
function Bots.enemy(me)
  local a = A(me)
  local best, bestV = nil, -1
  local lead, leadV = nil, -1
  for _, c in ipairs(others(me)) do
    local p = progress(me, c)
    if p > leadV and c ~= S.winner then lead, leadV = c, p end
  end
  for _, c in ipairs(others(me)) do
    if not loyalTo(me, c) then
      -- на кого уже давят другие — того добивать не спешим
      local pressed = 0
      for _, e in ipairs(Fx.permanents()) do
        if e.info.holder == c and e.info.author ~= c and e.info.author ~= me and not e.info.class
           and e.card and e.card.place == "target" then pressed = pressed + 1 end
      end
      local v = progress(me, c) + 4 * grudge(me, c) * a.grudge - 3 * pressed
      if c == S.winner then v = v + 15 end
      if a.id == "opportunist" and c == lead and leadV >= 15 and c ~= S.winner then v = v - 12 end
      if v > bestV then best, bestV = c, v end
    end
  end
  -- в начале партии бьют только заметного лидера (как в симуляциях)
  if bestV < 12 - 4 * a.aggr then return nil end
  return best
end

local function isEnemy(me, other)
  if not other or other == me then return false end
  if other == Bots.enemy(me) then return true end
  return grudge(me, other) * A(me).grudge >= 3
end

---------------------------------------------------------------------------
-- Оплата
---------------------------------------------------------------------------

-- Чем заплатить cost за карту c (id ресурса или nil — не по карману)
local function payWeight(me, rid, cost)
  local w = 1.0
  if rid == clsRes(me) then w = 2.5 end
  if rid == "wealth" and rid ~= clsRes(me) then w = 1.2 end
  local after = Res.get(me, rid) - cost
  local pen = w * cost
  if not Data.res[rid].hidden and after < 2 then pen = pen + 6 end
  if S.winner == me and (rid == "wealth" or not Data.res[rid].hidden) and after < 3 then pen = pen + 40 end
  if rid == Data.rules.universal_resource and after < 2 then pen = pen + 2 end
  return pen
end

function Bots.payWith(me, c)
  local cost = Util.int(c.cost)
  local opts = Pay.options(me, c)
  if cost <= 0 or #opts == 0 then return "free", 0 end
  local req = c.requires
  local best, bestPen = nil, math.huge
  for _, rid in ipairs(opts) do
    local need = cost + ((req and req.res == rid) and Util.int(req.n) or 0)
    local extraOk = not req or req.res == rid or Res.get(me, req.res) >= Util.int(req.n)
    if Res.get(me, rid) >= need and extraOk then
      local pen = payWeight(me, rid, cost)
      if pen < bestPen then best, bestPen = rid, pen end
    end
  end
  return best, bestPen
end

---------------------------------------------------------------------------
-- Оценка карт
---------------------------------------------------------------------------

local PRESS_RES = {dezertirstvo = "army", ["sluhi-pri-dvore"] = "aristocracy", pamflety = "people",
                   anafema = "church", reviziya = "wealth", shantazh = "*"}
local CONVERT = {["podderzhka-armii"] = {"army"}, ["finansovye-mahinacii"] = {"wealth"},
                 ["hleba-i-zrelisch"] = {"people"}, liturgiya = {"people", "church"}}

local function sphereValue(me, c)
  local r = c and Data.resourceByName(c.resource)
  if not r then return 0 end
  local v = 4
  if r.id == clsRes(me) then v = v + 6 end
  if r.id == Data.rules.universal_resource then v = v + 3 end
  if r.id == "wealth" then v = v + 1 + A(me).econ * 2 end
  -- ресурс на нуле или около: сфера лечит «Цену нуля» и бережёт трон
  if (not r.hidden or r.id == "wealth") and Res.get(me, r.id) <= 1 then v = v + 4 end
  return v
end
Bots.sphereValue = sphereValue

local function permsOf(me) return #Play.permanentsOf(me) end
local function permRoom(me) return permsOf(me) < Util.int(Data.rules.max_permanents_per_author) end

-- Чужие снимаемые постоянные карты передо мной
local function foreignOnMe(me)
  local n = 0
  for _, e in ipairs(Fx.permanents()) do
    if Fx.removable(e) and e.info.author ~= me and e.info.holder == me
       and not (e.card and e.card.place == "winner") then n = n + 1 end
  end
  return n
end

local function enemyPerms(me, enemy)
  local n = 0
  for _, e in ipairs(Fx.permanents()) do
    if Fx.removable(e) and e.info.author == enemy then n = n + 1 end
  end
  return n
end

local function someoneVulnerable(me)
  for _, o in ipairs(others(me)) do
    if #Fx.vulnerableSpheres(o) > 0 then return true end
  end
  return false
end

local function plotOut(me)
  local g = S.plots and S.plots[me]
  return (g and getObjectFromGUID(g)) or (S.plot_wait and S.plot_wait[me])
end

-- Ценность карты для бота и где её разыграть. Без проверки цены (ignorePay)
-- — «полезна ли вообще» (для сброса и Менялы).
-- Возвращает v, holder (на чьё поле класть: цвет, "center" или nil), why
function Bots.plan(me, c, obj, ignorePay)
  if not c then return -5 end
  local a = A(me)
  local cls = clsRes(me)
  local enemy = Bots.enemy(me)
  local id = c.id
  local W = S.winner
  if c.category == "law" then
    local rec = obj and S.law_archive and S.law_archive[obj.getGUID()]
    if rec and (rec.author == me or loyalTo(me, rec.author)) and Res.get(me, "influence") >= 5 then return 3, me, "закон из прошлого" end
    return -1
  end
  if c.out_of_turn or c.vote_reaction then
    -- карты вне очереди держим: они нужны в войне и голосовании
    if c.mechanic == "Война" then return 1.5 end
    return 0.5
  end
  if c.category ~= "sphere" and c.duration ~= "plot" and c.automation ~= "auto" then return -1 end
  if not ignorePay then
    if Pay.forbidden(me, c) then return -2 end
    if c.category ~= "sphere" and Fx.precheck(me, c) then return -2 end
  elseif Pay.forbidden(me, c) and c.type == Data.rules.winner_type then
    return -1
  end

  if c.category == "sphere" then
    local spheres = Play.spheresOf(me)
    local v = sphereValue(me, c)
    if #spheres < Util.int(Data.rules.max_spheres) then return 6 + v, me, "сфера" end
    local worst = math.huge
    for _, o in ipairs(spheres) do worst = math.min(worst, sphereValue(me, Data.card[o.getGMNotes()])) end
    if v > worst + 2 then return 3 + v - worst, me, "сфера с заменой" end
    return 0
  end

  if c.category == "class" then
    if id == "gvardiya" then
      if W == me or foreignOnMe(me) > 0 then
        if Res.get(me, "wealth") >= 3 then return 7, me, "Гвардия" end
      end
      return 1
    elseif id == "kancelyariya" then
      return 4, me, "Канцелярия"
    elseif id == "dolg" then
      local b = B(me)
      if Res.get(me, "wealth") < 10 or (b and b.last_loan and Util.int(S.round) - Util.int(b.last_loan) < 3) then return 1 end
      if b and not ignorePay then b.last_loan = Util.int(S.round) end
      return 3 + 2 * a.econ, Bots.debtor(me), "Долг"
    elseif id == "blagoslovenie" then
      for _, rec in ipairs(Codex.list()) do
        if rec.author == me or loyalTo(me, rec.author) then return 3, me, "Благословение" end
      end
      return 0.5
    elseif c.duration == "plot" then
      if plotOut(me) then return 0.5 end
      return Bots.plotValue(me, c), me, "заговор"
    end
    return -1
  end

  local v, holder = 0, nil
  local mech = c.mechanic or ""
  if CONVERT[id] then
    if not permRoom(me) then return 0.5 end
    local good = false
    for _, r in ipairs(CONVERT[id]) do if r == cls then good = true end end
    if id == "finansovye-mahinacii" then good = good or a.econ >= 0.8 end
    v, holder = good and 9 or 2, me
  elseif PRESS_RES[id] then
    if not enemy or not permRoom(me) then return 0.5 end
    local r = PRESS_RES[id]
    local hit = r == "*" and 3 or seen(me, enemy, r)
    if hit <= 1 then return 0.5 end
    v = 4 + a.aggr * 4 + ((r == clsRes(enemy) or r == "*") and 3 or 0)
    holder = enemy
  elseif id == "peticiya-naroda" then
    return -1
  elseif mech == "Удар" then
    if not enemy then return 0.5 end
    v = 6 + a.aggr * 3
  elseif id == "rekviziciya" then
    v = someoneVulnerable(me) and 9 or 0
  elseif id == "podzhog" then
    v = someoneVulnerable(me) and (3 + a.aggr * 4) or 0
  elseif id == "vykup" then
    v = someoneVulnerable(me) and 6 or 0
  elseif id == "konfiskaciya" then
    v = someoneVulnerable(me) and 8 or 0
  elseif id == "rodovye-zemli" then
    local mine = false
    for _, o in ipairs(Play.spheresOf(me)) do
      local sc = Data.card[o.getGMNotes()]
      local r = sc and Data.resourceByName(sc.resource)
      if r and r.id == cls and not Fx.protected(o.getGUID()) then mine = true end
    end
    if not (mine and permRoom(me)) then return 0.5 end
    v, holder = 3, me
  elseif id == "desyatina" then
    if not permRoom(me) or #Play.spheresOf(me) == 0 then return 0.5 end
    v, holder = 4 + a.econ, me
  elseif mech == "Отмена" or mech == "Защита" or mech == "Снятие" then
    if foreignOnMe(me) > 0 then v = 9
    elseif enemy and enemyPerms(me, enemy) > 0 then v = 2 + a.aggr * 3
    else return 0.5 end
  elseif mech == "Поддержка трона" then
    if not W then return 1 end
    if not permRoom(me) then return 0.5 end
    if W == me then v = 7 elseif loyalTo(me, W) then v = 4 else return 0.5 end
    holder = W
  elseif id == "zakonoproekt" then
    v = 1 + a.law * 4
  elseif id == "sozyv-soveta" then
    local target = false
    for _, rec in ipairs(Codex.list()) do
      if rec.author ~= me and not rec.hidden and isEnemy(me, rec.author) then target = true end
    end
    if not target or Res.get(me, "influence") < 6 then return 0.5 end
    v = 2 + a.law * 3
  elseif id == "sozhzhenie-ukazov" then
    local i = Codex.topUnblessed()
    local rec = i and Codex.list()[i]
    if not rec or rec.author == me or loyalTo(me, rec.author) then return 0.5 end
    v = 4
  elseif id == "manifest-o-svobodah" then
    local any = false
    for _, rec in ipairs(Codex.list()) do if rec.author ~= me and isEnemy(me, rec.author) then any = true end end
    if not any then return 0.5 end
    v = 4
  elseif id == "greh-gordyni" then
    if not W or W == me or loyalTo(me, W) or Codex.count() < 2 then return 0.5 end
    v = 2 + Codex.count()
  elseif id == "chrezvychaynaya-mera" or id == "taynyy-ukaz" then
    v = (W == me) and 3 + a.law * 2 or 0
  elseif id == "doneseniya" then
    v = #Fx.hand(me) <= 7 and 4 or 1
  elseif id == "razvedka" then
    v = #Fx.hand(me) <= 8 and 3 or 1
  elseif id == "arhiv" then
    v = 2.5
  elseif id == "smena-kursa" then
    v = Bots.junkCount(me, obj) >= 2 and 3 or 0.5
  elseif id == "perehvat" then
    v = enemy and 2 + a.aggr * 2 or 0
  elseif id == "podmetnoe-pismo" then
    v = 0.5
  elseif id == "rodoslovnaya" then
    v = #Play.spheresOf(me) * (cls == "aristocracy" and 2 or 1)
  elseif id == "precedent" then
    v = 0.5
  else
    v = 1
  end
  if c.duration == "permanent" and not holder then holder = me end
  return v, holder, c.name
end

-- Сколько в руке карт, которые боту не нужны
function Bots.junkCount(me, skip)
  local n = 0
  for _, o in ipairs(Fx.hand(me)) do
    if o ~= skip and o.getGMNotes() ~= "smena-kursa" and Bots.plan(me, Data.card[o.getGMNotes()], o, true) <= 1 then n = n + 1 end
  end
  return n
end

-- Заговор: «Яд в кубке», если кто-то близок к трону; иначе по обстановке
function Bots.plotValue(me, c)
  local near = false
  for _, o in ipairs(others(me)) do
    if progress(me, o) >= 20 then near = true end
  end
  if c.plot_trigger == "claim" then return near and 5 or 2.5 end
  if c.plot_trigger == "war" then return (S.winner and S.winner ~= me) and 3 or 1.5 end
  if c.plot_trigger == "vote_passed" then return Codex.count() > 0 and 2.5 or 2 end
  return 1
end

-- Кому дать «Долг»: тому, у кого меньше всего сфер Богатства на виду
function Bots.debtor(me)
  local best, bv = nil, math.huge
  for _, c in ipairs(others(me)) do
    if c ~= S.winner then
      local v = #Play.spheresOf(c) + (isEnemy(me, c) and 5 or 0)
      if v < bv then best, bv = c, v end
    end
  end
  return best
end

---------------------------------------------------------------------------
-- Розыгрыш карты ботом
---------------------------------------------------------------------------

-- Куда класть: свободное место в зоне «Постоянные карты» нужного поля
local function spotFor(holder, me)
  if holder == "center" then return Board.centerZonePos("center", 1.2) end
  local who = holder or me
  local z = Board.seatZone(who, "permanents")
  local n = 0
  for _, e in ipairs(Fx.permanents()) do
    if Tokens.inField(who, e.obj.getPosition()) then n = n + 1 end
  end
  local x = z.x - z.w / 2 + 1.1 + (n % 5) * 2.2
  return Board.seatToWorld(who, x, z.z, 1.2 + 0.2 * math.floor(n / 5))
end

function Bots.play(me, obj, holder)
  local c = Data.card[obj.getGMNotes()]
  if not c then return end
  Bots.onBack(me, obj)   -- в этот ход эту карту больше не пробуем
  local pos = c.category == "sphere" and Board.seatZonePos(me, "spheres", 1.2) or spotFor(holder, me)
  obj.setRotation({0, Board.cardRot(holder and holder ~= "center" and holder or me), 0})
  obj.setPosition(pos)
  think(me, string.format("играет «%s»%s.", c.name,
    (holder and holder ~= me and holder ~= "center") and (" против " .. Seats.name(holder)) or ""))
  if holder and holder ~= me and holder ~= "center" and holder ~= S.winner then say(me, "hit") end
  Play.start(me, obj)
end

-- Play вернул карту в руку: в этот ход её больше не пробуем
function Bots.onBack(color, obj)
  local b = B(color)
  if not b or not obj then return end
  b.failed = b.failed or {}
  b.failed[obj.getGUID()] = Util.int(S.round) .. ":" .. Util.int(S.turn)
end

local function failedNow(color, obj)
  local b = B(color)
  return b and b.failed and b.failed[obj.getGUID()] == (Util.int(S.round) .. ":" .. Util.int(S.turn))
end

-- Лучшая карта, которую можно сыграть сейчас
function Bots.bestCard(me)
  local best, bestV, bestHolder = nil, 0, nil
  local cards = Fx.hand(me)
  for _, o in ipairs(getObjectsWithTag("vv_class")) do
    if Board.inSeatZone(me, "class", o.getPosition()) then table.insert(cards, o) end
  end
  for _, o in ipairs(cards) do
    local c = Data.card[o.getGMNotes()]
    if c and not failedNow(me, o) then
      local v, holder = Bots.plan(me, c, o, false)
      if v > 2 then
        local rid, pen = Bots.payWith(me, c)
        if c.category == "law" then rid = "free" pen = 2 end
        if rid then
          local score = v - (pen or 0) * 0.25
          if rid == Data.rules.universal_resource and Res.get(me, rid) - Util.int(c.cost) < 2 and v < 7 then score = -1 end
          if score > bestV then best, bestV, bestHolder = o, score, holder end
        end
      end
    end
  end
  return best, bestHolder, bestV
end

---------------------------------------------------------------------------
-- Ход бота: шаги с ожиданием, пока движок не освободится
---------------------------------------------------------------------------

local function idle(color)
  if Play.busy(color) or UIx.hasDialog(color) then return false end
  if Vote.active() or War.active() then return false end
  if Bots.waiting and next(Bots.waiting) then return false end
  return true
end
Bots.idle = idle

Bots.waiting = {}   -- [цвет] = true, пока бот «думает» над окном

local turnState = {}

function Bots.onTurn(color)
  if not Bots.is(color) or not S.started or S.ended then return end
  -- предел кругов для автотестов (партия из одних ботов иначе не кончается)
  if S.bots_max_round and Util.int(S.round) > Util.int(S.bots_max_round) then return end
  local key = Util.int(S.round) .. ":" .. Util.int(S.turn)
  turnState[color] = {key = key, phase = 1, plays = 0, n = 0, used = {}}
  Wait.time(function() Bots.step(color, key) end, pace("start"))
end

local function againLater(color, key, t)
  Wait.time(function() Bots.step(color, key) end, t or 0.6)
end

function Bots.step(color, key)
  local st = turnState[color]
  if not st or st.key ~= key then return end
  if S.ended or S.current ~= color or not Bots.is(color) then turnState[color] = nil return end
  if (Util.int(S.round) .. ":" .. Util.int(S.turn)) ~= key then turnState[color] = nil return end
  st.n = st.n + 1
  if st.n > 400 and not st.timeout then
    -- что-то зависло (ждём человека очень долго): карты больше не играем, ход передаём
    st.timeout = true
    think(color, "слишком долго жду — передаю ход.")
    st.phase = 7
  end
  if S.bots_paused then return againLater(color, key, 1.0) end
  if not idle(color) then
    st.stall = Util.int(st.stall) + 1
    -- ~каждые 12 с ожидания: проверить, не потерялось ли что-то (окно, голосование)
    if st.stall % 20 == 0 then Bots.unstick(false, st.stall) end
    return againLater(color, key, 0.6)
  end
  st.stall = 0
  local acted = false
  if st.phase == 1 then acted = Bots.housekeeping(color, st)
  elseif st.phase == 2 then acted = Bots.throneStep(color, st)
  elseif st.phase == 3 then acted = Bots.playStep(color, st)
  elseif st.phase == 4 then acted = Bots.winnerStep(color, st)
  elseif st.phase == 5 then acted = Bots.changerStep(color, st)
  elseif st.phase == 6 then acted = Bots.limitStep(color, st)
  elseif st.phase == 7 and not st.paused_end then
    -- небольшая пауза перед передачей хода, чтобы люди успели прочитать
    st.paused_end = true
    return againLater(color, key, pace("finish"))
  else
    turnState[color] = nil
    Turn.finish(fake(color), false)
    -- если движок не отпустил ход (рука, голосование) — попробуем ещё раз
    if S.current == color and (Util.int(S.round) .. ":" .. Util.int(S.turn)) == key then
      turnState[color] = st
      st.phase = 6
      return againLater(color, key, 1.0)
    end
    return
  end
  if not acted then st.phase = st.phase + 1 end
  againLater(color, key, acted and pace("action") or 0.1)
end

-- 1. Кнопки на картах, заговоры, долги
function Bots.housekeeping(me, st)
  -- раскрытый заговор — вернуть к себе
  local g = S.plots and S.plots[me]
  local po = g and getObjectFromGUID(g)
  if po and not st.used.plot then
    local rz = po.getRotation()
    local z = (rz.z or rz[3] or 0) % 360
    if z < 90 or z > 270 then
      st.used.plot = true
      po.setRotation({0, Board.cardRot(me), 0})
      po.setPosition(Board.seatZonePos(me, "class", 1.5))
      Play.classBack(me, po)
      return true
    end
  end
  local a = A(me)
  for _, e in ipairs(Fx.permanents()) do
    local c, info = e.card, e.info
    local k = e.guid
    if c and not st.used[k] then
      local press = nil
      if c.debt and info.holder == me and info.author ~= me and info.loan
         and Res.get(me, "wealth") >= Util.int(info.loan) + 6 then press = 1
      elseif c.id == "shantazh" and info.holder == me and (Res.get(me, "influence") >= 12 or Res.get(me, "wealth") >= 14) then press = 1
      elseif info.author == me and c.id == "finansovye-mahinacii" and Bots.junkCount(me) >= 1 then press = 1
      elseif info.author == me and c.id == "hleba-i-zrelisch" and Res.get(me, "wealth") >= 5 then press = 1
      elseif info.author == me and c.id == "liturgiya" and Res.get(me, "influence") >= 8 then press = 1
      elseif info.author == me and c.id == "pamflety" and Res.get(me, "influence") >= 10 + (1 - a.aggr) * 6 then press = 1
      elseif info.author == me and c.id == "usluga" and not info.demand then press = 1
      end
      if press then
        st.used[k] = true
        think(me, "жмёт кнопку на «" .. c.name .. "».")
        Fx.button(e.obj, me, press)
        return true
      end
    end
  end
  return false
end

-- Стоит ли объявлять претензию
function Bots.wantsClaim(me)
  if not Throne.eligible(me) or S.winner == me then return false end
  for _, r in ipairs(Data.resources) do
    if (not r.hidden or r.id == "wealth") and Res.get(me, r.id) < 2 then return false end
  end
  if S.claim and S.claim.color == me then return false end
  local a = A(me)
  if not S.winner and not S.claim then return true end
  -- война: сравниваем силы «на глаз»
  local rival = S.winner or (S.claim and S.claim.color)
  if S.winner and War.sworn(me) then return false end
  local mine, his = 0, 0
  for _, r in ipairs(Data.resources) do
    mine = mine + War.limit(me, r.id)
    his = his + math.min(seen(me, rival, r.id), 1 + math.floor(seen(me, rival, r.id) / 10))
  end
  return mine >= his * (1.2 - a.aggr * 0.4)
end

-- 2. Трон
function Bots.throneStep(me, st)
  if st.used.claim then return false end
  st.used.claim = true
  if Bots.wantsClaim(me) then
    think(me, S.winner and "идёт войной на трон." or "объявляет претензию.")
    say(me, "claim")
    Throne.claimBtn(fake(me))
    return true
  end
  return false
end

-- 3. Карты
function Bots.playStep(me, st)
  local maxPlays = 3 + (#Fx.hand(me) > 8 and 1 or 0)
  if st.plays >= maxPlays then return false end
  local obj, holder, v = Bots.bestCard(me)
  if not obj then return false end
  st.plays = st.plays + 1
  think(me, string.format("лучшая карта сейчас — «%s» (оценка %.1f).", Data.card[obj.getGMNotes()].name, v))
  Bots.play(me, obj, holder)
  return true
end

-- 4. Победитель выносит закон
function Bots.winnerStep(me, st)
  if st.used.law or S.winner ~= me then return false end
  st.used.law = true
  local b = B(me)
  if Vote.used(me) or War.active() or Codex.count() >= Codex.limit() then return false end
  local every = (A(me).law >= 0.8 and 2 or 3) * (1 + Util.int(b.law_fails))
  if b.last_law and Util.int(S.round) - Util.int(b.last_law) < every then return false end
  b.last_law = Util.int(S.round)
  think(me, "выносит закон на голосование.")
  Vote.proposeLaw(me, nil, function(accepted)
    b.law_fails = accepted and 0 or math.min(3, Util.int(b.law_fails) + 1)
  end)
  return true
end

-- 5. Меняла: ненужные карты — в обмен, у трона — карты своего сословия
function Bots.changerStep(me, st)
  if S.changer_off then return false end
  local cls = clsRes(me)
  local near = Res.get(me, cls) >= 25 and Res.get(me, cls) < Util.int(Data.rules.throne_threshold)
  local hand = Fx.hand(me)
  for _, o in ipairs(hand) do
    local c = Data.card[o.getGMNotes()]
    local rate = Changer.rate(c)
    if rate and not st.used["ch" .. o.getGUID()] then
      local v = Bots.plan(me, c, o, true)
      -- Склонность на нуле: карта её сословия у Менялы спасает от «Цены нуля»
      local zero = not Data.res[rate].hidden and Res.get(me, rate) == 0 and v < 8
      local sell = zero or (v <= 0) or (v <= 1 and #hand > 5) or (near and rate == cls and v < 8)
      if sell then
        st.used["ch" .. o.getGUID()] = true
        o.setPosition(Board.centerZonePos("changer", 1.2))
        think(me, "сдаёт Меняле «" .. c.name .. "».")
        Changer.onDrop(me, o, c, function(obj, color) Piles.toHand(obj, color) end)
        return true
      end
    end
  end
  if not st.used.buy and #hand <= 4 and Res.get(me, "influence") >= 9 then
    st.used.buy = true
    Changer.buy(fake(me))
    return true
  end
  return false
end

-- 6. Предел руки
function Bots.limitStep(me, st)
  local hand = Fx.hand(me)
  local lim = Util.int(Data.rules.hand_limit)
  if #hand <= lim then return false end
  local worst, wv = nil, math.huge
  for _, o in ipairs(hand) do
    local v = Bots.plan(me, Data.card[o.getGMNotes()], o, true)
    if v < wv then worst, wv = o, v end
  end
  if not worst then return false end
  Piles.discard(worst)
  Log.add(Log.who(me) .. " сбрасывает «" .. Data.card[worst.getGMNotes()].name .. "».")
  return true
end

---------------------------------------------------------------------------
-- Ответы на окна
---------------------------------------------------------------------------

local lastOp = {}

local function has(s, sub) return s and s:find(sub, 1, true) ~= nil end
local function starts(s, sub) return s and s:sub(1, #sub) == sub end

-- Номер варианта, в котором есть подстрока
local function find(options, sub)
  for i, o in ipairs(options) do if has(o, sub) then return i end end
  return nil
end

-- Лучший вариант по оценке; листание, если подходящего на странице нет
local function pick(options, score, minGood)
  local best, bv = nil, -math.huge
  for i, o in ipairs(options) do
    if o ~= "Дальше →" and o ~= "← Назад" then
      local v = score(o, i)
      if v > bv then best, bv = i, v end
    end
  end
  local nextPage = find(options, "Дальше →")
  if nextPage and (not best or bv < (minGood or 1)) then return nextPage end
  return best or 1
end

-- Вариант с именем игрока (Log.who)
local function playerScore(me, wantEnemy)
  local enemy = Bots.enemy(me)
  return function(label)
    for _, c in ipairs(S.order) do
      if label == Log.who(c) or has(label, Log.who(c)) then
        if c == me then return -10 end
        local v = progress(me, c) / 10 + grudge(me, c)
        if c == enemy then v = v + 10 end
        if loyalTo(me, c) then v = v - 8 end
        return wantEnemy and v or -v
      end
    end
    return -5
  end
end

local function resByShort(label)
  for _, r in ipairs(Data.resources) do
    if has(label, "— " .. r.short) or has(label, r.short .. " (у вас") then return r.id end
  end
  for _, r in ipairs(Data.resources) do
    if has(label, r.short) or has(label, r.name) then return r.id end
  end
  return nil
end

local function cardByName(name)
  for _, c in ipairs(Data.cards) do if c.name == name then return c end end
  return nil
end

-- Оценка карты по названию в подписи («Взять «…»», «[  ] …»)
local function labelCard(label)
  local n = label:match("«(.-)»") or label:gsub("^%[.-%]%s*", "")
  return cardByName(n)
end

-- Решение бота по окну. Возвращает номер варианта.
function Bots.decide(me, title, options, op)
  local a = A(me)
  local cls = clsRes(me)
  local enemy = Bots.enemy(me)
  title = title or ""

  -- оплата (карта, кнопка на карте)
  if has(title, "Чем платите?") then
    return pick(options, function(o)
      if starts(o, "Отмена") then return -100 end
      local rid = resByShort(o)
      local n = tonumber(o:match("Заплатить (%d+)")) or 3
      return rid and -payWeight(me, rid, n) or -50
    end, -math.huge)
  end
  if has(title, "Сесть на трон?") then
    say(me, "seat")
    return 1
  end
  if has(title, "Присягнуть ему") then
    local yes = a.loyal >= 0.5 or (a.id ~= "ambitious" and a.id ~= "avenger" and math.random() < 0.3)
    return yes and 1 or 2
  end
  -- голосование
  if has(title, "Ваш голос?") or has(title, "Отменить закон") or has(title, "Голос должника") then
    return Bots.vote(me) and 1 or 2
  end
  -- заговоры
  if has(title, "Раскрыть «") then
    local yes = false
    if has(title, "объявил претензию") then
      for _, c in ipairs(S.order) do
        if starts(title, Log.who(c)) then yes = c ~= me and not loyalTo(me, c) end
      end
    elseif has(title, "Война против Победителя") then
      yes = S.winner ~= nil and isEnemy(me, S.winner)
    elseif has(title, "Закон принят") then
      local v = S.vote
      yes = v ~= nil and v.initiator ~= me and isEnemy(me, v.initiator)
    end
    return yes and 1 or (find(options, "Нет") or 2)
  end
  -- Гражданская война
  if has(title, "Чью казну поддержите") then return Bots.warSide(me, options) end
  if has(title, "вложить в казну") then return Bots.warAmount(me, title, options) end
  if starts(title, "Ваш взнос:") then return 1 end
  if starts(title, "Казны вскрыты") then return 1 end
  if starts(title, "Вы победили в войне") then
    return find(options, "Забрать у него 1 сферу") or find(options, "Забрать половину") or 1
  end
  if has(title, "Чья армия") or has(title, "Чьим вкладчикам") then
    local w = S.war
    local mine = w and ((me == w.a) and "a" or ((me == w.d) and "d") or (w.bids[me] and w.bids[me].side))
    local leader = w and (mine == "a" and w.a or w.d)
    return (leader and find(options, Seats.name(leader))) or 1
  end
  -- деньги и сферы
  if has(title, "предлагает вам в долг") then
    return (Res.get(me, "wealth") < 6 and a.id ~= "avenger") and 1 or 2
  end
  if has(title, "требует вашу сферу") then
    if #options >= 2 then
      local sname = title:match("сферу «(.-)»")
      local v = sphereValue(me, cardByName(sname or ""))
      if v >= 8 or Res.get(me, "wealth") >= 12 then return 2 end
    end
    return 1
  end
  if has(title, "постоянные карты на столе") or has(title, "Лимит постоянных карт") then
    return pick(options, function(o)
      local c = labelCard(o)
      return -(c and Bots.plan(me, c, nil, true) or 0)
    end, -math.huge)
  end
  if has(title, "сфер (больше нельзя)") then
    return pick(options, function(o) return -sphereValue(me, labelCard(o)) end, -math.huge)
  end
  if starts(title, "Закон из прошлого") then return 1 end
  if has(title, "Положить его в «Канцелярию»") then return 2 end
  if starts(title, "Верх колоды") then
    return pick(options, function(o)
      local c = labelCard(o)
      return c and Bots.plan(me, c, nil, true) or 0
    end, -math.huge)
  end
  if starts(title, "Куда положить «") then return 1 end
  if has(title, "Какую карту взять из сброса") then
    return pick(options, function(o)
      local c = cardByName(o)
      return c and Bots.plan(me, c, nil, true) or 0
    end, 3)
  end
  -- число (−/+)
  if has(title, "Выбрано:") then return Bots.number(me, title, options, op) end
  -- отметить карты
  if starts(options[1] or "", "Готово (выбрано") then return Bots.cards(me, title, options, op) end
  -- сферы
  if has(title, "Какую сферу забрать у") then
    return pick(options, function(o) return sphereValue(me, cardByName(o)) end, -math.huge)
  end
  if has(title, "На какую сферу положить") then
    return pick(options, function(o) return sphereValue(me, cardByName(o)) end, -math.huge)
  end
  if has(title, ": у кого?") then return pick(options, playerScore(me, true), -math.huge) end
  if has(title, " — сферы ") then
    return pick(options, function(o)
      local c = cardByName(o)
      local r = c and Data.resourceByName(c.resource)
      return sphereValue(me, c) + ((r and enemy and r.id == clsRes(enemy)) and 2 or 0)
    end, -math.huge)
  end
  -- законы
  if has(title, "На какой закон") then
    return pick(options, function(o)
      if has(o, "(автор " .. Seats.name(me) .. ")") then return 5 end
      return 0
    end, -math.huge)
  end
  if has(title, "закон") and has(title, "Какой") then
    return pick(options, function(o)
      if has(o, "(автор " .. Seats.name(me) .. ")") then return -10 end
      for _, c in ipairs(S.order) do
        if has(o, "(автор " .. Seats.name(c) .. ")") then return isEnemy(me, c) and 5 or 0 end
      end
      return 0
    end, 1)
  end
  if starts(title, "Куда положить? Сейчас он") then return 1 end
  if has(title, "Угоден ли закон") then
    local v = S.vote
    return (v and (v.initiator == me or not isEnemy(me, v.initiator))) and 1 or 2
  end
  if has(title, "Кто не участвует в голосовании") then return pick(options, playerScore(me, true), -math.huge) end

  -- действия карт (по тому, какое действие спрашивает)
  local kind = op and op.a and op.a.op
  if kind == "choose_player" then return pick(options, playerScore(me, true), -math.huge) end
  if kind == "choose_resource" then
    local victim = op.ctx and op.ctx.holder
    return pick(options, function(o)
      local rid = resByShort(o)
      if not rid then return -10 end
      local v = rid == cls and 5 or 0
      if victim then v = v + math.min(seen(me, victim, rid), 6) / 2 end
      return v
    end, -math.huge)
  end
  if kind == "choose_option" then
    return pick(options, function(o, i)
      local opt = op.a.options and op.a.options[i]
      return opt and Bots.valueOf(me, opt["do"] or {}, op.ctx) or 0
    end, -math.huge)
  end
  if kind == "remove_permanent" or kind == "seize_permanent" then
    local who = Log.who(me)
    return pick(options, function(o)
      local v = 0
      if has(o, "перед " .. who) and not has(o, "(автор " .. who .. ")") then v = v + 10 end
      if has(o, "(автор " .. who .. ")") then v = v - 20 end
      if enemy and has(o, "(автор " .. Log.who(enemy) .. ")") then v = v + 4 end
      local c = labelCard(o:match("^(.-) — ") or o)
      if c and CONVERT[c.id] and kind == "seize_permanent" then v = v + 3 end
      return v
    end, 1)
  end

  -- не понял вопроса: первый вариант, но не «Отмена»
  local i = 1
  for k, o in ipairs(options) do
    if not (starts(o, "Отмена") or starts(o, "Нет") or starts(o, "Закрыть")) then i = k break end
  end
  think(me, "не понял окна «" .. title:sub(1, 80) .. "», выбрал «" .. tostring(options[i]) .. "».")
  return i
end

-- Ценность списка действий для бота (выбор варианта у карты)
function Bots.valueOf(me, list, ctx)
  local v = 0
  for _, act in ipairs(list) do
    if act.op == "change" then
      local who = Fx.who(act.who, ctx)
      local n = type(act.n) == "number" and act.n or 2
      local rid = Fx.rid(act.res, ctx)
      local w = (rid == clsRes(who or me)) and 2 or 1
      if who == me then v = v + n * w
      elseif who then
        -- бьём туда, где у цели больше (на нуле удар пропадает)
        local have = rid and seen(me, who, rid) or 0
        v = v - math.min(n, -have) * w
        if rid and not Data.res[rid].hidden and have > 0 and have <= -n then v = v + 3 end
      end
    end
  end
  return v
end

-- Голос бота: true — «за»
function Bots.vote(me)
  local v = S.vote
  if not v then return false end
  local a = A(me)
  if v.kind == "cancel" then
    local i = Codex.index(v.law_uid)
    local rec = i and Codex.list()[i]
    if not rec or rec.author == me then return false end
    return isEnemy(me, rec.author) and Res.get(me, "influence") >= 2
  end
  local ini = v.initiator
  if ini == me then return true end
  if isEnemy(me, ini) then return math.random() < 0.15 end
  if ini == S.winner then return loyalTo(me, ini) or math.random() < 0.35 + a.loyal * 0.4 end
  return math.random() < 0.55
end

-- Война: за кого
function Bots.warSide(me, options)
  local w = S.war
  local a = A(me)
  local pref = nil
  local e = Bots.enemy(me)
  if e == w.d then pref = "a" elseif e == w.a then pref = "d" end
  if w.kind == "throne" and loyalTo(me, w.d) then pref = "d" end
  if not pref and a.id == "opportunist" then
    pref = progress(me, w.a) > progress(me, w.d) + 5 and "a" or "d"
  end
  if not pref and (w.everyone or a.aggr >= 0.6) then pref = "d" end
  B(me).war_side = pref
  think(me, "в войне — " .. (pref and War.sideName(w, pref) or "не участвует") .. ".")
  if not pref then return find(options, "Не участвовать") or #options end
  return find(options, War.sideName(w, pref)) or find(options, "Не участвовать") or 1
end

-- Война: сколько вложить ресурса из заголовка
function Bots.warAmount(me, title, options)
  local w = S.war
  local rid = nil
  for _, r in ipairs(Data.resources) do
    if starts(title, "Сколько " .. r.short .. " вложить") then rid = r.id end
  end
  local lim = #options - 2
  if not rid or lim <= 0 then return 1 end
  local leader = (me == w.a or me == w.d)
  local share = leader and 1.0 or (w.everyone and 0.5 or 0.6)
  if rid == clsRes(me) and not leader then share = share * 0.5 end
  if rid == Data.rules.universal_resource and Res.get(me, rid) - lim < 3 then share = share * 0.5 end
  local n = math.floor(lim * share + 0.5)
  if w.everyone and n < 1 then n = 1 end
  return math.max(0, math.min(lim, n)) + 1
end

-- Число кнопками «−/+»
function Bots.number(me, title, options, op)
  local value, minV, maxV = title:match("Выбрано: (%-?%d+) %(от (%-?%d+) до (%-?%d+)%)")
  value, minV, maxV = tonumber(value) or 0, tonumber(minV) or 0, tonumber(maxV) or 0
  local id = op and op.ctx and op.ctx.card and op.ctx.card.id
  local target = minV
  if id == "hleba-i-zrelisch" then target = Res.get(me, "wealth") - 3
  elseif id == "liturgiya" then target = Res.get(me, "influence") - 4
  elseif id == "dolg" then target = minV
  else target = math.floor((minV + maxV) / 2) end
  local step = tonumber((options[2] or ""):match("^%+(%d+)")) or 1
  target = math.max(minV, math.min(maxV, target))
  target = minV + math.floor((target - minV) / step) * step
  if value == target then return 1 end
  if target == maxV then return 6 end
  if target - value >= step * 5 then return 4 end
  if target > value then return 2 end
  if value - target >= step * 5 then return 5 end
  return 3
end

-- Отметить карты руки (сброс за Богатство, «Смена курса»)
function Bots.cards(me, title, options, op)
  local b = B(me)
  b.toggles = Util.int(b.toggles) + 1
  local max = tonumber(title:match("до (%d+)")) or 99
  local chosen = tonumber(options[1]:match("выбрано (%d+)")) or 0
  if b.toggles <= 12 and chosen < max then
    for i = 2, #options do
      local o = options[i]
      if starts(o, "[  ]") then
        local c = cardByName(o:sub(6))
        if c and Bots.plan(me, c, nil, true) <= 1 then return i end
      end
    end
  end
  b.toggles = 0
  return 1
end

-- Текст закона или требования
function Bots.text(me, title)
  if has(title, "Требование к Победителю") then return LAWS.demand end
  local list = (S.winner == me) and LAWS.throne or LAWS.council
  local used = {}
  for _, rec in ipairs(Codex.list()) do used[rec.text or ""] = true end
  local b = B(me)
  b.tried = b.tried or {}
  local free, least = {}, math.huge
  for _, t in ipairs(list) do
    if not used[t] then least = math.min(least, Util.int(b.tried[t])) end
  end
  for _, t in ipairs(list) do
    if not used[t] and Util.int(b.tried[t]) == least then table.insert(free, t) end
  end
  if #free == 0 then return nil end
  local t = free[math.random(#free)]
  b.tried[t] = Util.int(b.tried[t]) + 1
  return t
end

-- Окно открылось у бота: ответить с задержкой
local lastAsk = {}   -- [цвет] = {title, options, id}: переспросить, если ответ потерялся

function Bots.onAsk(color, title, options, id)
  if not Bots.is(color) then return end
  lastAsk[color] = {title = title, options = options, id = id}
  local op = Bots.op
  if op then lastOp[color] = op
  elseif has(title, "(стр.") or has(title, "Выбрано:") or starts(options[1] or "", "Готово (выбрано") then
    op = lastOp[color]
  end
  Bots.waiting[color] = true
  local function answer()
    if UIx.askId(color) ~= id then
      Bots.waiting[color] = nil
      return
    end
    if S.bots_paused then return Wait.time(answer, 1.0) end
    Bots.waiting[color] = nil
    if not Bots.is(color) then return end
    -- карты войны — до ответа на окно взноса
    if has(title, "Чью казну поддержите") or (color == (S.war and S.war.a) or color == (S.war and S.war.d)) and has(title, "вложить в казну") then
      if Bots.react(color, "war_open") then return end
    end
    if starts(title, "Казны вскрыты") and Bots.react(color, "war_after") then return end
    if UIx.isTextAsk(color) then
      local text = Bots.text(color, title)
      if text then
        UIx.typed(color, text)
        think(color, "пишет: «" .. text .. "».")
        return UIx.answer(fake(color), color, 1)
      end
      return UIx.answer(fake(color), color, 2)
    end
    local ok, i = pcall(Bots.decide, color, title, options, op)
    if not ok then
      think(color, "ошибка решения: " .. tostring(i))
      i = 1
    end
    UIx.answer(fake(color), color, i or 1)
  end
  Wait.time(answer, delay())
end

-- Карты вне очереди в войне: одна за войну на бота
function Bots.react(color, when)
  local w = S.war
  local b = B(color)
  if not w or not b then return false end
  local key = when .. Util.int(w.round) .. ":" .. Util.int(w.turn)
  if b.reacted == key then return false end
  b.reacted = key
  local mine = (color == w.a and "a") or (color == w.d and "d") or b.war_side
  if not mine then return false end
  for _, o in ipairs(Fx.hand(color)) do
    local c = Data.card[o.getGMNotes()]
    if c and c.mechanic == "Война" and not Fx.precheck(color, c) and Bots.payWith(color, c) then
      local good = true
      if when == "war_after" then
        local t = War.totals()
        local other = mine == "a" and "d" or "a"
        good = c.id == "perebezhchik" and t[mine] < t[other]
      elseif c.id == "perebezhchik" then
        good = false
      elseif c.id == "kto-ne-s-nami-tot-protiv-nas" then
        good = color == w.d
      end
      if good then
        think(color, "играет в войне «" .. c.name .. "».")
        Bots.play(color, o, nil)
        return true
      end
    end
  end
  return false
end

---------------------------------------------------------------------------
-- Меню ботов (хозяин стола)
---------------------------------------------------------------------------

local function freeSeats()
  local out = {}
  for _, s in ipairs(Data.seats) do
    local pl = Player[s.color]
    local p = S.players[s.color]
    if not (pl and pl.seated) and not (p and p.class) then table.insert(out, s.color) end
  end
  return out
end

function Bots.add(color, classId, archId)
  S.bots = S.bots or {}
  S.bots[color] = {arch = archId, grudge = {}}
  local p = State.player(color)
  p.class = classId
  p.name = Data.seat[color].name .. " · " .. Bots.arch[archId].name
  Log.add(string.format("За место «%s» садится бот: %s, характер — %s.", Data.seat[color].name,
    Data.class[classId].name, Bots.arch[archId].name))
  UIx.refreshPlayer(color)
  UIx.refreshSummary()
  Board.refreshSeat(color)
end

local function randomClass()
  local taken = {}
  for _, p in pairs(S.players) do if p.class then taken[p.class] = true end end
  local free = {}
  for _, c in ipairs(Data.classes) do if not taken[c.id] then table.insert(free, c.id) end end
  if #free == 0 then return Data.classes[math.random(#Data.classes)].id end
  return free[math.random(#free)]
end

local function askAdd(player, color)
  local labels, ids = {}, {}
  for _, c in ipairs(Data.classes) do table.insert(labels, c.name) table.insert(ids, c.id) end
  table.insert(labels, "Случайный (из свободных)")
  table.insert(labels, "Отмена")
  UIx.ask(player.color, "Класс бота (" .. Data.seat[color].name .. ")?", labels, function(i)
    if i > #ids + 1 then return end
    local classId = ids[i] or randomClass()
    local al, aids = {}, {}
    for _, a in ipairs(Bots.ARCH) do table.insert(al, a.name) table.insert(aids, a.id) end
    table.insert(al, "Случайный")
    UIx.ask(player.color, "Характер бота?", al, function(j)
      local archId = aids[j] or aids[math.random(#aids)]
      if S.started then return Seats.tell(player, "Партия уже началась.") end
      Bots.add(color, classId, archId)
    end)
  end)
end

function Bots.menu(player)
  if not player.host then return Seats.tell(player, "Ботами управляет хозяин стола.") end
  local opts, acts = {}, {}
  if not S.started then
    for _, c in ipairs(freeSeats()) do
      table.insert(opts, "Посадить бота: " .. Data.seat[c].name)
      table.insert(acts, {"add", c})
    end
    if #opts > 1 then
      table.insert(opts, "Заполнить ботами все свободные места")
      table.insert(acts, {"fill"})
    end
  else
    for _, c in ipairs(S.order) do
      if Bots.is(c) then
        table.insert(opts, "Отдать место человеку: " .. Seats.name(c))
        table.insert(acts, {"human", c})
      elseif not (Player[c] and Player[c].seated) then
        table.insert(opts, "Отдать боту пустое место: " .. Seats.name(c))
        table.insert(acts, {"bot", c})
      end
    end
  end
  if Bots.any() then
    if not S.started then
      table.insert(opts, "Убрать всех ботов")
      table.insert(acts, {"clear"})
    end
    table.insert(opts, S.bots_paused and "Боты: продолжить" or "Боты: пауза")
    table.insert(acts, {"pause"})
    for _, sp in ipairs(Bots.SPEEDS) do
      if sp.id ~= Util.int(S.bot_speed) then
        table.insert(opts, "Скорость ботов: " .. sp.name)
        table.insert(acts, {"speed", sp.id})
      end
    end
    table.insert(opts, "Разбудить зависших ботов")
    table.insert(acts, {"kick"})
    table.insert(opts, S.bots_quiet and "Реплики ботов в чате: включить" or "Реплики ботов в чате: выключить")
    table.insert(acts, {"quiet"})
  end
  table.insert(opts, "Закрыть")
  Fx.askList(player.color, "Боты. Бот ходит сам и сам отвечает на свои окна; почему он так сыграл — в полном логе («[бот]»).", opts, function(i)
    local a = acts[i]
    if not a then return end
    if a[1] == "add" then return askAdd(player, a[2]) end
    if a[1] == "fill" then
      local used = {}
      for _, c in ipairs(freeSeats()) do
        local arch = Bots.ARCH[math.random(#Bots.ARCH)].id
        Bots.add(c, randomClass(), arch)
      end
      return
    end
    if a[1] == "clear" then
      for c, _ in pairs(S.bots or {}) do
        S.players[c] = nil
        UIx.refreshPlayer(c)
        Board.refreshSeat(c)
      end
      S.bots = nil
      UIx.refreshSummary()
      Log.add("Все боты ушли из-за стола.")
      return
    end
    if a[1] == "human" then
      S.bots[a[2]] = nil
      Log.add("Место " .. Seats.name(a[2]) .. " теперь ведёт человек.")
      return
    end
    if a[1] == "bot" then
      S.bots = S.bots or {}
      S.bots[a[2]] = {arch = Bots.ARCH[math.random(#Bots.ARCH)].id, grudge = {}}
      Log.add("Место " .. Seats.name(a[2]) .. " теперь ведёт бот (" .. A(a[2]).name .. ").")
      Bots.resume()
      return
    end
    if a[1] == "pause" then
      S.bots_paused = not S.bots_paused
      Log.add(S.bots_paused and "Боты на паузе." or "Боты продолжают.")
      return
    end
    if a[1] == "speed" then
      S.bot_speed = a[2]
      for _, sp in ipairs(Bots.SPEEDS) do
        if sp.id == a[2] then Log.add("Скорость ботов: " .. sp.name .. ".") end
      end
      return
    end
    if a[1] == "kick" then
      Log.add("Хозяин стола будит ботов.")
      Bots.unstick(true)
      Bots.resume(true)
      return
    end
    if a[1] == "quiet" then S.bots_quiet = not S.bots_quiet return end
  end)
end

-- После загрузки стола или передачи места боту: подхватить ход.
-- force — начать ход бота заново, даже если он вроде бы идёт («Разбудить»).
function Bots.resume(force)
  if not (S.started and not S.ended and S.current) then return end
  if Bots.is(S.current) and (force or not turnState[S.current]) then
    turnState[S.current] = nil
    Wait.time(function() Bots.onTurn(S.current) end, 2)
  end
end

-- Сторож: что-то ждёт ответа, которого уже не будет (окна пропадают при
-- загрузке и «Перемотке назад» TTS). Чиним то, что можно починить, не трогая людей.
-- force — хозяин стола нажал «Разбудить»: и незаконченный розыгрыш бота отменить.
function Bots.unstick(force, stall)
  stall = Util.int(stall)
  -- бот ждёт своего окна, а ответ не запланирован — переспросить
  for c, _ in pairs(S.bots or {}) do
    local la = lastAsk[c]
    if UIx.hasDialog(c) and not Bots.waiting[c] and la and UIx.askId(c) == la.id then
      think(c, "переспрашивает себя: окно осталось без ответа.")
      Bots.onAsk(c, la.title, la.options, la.id)
    end
    if Bots.waiting[c] and not UIx.hasDialog(c) then Bots.waiting[c] = nil end
    -- розыгрыш бота без окна: карта вернётся в руку
    if Play.busy(c) and not UIx.hasDialog(c) and (force or stall >= 40) then
      think(c, "незаконченный розыгрыш — карта возвращается в руку.")
      Play.cancel(c)
    end
  end
  -- голосование: все голоса поданы, а итога нет; или боту не задали вопрос
  local v = S.vote
  if v and not v.closed then
    local all = true
    for _, c in ipairs(v.voters) do
      if v.ballots[c] == nil and not v.excluded[c] then
        all = false
        local ctrl = Vote.controller(c)
        if Bots.is(ctrl) and not UIx.hasDialog(ctrl) and not Bots.waiting[ctrl] then
          v.queue[ctrl] = v.queue[ctrl] or {}
          if not Util.contains(v.queue[ctrl], c) then table.insert(v.queue[ctrl], c) end
          Vote.askNext(ctrl)
        end
      end
    end
    if all then
      if not v.closing then
        Vote.checkComplete()
      elseif force or stall >= 40 then
        Log.add("Итог голосования задержался — подводим его.")
        Vote.tally()
      end
    end
  end
  -- война: бот без окна взноса или «Дальше»
  local w = S.war
  if w and w.phase == "bids" then
    for c, _ in pairs(S.bots or {}) do
      if Util.contains(S.order, c) and not (w.bids[c] and w.bids[c].ready) and not UIx.hasDialog(c) and not Bots.waiting[c] then
        War.askBid(c)
      end
    end
    War.checkBids()
  elseif w and w.phase == "after" then
    for c, _ in pairs(S.bots or {}) do
      if Util.contains(S.order, c) and not w.acked[c] and not UIx.hasDialog(c) and not Bots.waiting[c] then
        War.askAck(c)
      end
    end
    War.checkAck()
  end
end
