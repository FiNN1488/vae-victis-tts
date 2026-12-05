-- Ход игрока (ТЗ 2.3, 2.4, 6.3).
-- Начало хода: доход сфер и жетонов Покровителей, «Цена нуля» (если включена),
-- напоминание о постоянных картах, добор 1 карты.
-- Конец хода: кнопка «Ход окончен» проверяет предел руки и передаёт ход.
-- Ход идёт по часовой стрелке (каждый передаёт ход игроку слева).
-- Первого игрока модуль выбирает случайно.
Turn = {}

-- Порядок ходов. S.order идёт по местам против часовой стрелки
-- (вправо от Белого), поэтому для хода по часовой — в обратную сторону.
function Turn.order()
  local out = {}
  for i = #S.order, 1, -1 do table.insert(out, S.order[i]) end
  return out
end

function Turn.next(color)
  local order = Turn.order()
  for i, c in ipairs(order) do
    if c == color then return order[(i % #order) + 1] end
  end
  return order[1]
end

local function universal() return Data.rules.universal_resource end

-- Сферы перед игроком (на его поле), без повторов
function Turn.spheres(color)
  local seen, out = {}, {}
  for _, o in ipairs(getObjectsWithTag("vv_sphere")) do
    if not o.held_by_color and Tokens.inField(color, o.getPosition()) then
      local id = o.getGMNotes()
      if Data.card[id] and not seen[id] then
        seen[id] = true
        table.insert(out, Data.card[id])
      end
    end
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

-- Доход в начале хода
function Turn.income(color)
  for _, c in ipairs(Turn.spheres(color)) do
    local r = Data.resourceByName(c.resource)
    if r then
      Res.change(color, r.id, Util.int(c.income or Data.rules.sphere_income), "сфера «" .. c.name .. "»")
    end
  end
  local n = Patrons.count(color)
  if n > 0 then
    Res.change(color, universal(), n, "жетоны Покровителей (" .. n .. ")")
  end
  if S.zero_price then
    local k = 0
    for _, r in ipairs(Data.resources) do
      if not r.hidden and Res.get(color, r.id) == 0 then k = k + 1 end
    end
    if k > 0 then
      Res.change(color, universal(), -k, "«Цена нуля»: Склонностей на нуле — " .. k)
    end
  end
end

-- Постоянные карты, которые должны сработать (ТЗ 2.4). Эффекты карт
-- появятся на этапе 4 — пока модуль только напоминает о них.
local function permanentNames(test)
  local out = {}
  for _, o in ipairs(getObjectsWithTag("vv_card")) do
    local c = Data.card[o.getGMNotes()]
    if c and c.duration == "permanent" and c.category ~= "sphere" and not o.held_by_color
        and test(o.getPosition()) then
      table.insert(out, "«" .. c.name .. "»")
    end
  end
  table.sort(out)
  return out
end

function Turn.remindPermanents(color)
  local mine = permanentNames(function(pos) return Tokens.inField(color, pos) end)
  local center = permanentNames(function(pos) return Piles.inCenter("center", pos) end)
  local parts = {}
  if #mine > 0 then table.insert(parts, "перед игроком — " .. table.concat(mine, ", ")) end
  if #center > 0 then table.insert(parts, "в центре — " .. table.concat(center, ", ")) end
  if #parts > 0 then
    Log.add("Постоянные карты срабатывают (" .. table.concat(parts, "; ") .. ") — эффекты пока применяются вручную.")
  end
end

-- Начало партии: случайный первый игрок
function Turn.startGame()
  if not S.started or S.current then return end
  local order = Turn.order()
  local first = order[math.random(#order)]
  S.first = first
  S.round, S.turn = 1, 0
  Log.add("Первым ходит " .. Log.who(first) .. " (выбран случайно). Ход идёт по часовой стрелке.")
  Turn.begin(first)
end

function Turn.begin(color)
  if color == S.first and Util.int(S.turn) > 0 then
    S.round = Util.int(S.round) + 1
    S.turn = 0
  end
  S.turn = Util.int(S.turn) + 1
  S.current = color
  Log.add("Начало хода: " .. Log.who(color) .. ".")
  Turn.income(color)
  Turn.remindPermanents(color)
  Piles.draw(color)
  UIx.refreshTurn()
  broadcastToAll("Ходит " .. Seats.name(color) .. ".", {0.83, 0.69, 0.22})
end

-- Сколько карт у игрока на руке
function Turn.handCount(color)
  local pl = Player[color]
  local n = 0
  for _, o in ipairs(pl and pl.getHandObjects and pl.getHandObjects() or {}) do
    if o.type == "Card" then n = n + 1 end
  end
  return n
end

-- Кнопка «Ход окончен» (force — ведущий передаёт ход за игрока)
function Turn.finish(player, force)
  if not (S.started and not S.ended and S.current) then
    Seats.tell(player, "Партия ещё не идёт.")
    return
  end
  local color = S.current
  if force then
    if not player.host then
      Seats.tell(player, "Передать ход за другого может только хозяин стола.")
      return
    end
    Play.cancel(color)
    Log.add("Ведущий передаёт ход дальше за " .. Log.who(color) .. ".")
  else
    if player.color ~= color then
      Seats.tell(player, "Сейчас не ваш ход.")
      return
    end
    if Play.busy(color) then
      Seats.tell(player, "Сначала закончите розыгрыш карты (окно оплаты).")
      return
    end
    local n, lim = Turn.handCount(color), Util.int(Data.rules.hand_limit)
    if n > lim then
      Seats.tell(player, string.format(
        "На руке %d карт, а можно не больше %d. Перетащите ещё %d в «Сброс» и снова нажмите «Ход окончен».",
        n, lim, n - lim))
      return
    end
    Log.add("Ход окончен: " .. Log.who(color) .. ".")
  end
  Turn.begin(Turn.next(color))
end
