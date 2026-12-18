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
  -- автор и хозяин места снятой карты («Скандал в свете», «Перекуп», «Индульгенция»)
  if w == "removed_author" then return ctx.removed_author end
  if w == "removed_holder" then return ctx.removed_holder end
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
    if v.count == "codex" then return Codex.count() end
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
      or Piles.inCenter("box", pos)
      or (info.class and Board.inSeatZone(info.author, "class", pos))   -- классовую карту забрали к себе
    if gone then
      S.permanents[g] = nil
    else
      table.insert(out, {guid = g, obj = o, info = info, card = Data.card[info.id]})
    end
  end
  -- слева направо: новые первыми (FiNN 10.12.2026) — по номеру розыгрыша seq
  table.sort(out, function(a, b)
    local sa, sb = Util.int(a.info.seq), Util.int(b.info.seq)
    if sa ~= sb then return sa > sb end
    return a.guid < b.guid
  end)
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

-- Классовая карта возвращается к автору в его зону классовых карт
function Fx.returnClassCard(e)
  local o, author = e.obj, e.info.author
  if not o then return end
  o.clearButtons()
  o.setLock(false)
  o.setRotation({0, Board.cardRot(author), 0})
  o.setPositionSmooth(Board.seatZonePos(author, "class", 2), false, true)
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
    -- Победитель может положить карту поддержки трона и перед собой: тогда обе
    -- половины эффекта его (FiNN 10.12.2026, дыра №6)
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
    elseif p == "foreign_permanent" then
      local any = false
      for _, e in ipairs(Fx.permanents()) do
        if Fx.removable(e) and e.info.author ~= color then any = true end
      end
      if not any then return "На столе нет чужих постоянных карт, которые можно снять." end
    elseif p == "winner" then
      if not S.winner then return "Трона ещё нет — карте не на кого действовать." end
    elseif p == "codex_not_empty" then
      if Codex.count() == 0 then return "В Кодексе нет законов." end
    elseif p == "vote_active" then
      if not Vote.active() then return "Эту карту играют только во время голосования." end
    elseif p == "vote_voter" then
      if not (Vote.active() and Util.contains(S.vote.voters, color)) then return "Вы не голосуете в этом голосовании." end
    elseif p == "pending_law" then
      if not ((Vote.active() and S.vote.kind == "law") or S.chancery) then
        return "Нет закона, который ещё не вступил в силу (на голосовании или в «Канцелярии»)."
      end
    elseif p == "no_vote_this_turn" then
      if Vote.used(color) then return "Голосование в этот ход у вас уже было." end
      if Vote.active() then return "Уже идёт голосование." end
      if War.active() then return "Идёт Гражданская война — голосовать после неё." end
    elseif p == "war_open" then
      if not (War.active() and S.war.phase == "bids") then return "Эту карту играют только во время войны, до раскрытия казн." end
    elseif p == "war_after" then
      local w = S.war
      if not (War.active() and w.phase == "after") then return "Эту карту играют только после раскрытия казн, до итога войны." end
      local bid = w.bids[color]
      if color == w.a or color == w.d then return "Лидер стороны не может перебежать." end
      if not (bid and bid.side and next(w.paid[color] or {})) then return "Вы ничего не вложили в эту войну." end
      if w.defected[color] then return "Вы уже перебежали." end
      if w.kind == "throne" and bid.side == "d" and War.pledged(color) then return "Вы присягнули войсками Победителю — против него карты войны не играют." end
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

-- Снимаемая ли постоянная карта: классовые, «Услуга» (unremovable) и сама
-- разыгрываемая карта не снимаются (ТЗ 2.5)
function Fx.removable(e, skipObj)
  return not e.info.class and e.obj ~= skipObj and not (e.card and e.card.unremovable)
end

-- Список постоянных карт под выбор: scope any — любые, foreign — чужие (автор не я),
-- foreign_on_me — чужие, лежащие передо мной
local function permanentChoices(ctx, scope)
  local list = {}
  for _, e in ipairs(Fx.permanents()) do
    local ok = Fx.removable(e, ctx.obj)
    if scope == "foreign_on_me" then ok = ok and e.info.author ~= ctx.me and e.info.holder == ctx.me end
    if scope == "foreign" then ok = ok and e.info.author ~= ctx.me end
    if ok then table.insert(list, e) end
  end
  local labels = {}
  for _, e in ipairs(list) do
    local where = e.info.holder == "center" and "в центре" or ("перед " .. Log.who(e.info.holder or e.info.author))
    table.insert(labels, e.card.name .. " — " .. where .. " (автор " .. Log.who(e.info.author) .. ")")
  end
  return list, labels
end

-- Снять постоянную карту. to = "hand" — себе в руку («Перекуп»), иначе в сброс.
-- Запоминает автора и хозяина места снятой карты (removed_author, removed_holder).
ops.remove_permanent = function(a, ctx, nxt)
  local list, labels = permanentChoices(ctx, a.scope)
  if #list == 0 then
    Log.add(name(ctx.card) .. ": снимать нечего.")
    return nxt(a.stop_if_none)
  end
  Fx.askList(ctx.me, a.prompt or "Какую постоянную карту снять?", labels, function(i)
    local e = list[i] or list[1]
    ctx.removed_author, ctx.removed_holder = e.info.author, e.info.holder
    if a.to == "hand" then
      S.permanents[e.guid] = nil
      e.obj.clearButtons()
      Piles.toHand(e.obj, ctx.me)
      Log.add(string.format("%s забирает себе в руку %s%s (%s).", Log.who(ctx.me), name(e.card),
        e.info.holder and e.info.holder ~= "center" and (" (лежала перед " .. Log.who(e.info.holder) .. ")") or "", name(ctx.card)))
    else
      Fx.removePermanent(e, ctx.me, " (" .. name(ctx.card) .. ")")
    end
    nxt()
  end)
end

-- «Самоуправство»: чужая постоянная карта остаётся на месте, автором становлюсь я.
-- Она входит в мой лимит постоянных карт: лимит полон — убираю одну свою старую.
ops.seize_permanent = function(a, ctx, nxt)
  local list, labels = permanentChoices(ctx, "foreign")
  if #list == 0 then
    Log.add(name(ctx.card) .. ": присваивать нечего.")
    return nxt()
  end
  Fx.askList(ctx.me, a.prompt or "Какую чужую постоянную карту присвоить?", labels, function(i)
    local e = list[i] or list[1]
    local was = e.info.author
    local mine = Play.permanentsOf(ctx.me, e.guid)
    local limit = Util.int(Data.rules.max_permanents_per_author)
    local function take()
      e.info.author = ctx.me
      e.info.seq = Fx.nextSeq()
      Log.add(string.format("%s присваивает %s: автор теперь он, а не %s (%s).", Log.who(ctx.me), name(e.card), Log.who(was), name(ctx.card)))
      nxt()
    end
    if #mine < limit then return take() end
    local l2 = {}
    for _, m in ipairs(mine) do table.insert(l2, "Убрать «" .. Data.card[m.id].name .. "»") end
    Fx.askList(ctx.me, "Лимит постоянных карт полон. Какую свою старую убрать в сброс?", l2, function(j)
      local m = mine[j] or mine[1]
      S.permanents[m.guid] = nil
      m.obj.clearButtons()
      Piles.discard(m.obj)
      Log.add(string.format("%s убирает в сброс свою постоянную карту «%s» (лимит %d).", Log.who(ctx.me), Data.card[m.id].name, limit))
      take()
    end)
  end)
end

-- Выбор из вариантов; у каждого варианта свой список действий
ops.choose_option = function(a, ctx, nxt)
  local labels = {}
  for _, o in ipairs(a.options or {}) do table.insert(labels, o.label) end
  if #labels == 0 then return nxt() end
  Fx.askList(ctx.me, a.prompt or "Выберите вариант", labels, function(i)
    local o = a.options[i] or a.options[1]
    Fx.run(o["do"] or {}, ctx, function() nxt() end)
  end)
end

-- Выполнить then, только если игрок who — не я (например, сняли карту не с себя)
ops.if_other = function(a, ctx, nxt)
  local who = Fx.who(a.who, ctx)
  if who and who ~= "center" and who ~= ctx.me then
    return Fx.run(a["then"] or {}, ctx, function() nxt() end)
  end
  nxt()
end

-- Заплатить n ОДНИМ ресурсом: первым по списку order, которого хватает;
-- ни одного не хватает — сколько есть из первого ненулевого («Индульгенция»).
-- "*" в order — любой ресурс (берётся тот, которого больше всего).
ops.pay_first = function(a, ctx, nxt)
  local from, to, n = Fx.who(a.from, ctx), Fx.who(a.to or "me", ctx), Fx.val(a.n, ctx)
  if not (from and to) or n <= 0 then return nxt() end
  local order = {}
  for _, rid in ipairs(a.order or {}) do
    if rid == "*" then
      local best, bv = nil, -1
      for _, r in ipairs(Data.resources) do
        local v = Res.get(from, r.id)
        if v > bv then best, bv = r.id, v end
      end
      table.insert(order, best)
    else
      table.insert(order, rid)
    end
  end
  local pick = nil
  for _, rid in ipairs(order) do
    if Res.get(from, rid) >= n then pick = rid break end
  end
  if not pick then
    for _, rid in ipairs(order) do
      if Res.get(from, rid) > 0 then pick = rid break end
    end
  end
  if pick then Res.transfer(from, to, pick, n, name(ctx.card) .. ":") end
  nxt()
end

-- Содержание карты в начале хода автора («Гвардия»): заплатить n ресурса
-- в банк; нечем — карта возвращается автору (классовая — в его зону)
ops.upkeep = function(a, ctx, nxt)
  local rid, n = Fx.rid(a.res, ctx), Fx.val(a.n, ctx)
  if Res.get(ctx.me, rid) >= n then
    Res.change(ctx.me, rid, -n, "содержание " .. name(ctx.card))
    return nxt()
  end
  S.permanents[ctx.obj.getGUID()] = nil
  ctx.obj.clearButtons()
  if ctx.card.category == "class" then
    ctx.obj.setRotation({0, Board.cardRot(ctx.me), 0})
    ctx.obj.setPositionSmooth(Board.seatZonePos(ctx.me, "class", 2), false, true)
  else
    Piles.toHand(ctx.obj, ctx.me)
  end
  Log.add(string.format("%s: нечем платить содержание (%d %s) — %s возвращается к автору.",
    Log.who(ctx.me), n, Data.res[rid].short, name(ctx.card)))
  nxt()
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

---------------------------------------------------------------------------
-- Трон, Кодекс и голосования (этап 5; engine/codex.lua, vote.lua, throne.lua)
---------------------------------------------------------------------------

-- «Законопроект»: свой закон на голосование
ops.propose_law = function(a, ctx, nxt)
  Vote.proposeLaw(ctx.me, ctx.card.name, function() nxt() end)
end

-- «Созыв Совета»: отмена закона голосованием, надбавку делят поддержавшие
ops.propose_cancel = function(a, ctx, nxt)
  Vote.proposeCancel(ctx.me, ctx.card.name, function() nxt() end)
end

-- «Чрезвычайная мера»: закон без голосования (может лечь в «Канцелярию»)
-- «Тайный указ» (secret): рубашкой вверх наверх Кодекса, раскроется в начале
-- следующего хода автора
ops.law_now = function(a, ctx, nxt)
  local prompt = a.secret and "Текст тайного указа (его увидят только при раскрытии):" or "Текст закона (вводится без голосования):"
  UIx.askText(ctx.me, prompt, function(text)
    if not text then
      Log.add(Log.who(ctx.me) .. " не вписал закон — " .. name(ctx.card) .. " сыграна впустую.")
      return nxt()
    end
    local rec = Codex.newRecord(ctx.me, text, a.secret and "secret" or "emergency")
    if a.secret then
      rec.hidden = true
      Codex.push(rec)
      Log.add("", string.format("Текст тайного указа %s: «%s».", Log.who(ctx.me), text))
      return nxt()
    end
    Codex.add(rec, {chancery = true}, function() nxt() end)
  end)
end

-- Выбрать закон Кодекса; filter(rec, i) — какие можно
local function chooseLaw(ctx, prompt, filter, cb)
  local labels, idx = Codex.choices(filter)
  if #labels == 0 then
    Log.add(name(ctx.card) .. ": подходящих законов в Кодексе нет.")
    return cb(nil)
  end
  Fx.askList(ctx.me, prompt, labels, function(k) cb(idx[k]) end)
end

-- «Сожжение указов»: верхний неблагословлённый закон — из игры
ops.codex_burn_top = function(a, ctx, nxt)
  local i = Codex.topUnblessed()
  if not i then
    Log.add(name(ctx.card) .. ": в Кодексе нет неблагословлённых законов.")
    return nxt()
  end
  Codex.remove(i, "сожжён: " .. name(ctx.card))
  nxt()
end

-- «Манифест о свободах» и т.п.: снять выбранный закон (подходит ли — решает стол)
ops.codex_remove_choose = function(a, ctx, nxt)
  chooseLaw(ctx, a.prompt or "Какой закон снять?", nil, function(i)
    if i then Codex.remove(i, "снят: " .. name(ctx.card)) end
    nxt()
  end)
end

-- «Прецедент»: переложить закон на любое место
ops.codex_move = function(a, ctx, nxt)
  if Codex.count() < 2 then
    Log.add(name(ctx.card) .. ": в Кодексе меньше двух законов — переставлять нечего.")
    return nxt()
  end
  chooseLaw(ctx, "Какой закон переложить?", nil, function(i)
    if not i then return nxt() end
    local n = Codex.count()
    local labels = {}
    for pos = 1, n do table.insert(labels, pos == 1 and "Наверх (1-й сверху)" or (pos .. "-й сверху")) end
    Fx.askList(ctx.me, "Куда положить? Сейчас он " .. (n - i + 1) .. "-й сверху.", labels, function(k)
      Codex.move(i, n - (k or 1) + 1)
      nxt()
    end)
  end)
end

-- «Верховный суд»: отменить закон на голосовании или в «Канцелярии»
ops.cancel_pending = function(a, ctx, nxt)
  if S.vote and S.vote.kind == "law" and not S.vote.closed then
    S.vote.cancelled = true
    Log.add(string.format("%s: закон на голосовании отменён (%s).", Log.who(ctx.me), name(ctx.card)))
    Vote.tally()
    return nxt()
  end
  if S.chancery then
    local rec = S.chancery.law
    S.chancery = nil
    local o = rec.guid and getObjectFromGUID(rec.guid)
    if o then o.setLock(false) Changer.toBox(o) end
    Log.add(string.format("%s: закон %s в «Канцелярии» отменён (%s).", Log.who(ctx.me), Codex.title(rec), name(ctx.card)))
    Codex.refreshNotebook()
    return nxt()
  end
  Log.add(name(ctx.card) .. ": нет закона, который ещё не вступил в силу.")
  nxt()
end

-- Карты голосования вне очереди
-- Карты Гражданской войны (engine/war.lua)
ops.war_double_army = function(a, ctx, nxt)
  War.chooseSide(ctx.me, "Чья армия в этой войне весит вдвое?", function(side)
    if S.war then
      S.war.double_army[side] = true
      Log.add(string.format("%s: Склонность армии в казне — %s — весит вдвое.", name(ctx.card), War.sideName(S.war, side)))
    end
    nxt()
  end)
end

ops.war_church_back = function(a, ctx, nxt)
  War.chooseSide(ctx.me, "Чьим вкладчикам церковь вернётся после войны?", function(side)
    if S.war then
      S.war.church_back[side] = true
      Log.add(string.format("%s: церковь в казне — %s — после войны вернётся вкладчикам.", name(ctx.card), War.sideName(S.war, side)))
    end
    nxt()
  end)
end

ops.war_supplies = function(a, ctx, nxt)
  if S.war and not S.war.supplier then
    S.war.supplier = ctx.me
    Log.add(string.format("%s: всё Богатство, вложенное в эту войну, достанется %s.", name(ctx.card), Log.who(ctx.me)))
  elseif S.war then
    Log.add(name(ctx.card) .. ": поставки уже перехватил " .. Log.who(S.war.supplier) .. " — карта ничего не даёт.")
  end
  nxt()
end

ops.war_everyone = function(a, ctx, nxt)
  if S.war then
    Log.add(name(ctx.card) .. ": каждый обязан вложить хотя бы 2 ресурса, иначе −3 Склонности народа.")
    War.everyone(ctx.me)
  end
  nxt()
end

ops.war_defect = function(a, ctx, nxt)
  if S.war then War.defect(ctx.me) end
  nxt()
end

-- «Услуга» (Делатель королей): требование, потери Победителя, выполнение
ops.usluga_demand = function(a, ctx, nxt)
  local info = S.permanents[ctx.obj.getGUID()]
  UIx.askText(ctx.me, "Требование к Победителю: выполнимое им в его ход (не закон, не отмена, не отречение).", function(text)
    if text and info then
      info.demand = text
      Log.add(string.format("%s требует от Победителя %s по «Услуге»: «%s». Пока не выполнено — в начале хода Победителя −1 Влияния и −1 аристократии.",
        Log.who(ctx.me), Log.who(info.holder), text))
    end
    nxt()
  end)
end

ops.usluga_toll = function(a, ctx, nxt)
  local info = S.permanents[ctx.obj.getGUID()]
  if not (info and info.demand) then
    Log.add("«Услуга»: требование ещё не озвучено — потерь нет.")
    return nxt()
  end
  Fx.run({{op = "change", who = "holder", res = Data.rules.universal_resource, n = -1},
          {op = "change", who = "holder", res = "aristocracy", n = -1}}, ctx, nxt)
end

ops.usluga_done = function(a, ctx, nxt)
  S.permanents[ctx.obj.getGUID()] = nil
  Fx.returnClassCard({obj = ctx.obj, info = {author = ctx.me}, card = ctx.card})
  Log.add(string.format("«Услуга» выполнена: карта возвращается к %s.", Log.who(ctx.me)))
  nxt()
end

ops.vote_exclude = function(a, ctx, nxt)
  local v = S.vote
  local list = {}
  for _, c in ipairs(v and v.voters or {}) do
    if not v.excluded[c] then table.insert(list, c) end
  end
  if #list == 0 then return nxt() end
  Fx.askList(ctx.me, "Кто не участвует в голосовании?", playerLabels(list), function(i)
    local c = list[i] or list[1]
    if S.vote == v then
      v.excluded[c] = true
      Log.add(string.format("%s не участвует в голосовании (%s). Большинство считается без него.", Log.who(c), name(ctx.card)))
      Vote.checkComplete()
    end
    nxt()
  end)
end

ops.vote_double = function(a, ctx, nxt)
  local v = S.vote
  if v then
    v.weight[ctx.me] = 2
    Log.add(string.format("%s: в этом голосовании его голос считается за два (%s).", Log.who(ctx.me), name(ctx.card)))
  end
  nxt()
end

ops.vote_pulpit = function(a, ctx, nxt)
  local v = S.vote
  Fx.askList(ctx.me, "Угоден ли закон Богу? Кто проголосует иначе, −2 Склонности церкви.", {"«За»", "«Против»"}, function(i)
    if S.vote == v and v then
      v.pulpit = {side = (i == 1), by = ctx.me}
      Log.add(string.format("%s с амвона объявляет: %s.", Log.who(ctx.me), i == 1 and "«за»" or "«против»"))
    end
    nxt()
  end)
end

ops.vote_referendum = function(a, ctx, nxt)
  if S.vote then
    S.vote.referendum = true
    Log.add(name(ctx.card) .. ": побеждает сторона, чьи сторонники в сумме имеют больше Склонности народа.")
  end
  nxt()
end

-- «Конфискация»: сфера другого игрока — в собственность трона
ops.confiscate = function(a, ctx, nxt)
  chooseSphere(ctx, "Какую сферу забрать в собственность трона", function(owner, sphere)
    if not sphere then return nxt() end
    for _, e in ipairs(attachedTo(sphere.getGUID())) do Fx.removePermanent(e, ctx.me, " — сфера ушла трону") end
    Throne.confiscate(sphere)
    Log.add(string.format("%s забирает сферу «%s» у %s в собственность трона (%s). Трон падёт — сфера уйдёт в сброс.",
      Log.who(ctx.me), sphereName(sphere), Log.who(owner), name(ctx.card)))
    nxt()
  end)
end

-- «Плебисцит»: в начале хода автора — к игроку, у кого народа больше, чем у Победителя
ops.plebiscite = function(a, ctx, nxt)
  local w = S.winner
  if not w then return nxt() end
  local best, who, tie = Res.get(w, "people"), nil, false
  for _, c in ipairs(S.order) do
    if c ~= w then
      local v = Res.get(c, "people")
      if v > best then best, who, tie = v, c, false
      elseif who and v == best then tie = true end
    end
  end
  local info = S.permanents[ctx.obj.getGUID()]
  if who and not tie and info and who ~= info.author then
    Log.add(string.format("%s переходит к %s: у него Склонность народа выше, чем у Победителя.", name(ctx.card), Log.who(who)))
    info.author = who
  end
  nxt()
end

-- «Долг»: дать игроку в долг (не меньше min_loan Богатства); он вправе отказаться
ops.loan = function(a, ctx, nxt)
  local debtor = ctx.holder
  local D = Data.rules.debt or {}
  local minLoan = Util.int(D.min_loan or 3)
  local have = Res.get(ctx.me, "wealth")
  local info = S.permanents[ctx.obj.getGUID()]
  local function giveBack(msg)
    S.permanents[ctx.obj.getGUID()] = nil
    Fx.returnClassCard({obj = ctx.obj, info = {author = ctx.me}, card = ctx.card})
    if msg then Log.add(msg) end
    nxt()
  end
  for _, e in ipairs(Fx.permanents()) do
    if e.guid ~= ctx.obj.getGUID() and e.card and e.card.debt and e.info.holder == debtor and e.info.loan then
      return giveBack("На " .. Log.who(debtor) .. " уже лежит «Долг» — второй нельзя.")
    end
  end
  if have < minLoan then return giveBack(string.format("%s: в долг дают не меньше %d Богатства.", Log.who(ctx.me), minLoan)) end
  Fx.askNumber(ctx.me, "Сколько Богатства дать в долг " .. Log.who(debtor) .. "?", minLoan, have, 1, function(n)
    UIx.ask(debtor, string.format("%s предлагает вам в долг %d Богатства. Пока долг лежит, ваш голос на голосованиях подаёт он. Погашение — сумма +%d.",
      Log.who(ctx.me), n, Util.int(D.repay_extra or 2)), {"Взять в долг", "Отказаться"}, function(i)
      if i ~= 1 then return giveBack(Log.who(debtor) .. " отказывается от займа.") end
      Res.transfer(ctx.me, debtor, "wealth", n, "заём:")
      if info then info.loan = n end
      Log.add(string.format("%s берёт в долг %d Богатства у %s.", Log.who(debtor), n, Log.who(ctx.me)))
      nxt()
    end)
  end)
end

-- Погасить «Долг»: сумма + repay_extra Богатства Патрицию, карта — к нему
ops.repay = function(a, ctx, nxt)
  local info = S.permanents[ctx.obj.getGUID()]
  if not (info and info.loan) then return nxt() end
  local D = Data.rules.debt or {}
  local sum = Util.int(info.loan) + Util.int(D.repay_extra or 2)
  local debtor = ctx.actor or ctx.holder
  if Res.get(debtor, "wealth") < sum then
    Seats.tell(Player[debtor], string.format("Погашение — %d Богатства, у вас меньше.", sum))
    return nxt()
  end
  Res.transfer(debtor, info.author, "wealth", sum, "погашение долга:")
  S.permanents[ctx.obj.getGUID()] = nil
  Fx.returnClassCard({obj = ctx.obj, info = info, card = ctx.card})
  Log.add(string.format("%s гасит долг: «Долг» возвращается к %s.", Log.who(debtor), Log.who(info.author)))
  nxt()
end

-- «Благословение»: переложить на другой закон
ops.rebless = function(a, ctx, nxt)
  local info = S.permanents[ctx.obj.getGUID()]
  if not info then return nxt() end
  chooseLaw(ctx, "На какой закон переложить " .. name(ctx.card) .. "?", nil, function(i)
    if i then
      info.on_law = Codex.list()[i].uid
      Log.add(string.format("%s перекладывает %s на закон %s.", Log.who(ctx.me), name(ctx.card), Codex.title(Codex.list()[i])))
      Codex.layout()
    end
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
    -- боты знают, какое действие сейчас спрашивает и кто его автор (engine/bots.lua)
    local prev = Bots and Bots.op
    if Bots then Bots.op = {a = a, ctx = ctx} end
    h(a, ctx, step)
    if Bots then Bots.op = prev end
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

-- Номер розыгрыша постоянной карты: новые срабатывают первыми (ТЗ 2.4)
function Fx.nextSeq()
  S.perm_seq = Util.int(S.perm_seq) + 1
  return S.perm_seq
end

-- Постоянная карта легла на стол: запомнить автора, кнопки, сфера под ней
function Fx.register(color, obj, c, done)
  S.permanents = S.permanents or {}
  local g = obj.getGUID()
  local info = {author = color, id = c.id, class = c.category == "class" or nil, holder = Fx.holderAt(obj.getPosition()),
                seq = Fx.nextSeq()}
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
  -- карта ложится на закон Кодекса («Благословение», «Привилегия»)
  if c.attach == "law" then
    local labels, idx = Codex.choices()
    if #labels == 0 then
      S.permanents[g] = nil
      if info.class then Fx.returnClassCard({obj = obj, info = info}) else Piles.toHand(obj, color) end
      Log.add(name(c) .. ": в Кодексе нет законов — карта вернулась.")
      return done()
    end
    return Fx.askList(color, "На какой закон положить " .. name(c) .. "?", labels, function(k)
      local i = idx[k] or idx[1]
      info.on_law = Codex.list()[i].uid
      Log.add(string.format("%s кладёт %s на закон %s.", Log.who(color), name(c), Codex.title(Codex.list()[i])))
      Codex.layout()
      done()
    end)
  end
  -- что делает карта, когда легла («Долг»: заём)
  if c.on_place and #c.on_place > 0 then
    return Fx.run(c.on_place, {me = color, holder = info.holder, target = info.holder, card = c, obj = obj, vars = {}}, done)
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

-- Начало хода color: постоянные карты перед ним и в центре (ТЗ 2.4), слева
-- направо — новые первыми. Затем — карты, которые color разыграл и которые
-- что-то делают в начале хода автора, где бы ни лежали (on_author_turn_start:
-- содержание «Гвардии», доход «Долга»).
function Fx.turnStart(color, done)
  local list, manual = {}, {}
  for _, e in ipairs(Fx.permanents()) do
    local pos = e.obj.getPosition()
    local here = Tokens.inField(color, pos)
    local center = Piles.inCenter("center", pos)
    if (here or center) and e.card then
      if e.card.automation == "auto" and e.card.on_turn_start and #e.card.on_turn_start > 0 then
        if here or e.card.place == "center" then table.insert(list, {e = e, ops = e.card.on_turn_start, holder = color}) end
      elseif e.card.automation ~= "auto" and not e.card.on_author_turn_start then
        table.insert(manual, name(e.card))
      end
    end
  end
  for _, e in ipairs(Fx.permanents()) do
    local a = e.card and e.card.on_author_turn_start
    if e.info.author == color and a and #a > 0 then
      table.insert(list, {e = e, ops = a, holder = Fx.holderAt(e.obj.getPosition()) or color, author = true})
    end
  end
  if #manual > 0 then
    Log.add("Постоянные карты с ручным эффектом: " .. table.concat(manual, ", ") .. " — примените их сами.")
  end
  local i = 0
  local function nextCard()
    i = i + 1
    local it = list[i]
    if not it then return done and done() end
    local e = it.e
    if not S.permanents[e.guid] then return nextCard() end   -- карту уже сняли по ходу
    Log.add(string.format("Срабатывает %s (автор — %s).", name(e.card), Log.who(e.info.author)))
    Fx.run(it.ops, {me = e.info.author, holder = it.holder, target = it.holder, card = e.card, obj = e.obj, vars = {}}, nextCard)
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
