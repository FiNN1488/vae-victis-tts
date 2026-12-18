-- Розыгрыш карт с руки и оплата (ТЗ 2.5, 6.4).
-- Игрок вытаскивает карту из руки на стол — модуль считает её сыгранной:
--   в зону «Сброс» — это просто сброс, без оплаты;
--   на «Менялу» — обмен на ресурс, в «Коробку» — продажа (engine/changer.lua);
--   сфера — бесплатно, ложится в зону сфер (не больше 6, седьмая — с заменой);
--   классовая карта — бесплатно, остаётся, где положили;
--   остальные — окно «Чем платите?» с допустимыми способами по таблице 2.5.
-- Отмена или нехватка ресурса — карта возвращается в руку.
-- Перед оплатой проверяется, куда положена постоянная карта и есть ли на столе
-- то, на что карта действует (engine/fx.lua). После оплаты у карт из колоды —
-- окно «Вето», затем эффект. Разовая карта уходит в сброс, постоянная остаётся,
-- где её положили. Лимит постоянных карт — по автору (классовые и сферы не в
-- счёт): положил лишнюю — сам выбирает, какую свою старую убрать в сброс.
Play = {}
Pay = {}

local fromHand = {}   -- [guid карты] = цвет руки, из которой её взяли
local recent = {}     -- [guid] = true: карта только что сыграна (TTS иногда шлёт событие дважды)

---------------------------------------------------------------------------
-- Кто чем платит (ТЗ 2.5)
---------------------------------------------------------------------------

-- Может ли игрок вообще разыграть карту. nil — можно, иначе причина.
function Pay.forbidden(color, c)
  local R = Data.rules
  if c.type == R.council_type and S.winner == color then
    return "Карты Совета Победитель не разыгрывает."
  end
  if c.type == R.winner_type and S.winner ~= color then
    return "Карты Победителя разыгрывает только Победитель."
  end
  return nil
end

-- Допустимые ресурсы оплаты (id), по порядку предпочтения
function Pay.options(color, c)
  if c.category == "sphere" or c.category == "class" or c.category == "law" then return {} end
  local U = Data.rules.universal_resource
  local r = Data.estateResource(c.type)
  if not r then return {U} end                          -- Совет, Победитель, общие действия
  local p = S.players[color]
  local own = S.winner == color or (p and p.class and Data.class[p.class].resource == r.id)
  if own then return {U, r.id} end                      -- своё сословие: на выбор
  if r.strict then return {r.id} end                    -- финансовые чужим — только Богатством
  return {U}                                            -- чужое сословие — только Влиянием
end

---------------------------------------------------------------------------
-- Где карта: рука, поле
---------------------------------------------------------------------------

-- Чья рука под точкой (по зоне руки из layout.json)
function Play.handAt(pos)
  local h = Data.layout.hand
  for _, s in ipairs(Data.seats) do
    local x, z = Board.worldToSeat(s.color, pos[1] or pos.x, pos[3] or pos.z)
    if math.abs(x) <= h.width / 2 and math.abs(z - h.z) <= h.depth / 2 then return s.color end
  end
  return nil
end

local function cardOf(obj)
  if not obj or obj.type ~= "Card" then return nil end
  return Data.card[obj.getGMNotes()]
end

local function back(obj, color, msg)
  recent[obj.getGUID()] = nil
  if Bots then Bots.onBack(color, obj) end
  local c = cardOf(obj)
  if c and c.category == "class" then
    -- классовая карта возвращается в свою зону, а не в руку
    obj.setRotation({0, Board.cardRot(color), 0})
    obj.setPositionSmooth(Board.seatZonePos(color, "class", 2), false, true)
  else
    Piles.toHand(obj, color)
  end
  if msg then Seats.tell(Player[color], msg) end
end

---------------------------------------------------------------------------
-- Ожидающие розыгрыши (окно оплаты или выбор карты для сброса)
---------------------------------------------------------------------------

local function clearPending(color)
  if S.pending then S.pending[color] = nil end
end

function Play.busy(color)
  return S.pending and S.pending[color] ~= nil
end

-- Прервать розыгрыш: карта возвращается в руку
function Play.cancel(color)
  local g = S.pending and S.pending[color]
  if not g then return end
  S.pending[color] = nil
  UIx.closeDialog(color)
  local o = getObjectFromGUID(g)
  if o then back(o, color) end
end

-- После загрузки окна пропали — карты незаконченных розыгрышей вернуть в руку
function Play.restore()
  for color, _ in pairs(S.pending or {}) do Play.cancel(color) end
end

---------------------------------------------------------------------------
-- События TTS
---------------------------------------------------------------------------

-- Классовую карту играют прямо из своей зоны «Классовые карты»
local function inOwnClassZone(color, obj, c)
  return c and c.category == "class" and S.players[color] ~= nil
     and Board.inSeatZone(color, "class", obj.getPosition())
end

function Play.onPickUp(color, obj)
  local c = cardOf(obj)
  if not c then return end
  local hand = Play.handAt(obj.getPosition())
  if hand then
    fromHand[obj.getGUID()] = hand
  elseif inOwnClassZone(color, obj, c) then
    fromHand[obj.getGUID()] = color
  end
end

function Play.onDrop(color, obj)
  local g = obj.getGUID()
  local origin = fromHand[g]
  fromHand[g] = nil
  if not origin then
    local c = cardOf(obj)
    if inOwnClassZone(color, obj, c) then return Play.classBack(color, obj) end
    return Fx.onMoved(color, obj)
  end
  if recent[g] then return end
  recent[g] = true
  Wait.time(function() recent[g] = nil end, 1)
  if Play.handAt(obj.getPosition()) then return end      -- вернули в руку или переложили в другую
  if inOwnClassZone(origin, obj, cardOf(obj)) then return end  -- переложили внутри своей зоны
  local oc = cardOf(obj)
  if oc and oc.category == "class" and Board.inSeatZone(origin, "class", obj.getPosition(), 1.5) then
    -- положили на край своей зоны: непонятно, разыграли или нет — возвращаем в зону
    return back(obj, origin, "Положите карту подальше от зоны «Классовые карты» — или прямо в неё, чтобы не разыгрывать.")
  end
  Play.start(origin, obj)
end

---------------------------------------------------------------------------
-- Розыгрыш
---------------------------------------------------------------------------

local function costText(n, rid)
  return n .. " (" .. Data.res[rid].short .. ")"
end

function Play.start(color, obj)
  local c = cardOf(obj)
  if not c then return end
  if c.category == "law" then
    if Piles.inCenter("discard", obj.getPosition()) then return end
    return Codex.playFromPast(color, obj, back)
  end
  local name = "«" .. c.name .. "»"

  if Piles.inCenter("discard", obj.getPosition()) then
    Log.add(Log.who(color) .. " сбрасывает " .. name .. ".")
    return
  end
  -- на «Менялу» — обмен на ресурс, в «Коробку» — продажа (engine/changer.lua)
  if Changer.onDrop(color, obj, c, back) then return end
  if Play.busy(color) then
    back(obj, color, "Сначала закончите розыгрыш предыдущей карты.")
    return
  end
  -- «Верховный суд» и т.п.: во время голосования — и в чужой ход
  local voteReaction = c.vote_reaction and Vote.active()
  if S.current ~= color and not c.out_of_turn and not voteReaction then
    back(obj, color, "Сейчас ход другого игрока. Вне очереди можно играть только карты с пометкой «Вне очереди».")
    return
  end
  local why = Pay.forbidden(color, c)
  if not why and c.cancels then why = Fx.vetoAllowed(color) end
  if not why and c.duration == "plot" then why = Play.plotCheck(color, obj) end
  if not why and c.category ~= "sphere" then
    local _, placeErr = Fx.checkPlace(color, obj, c)
    why = placeErr or Fx.precheck(color, c)
  end
  if why then
    back(obj, color, why)
    return
  end

  if c.category == "sphere" then
    S.pending = S.pending or {}
    S.pending[color] = obj.getGUID()
    return Play.placeSphere(color, obj, function() clearPending(color) end, c)
  end

  local cost = Util.int(c.cost)
  local opts = Pay.options(color, c)
  if cost <= 0 or #opts == 0 then return Play.done(color, obj, c, nil, 0) end

  -- сколько нужно иметь: цена + то, что карта потребует сверх цены (requires)
  local req = c.requires
  local can = {}
  for _, rid in ipairs(opts) do
    local need = cost + ((req and req.res == rid) and Util.int(req.n) or 0)
    local extraOk = not req or req.res == rid or Res.get(color, req.res) >= Util.int(req.n)
    if Res.get(color, rid) >= need and extraOk then table.insert(can, rid) end
  end
  if #can == 0 then
    local names = {}
    for _, rid in ipairs(opts) do table.insert(names, Data.res[rid].short) end
    local extra = req and string.format(" и ещё %d (%s) на эффект", Util.int(req.n), Data.res[req.res].short) or ""
    back(obj, color, string.format("Не хватает ресурсов на %s: нужно %d (%s)%s.", name, cost, table.concat(names, " или "), extra))
    return
  end

  S.pending = S.pending or {}
  S.pending[color] = obj.getGUID()
  obj.setLock(true)
  if c.cancels then Fx.pauseWindow(true) end   -- окно «Вето» ждёт, пока игрок платит
  local labels = {}
  for _, rid in ipairs(can) do
    table.insert(labels, string.format("Заплатить %d — %s (у вас %d)", cost, Data.res[rid].short, Res.get(color, rid)))
  end
  table.insert(labels, "Отмена — вернуть карту в руку")
  UIx.ask(color, name .. " — цена " .. cost .. ". Чем платите?", labels, function(i)
    local rid = can[i]
    if not rid or Res.get(color, rid) < cost then
      if rid then Seats.tell(Player[color], "Ресурса уже не хватает — карта возвращена в руку.") end
      Play.cancel(color)
      if c.cancels then Fx.pauseWindow(false) end
      return
    end
    Play.done(color, obj, c, rid, cost)
  end)
end

-- Оплата прошла (или карта бесплатная): лог, списание, окно «Вето», эффект
-- Заговоры Аристократа (ТЗ 3): перед собой, не больше одного, рубашкой вверх
local function isPlot(o)
  local c = o and Data.card[o.getGMNotes()]
  return c and c.duration == "plot"
end

-- Учёт заговоров: S.plots[цвет] = guid выложенного заговора;
-- S.plot_wait[цвет] = true — заговор вернулся, новый только в следующий свой ход
-- (ТЗ 3; до этого засчитывались только карты вне зоны — FiNN 06.12.2026 положил
-- заговор на край зоны и смог выложить второй)
local function plotOnTable(color)
  local g = S.plots and S.plots[color]
  local o = g and getObjectFromGUID(g)
  if not o or Play.handAt(o.getPosition()) or Board.inSeatZone(color, "class", o.getPosition(), 0) then
    if S.plots then S.plots[color] = nil end
    return nil
  end
  return o
end

function Play.plotCheck(color, obj)
  if Fx.holderAt(obj.getPosition()) ~= color then
    return "Заговор кладут перед собой, на своё поле."
  end
  local o = plotOnTable(color)
  if o and o ~= obj then
    return "Перед вами уже лежит заговор. Новый можно выложить, когда тот вернётся к вам, — в следующий свой ход."
  end
  if S.plot_wait and S.plot_wait[color] then
    return "Заговор уже возвращался к вам в этот ход. Новый можно выложить в следующий свой ход."
  end
  return nil
end

-- Классовую карту положили обратно в свою зону: лицом вверх; заговор — вернулся
function Play.classBack(color, obj)
  local c = cardOf(obj)
  obj.setRotation({0, Board.cardRot(color), 0})
  if c.duration == "plot" and S.plots and S.plots[color] == obj.getGUID() then
    S.plots[color] = nil
    S.plot_wait = S.plot_wait or {}
    S.plot_wait[color] = true
    Log.add(Log.who(color) .. " забирает заговор обратно. Новый — в следующий свой ход.")
  end
end

-- Начало хода игрока: снова можно выложить заговор
function Play.newTurn(color)
  if S.plot_wait then S.plot_wait[color] = nil end
end

-- Раскрытие заговора: игрок перевернул его лицом вверх (клавиша F)
function Play.onRotate(color, obj, flipNew, flipOld)
  if not isPlot(obj) or flipNew == flipOld then return end
  local owner = Tokens.fieldAt(obj.getPosition())
  if not owner or Board.inSeatZone(owner, "class", obj.getPosition()) then return end
  if flipNew < 90 or flipNew > 270 then
    local c = Data.card[obj.getGMNotes()]
    Log.add(string.format("%s раскрывает заговор «%s». Сработал он или провалился — решают по условию на карте; потом карта возвращается Аристократу в зону классовых карт.",
      Log.who(owner), c.name))
  end
end

function Play.done(color, obj, c, rid, cost)
  local name = "«" .. c.name .. "»"
  if c.duration == "plot" then
    -- название не пишем: что за заговор, знает только хозяин
    obj.setLock(false)
    obj.setRotation({0, Board.cardRot(color), 180})
    S.plots = S.plots or {}
    S.plots[color] = obj.getGUID()
    Log.add(Log.who(color) .. " выкладывает заговор рубашкой вверх.")
    clearPending(color)
    return
  end
  local kind = c.duration == "permanent" and "постоянная" or (c.duration == "plot" and "заговор" or "разовая")
  local paid = rid and (", платит " .. costText(cost, rid)) or ", бесплатно"
  Log.add(string.format("%s разыгрывает %s (%s, %s)%s.", Log.who(color), name, c.type, kind, paid))
  if rid then Res.change(color, rid, -cost, "оплата " .. name) end
  obj.setLock(false)

  -- «Вето»: отменяет карту, на которую отвечает
  if c.cancels then
    local r = S.react
    clearPending(color)
    if r then
      local target = getObjectFromGUID(r.guid)
      Log.add(string.format("%s накладывает «Вето» на «%s» — эффект отменён, карта уходит в сброс, цена не возвращается.",
        Log.who(color), Data.card[r.id].name))
    end
    Fx.veto(color)
    Wait.time(function() Piles.discard(obj) end, 1.5)
    return
  end

  -- классовые карты: без окна «Вето», постоянные — на учёт (вне лимита)
  if c.category == "class" then
    if c.duration == "permanent" then
      return Fx.register(color, obj, c, function() clearPending(color) end)
    end
    return Fx.play(color, obj, c, function() clearPending(color) end)
  end

  Fx.window(color, obj, c, function(ok)
    if not ok then
      clearPending(color)
      Wait.time(function() Piles.discard(obj) end, 1)
      return
    end
    if c.duration == "permanent" then return Play.permanent(color, obj, c) end
    Fx.play(color, obj, c, function()
      clearPending(color)
      Wait.time(function() Piles.discard(obj) end, 1.5)
    end)
  end)
end

-- Свои постоянные карты на столе (по автору, без классовых), кроме карты skip.
-- Старые первыми: при лимите игрок обычно убирает самую старую.
function Play.permanentsOf(color, skip)
  local out = {}
  local all = Fx.permanents()   -- новые первыми
  for i = #all, 1, -1 do
    local e = all[i]
    if e.info.author == color and e.guid ~= skip and not e.info.class then
      table.insert(out, {guid = e.guid, obj = e.obj, id = e.info.id})
    end
  end
  return out
end

function Play.permanent(color, obj, c)
  local g = obj.getGUID()
  local mine = Play.permanentsOf(color, g)
  local limit = Util.int(Data.rules.max_permanents_per_author)
  local function register()
    Fx.register(color, obj, c, function() clearPending(color) end)
  end
  if #mine < limit then return register() end

  local labels = {}
  for _, m in ipairs(mine) do table.insert(labels, "Убрать «" .. Data.card[m.id].name .. "»") end
  UIx.ask(color, string.format("У вас уже %d постоянные карты на столе (больше нельзя). Какую свою старую убрать в сброс?",
    #mine), labels, function(i)
    local m = mine[i] or mine[1]
    S.permanents[m.guid] = nil
    m.obj.clearButtons()
    Piles.discard(m.obj)
    Log.add(string.format("%s убирает в сброс свою постоянную карту «%s» (лимит %d).",
      Log.who(color), Data.card[m.id].name, limit))
    register()
  end)
end

-- Сферы перед игроком (объекты), кроме карты skipGuid
function Play.spheresOf(color, skipGuid)
  local out = {}
  for _, o in ipairs(getObjectsWithTag("vv_sphere")) do
    if o.getGUID() ~= skipGuid and not o.held_by_color and Tokens.inField(color, o.getPosition()) then
      table.insert(out, o)
    end
  end
  table.sort(out, function(a, b) return a.getGUID() < b.getGUID() end)
  return out
end

-- Место сферы номер i (с нуля) в зоне сфер: в ряд слева направо
function Play.sphereSpot(color, i)
  local z = Board.seatZone(color, "spheres")
  return Board.seatToWorld(color, z.x - z.w / 2 + 1.05 + (i % 6) * 2.05, z.z, 1 + math.floor(i / 6) * 0.3)
end

-- Первое свободное место в ряду сфер (занятые — где уже лежат сферы)
local function freeSpot(color, spheres)
  for i = 0, 11 do
    local p = Play.sphereSpot(color, i)
    local taken = false
    for _, o in ipairs(spheres) do
      local q = o.getPosition()
      local dx, dz = (q.x or q[1]) - p[1], (q.z or q[3]) - p[3]
      if dx * dx + dz * dz < 1.0 then taken = true end
    end
    if not taken then return p end
  end
  return Play.sphereSpot(color, #spheres)
end

-- Положить сферу obj перед игроком color: бесплатно, любых видов, но не больше
-- лимита (ТЗ 2.5). Лимит набран — игрок выбирает, какую свою сферу убрать.
-- newCard — данные карты, если сферу только что сыграли с руки (для лога).
function Play.placeSphere(color, obj, done, newCard)
  local g = obj.getGUID()
  local mine = Play.spheresOf(color, g)
  local limit = Util.int(Data.rules.max_spheres)
  local function logNew()
    if not newCard then return end
    local r = Data.resourceByName(newCard.resource)
    Log.add(string.format("%s кладёт сферу «%s»%s.", Log.who(color), newCard.name,
      r and (" (+" .. Util.int(newCard.income or Data.rules.sphere_income) .. " " .. r.short .. " в начале хода)") or ""))
  end
  if #mine < limit then
    obj.setLock(false)
    obj.setRotation({0, Board.cardRot(color), 0})
    obj.setPositionSmooth(freeSpot(color, mine), false, true)
    logNew()
    return done and done()
  end

  obj.setLock(true)
  local labels = {}
  for _, o in ipairs(mine) do
    local mc = Data.card[o.getGMNotes()]
    table.insert(labels, "Убрать «" .. (mc and mc.name or "?") .. "»")
  end
  local cname = Data.card[obj.getGMNotes()] and Data.card[obj.getGMNotes()].name or "?"
  UIx.ask(color, string.format("У вас уже %d сфер (больше нельзя). Какую убрать в сброс вместо «%s»?",
    #mine, cname), labels, function(i)
    local old = mine[i] or mine[1]
    local oc = Data.card[old.getGMNotes()]
    local spot = old.getPosition()
    for _, e in ipairs(Fx.permanents()) do
      if e.info.on == old.getGUID() then Fx.removePermanent(e, color, " — её сфера ушла в сброс") end
    end
    Piles.discard(old)
    Log.add(string.format("%s убирает в сброс сферу «%s» (лимит %d).", Log.who(color), oc and oc.name or "?", limit))
    obj.setLock(false)
    obj.setRotation({0, Board.cardRot(color), 0})
    obj.setPositionSmooth({spot.x or spot[1], (spot.y or spot[2]) + 0.5, spot.z or spot[3]}, false, true)
    logNew()
    if done then done() end
  end)
end
