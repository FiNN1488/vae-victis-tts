-- Подготовка партии (ТЗ 2.2): выбор класса, стартовые ресурсы,
-- стартовые сферы, классовые карты, портреты, тасовка и раздача.
Setup = {}

-- Игрок выбирает класс своего цвета (только до начала партии)
function Setup.chooseClass(player, color, classId)
  if S.started then
    Seats.tell(player, "Партия уже началась — класс сменить нельзя.")
    return
  end
  if player.color ~= color then
    Seats.tell(player, "Класс можно выбрать только за свой цвет.")
    return
  end
  local cl = Data.class[classId]
  if not cl then return end
  local p = State.player(color)
  if p.class == classId then return end
  p.class = classId

  -- В правилах классы за столом разные; повтор возможен после переворотов
  for other, op in pairs(S.players) do
    if other ~= color and op.class == classId then
      Seats.tell(player, "Внимание: класс «" .. cl.name .. "» уже выбрал " .. Seats.name(other) .. ".")
    end
  end
  Log.add(Seats.name(color) .. " выбирает класс «" .. cl.name .. "».")
  UIx.refreshPlayer(color)
  UIx.refreshSummary()
  Board.refreshSeat(color)
end

-- Цвета, выбравшие класс, по порядку мест
function Setup.participants()
  local out = {}
  for _, s in ipairs(Data.seats) do
    local p = S.players[s.color]
    if p and p.class then table.insert(out, s.color) end
  end
  return out
end

function Setup.start(player)
  if player and not player.host then
    Seats.tell(player, "Начать партию может только хозяин стола.")
    return
  end
  if S.started then
    Seats.tell(player, "Партия уже идёт.")
    return
  end
  local order = Setup.participants()
  if #order == 0 then
    Seats.tell(player, "Никто ещё не выбрал класс.")
    return
  end
  local R = Data.rules
  if #order > Util.int(R.max_players) then
    Seats.tell(player, "Игроков больше " .. R.max_players .. " — так нельзя.")
    return
  end
  if #order < Util.int(R.min_players) then
    broadcastToAll("Игроков меньше " .. R.min_players .. ": партия запущена в пробном режиме.", {1, 0.6, 0.4})
  end

  -- игроки без класса в партии не участвуют
  for color, p in pairs(S.players) do
    if not p.class then S.players[color] = nil end
  end

  S.started = true
  S.order = order
  for _, color in ipairs(order) do
    local p = S.players[color]
    p.name = Seats.name(color)
    p.res = {}
    for _, r in ipairs(Data.resources) do p.res[r.id] = Util.int(R.start_each) end
    local rid = Data.class[p.class].resource
    p.res[rid] = p.res[rid] + Util.int(R.start_class_bonus)
  end

  Setup.writeHeader()
  Setup.spawnTable()
  for _, color in ipairs(order) do Tokens.build(color) end
  Patrons.setup()
  UIx.refreshAll()
  Board.refreshAll()
end

function Setup.writeHeader()
  local R = Data.rules
  Log.header("Партия «Горе Побеждённым» — " .. Util.now())
  local who = {}
  for _, color in ipairs(S.order) do table.insert(who, Log.who(color)) end
  Log.header("Игроки по кругу: " .. table.concat(who, ", ") .. ".")
  Log.header(string.format("Старт: у каждого по %d каждого ресурса и ещё +%d к ресурсу своего класса; на руку по %d карт.",
    Util.int(R.start_each), Util.int(R.start_class_bonus), Util.int(R.start_hand)))
  Log.header("Вариант «Цена нуля»: " .. (S.zero_price and "включён" or "выключен") .. ".")
  Log.header("")
end

-- Скрытая зона над классовыми картами игрока (видна только ему)
function Setup.classZone(color)
  local z = Board.seatZone(color, "class")
  local p = Board.seatToWorld(color, z.x, z.z, 1.5)
  Cards.spawn({
    Name = "FogOfWarTrigger",
    Transform = {posX = p[1], posY = p[2], posZ = p[3], rotX = 0, rotY = Board.seatRot(color), rotZ = 0,
                 scaleX = z.w + 0.6, scaleY = 3, scaleZ = z.h + 1.6},
    FogColor = color,
    Locked = true,
    Tags = {"vv_hidden_zone"},
  }, function(o) o.interactable = false end)
end

-- Портрет и классовые карты класса classId на месте color (старт и смерть
-- персонажа). Классовые карты — каждая отдельно, веером (видны названия), под
-- скрытой зоной: что лежит у игрока, видит только он (заговоры — тайна).
function Setup.spawnClassSet(color, classId)
  local rot = Board.cardRot(color)
  Cards.spawn(Cards.cardData(Cards.portraitId(classId), Board.seatZonePos(color, "portrait"), rot, false))
  local classIds = Data.classCardIds(classId)
  for i, id in ipairs(classIds) do
    local zc = Board.seatZone(color, "class")
    local dz = 0.7 * ((#classIds - 1) / 2 - (i - 1))
    local pos = Board.seatToWorld(color, zc.x, zc.z + dz, 1 + 0.2 * i)
    Cards.spawn(Cards.cardData(id, pos, rot, false))
  end
end

-- Раскладка карт на старте
function Setup.spawnTable()
  local starters = {}
  for _, color in ipairs(S.order) do
    local p = S.players[color]
    local rot = Board.cardRot(color)

    Setup.spawnClassSet(color, p.class)
    if #Data.classCardIds(p.class) > 0 then Setup.classZone(color) end

    local sphere = Data.starterSphereId(p.class)
    if sphere then
      table.insert(starters, sphere)
      Cards.spawn(Cards.cardData(sphere, Play.sphereSpot(color, 0), rot, false))
      Log.add(Log.who(color) .. " кладёт стартовую сферу «" .. Data.card[sphere].name .. "».")
    end
  end

  -- Запас пустых законов для Кодекса
  local laws = {}
  for _, c in ipairs(Data.cards) do
    if c.category == "law" then
      for _ = 1, Util.int(Data.rules.laws_stock) do table.insert(laws, c.id) end
      break
    end
  end
  if #laws > 0 then
    Cards.spawn(Cards.deckData(laws, Board.centerZonePos("laws"), Board.centerCardRot(), false, "Запас законов"))
  end

  -- Общая колода: тасуем и раздаём по 6
  local ids = Cards.mainDeckIds(starters)
  Cards.spawn(Cards.deckData(ids, Board.centerZonePos("deck", 2), Board.centerCardRot(), true, "Колода"), function(deck)
    deck.addTag("vv_main_deck")
    deck.shuffle()
    Wait.frames(function()
      for _, color in ipairs(S.order) do
        Piles.dealTo(deck, Util.int(Data.rules.start_hand), color)
      end
      Log.add(string.format("Колода перетасована (%d карт), каждому роздано по %d.",
        #ids, Util.int(Data.rules.start_hand)))
      local later = {}
      for _, g in ipairs(Data.rules.precedent or {}) do
        if not Cards.unlocked(g.id) then
          table.insert(later, string.format("%s — %s", g.name, g.when))
        end
      end
      if #later > 0 then
        Log.add("«Прецедентное право»: эти карты придут в колоду позже. " .. table.concat(later, "; ") .. ".")
      end
      -- карты долетят до рук — и начинается первый ход
      Wait.time(Turn.startGame, 2)
    end, 10)
  end)
end

-- Переключатель варианта «Цена нуля» (только до начала партии)
function Setup.toggleZeroPrice(player)
  if not player.host then
    Seats.tell(player, "Менять варианты правил может только хозяин стола.")
    return
  end
  if S.started then
    Seats.tell(player, "Партия уже идёт — вариант правил не меняется.")
    return
  end
  S.zero_price = not S.zero_price
  UIx.refreshHost()
end

function Setup.finish(player)
  if player and not player.host then
    Seats.tell(player, "Закончить партию может только хозяин стола.")
    return
  end
  if not S.started then
    Seats.tell(player, "Партия ещё не началась.")
    return
  end
  if not S.ended then
    S.ended = true
    Log.add("Партия окончена.")
    UIx.refreshTurn()
  end
  Log.exportFull()
  broadcastToAll("Полный лог открыт: блокнот (Notebook) → вкладка «" .. Log.TAB_FULL .. "».", {0.83, 0.69, 0.22})
end
