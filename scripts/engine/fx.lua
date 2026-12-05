-- Движок эффектов карт (ТЗ 7). Код не знает ни одной карты по имени:
-- эффекты описаны в data/effects.json (вклеены в cards.json), здесь —
-- только исполнитель действий (op) и правила раскладки постоянных карт.
--
-- Действия выполняются по очереди. Если действие ждёт ответа игрока (окно
-- выбора), цепочка продолжается, когда игрок ответит. ctx — контекст:
--   me — кто разыграл карту (автор), target — цель, holder — перед кем лежит
--   постоянная карта, card — данные карты, obj — сама карта, vars — выбранное.
Fx = {}

local reactCallback = nil   -- продолжение розыгрыша после окна «Вето»

local function name(c) return "«" .. c.name .. "»" end

---------------------------------------------------------------------------
-- Значения
---------------------------------------------------------------------------

function Fx.who(w, ctx)
  if w == "me" or w == "author" then return ctx.me end
  if w == "target" then return ctx.target end
  if w == "holder" then return ctx.holder end
  if w == "winner" then return S.winner end
  return nil
end

function Fx.rid(r, ctx)
  if type(r) == "string" and r:sub(1, 1) == "$" then return ctx.vars[r:sub(2)] end
  return r
end

function Fx.val(v, ctx)
  if type(v) == "number" then return Util.int(v) end
  if type(v) == "string" then
    if v:sub(1, 1) == "$" then return Util.int(ctx.vars[v:sub(2)]) end
    return Util.int(tonumber(v))
  end
  if type(v) == "table" then
    if v.neg ~= nil then return -Fx.val(v.neg, ctx) end
    if v.half ~= nil then return math.floor(Fx.val(v.half, ctx) / 2) end
    if v.count == "my_spheres" then return #Play.spheresOf(ctx.me) end
    if v.res then return Res.get(Fx.who(v.who or "me", ctx), Fx.rid(v.res, ctx)) end
    if v.min then
      local m = nil
      for _, x in ipairs(v.min) do
        local y = Fx.val(x, ctx)
        m = m and math.min(m, y) or y
      end
      return m or 0
    end
  end
  return 0
end

---------------------------------------------------------------------------
-- Что где лежит
---------------------------------------------------------------------------

-- Перед кем лежит предмет: цвет участника, "center" или nil
function Fx.holderAt(pos)
  local owner = Tokens.fieldAt(pos)
  if owner then return owner end
  if Piles.inCenter("center", pos) then return "center" end
  return nil
end

-- Живые записи реестра постоянных карт: {guid, obj, info, card}
function Fx.permanents()
  local out = {}
  for g, info in pairs(S.permanents or {}) do
    local o = getObjectFromGUID(g)
    local pos = o and o.getPosition()
    local gone = not o or Play.handAt(pos) or Piles.inCenter("discard", pos) or Piles.inCenter("deck", pos)
      or (info.class and Board.inSeatZone(info.author, "class", pos))   -- классовую карту забрали к себе
    if gone then
      S.permanents[g] = nil
    else
      table.insert(out, {guid = g, obj = o, info = info, card = Data.card[info.id]})
    end
  end
  table.sort(out, function(a, b) return a.guid < b.guid end)
  return out
end

-- Убрать постоянную карту со стола в сброс
function Fx.removePermanent(entry, byColor, why)
  S.permanents[entry.guid] = nil
  entry.obj.clearButtons()
  Piles.discard(entry.obj)
  local where = entry.info.holder and entry.info.holder ~= "center" and (" (лежала перед " .. Log.who(entry.info.holder) .. ")") or ""
  Log.add(string.format("%s убирает в сброс %s%s%s.", Log.who(byColor), name(entry.card), where, why or ""))
end

-- Защищена ли сфера (на ней лежит карта с protects_sphere)
function Fx.protected(sphereGuid)
  for _, e in ipairs(Fx.permanents()) do
    if e.info.on == sphereGuid and e.card and e.card.protects_sphere then return true end
  end
  return false
end

-- Сферы игрока, которые можно забрать или уничтожить
function Fx.vulnerableSpheres(color)
  local out = {}
  for _, o in ipairs(Play.spheresOf(color)) do
    if not Fx.protected(o.getGUID()) then table.insert(out, o) end
  end
  return out
end

-- Стоит ли перед игроком «Гвардия» (карта с guard)
-- Защищает только РАЗЫГРАННАЯ «Гвардия» (есть в реестре постоянных карт).
-- Та, что ещё лежит у Генерала среди классовых карт, не действует
-- (ошибка найдена FiNN 05.12.2026: «Обвинения» срезали аристократию только до 1).
function Fx.guarded(color)
  for _, e in ipairs(Fx.permanents()) do
    if e.card and e.card.guard and not e.obj.held_by_color
       and Tokens.inField(color, e.obj.getPosition()) then return true end
  end
  return false
end

-- Карты в руке игрока (только карты игры)
function Fx.hand(color)
  local out = {}
  local pl = Player[color]
  for _, o in ipairs(pl and pl.getHandObjects and pl.getHandObjects() or {}) do
    if o.type == "Card" and Data.card[o.getGMNotes()] then table.insert(out, o) end
  end
  return out
end

local function others(color)
  local out = {}
  for _, c in ipairs(S.order) do
    if c ~= color then table.insert(out, c) end
  end
  return out
end

---------------------------------------------------------------------------
-- Проверки до оплаты: место постоянной карты и условия precheck
---------------------------------------------------------------------------

-- Можно ли положить карту сюда. Возвращает holder (или nil) и текст ошибки.
function Fx.checkPlace(color, obj, c)
  local place = c.place
  if not place or c.duration ~= "permanent" then return nil end
  local h = Fx.holderAt(obj.getPosition())
  if place == "self" or place == "sphere_own" then
    if h ~= color then return nil, "Положите " .. name(c) .. " на своё поле." end
    if place == "sphere_own" and #Fx.vulnerableSpheres(color) == 0 and #Play.spheresOf(color) == 0 then
      return nil, "У вас нет сфер — " .. name(c) .. " некуда положить."
    end
    return color
  end
  if place == "target" then
    if not h or h == "center" or h == color then
      return nil, "Положите " .. name(c) .. " на поле игрока, против которого она играется."
    end
    return h
  end
  if place == "winner" then
    if not S.winner then return nil, "Трона ещё нет — " .. name(c) .. " кладут перед Победителем." end
    if S.winner == color then return nil, "Победитель не кладёт " .. name(c) .. " сам себе." end
    if h ~= S.winner then return nil, "Положите " .. name(c) .. " на поле Победителя." end
    return h
  end
  if place == "center" then
    if h ~= "center" then return nil, "Положите " .. name(c) .. " в «Центр стола»." end
    return "center"
  end
  if place == "sphere_any" then
    if not h or h == "center" then return nil, "Положите " .. name(c) .. " на поле игрока, на чью сферу она ляжет." end
    if #Play.spheresOf(h) == 0 then return nil, "У этого игрока нет сфер." end
    return h
  end
  return h
end

function Fx.precheck(color, c)
  for _, p in ipairs(c.precheck or {}) do
    if p == "other_sphere" then
      local any = false
      for _, o in ipairs(others(color)) do
        if #Fx.vulnerableSpheres(o) > 0 then any = true end
      end
      if not any then return "Ни у кого из других игроков нет сферы, которую можно тронуть." end
    elseif p == "any_permanent" then
      local any = false
      for _, e in ipairs(Fx.permanents()) do
        if not e.info.class then any = true end
      end
      if not any then return "На столе нет постоянных карт." end
    elseif p == "foreign_permanent_on_me" then
      local any = false
      for _, e in ipairs(Fx.permanents()) do
        if not e.info.class and e.info.author ~= color and e.info.holder == color then any = true end
      end
      if not any then return "Перед вами нет чужих постоянных карт." end
    elseif p == "discard_not_empty" then
      if #Piles.objects("discard") == 0 then return "Сброс пуст." end
    end
  end
  return nil
end

---------------------------------------------------------------------------
-- Окна выбора
---------------------------------------------------------------------------

-- Выбор из списка с листанием, если вариантов больше, чем кнопок
function Fx.askList(color, title, labels, cb, page)
  page = page or 1
  local max = UIx.DLG_MAX
  if #labels <= max then return UIx.ask(color, title, labels, cb) end
  local per = max - 2
  local first = (page - 1) * per + 1
  local shown, map = {}, {}
  for i = first, math.min(#labels, first + per - 1) do
    table.insert(shown, labels[i])
    table.insert(map, i)
  end
  local hasNext = first + per <= #labels
  if hasNext then table.insert(shown, "Дальше →") end
  if page > 1 then table.insert(shown, "← Назад") end
  UIx.ask(color, title .. string.format(" (стр. %d)", page), shown, function(i)
    if map[i] then return cb(map[i]) end
    local extra = i - #map
    if hasNext and extra == 1 then return Fx.askList(color, title, labels, cb, page + 1) end
    return Fx.askList(color, title, labels, cb, page - 1)
  end)
end

-- Выбор числа кнопками «−/+»
function Fx.askNumber(color, prompt, minV, maxV, step, cb, value)
  step = math.max(1, step or 1)
  maxV = minV + math.floor((maxV - minV) / step) * step
  value = value or minV
  if maxV <= minV then return cb(minV) end
  local opts = {
    {"Готово: " .. value, function() cb(value) end},
    {"+" .. step, function() Fx.askNumber(color, prompt, minV, maxV, step, cb, math.min(maxV, value + step)) end},
    {"−" .. step, function() Fx.askNumber(color, prompt, minV, maxV, step, cb, math.max(minV, value - step)) end},
    {"+" .. step * 5, function() Fx.askNumber(color, prompt, minV, maxV, step, cb, math.min(maxV, value + step * 5)) end},
    {"−" .. step * 5, function() Fx.askNumber(color, prompt, minV, maxV, step, cb, math.max(minV, value - step * 5)) end},
    {"Всё: " .. maxV, function() Fx.askNumber(color, prompt, minV, maxV, step, cb, maxV) end},
  }
  local labels = {}
  for _, o in ipairs(opts) do table.insert(labels, o[1]) end
  UIx.ask(color, string.format("%s\nВыбрано: %d (от %d до %d)", prompt, value, minV, maxV), labels, function(i)
    (opts[i] or opts[1])[2]()
  end)
end

-- Отметить несколько карт руки (до max) и нажать «Готово»
function Fx.askCards(color, prompt, cards, max, cb, chosen)
  chosen = chosen or {}
  local count = 0
  for _, v in pairs(chosen) do if v then count = count + 1 end end
  local labels, shownCards = {}, {}
  table.insert(labels, "Готово (выбрано " .. count .. ")")
  for i, o in ipairs(cards) do
    if #labels >= UIx.DLG_MAX then break end
    local c = Data.card[o.getGMNotes()]
    table.insert(labels, (chosen[i] and "[x] " or "[  ] ") .. (c and c.name or "?"))
    table.insert(shownCards, i)
  end
  UIx.ask(color, prompt, labels, function(k)
    if k == 1 or not shownCards[k - 1] then
      local out = {}
      for i, o in ipairs(cards) do if chosen[i] then table.insert(out, o) end end
      return cb(out)
    end
    local i = shownCards[k - 1]
    if chosen[i] then chosen[i] = nil
    elseif count < max then chosen[i] = true
    else Seats.tell(Player[color], "Больше " .. max .. " выбрать нельзя.") end
    Fx.askCards(color, prompt, cards, max, cb, chosen)
  end)
end

local function playerLabels(list)
  local labels = {}
  for _, c in ipairs(list) do table.insert(labels, Log.who(c)) end
  return labels
end

local function sphereLabels(list)
  local labels = {}
  for _, o in ipairs(list) do
    local c = Data.card[o.getGMNotes()]
    table.insert(labels, c and c.name or "?")
  end
  return labels
end

---------------------------------------------------------------------------
-- Изменения ресурсов (с защитой «Гвардии»: Склонности не ниже 1 из-за чужих карт)
---------------------------------------------------------------------------

local function guardLimit(ctx, who, rid, n)
  if n >= 0 or who == ctx.me or Data.res[rid].hidden or not Fx.guarded(who) then return n end
  local cur = Res.get(who, rid)
  local limited = math.max(n, math.min(0, 1 - cur))
  if limited ~= n then
    Log.add(string.format("«Гвардия» защищает %s: %s не ниже 1.", Log.who(who), Data.res[rid].short))
  end
  return limited
end

local function reason(ctx) return name(ctx.card) end

---------------------------------------------------------------------------
-- Действия
---------------------------------------------------------------------------
Fx.ops = {}
local ops = Fx.ops

ops.change = function(a, ctx, nxt)
  local who, rid = Fx.who(a.who, ctx), Fx.rid(a.res, ctx)
  local n = Fx.val(a.n, ctx)
  if who and rid and n ~= 0 then
    n = guardLimit(ctx, who, rid, n)
    if n ~= 0 then Res.change(who, rid, n, reason(ctx)) end
  end
  nxt()
end

ops.transfer = function(a, ctx, nxt)
  local from, to, rid = Fx.who(a.from, ctx), Fx.who(a.to, ctx), Fx.rid(a.res, ctx)
  local n = Fx.val(a.n, ctx)
  if from and to and rid and n > 0 then
    n = -guardLimit(ctx, from, rid, -n)
    if n > 0 then
      local moved = Res.transfer(from, to, rid, n, name(ctx.card) .. ":")
      if moved == 0 then
        Log.add(string.format("%s: у %s нет ресурса «%s» — ничего не передано.", name(ctx.card), Log.who(from), Data.res[rid].short))
      end
    end
  end
  nxt()
end

ops.if_res = function(a, ctx, nxt)
  local who = Fx.who(a.who, ctx)
  if who and Res.get(who, Fx.rid(a.res, ctx)) >= Fx.val(a.n, ctx) then
    return Fx.run(a["then"] or {}, ctx, nxt)
  end
  Log.add(string.format("%s: не хватает ресурса — в этот раз не сработала.", name(ctx.card)))
  nxt()
end

ops.choose_player = function(a, ctx, nxt)
  local list = others(ctx.me)
  if #list == 0 then
    Log.add(name(ctx.card) .. ": нет других игроков — эффекта нет.")
    return nxt(true)
  end
  if #list == 1 then
    ctx[a.as or "target"] = list[1]
    return nxt()
  end
  Fx.askList(ctx.me, a.prompt or "Выберите игрока", playerLabels(list), function(i)
    ctx[a.as or "target"] = list[i] or list[1]
    nxt()
  end)
end

ops.choose_resource = function(a, ctx, nxt)
  local list = {}
  for _, r in ipairs(Data.resources) do
    if a.from == "all" or (a.from == "open" and not r.hidden) then table.insert(list, r) end
  end
  local labels = {}
  for _, r in ipairs(list) do table.insert(labels, r.name) end
  Fx.askList(ctx.me, a.prompt or "Выберите ресурс", labels, function(i)
    ctx.vars[a.as or "r"] = (list[i] or list[1]).id
    nxt()
  end)
end

ops.choose_number = function(a, ctx, nxt)
  local minV, maxV = Fx.val(a.min or 0, ctx), Fx.val(a.max, ctx)
  Fx.askNumber(ctx.me, a.prompt or "Сколько?", minV, math.max(minV, maxV), Fx.val(a.step or 1, ctx), function(v)
    ctx.vars[a.as or "n"] = v
    nxt()
  end)
end

ops.draw = function(a, ctx, nxt)
  local who, n = Fx.who(a.who, ctx), Fx.val(a.n, ctx)
  local i = 0
  local function one()
    i = i + 1
    if i > n then return nxt() end
    Piles.draw(who)
    Wait.time(one, 0.3)
  end
  one()
end

ops.discard_random = function(a, ctx, nxt)
  local who = Fx.who(a.who, ctx)
  for _ = 1, Fx.val(a.n or 1, ctx) do
    local hand = Fx.hand(who)
    if #hand == 0 then
      Log.add(Log.who(who) .. ": рука пуста — сбрасывать нечего.")
      break
    end
    local o = hand[math.random(#hand)]
    Piles.discard(o)
    Log.add(string.format("%s сбрасывает случайную карту «%s» (%s).", Log.who(who), Data.card[o.getGMNotes()].name, name(ctx.card)))
  end
  nxt()
end

ops.swap_random = function(a, ctx, nxt)
  local other = Fx.who(a.with, ctx)
  local mine, theirs = Fx.hand(ctx.me), Fx.hand(other)
  if #mine == 0 or #theirs == 0 then
    Log.add(name(ctx.card) .. ": у кого-то пустая рука — обмена нет.")
    return nxt()
  end
  local a1, b1 = mine[math.random(#mine)], theirs[math.random(#theirs)]
  Piles.toHand(a1, other)
  Piles.toHand(b1, ctx.me)
  Log.add(string.format("%s и %s обмениваются случайной картой.", Log.who(ctx.me), Log.who(other)),
    string.format("%s и %s обмениваются случайной картой: «%s» ↔ «%s».", Log.who(ctx.me), Log.who(other),
      Data.card[a1.getGMNotes()].name, Data.card[b1.getGMNotes()].name))
  nxt()
end

ops.discard_choose = function(a, ctx, nxt)
  local who = Fx.who(a.who, ctx)
  local hand = Fx.hand(who)
  local max = math.min(Fx.val(a.max or 99, ctx), #hand)
  if max == 0 then
    ctx.vars[a.as or "n"] = 0
    return nxt()
  end
  Fx.askCards(who, a.prompt or "Какие карты сбросить?", hand, max, function(list)
    local names = {}
    for _, o in ipairs(list) do
      table.insert(names, "«" .. Data.card[o.getGMNotes()].name .. "»")
      Piles.discard(o)
    end
    ctx.vars[a.as or "n"] = #list
    if #list > 0 then
      Log.add(string.format("%s сбрасывает %d: %s.", Log.who(who), #list, table.concat(names, ", ")))
    end
    nxt()
  end)
end

ops.remove_permanent = function(a, ctx, nxt)
  local list = {}
  for _, e in ipairs(Fx.permanents()) do
    local ok = not e.info.class and e.obj ~= ctx.obj
    if a.scope == "foreign_on_me" then ok = ok and e.info.author ~= ctx.me and e.info.holder == ctx.me end
    if ok then table.insert(list, e) end
  end
  if #list == 0 then
    Log.add(name(ctx.card) .. ": снимать нечего.")
    return nxt()
  end
  local labels = {}
  for _, e in ipairs(list) do
    local where = e.info.holder == "center" and "в центре" or ("перед " .. Log.who(e.info.holder or e.info.author))
    table.insert(labels, e.card.name .. " — " .. where)
  end
  Fx.askList(ctx.me, "Какую постоянную карту снять?", labels, function(i)
    Fx.removePermanent(list[i] or list[1], ctx.me, " (" .. name(ctx.card) .. ")")
    nxt()
  end)
end

-- Выбрать чужую сферу: сначала игрока, потом сферу
local function chooseSphere(ctx, prompt, cb)
  local owners = {}
  for _, o in ipairs(others(ctx.me)) do
    if #Fx.vulnerableSpheres(o) > 0 then table.insert(owners, o) end
  end
  if #owners == 0 then
    Log.add(name(ctx.card) .. ": ни у кого нет сферы, которую можно тронуть.")
    return cb(nil)
  end
  local function pickSphere(owner)
    local spheres = Fx.vulnerableSpheres(owner)
    Fx.askList(ctx.me, prompt .. " — сферы " .. Log.who(owner), sphereLabels(spheres), function(i)
      cb(owner, spheres[i] or spheres[1])
    end)
  end
  if #owners == 1 then return pickSphere(owners[1]) end
  Fx.askList(ctx.me, prompt .. ": у кого?", playerLabels(owners), function(i) pickSphere(owners[i] or owners[1]) end)
end

-- Карты, лежащие на сфере (Десятина и т.п.), — вместе со сферой
local function attachedTo(sphereGuid)
  local out = {}
  for _, e in ipairs(Fx.permanents()) do
    if e.info.on == sphereGuid then table.insert(out, e) end
  end
  return out
end

function Fx.followSphere(sphere)
  local p = sphere.getPosition()
  for _, e in ipairs(attachedTo(sphere.getGUID())) do
    e.obj.setPosition({p.x or p[1], (p.y or p[2]) + 0.3, (p.z or p[3]) - 0.9})
  end
end

local function sphereName(o)
  local c = Data.card[o.getGMNotes()]
  return c and c.name or "?"
end

ops.take_sphere = function(a, ctx, nxt)
  chooseSphere(ctx, "Какую сферу забрать", function(owner, sphere)
    if not sphere then return nxt() end
    Log.add(string.format("%s забирает сферу «%s» у %s (%s).", Log.who(ctx.me), sphereName(sphere), Log.who(owner), name(ctx.card)))
    Play.placeSphere(ctx.me, sphere, function() Fx.followSphere(sphere); nxt() end)
  end)
end

ops.destroy_sphere = function(a, ctx, nxt)
  chooseSphere(ctx, "Какую сферу уничтожить", function(owner, sphere)
    if not sphere then return nxt() end
    for _, e in ipairs(attachedTo(sphere.getGUID())) do Fx.removePermanent(e, ctx.me, " — сфера уничтожена") end
    Piles.discard(sphere)
    Log.add(string.format("%s уничтожает сферу «%s» у %s (%s).", Log.who(ctx.me), sphereName(sphere), Log.who(owner), name(ctx.card)))
    nxt()
  end)
end

-- «Выкуп»: владелец отдаёт сферу (за price Богатства, 0 — даром)
-- или платит refuse Богатства в банк. Не хватает на отказ — отдаёт.
ops.buyout = function(a, ctx, nxt)
  local price = Fx.val(a.price or 0, ctx)
  local refuse = Fx.val(a.refuse or price, ctx)
  chooseSphere(ctx, "Какую сферу потребовать", function(owner, sphere)
    if not sphere then return nxt() end
    local sname = sphereName(sphere)
    if price > 0 then
      Log.add(string.format("%s предлагает %s %d Богатства за сферу «%s».", Log.who(ctx.me), Log.who(owner), price, sname))
    else
      Log.add(string.format("%s требует у %s сферу «%s».", Log.who(ctx.me), Log.who(owner), sname))
    end
    local labels = {price > 0 and ("Продать «" .. sname .. "» за " .. price .. " Богатства") or ("Отдать «" .. sname .. "»")}
    local canRefuse = Res.get(owner, "wealth") >= refuse
    if canRefuse then table.insert(labels, "Оставить себе: заплатить " .. refuse .. " Богатства в банк") end
    UIx.ask(owner, Log.who(ctx.me) .. " требует вашу сферу «" .. sname .. "»." ..
        (canRefuse and "" or " Богатства на отказ не хватает — придётся отдать."), labels, function(i)
      if i == 2 and canRefuse then
        Res.change(owner, "wealth", -refuse, "отказ отдать «" .. sname .. "»")
        Log.add(string.format("%s оставляет сферу «%s» себе и платит %d Богатства в банк.", Log.who(owner), sname, refuse))
        return nxt()
      end
      if price > 0 then Res.transfer(ctx.me, owner, "wealth", price, "выкуп сферы «" .. sname .. "»:") end
      Log.add(string.format("%s отдаёт сферу «%s» игроку %s.", Log.who(owner), sname, Log.who(ctx.me)))
      Play.placeSphere(ctx.me, sphere, function() Fx.followSphere(sphere); nxt() end)
    end)
  end)
end

ops.peek_res = function(a, ctx, nxt)
  local who, rid = Fx.who(a.who, ctx), Fx.rid(a.res, ctx)
  local to = Fx.who(a.to or "me", ctx)
  local text = string.format("%s: у %s осталось %d (%s).", name(ctx.card), Log.who(who), Res.get(who, rid), Data.res[rid].short)
  Seats.tell(Player[to], text)
  Log.add(string.format("%s показывает %s, сколько у него осталось (%s).", Log.who(who), Log.who(to), Data.res[rid].short), text)
  nxt()
end

-- Разведка: посмотреть верх колоды, одну взять, остальные наверх или вниз
ops.scout = function(a, ctx, nxt)
  local deck = Piles.pile("deck")
  if not deck then
    Log.add(name(ctx.card) .. ": колода пуста.")
    return nxt()
  end
  if deck.type ~= "Deck" then
    Piles.toHand(deck, ctx.me)
    Log.add(Log.who(ctx.me) .. " берёт последнюю карту колоды.")
    return nxt()
  end
  local top = {}
  for i, info in ipairs(deck.getObjects()) do
    if i > Fx.val(a.n or 3, ctx) then break end
    table.insert(top, info)
  end
  local labels = {}
  for _, info in ipairs(top) do
    local c = Data.card[info.gm_notes or ""]
    table.insert(labels, "Взять «" .. (c and c.name or info.name or "?") .. "»")
  end
  UIx.ask(ctx.me, "Верх колоды (первая — самая верхняя). Какую карту взять?", labels, function(i)
    local pick = top[i] or top[1]
    local h = Player[ctx.me].getHandTransform()
    deck.takeObject({guid = pick.guid, position = {h.position.x, h.position.y + 0.5, h.position.z}, rotation = Piles.handRot(h), smooth = true})
    Log.add(Log.who(ctx.me) .. " берёт одну карту из трёх верхних (" .. name(ctx.card) .. ").")
    local rest = {}
    for _, info in ipairs(top) do if info.guid ~= pick.guid then table.insert(rest, info) end end
    local bottom = 0
    local function nextCard(k)
      if k > #rest then
        if bottom > 0 then Log.add(string.format("%s кладёт %d карт(ы) под колоду.", Log.who(ctx.me), bottom)) end
        return nxt()
      end
      local info = rest[k]
      local c = Data.card[info.gm_notes or ""]
      UIx.ask(ctx.me, "Куда положить «" .. (c and c.name or "?") .. "»?", {"Оставить наверху", "Положить вниз колоды"}, function(j)
        if j == 2 then
          bottom = bottom + 1
          Piles.toBottom(deck, info.guid)
        end
        Wait.time(function() nextCard(k + 1) end, 0.6)
      end)
    end
    nextCard(1)
  end)
end

-- Архив: взять в руку любую карту из сброса
ops.archive = function(a, ctx, nxt)
  local pile = Piles.pile("discard")
  if not pile then
    Log.add(name(ctx.card) .. ": сброс пуст.")
    return nxt()
  end
  if pile.type ~= "Deck" then
    Piles.toHand(pile, ctx.me)
    Log.add(string.format("%s берёт из сброса «%s».", Log.who(ctx.me), sphereName(pile)))
    return nxt()
  end
  local list = pile.getObjects()
  local labels = {}
  for _, info in ipairs(list) do
    local c = Data.card[info.gm_notes or ""]
    table.insert(labels, c and c.name or info.name or "?")
  end
  Fx.askList(ctx.me, "Какую карту взять из сброса?", labels, function(i)
    local info = list[i] or list[1]
    local h = Player[ctx.me].getHandTransform()
    pile.takeObject({guid = info.guid, position = {h.position.x, h.position.y + 0.5, h.position.z}, rotation = Piles.handRot(h), smooth = true})
    Log.add(string.format("%s берёт из сброса «%s».", Log.who(ctx.me), labels[i] or labels[1]))
    nxt()
  end)
end

-- Выполнить список действий по очереди; done вызывается в конце
function Fx.run(list, ctx, done)
  ctx.vars = ctx.vars or {}
  local i = 0
  local function step(stop)
    if stop then return done and done() end
    i = i + 1
    local a = list and list[i]
    if not a then return done and done() end
    local h = ops[a.op]
    if not h then
      Log.add("Неизвестное действие «" .. tostring(a.op) .. "» у " .. name(ctx.card) .. " — пропущено.")
      return step()
    end
    h(a, ctx, step)
  end
  step()
end

---------------------------------------------------------------------------
-- Окно «Вето» (ТЗ 5: вне очереди, в ответ на розыгрыш карты из колоды)
---------------------------------------------------------------------------

local function reactable(c)
  return (c.category == "deck" or c.category == "common_action") and not c.cancels
end

-- proceed(true) — эффект срабатывает; proceed(false, кто) — отменён «Вето»
function Fx.window(color, obj, c, proceed)
  local secs = Util.int(Data.rules.veto_window or 0)
  if secs <= 0 or not reactable(c) or #S.order < 2 then return proceed(true) end
  local g = obj.getGUID()
  S.react = {author = color, guid = g, id = c.id}
  reactCallback = proceed
  broadcastToAll(string.format("%s разыгрывает «%s». %d с на «Вето».", Seats.name(color), c.name, secs), {0.83, 0.69, 0.22})
  Wait.time(function()
    local r = S.react
    if r and r.guid == g and not r.paused then
      S.react = nil
      local cb = reactCallback
      reactCallback = nil
      if cb then cb(true) end
    end
  end, secs)
end

-- Можно ли сейчас сыграть «Вето» (nil — можно, иначе причина)
function Fx.vetoAllowed(color)
  local r = S.react
  if not r then return "«Вето» играют только в ответ на розыгрыш карты из колоды — сразу после него." end
  if r.author == color then return "Свою карту отменить «Вето» нельзя." end
  return nil
end

function Fx.pauseWindow(on)
  if S.react then S.react.paused = on end
  if not on and S.react then
    -- игрок передумал платить за «Вето»: эффект срабатывает сразу
    S.react = nil
    local cb = reactCallback
    reactCallback = nil
    if cb then cb(true) end
  end
end

function Fx.veto(color)
  S.react = nil
  local cb = reactCallback
  reactCallback = nil
  if cb then cb(false, color) end
end

---------------------------------------------------------------------------
-- Розыгрыш и начало хода
---------------------------------------------------------------------------

-- Эффект разовой карты или классовой карты при розыгрыше
function Fx.play(color, obj, c, done)
  if c.automation ~= "auto" or not c.on_play or #c.on_play == 0 then
    if c.automation ~= "auto" then
      Log.add(name(c) .. ": эффект применяется вручную" .. (c.manual_note and (" (" .. c.manual_note .. ")") or "") .. ".")
    end
    return done()
  end
  Fx.run(c.on_play, {me = color, card = c, obj = obj, vars = {}}, done)
end

-- Постоянная карта легла на стол: запомнить автора, кнопки, сфера под ней
function Fx.register(color, obj, c, done)
  S.permanents = S.permanents or {}
  local g = obj.getGUID()
  local info = {author = color, id = c.id, class = c.category == "class" or nil, holder = Fx.holderAt(obj.getPosition())}
  S.permanents[g] = info
  Fx.addButtons(obj, c)
  if c.automation ~= "auto" then
    Log.add(name(c) .. ": эффект применяется вручную" .. (c.manual_note and (" (" .. c.manual_note .. ")") or "") .. ".")
  elseif c.manual_note then
    Log.add(name(c) .. ": " .. c.manual_note)
  end
  if c.place == "sphere_own" or c.place == "sphere_any" then
    local owner = info.holder
    local spheres = c.place == "sphere_own" and Play.spheresOf(owner) or Play.spheresOf(owner)
    if #spheres == 0 then return done() end
    return Fx.askList(color, "На какую сферу положить " .. name(c) .. "?", sphereLabels(spheres), function(i)
      local s = spheres[i] or spheres[1]
      info.on = s.getGUID()
      local p = s.getPosition()
      obj.setRotation({0, Board.cardRot(owner), 0})
      obj.setPosition({p.x or p[1], (p.y or p[2]) + 0.3, (p.z or p[3])})
      Fx.followSphere(s)
      Log.add(string.format("%s кладёт %s на сферу «%s» (%s).", Log.who(color), name(c), sphereName(s), Log.who(owner)))
      done()
    end)
  end
  if info.holder and info.holder ~= color and info.holder ~= "center" then
    Log.add(string.format("%s кладёт %s перед %s.", Log.who(color), name(c), Log.who(info.holder)))
  end
  done()
end

-- Доход сферы: карты на ней (Десятина) тоже срабатывают
function Fx.sphereIncome(sphere)
  for _, e in ipairs(attachedTo(sphere.getGUID())) do
    if e.card.automation == "auto" and e.card.on_sphere_income then
      Fx.run(e.card.on_sphere_income, {me = e.info.author, card = e.card, obj = e.obj, holder = e.info.holder, vars = {}})
    end
  end
end

-- Начало хода color: постоянные карты перед ним и в центре (ТЗ 2.4)
function Fx.turnStart(color, done)
  local list, manual = {}, {}
  for _, e in ipairs(Fx.permanents()) do
    local pos = e.obj.getPosition()
    local here = Tokens.inField(color, pos)
    local center = Piles.inCenter("center", pos)
    if (here or center) and e.card then
      if e.card.automation == "auto" and e.card.on_turn_start and #e.card.on_turn_start > 0 then
        if here or e.card.place == "center" then table.insert(list, e) end
      elseif e.card.automation ~= "auto" then
        table.insert(manual, name(e.card))
      end
    end
  end
  if #manual > 0 then
    Log.add("Постоянные карты с ручным эффектом: " .. table.concat(manual, ", ") .. " — примените их сами.")
  end
  local i = 0
  local function nextCard()
    i = i + 1
    local e = list[i]
    if not e then return done and done() end
    Log.add(string.format("Срабатывает %s (автор — %s).", name(e.card), Log.who(e.info.author)))
    Fx.run(e.card.on_turn_start, {me = e.info.author, holder = color, target = color, card = e.card, obj = e.obj, vars = {}}, nextCard)
  end
  nextCard()
end

-- Постоянную карту переложили рукой: обновить, перед кем она лежит
function Fx.onMoved(color, obj)
  local info = S.permanents and S.permanents[obj.getGUID()]
  if not info then return end
  local h = Fx.holderAt(obj.getPosition())
  if h and h ~= info.holder then
    local c = Data.card[info.id]
    info.holder = h
    local where = h == "center" and "в центр стола" or ("перед " .. Log.who(h))
    Log.add(string.format("%s перекладывает %s %s.", Log.who(color), name(c), where))
  end
end

---------------------------------------------------------------------------
-- Кнопки на лежащих картах (Откупиться, Отозвать, Памфлеты…)
---------------------------------------------------------------------------

function Fx.addButtons(obj, c)
  obj.clearButtons()
  for i, b in ipairs(c.buttons or {}) do
    if i > 3 then break end
    obj.createButton({click_function = "vvCardBtn" .. i, function_owner = Global, label = b.label,
      position = {0, 0.3, -1.7 - (i - 1) * 0.45}, rotation = {0, 180, 0}, width = 1300, height = 190, font_size = 110,
      color = {0.23, 0.18, 0.13}, font_color = {0.96, 0.93, 0.86}})
  end
end

function Fx.restoreButtons()
  for _, e in ipairs(Fx.permanents()) do
    if e.card and e.card.buttons then Fx.addButtons(e.obj, e.card) end
  end
end

local function turnKey() return Util.int(S.round) .. ":" .. Util.int(S.turn) end

function Fx.button(obj, color, i)
  local g = obj.getGUID()
  local info = S.permanents and S.permanents[g]
  if not info then return end
  local c = Data.card[info.id]
  local b = c and c.buttons and c.buttons[i]
  if not b then return end
  local pl = Player[color]
  local holder = Fx.holderAt(obj.getPosition())
  if not S.players[color] then return Seats.tell(pl, "Вы не участвуете в партии.") end
  if b.who == "holder" and color ~= holder then return Seats.tell(pl, "Эта кнопка — для того, перед кем лежит карта.") end
  if b.who == "author" and color ~= info.author then return Seats.tell(pl, "Эта кнопка — для того, кто сыграл карту.") end
  if b.own_turn and S.current ~= color then return Seats.tell(pl, "Только в свой ход.") end
  if Play.busy(color) then return Seats.tell(pl, "Сначала закончите текущее действие.") end
  if b.once_per_turn and info.used == turnKey() then return Seats.tell(pl, "В этот ход уже использовано.") end

  local function act(paidRid, paidN)
    if paidRid then Res.change(color, paidRid, -paidN, name(c) .. ": «" .. b.label .. "»") end
    info.used = turnKey()
    Log.add(string.format("%s: %s — «%s».", Log.who(color), name(c), b.label))
    S.pending[color] = g
    Fx.run(b["do"] or {}, {me = info.author, holder = holder, target = holder, actor = color, card = c, obj = obj, vars = {}}, function()
      S.pending[color] = nil
      if b.discard then
        S.permanents[g] = nil
        obj.clearButtons()
        Piles.discard(obj)
        Log.add(name(c) .. " уходит в сброс.")
      end
    end)
  end

  if not b.pay or #b.pay == 0 then return act() end
  local can, labels = {}, {}
  for _, p in ipairs(b.pay) do
    if Res.get(color, p.res) >= Util.int(p.n) then
      table.insert(can, p)
      table.insert(labels, string.format("Заплатить %d — %s", Util.int(p.n), Data.res[p.res].short))
    end
  end
  if #can == 0 then return Seats.tell(pl, "Не хватает ресурсов.") end
  table.insert(labels, "Отмена")
  UIx.ask(color, name(c) .. ": «" .. b.label .. "». Чем платите?", labels, function(k)
    local p = can[k]
    if p then act(p.res, Util.int(p.n)) end
  end)
end
