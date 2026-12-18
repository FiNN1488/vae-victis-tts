-- Меняла и коробка (ТЗ 2.5.2, 2.5.3; решено FiNN 11.12.2026).
-- Меняла — не карта, а место в центре стола, одно на всех:
--   карту из руки положили на «Менялу» — она уходит в сброс, игрок получает
--   1 ресурс по типу карты (data/rules.json, changer.rates);
--   кнопка «Купить карту» — добор сверх бесплатного за 3 Влияния.
-- Коробка — карты, вышедшие из игры насовсем: проданную карту кладут в
-- «Коробку», игрок получает 1 Богатства. Из коробки карты в колоду не
-- возвращаются (сброс перетасовывается без неё).
-- Менялу убирает только закон Победителя: хозяин стола выключает его кнопкой.
Changer = {}

local function cardName(c) return "«" .. c.name .. "»" end

local function rules() return Data.rules.changer or {} end

-- Что даёт карта у Менялы: id ресурса или nil (сферы, классовые и законы не берёт)
function Changer.rate(c)
  if not c or c.category == "sphere" or c.category == "class" or c.category == "law" then return nil end
  local r = (rules().rates or {})[c.type]
  if r == "estate" then
    local e = Data.estateResource(c.type)
    return e and e.id or nil
  end
  return r
end

-- Причина, по которой нельзя пользоваться Менялой или продавать (nil — можно)
local function refuse(color, needChanger)
  if S.current ~= color then return "Меняла и продажа — только в свой ход." end
  if needChanger and S.changer_off then return "Менялы нет: его убрали законом Победителя." end
  if Play.busy(color) then return "Сначала закончите розыгрыш карты." end
  return nil
end

-- Карту из руки бросили на «Менялу» или в «Коробку». true — обработано.
-- back(obj, color, msg) — вернуть карту владельцу с сообщением.
function Changer.onDrop(color, obj, c, back)
  local pos = obj.getPosition()
  if Piles.inCenter("changer", pos) then
    local why = refuse(color, true)
    local rid = Changer.rate(c)
    if not why and not rid then why = "Меняла не берёт " .. cardName(c) .. "." end
    if why then back(obj, color, why) return true end
    Piles.discard(obj)
    Log.add(string.format("%s сдаёт Меняле %s.", Log.who(color), cardName(c)))
    Res.change(color, rid, 1, "Меняла")
    return true
  end
  if Piles.inCenter("box", pos) then
    local why = refuse(color, false)
    if not why and (c.category == "class" or c.category == "law") then why = cardName(c) .. " не продаётся." end
    if why then back(obj, color, why) return true end
    Changer.toBox(obj)
    Log.add(string.format("%s продаёт %s — карта уходит в коробку, из игры насовсем.", Log.who(color), cardName(c)))
    Res.change(color, "wealth", Util.int(Data.rules.sell_price or 1), "продажа " .. cardName(c))
    return true
  end
  return false
end

-- Положить карту в коробку: рубашкой вверх, в стопку
function Changer.toBox(card)
  local pile = Piles.pile("box")
  local pos = Board.centerZonePos("box", 1.5)
  card.setLock(false)
  card.setRotation({0, Board.centerCardRot(), 180})
  card.setPosition(pos)
  if pile and pile ~= card and pile.getGUID() ~= card.getGUID() then
    Wait.time(function() group({pile, card}) end, 0.3)
  end
end

-- Кнопка «Купить карту у Менялы»
function Changer.buy(player)
  local color = player.color
  if not (S.started and not S.ended) then return Seats.tell(player, "Партия ещё не идёт.") end
  local why = refuse(color, true)
  if why then return Seats.tell(player, why) end
  local rid = rules().paid_draw_resource or Data.rules.universal_resource
  local cost = Util.int(rules().paid_draw_cost or 3)
  if Res.get(color, rid) < cost then
    return Seats.tell(player, string.format("Не хватает: карта у Менялы стоит %d (%s).", cost, Data.res[rid].short))
  end
  Res.change(color, rid, -cost, "Меняла: покупка карты")
  Piles.draw(color)
end

-- Хозяин стола убирает или возвращает Менялу (по закону Победителя)
function Changer.toggle(player)
  if not player.host then return Seats.tell(player, "Убрать Менялу может только закон Победителя — переключает хозяин стола.") end
  S.changer_off = not S.changer_off
  Log.add(S.changer_off and "Меняла убран со стола законом Победителя: нет обмена карт и платного добора."
    or "Меняла снова на столе.")
  UIx.refreshHost()
  UIx.refreshTurn()
end

function Changer.label()
  return S.changer_off and "Меняла: убран законом" or "Меняла: на столе"
end
