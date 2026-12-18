-- Трон, переворот и смерть персонажа (ТЗ 2.6, 2.6.5, 2.7, 4.1).
--   * Претензия: 30+ ресурса своего класса, кнопка «Претензия на трон» в свой
--     ход. Садятся в начале следующего своего хода, если условие ещё
--     выполнено; до посадки претензию можно отозвать.
--   * Трон занят или уже висит чужая претензия — это Гражданская война
--     (этап 6; пока её итог вносит хозяин стола кнопкой «Трон вручную»).
--   * Севший отдаёт жетоны Покровителей, открывает Богатство, бесплатно
--     вводит закон; другие могут присягнуть этому закону (Клятва).
--   * Любая Склонность или Богатство Победителя на нуле — переворот: трон
--     пуст, законы остаются, Победитель меняет класс (смерть персонажа).
--   * «Прецедентное право»: при первом событии группа карт замешивается в колоду.
Throne = {}

Throne.TAG = "vv_throne_text"

local function U() return Data.rules.universal_resource end

local function classResource(color)
  local p = S.players[color]
  return p and p.class and Data.class[p.class].resource
end

-- Хватает ли ресурса своего класса на трон
function Throne.eligible(color)
  local rid = classResource(color)
  return rid ~= nil and Res.get(color, rid) >= Util.int(Data.rules.throne_threshold)
end

-- Класс по ресурсу (переворот: сословие, чья Склонность упала; Богатство — Патриций)
function Throne.classFor(rid)
  for _, cl in ipairs(Data.classes) do
    if cl.resource == rid then return cl.id end
  end
  return nil
end

---------------------------------------------------------------------------
-- «Прецедентное право» (ТЗ 4.1)
---------------------------------------------------------------------------

function Throne.precedent(groupId)
  S.unlocked = S.unlocked or {}
  if S.unlocked[groupId] then return end
  S.unlocked[groupId] = true
  local g
  for _, x in ipairs(Data.rules.precedent or {}) do if x.id == groupId then g = x end end
  local ids = Cards.groupIds(groupId)
  if #ids == 0 then return end
  local main = Piles.pile("deck")
  local pos = Board.centerZonePos("deck", 3)
  local rot = Board.centerCardRot()
  Cards.spawn(Cards.deckData(ids, pos, rot, true, "Прецедент"), function(new)
    Wait.time(function()
      local d = Piles.pile("deck")
      if main and d and main ~= new then group({main, new}) end
      Wait.time(function()
        local deck = Piles.pile("deck")
        if deck and deck.type == "Deck" then deck.shuffle() end
      end, 1)
    end, 0.5)
  end)
  Log.add(string.format("«Прецедентное право»: случилось впервые — %s. В колоду замешаны карты группы «%s» (%d).",
    g and g.when or groupId, g and g.name or groupId, #ids))
end

---------------------------------------------------------------------------
-- Надпись на троне
---------------------------------------------------------------------------

function Throne.refreshMarker()
  local text = S.winner and ("Победитель:\n" .. Seats.name(S.winner)) or "Трон пуст"
  if S.claim then text = text .. "\nПретензия: " .. Seats.name(S.claim.color) end
  local o = S.throne_text and getObjectFromGUID(S.throne_text)
  if o and o.TextTool then return o.TextTool.setValue(text) end
  local z = Board.centerZone("throne")
  spawnObject({
    type = "3DText",
    position = Board.centerToWorld(z.x, z.z, 0.1),
    rotation = {90, 0, 0},
    callback_function = function(t)
      t.TextTool.setValue(text)
      t.TextTool.setFontSize(26)
      t.setLock(true)
      t.addTag(Throne.TAG)
      S.throne_text = t.getGUID()
    end,
  })
end

local function refreshAll()
  Tokens.refreshHidden()
  UIx.refreshAll()
  Board.refreshAll()
  Throne.refreshMarker()
end

---------------------------------------------------------------------------
-- Заговоры, которые отвечают на событие («Яд в кубке» — на претензию)
---------------------------------------------------------------------------

-- Игроки с выложенным заговором trigger, по часовой от first, кроме skip
function Throne.plotters(trigger, first, skip)
  local out = {}
  local start = 1
  for i, c in ipairs(S.order) do if c == first then start = i end end
  for k = 0, #S.order - 1 do
    local c = S.order[(start - 1 + k) % #S.order + 1]
    local g = S.plots and S.plots[c]
    local o = g and getObjectFromGUID(g)
    local pc = o and Data.card[o.getGMNotes()]
    if c ~= skip and pc and pc.plot_trigger == trigger then table.insert(out, {color = c, obj = o, card = pc}) end
  end
  return out
end

local function reveal(p)
  p.obj.setRotation({0, Board.cardRot(p.color), 0})
end

---------------------------------------------------------------------------
-- Претензия
---------------------------------------------------------------------------

function Throne.claimBtn(player)
  local color = player.color
  if not (S.started and not S.ended) then return Seats.tell(player, "Партия ещё не идёт.") end
  if S.current ~= color then return Seats.tell(player, "Претензию объявляют в свой ход.") end
  if Play.busy(color) or UIx.hasDialog(color) then return Seats.tell(player, "Сначала закончите текущее действие.") end
  if War.active() then return Seats.tell(player, "Идёт Гражданская война — дождитесь её итога.") end
  if Vote.active() then return Seats.tell(player, "Идёт голосование — дождитесь итога.") end
  if S.winner == color then return Seats.tell(player, "Вы уже на троне.") end
  if S.claim and S.claim.color == color then return Seats.tell(player, "Ваша претензия уже объявлена: сядете в начале следующего своего хода.") end
  local rid = classResource(color)
  if not Throne.eligible(color) then
    return Seats.tell(player, string.format("Для претензии нужно %d+ %s (у вас %d).",
      Util.int(Data.rules.throne_threshold), Data.res[rid].short, Res.get(color, rid)))
  end
  if S.winner then
    if War.sworn(color) then
      return Seats.tell(player, "Вы присягнули Победителю (Клятва): пока его закон наверху Кодекса, войну ему не объявить.")
    end
    Log.add(string.format("%s объявляет претензию на занятый трон — это Гражданская война против %s.", Log.who(color), Log.who(S.winner)))
    return War.declare(color, S.winner, "throne")
  end
  if S.claim then
    Log.add(string.format("%s объявляет вторую претензию на пустой трон — Гражданская война между претендентами: %s и %s.",
      Log.who(color), Log.who(S.claim.color), Log.who(color)))
    return War.declare(color, S.claim.color, "claimants")
  end
  S.claim = {color = color, round = Util.int(S.round), turn = Util.int(S.turn)}
  Log.add(string.format("%s объявляет претензию на трон (%s %d). Сядет в начале своего следующего хода, если условие ещё будет выполнено.",
    Log.who(color), Data.res[rid].short, Res.get(color, rid)))
  Throne.refreshMarker()
  -- «Яд в кубке»: заговор, раскрываемый на претензию (порядок — по часовой)
  local list = Throne.plotters("claim", color, color)
  local k = 0
  local function nextPlot()
    k = k + 1
    local p = list[k]
    if not p or not S.claim then return end
    UIx.ask(p.color, Log.who(color) .. " объявил претензию на трон. Раскрыть «" .. p.card.name .. "»?",
      {"Раскрыть", "Нет"}, function(i)
        if i ~= 1 then return nextPlot() end
        reveal(p)
        S.claim = nil
        Log.add(string.format("%s раскрывает заговор «%s»: претензия %s отменена.", Log.who(p.color), p.card.name, Log.who(color)))
        local loss = Util.int(p.card.claim_penalty or 5)
        Res.change(color, rid, -loss, "«" .. p.card.name .. "»")
        Log.add("Заговор вернётся Аристократу в зону классовых карт: перетащите его туда.")
        Throne.refreshMarker()
      end)
  end
  nextPlot()
end

---------------------------------------------------------------------------
-- Начало хода: посадка претендента, доход сфер трона
---------------------------------------------------------------------------

function Throne.turnStart(color, done)
  -- сферы в собственности трона приносят доход Победителю («Конфискация»)
  if S.winner == color then
    for _, o in ipairs(Throne.spheres()) do
      local c = Data.card[o.getGMNotes()]
      local r = c and Data.resourceByName(c.resource)
      if r then Res.change(color, r.id, Util.int(c.income or Data.rules.sphere_income), "сфера трона «" .. c.name .. "»") end
    end
  end
  if not (S.claim and S.claim.color == color) then return done() end
  if not Throne.eligible(color) then
    S.claim = nil
    Log.add(string.format("Претензия %s сгорает: условие трона больше не выполнено.", Log.who(color)))
    Throne.refreshMarker()
    return done()
  end
  UIx.ask(color, "Ваша претензия в силе. Сесть на трон?", {"Сесть на трон", "Отозвать претензию"}, function(i)
    if i == 2 then
      S.claim = nil
      Log.add(Log.who(color) .. " отзывает свою претензию на трон.")
      Throne.refreshMarker()
      return done()
    end
    Throne.seat(color, done)
  end)
end

---------------------------------------------------------------------------
-- Посадка
---------------------------------------------------------------------------

function Throne.seat(color, done)
  S.claim = nil
  S.winner = color
  S.reign = Util.int(S.reign) + 1   -- для Меча Бренна: законы этого правления
  Log.add(string.format("%s садится на трон и становится Победителем. Его Богатство теперь открыто (%d).",
    Log.who(color), Res.get(color, "wealth")))
  broadcastToAll(Seats.name(color) .. " — Победитель!", {0.83, 0.69, 0.22})
  Patrons.updateAll()          -- Победитель жетонов не держит
  -- «Спонсорство», ждавшее у трона, переходит к новому Победителю
  for _, e in ipairs(Fx.permanents()) do
    if e.card and e.card.follows_throne and e.info.holder == "throne" then
      local p = Board.seatToWorld(color, 2, 10.1, 1)
      e.obj.setPosition(p)
      e.info.holder = color
      Log.add(string.format("«%s» переходит к новому Победителю.", e.card.name))
    end
  end
  refreshAll()
  Throne.precedent("winner")
  local function after()
    Throne.checkZero(color, true)
    if done then done() end
  end
  UIx.askText(color, "Вы на троне! Впишите бесплатный закон (вводится без голосования). «Отмена» — без закона.", function(text)
    if not text then
      Log.add(Log.who(color) .. " не вводит бесплатный закон.")
      return after()
    end
    local rec = Codex.newRecord(color, text, "free")
    Codex.add(rec, {chancery = true}, function(r, where)
      if where == "codex" then Throne.offerOath(r) end
      after()
    end)
  end)
end

-- «Клятва» (ТЗ 2.6.5): первому закону Победителя можно присягнуть за 1 Влияния
function Throne.offerOath(rec)
  if not S.winner or rec.author ~= S.winner then return end
  local cost = Util.int((Data.rules.law or {}).oath_cost or 1)
  S.oath = {uid = rec.uid, winner = S.winner, sworn = {}}
  for _, c in ipairs(S.order) do
    if c ~= S.winner and Res.get(c, U()) >= cost then
      UIx.ask(c, string.format("Новый Победитель ввёл закон %s. Присягнуть ему за %d %s? Пока этот закон наверху Кодекса, вы не идёте против Победителя (ни войной, ни вкладом в казну врага), а трону он даёт в войне +1.",
        Codex.title(rec), cost, Data.res[U()].short), {"Присягнуть", "Нет"}, function(i)
        if i ~= 1 or not S.oath or S.oath.uid ~= rec.uid then return end
        if Res.get(c, U()) < cost then return end
        Res.change(c, U(), -cost, "Клятва")
        table.insert(S.oath.sworn, c)
        Log.add(string.format("%s присягает закону %s.", Log.who(c), Codex.title(rec)))
        Codex.refreshNotebook()
      end)
    end
  end
end

-- Щит (ТЗ 2.6.5): кто поддержал свежий верхний закон Победителя — для войны (этап 6)
function Throne.shield()
  local top = Codex.top()
  if not (top and S.winner and top.author == S.winner and top.winner_law) then return {} end
  local set, out = {}, {}
  for _, c in ipairs(top.supporters or {}) do set[c] = true end
  if S.oath and S.oath.uid == top.uid then
    for _, c in ipairs(S.oath.sworn or {}) do set[c] = true end
  end
  for _, c in ipairs(S.order) do
    if set[c] and c ~= S.winner then table.insert(out, c) end
  end
  return out
end

---------------------------------------------------------------------------
-- Переворот (ТЗ 2.7)
---------------------------------------------------------------------------

-- Ресурс Победителя на нуле (кроме Влияния) или nil
local function zeroOf(color)
  for _, r in ipairs(Data.resources) do
    if r.id ~= U() and Res.get(color, r.id) == 0 then return r.id end
  end
  return nil
end

-- Вызывается при каждом изменении ресурса. now — проверить сразу (посадка)
function Throne.checkZero(color, now)
  if not S.winner or color ~= S.winner or S.coup_pending then return end
  if War.active() then return end   -- взносы в войну: проверка после итога (War.finish)
  if not zeroOf(color) then return end
  if now then return Throne.coup() end
  S.coup_pending = true
  -- переворот — после того как текущее действие доиграет
  Wait.time(function()
    S.coup_pending = nil
    if S.winner == color and zeroOf(color) then Throne.coup() end
  end, 0.3)
end

-- Сферы в собственности трона («Конфискация»)
function Throne.spheres()
  local out = {}
  for _, o in ipairs(getObjectsWithTag("vv_sphere")) do
    if (S.throne_spheres or {})[o.getGUID()] and not o.held_by_color then table.insert(out, o) end
  end
  return out
end

function Throne.confiscate(sphere)
  S.throne_spheres = S.throne_spheres or {}
  S.throne_spheres[sphere.getGUID()] = true
  local z = Board.centerZone("throne")
  local n = #Throne.spheres()
  sphere.setRotation({0, Board.centerCardRot(), 0})
  sphere.setPosition(Board.centerToWorld(z.x + 0.3 * n, z.z - 0.6, 0.5 + 0.1 * n))
end

-- opts.no_death — трон потерян без смены класса (проиграл войну претенденту)
function Throne.coup(rid, why, opts)
  local w = S.winner
  if not w then return end
  opts = opts or {}
  if not opts.no_death then rid = rid or zeroOf(w) end
  local newClass = rid and Throne.classFor(rid)
  S.winner = nil
  S.coup_pending = nil
  Log.add(string.format("ПЕРЕВОРОТ: %s теряет трон%s. Законы остаются в Кодексе.", Log.who(w),
    why or (rid and (" — " .. Data.res[rid].short .. " на нуле") or "")))
  broadcastToAll("Переворот! " .. Seats.name(w) .. " больше не Победитель.", {1, 0.5, 0.4})
  Codex.dropSecrets()
  if S.oath then S.oath = nil end
  -- карты поддержки трона перед ним: сгорают, «Спонсорство» ждёт нового Победителя
  for _, e in ipairs(Fx.permanents()) do
    if e.card and e.card.on_throne_fall and e.card.automation == "auto" then
      Fx.run(e.card.on_throne_fall, {me = e.info.author, holder = e.info.holder, card = e.card, obj = e.obj, vars = {}})
    end
    if e.card and e.card.returns_on_fall and e.info.holder == w then
      S.permanents[e.guid] = nil
      Fx.returnClassCard(e)
      Log.add(string.format("«%s» возвращается к %s — Победитель пал.", e.card.name, Log.who(e.info.author)))
    elseif e.card and e.info.holder == w and e.card.mechanic == "Поддержка трона" then
      if e.card.follows_throne then
        local z = Board.centerZone("throne")
        e.obj.setPosition(Board.centerToWorld(z.x, z.z + 1.2, 0.6))
        e.info.holder = "throne"
        Log.add(string.format("«%s» ждёт у трона нового Победителя.", e.card.name))
      else
        Fx.removePermanent(e, w, " — трон пал")
      end
    end
  end
  for _, o in ipairs(Throne.spheres()) do
    S.throne_spheres[o.getGUID()] = nil
    Piles.discard(o)
    Log.add("Сфера трона «" .. (Data.card[o.getGMNotes()] or {name = "?"}).name .. "» уходит в сброс.")
  end
  Patrons.updateAll()
  refreshAll()
  if newClass then
    Throne.death(w, newClass, "переворот")
  end
end

---------------------------------------------------------------------------
-- Смерть персонажа (ТЗ 2.7): любая смена класса
---------------------------------------------------------------------------

local function sphereResource(o)
  local c = Data.card[o.getGMNotes()]
  local r = c and Data.resourceByName(c.resource)
  return r and r.id
end

-- Найти сферу ресурса rid: колода → сброс → коробка. Возвращает
-- (откуда, объект-стопка, guid внутри стопки или nil для одиночной карты)
local function findSphere(rid)
  for _, zone in ipairs({"deck", "discard", "box"}) do
    for _, pile in ipairs(Piles.objects(zone)) do
      if pile.type == "Deck" then
        for _, it in ipairs(pile.getObjects() or {}) do
          local c = Data.card[it.gm_notes or ""]
          local r = c and c.category == "sphere" and Data.resourceByName(c.resource)
          if r and r.id == rid then return zone, pile, it.guid end
        end
      else
        local c = Data.card[pile.getGMNotes()]
        local r = c and c.category == "sphere" and Data.resourceByName(c.resource)
        if r and r.id == rid then return zone, pile, nil end
      end
    end
  end
  return nil
end

local ZONE_NAME = {deck = "в колоде", discard = "в сбросе", box = "в коробке"}

-- Сферы павшего: остаётся одна сфера ресурса нового класса
local function settleSpheres(color, rid)
  local mine = Play.spheresOf(color)
  local keep = nil
  for _, o in ipairs(mine) do
    if sphereResource(o) == rid then keep = o break end
  end
  local found = nil
  if not keep then
    local zone, pile, guid = findSphere(rid)
    if zone then
      found = true
      local spot = Play.sphereSpot(color, 0)
      local function put(card)
        card.setLock(false)
        card.setRotation({0, Board.cardRot(color), 0})
        card.setPosition(spot)
        Log.add(string.format("%s находит сферу «%s» %s.", Log.who(color), (Data.card[card.getGMNotes()] or {name = "?"}).name, ZONE_NAME[zone]))
      end
      if guid then
        pile.takeObject({guid = guid, position = spot, smooth = false, callback_function = put})
      else
        put(pile)
      end
      if zone == "deck" then
        Wait.time(function() local d = Piles.pile("deck") if d and d.type == "Deck" then d.shuffle() end end, 1)
      end
    end
  end
  if not keep and not found and #mine > 0 then
    keep = mine[1]
    Log.add(string.format("Сферы своего нового сословия %s не нашёл нигде — оставляет одну любую: «%s». Обмен с владельцами — по договорённости, вручную.",
      Log.who(color), (Data.card[keep.getGMNotes()] or {name = "?"}).name))
  end
  for _, o in ipairs(mine) do
    if o ~= keep then
      for _, e in ipairs(Fx.permanents()) do
        if e.info.on == o.getGUID() then Fx.removePermanent(e, color, " — сфера ушла в сброс") end
      end
      Piles.discard(o)
    end
  end
  if keep then Log.add(string.format("%s сохраняет сферу «%s».", Log.who(color), (Data.card[keep.getGMNotes()] or {name = "?"}).name)) end
end

-- Убрать все классовые карты игрока: в зоне, на столе, заговоры
local function burnClassCards(color)
  for g, info in pairs(S.permanents or {}) do
    if info.class and info.author == color then
      S.permanents[g] = nil
      local o = getObjectFromGUID(g)
      if o then o.destruct() end
    end
  end
  if S.plots and S.plots[color] then
    local o = getObjectFromGUID(S.plots[color])
    if o then o.destruct() end
    S.plots[color] = nil
  end
  if S.plot_wait then S.plot_wait[color] = nil end
  for _, o in ipairs(getObjectsWithTag("vv_class")) do
    if Board.inSeatZone(color, "class", o.getPosition()) then o.destruct() end
  end
  for _, o in ipairs(getObjectsWithTag("vv_portrait")) do
    if Board.inSeatZone(color, "portrait", o.getPosition()) then o.destruct() end
  end
end

function Throne.death(color, classId, why)
  local p = S.players[color]
  if not p then return end
  local oldName = Data.class[p.class] and Data.class[p.class].name or "?"
  local newCl = Data.class[classId]
  Log.add(string.format("Смерть персонажа (%s): %s — был %s, становится %s.", why or "смена класса",
    Seats.name(color), oldName, newCl.name))

  -- постоянные карты перед ним: чужие классовые — к хозяевам, остальное — в сброс
  for _, e in ipairs(Fx.permanents()) do
    if e.info.holder == color then
      if e.info.class and e.info.author ~= color then
        S.permanents[e.guid] = nil
        e.obj.clearButtons()
        Fx.returnClassCard(e)
        Log.add(string.format("«%s» возвращается к %s.", e.card.name, Log.who(e.info.author)))
      elseif not e.info.class then
        Fx.removePermanent(e, color, " — смерть персонажа")
      end
    end
  end
  if p.class == "patrician" or (Data.class[p.class] and Data.class[p.class].resource == "wealth") then
    for _, e in ipairs(Fx.permanents()) do
      if e.info.author == color and e.card and e.card.debt and e.info.loan then
        Log.add(string.format("Долг %s прощён.", Log.who(e.info.holder)))
      end
    end
  end
  burnClassCards(color)

  -- рука — в сброс, новая рука
  for _, o in ipairs(Fx.hand(color)) do Piles.discard(o) end
  -- ресурсы — к стартовым (жетоны Покровителей — один раз после всего)
  p.class = classId
  local frozen = S.patrons_frozen
  S.patrons_frozen = true
  local R = Data.rules
  for _, r in ipairs(Data.resources) do
    local target = Util.int(R.start_each) + (r.id == newCl.resource and Util.int(R.start_class_bonus) or 0)
    local cur = Res.get(color, r.id)
    if cur ~= target then Res.change(color, r.id, target - cur, "смерть персонажа") end
  end
  S.patrons_frozen = frozen
  Setup.spawnClassSet(color, classId)
  settleSpheres(color, newCl.resource)
  local deck = Piles.pile("deck")
  if deck and deck.type == "Deck" then
    deck.deal(Util.int(R.start_hand), color)
  else
    for _ = 1, Util.int(R.start_hand) do Piles.draw(color) end
  end
  Log.add(string.format("%s получает новую руку (%d карт) и классовые карты: %s.", Log.who(color), Util.int(R.start_hand), newCl.name))
  if S.claim and S.claim.color == color then S.claim = nil end
  Patrons.updateAll()
  refreshAll()
end

---------------------------------------------------------------------------
-- Ручная правка трона (хозяин стола): итог войны до этапа 6, исправления
---------------------------------------------------------------------------

function Throne.hostMenu(player)
  if not player.host then return Seats.tell(player, "Править трон вручную может только хозяин стола.") end
  if not (S.started and not S.ended) then return Seats.tell(player, "Партия ещё не идёт.") end
  local color = player.color
  local opts = {"Посадить игрока на трон", "Снять Победителя (переворот)", "Сменить класс игроку (смерть персонажа)", "Прервать Гражданскую войну", "Закрыть"}
  UIx.ask(color, "Трон вручную — для исправлений.", opts, function(i)
    local labels = {}
    for _, c in ipairs(S.order) do table.insert(labels, Log.who(c)) end
    if i == 1 then
      return Fx.askList(color, "Кого посадить на трон?", labels, function(k)
        local c = S.order[k]
        if not c then return end
        if S.winner then Throne.coup(nil, " — снят вручную хозяином стола (итог войны)") end
        Log.add("Хозяин стола сажает на трон " .. Log.who(c) .. ".")
        Throne.seat(c)
      end)
    elseif i == 2 then
      if not S.winner then return Seats.tell(player, "Трон и так пуст.") end
      local rl, rids = {}, {}
      for _, r in ipairs(Data.resources) do
        if r.id ~= U() then table.insert(rl, "Новый класс по ресурсу: " .. r.short) table.insert(rids, r.id) end
      end
      return Fx.askList(color, "Переворот: на какое сословие сменится класс Победителя?", rl, function(k)
        if rids[k] then Throne.coup(rids[k], " — вручную, хозяином стола") end
      end)
    elseif i == 4 then
      if not War.active() then return Seats.tell(player, "Войны сейчас нет.") end
      return War.cancel(" хозяином стола")
    elseif i == 3 then
      return Fx.askList(color, "Кому сменить класс?", labels, function(k)
        local c = S.order[k]
        if not c then return end
        local cl, ids = {}, {}
        for _, x in ipairs(Data.classes) do table.insert(cl, x.name) table.insert(ids, x.id) end
        Fx.askList(color, "Новый класс для " .. Log.who(c), cl, function(m)
          if ids[m] then
            if S.winner == c then Throne.coup(Data.class[ids[m]].resource, " — вручную, хозяином стола")
            else Throne.death(c, ids[m], "вручную, хозяином стола") end
          end
        end)
      end)
    end
  end)
end
