-- Розыгрыш карт с руки и оплата (ТЗ 2.5, 6.4).
-- Игрок вытаскивает карту из руки на стол — модуль считает её сыгранной:
--   в зону «Сброс» — это просто сброс, без оплаты;
--   сфера — бесплатно, ложится в зону сфер (не больше 6, седьмая — с заменой);
--   классовая карта — бесплатно, остаётся, где положили;
--   остальные — окно «Чем платите?» с допустимыми способами по таблице 2.5.
-- Отмена или нехватка ресурса — карта возвращается в руку.
-- После оплаты разовая карта уходит в сброс, постоянная остаётся, где
-- её положили. Лимит постоянных карт — по автору (классовые и сферы не в счёт):
-- положил лишнюю — сам выбирает, какую свою старую убрать в сброс.
-- Эффекты карт применяются вручную до этапа 4.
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
  Piles.toHand(obj, color)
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

function Play.onPickUp(color, obj)
  if not cardOf(obj) then return end
  local hand = Play.handAt(obj.getPosition())
  if hand then fromHand[obj.getGUID()] = hand end
end

function Play.onDrop(color, obj)
  local g = obj.getGUID()
  local origin = fromHand[g]
  fromHand[g] = nil
  if not origin or recent[g] then return end
  recent[g] = true
  Wait.time(function() recent[g] = nil end, 1)
  if Play.handAt(obj.getPosition()) then return end      -- вернули в руку или переложили в другую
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
  if not c or c.category == "law" then return end
  local name = "«" .. c.name .. "»"

  if Piles.inCenter("discard", obj.getPosition()) then
    Log.add(Log.who(color) .. " сбрасывает " .. name .. ".")
    return
  end
  if Play.busy(color) then
    back(obj, color, "Сначала закончите розыгрыш предыдущей карты.")
    return
  end
  if S.current ~= color and not c.out_of_turn then
    back(obj, color, "Сейчас ход другого игрока. Вне очереди можно играть только карты с пометкой «Вне очереди».")
    return
  end
  local why = Pay.forbidden(color, c)
  if why then
    back(obj, color, why)
    return
  end

  if c.category == "sphere" then return Play.sphere(color, obj, c) end

  local cost = Util.int(c.cost)
  local opts = Pay.options(color, c)
  if cost <= 0 or #opts == 0 then return Play.done(color, obj, c, nil, 0) end

  local can = {}
  for _, rid in ipairs(opts) do
    if Res.get(color, rid) >= cost then table.insert(can, rid) end
  end
  if #can == 0 then
    local names = {}
    for _, rid in ipairs(opts) do table.insert(names, Data.res[rid].short) end
    back(obj, color, string.format("Не хватает ресурсов на %s: нужно %d (%s).", name, cost, table.concat(names, " или ")))
    return
  end

  S.pending = S.pending or {}
  S.pending[color] = obj.getGUID()
  obj.setLock(true)
  local labels = {}
  for _, rid in ipairs(can) do
    table.insert(labels, string.format("Заплатить %d — %s (у вас %d)", cost, Data.res[rid].short, Res.get(color, rid)))
  end
  table.insert(labels, "Отмена — вернуть карту в руку")
  UIx.ask(color, name .. " — цена " .. cost .. ". Чем платите?", labels, function(i)
    local rid = can[i]
    if not rid then return Play.cancel(color) end
    if Res.get(color, rid) < cost then
      Play.cancel(color)
      Seats.tell(Player[color], "Ресурса уже не хватает — карта возвращена в руку.")
      return
    end
    Play.done(color, obj, c, rid, cost)
  end)
end

-- Оплата прошла (или карта бесплатная): лог, списание, куда карта уходит
function Play.done(color, obj, c, rid, cost)
  local name = "«" .. c.name .. "»"
  local kind = c.duration == "permanent" and "постоянная" or (c.duration == "plot" and "заговор" or "разовая")
  local paid = rid and (", платит " .. costText(cost, rid)) or ", бесплатно"
  Log.add(string.format("%s разыгрывает %s (%s, %s)%s. Эффект пока применяется вручную.",
    Log.who(color), name, c.type, kind, paid))
  if rid then Res.change(color, rid, -cost, "оплата " .. name) end
  obj.setLock(false)

  if c.category == "class" then return clearPending(color) end
  if c.duration == "permanent" then
    return Play.permanent(color, obj, c)
  end
  clearPending(color)
  Wait.time(function() Piles.discard(obj) end, 1.5)
end

-- Свои постоянные карты на столе (по автору), кроме карты skip
function Play.permanentsOf(color, skip)
  local out = {}
  for g, info in pairs(S.permanents or {}) do
    local o = getObjectFromGUID(g)
    local gone = not o or Play.handAt(o.getPosition()) or Piles.inCenter("discard", o.getPosition())
        or Piles.inCenter("deck", o.getPosition())
    if gone then
      S.permanents[g] = nil
    elseif info.author == color and g ~= skip then
      table.insert(out, {guid = g, obj = o, id = info.id})
    end
  end
  table.sort(out, function(a, b) return a.guid < b.guid end)
  return out
end

function Play.permanent(color, obj, c)
  S.permanents = S.permanents or {}
  local g = obj.getGUID()
  local mine = Play.permanentsOf(color, g)
  local limit = Util.int(Data.rules.max_permanents_per_author)
  local function register()
    S.permanents[g] = {author = color, id = c.id}
    clearPending(color)
  end
  if #mine < limit then return register() end

  local labels = {}
  for _, m in ipairs(mine) do table.insert(labels, "Убрать «" .. Data.card[m.id].name .. "»") end
  UIx.ask(color, string.format("У вас уже %d постоянные карты на столе (больше нельзя). Какую свою старую убрать в сброс?",
    #mine), labels, function(i)
    local m = mine[i] or mine[1]
    S.permanents[m.guid] = nil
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

-- Сфера: бесплатно, любых видов, но не больше лимита (ТЗ 2.5).
-- Лимит набран — игрок выбирает, какую свою сферу убрать в сброс.
function Play.sphere(color, obj, c)
  local g = obj.getGUID()
  local mine = Play.spheresOf(color, g)
  local limit = Util.int(Data.rules.max_spheres)
  local function put()
    obj.setRotation({0, Board.cardRot(color), 0})
    obj.setPositionSmooth(freeSpot(color, mine), false, true)
    local r = Data.resourceByName(c.resource)
    Log.add(string.format("%s кладёт сферу «%s»%s.", Log.who(color), c.name,
      r and (" (+" .. Util.int(c.income or Data.rules.sphere_income) .. " " .. r.short .. " в начале хода)") or ""))
    clearPending(color)
  end
  if #mine < limit then return put() end

  S.pending = S.pending or {}
  S.pending[color] = g
  obj.setLock(true)
  local labels = {}
  for _, o in ipairs(mine) do
    local mc = Data.card[o.getGMNotes()]
    table.insert(labels, "Убрать «" .. (mc and mc.name or "?") .. "»")
  end
  UIx.ask(color, string.format("У вас уже %d сфер (больше нельзя). Какую убрать в сброс вместо «%s»?",
    #mine, c.name), labels, function(i)
    local old = mine[i] or mine[1]
    local oc = Data.card[old.getGMNotes()]
    local spot = old.getPosition()
    Piles.discard(old)
    Log.add(string.format("%s убирает в сброс сферу «%s» (лимит %d).", Log.who(color), oc and oc.name or "?", limit))
    obj.setLock(false)
    obj.setRotation({0, Board.cardRot(color), 0})
    obj.setPositionSmooth({spot.x or spot[1], (spot.y or spot[2]) + 0.5, spot.z or spot[3]}, false, true)
    local r = Data.resourceByName(c.resource)
    Log.add(string.format("%s кладёт сферу «%s»%s.", Log.who(color), c.name,
      r and (" (+" .. Util.int(c.income or Data.rules.sphere_income) .. " " .. r.short .. " в начале хода)") or ""))
    clearPending(color)
  end)
end
