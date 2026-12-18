-- Колода и сброс в центре стола (ТЗ 2.3, 6.3).
-- Стопки ищутся по месту: всё, что лежит в зоне «Колода» или «Сброс».
-- В TTS одна карта — это «Card», две и больше — «Deck».
Piles = {}

local MARGIN = 0.6     -- запас вокруг зоны: карта может лечь чуть криво

local function isCardish(o)
  return o and (o.type == "Card" or o.type == "Deck")
end

-- Лежит ли точка в зоне центра стола
function Piles.inCenter(zoneId, pos)
  local z = Board.centerZone(zoneId)
  local x, zz = pos[1] or pos.x, pos[3] or pos.z
  return math.abs(x - z.x) <= z.w / 2 + MARGIN and math.abs(zz - z.z) <= z.h / 2 + MARGIN
end

-- Все карты и колоды в зоне (кроме тех, что сейчас в руке у игрока)
function Piles.objects(zoneId)
  local out = {}
  for _, o in ipairs(getObjects()) do
    if isCardish(o) and not o.held_by_color and Piles.inCenter(zoneId, o.getPosition()) then
      table.insert(out, o)
    end
  end
  return out
end

-- Главная стопка зоны: колода, а если её нет — одиночная карта
function Piles.pile(zoneId)
  local card = nil
  for _, o in ipairs(Piles.objects(zoneId)) do
    if o.type == "Deck" then return o end
    card = card or o
  end
  return card
end

function Piles.size(obj)
  if obj.type == "Deck" then
    local q = obj.getQuantity()
    return (q and q > 0) and q or 1
  end
  return 1
end

-- Карту — в руку игрока (одиночную карту TTS раздать не умеет, кладём сами)
-- Поворот карты лицом к хозяину руки. У карт в TTS свой отсчёт поворота:
-- лицом к игроку карта повёрнута на 180° относительно зоны руки
-- (без этого карта, вернувшаяся в руку, лежала вверх ногами — FiNN 05.12.2026).
function Piles.handRot(h)
  return {0, ((h.rotation.y or h.rotation[2] or 0) + 180) % 360, 0}
end

function Piles.toHand(card, color)
  local pl = Player[color]
  local h = pl and pl.getHandTransform and pl.getHandTransform()
  if not h then return end
  card.setLock(false)
  card.setRotation(Piles.handRot(h))
  card.setPositionSmooth({h.position.x, h.position.y + 0.5, h.position.z}, false, true)
end

-- Раздать n карт из колоды в руку цвета. За пустым местом (бот, «Пересесть»)
-- никто не сидит — карты кладём к руке сами, не надеясь на deal.
function Piles.dealTo(deck, n, color)
  local pl = Player[color]
  if pl and pl.seated then return deck.deal(n, color) end
  local h = pl and pl.getHandTransform and pl.getHandTransform()
  if not h then return deck.deal(n, color) end
  for i = 1, n do
    deck.takeObject({position = {h.position.x, h.position.y + 0.5 + 0.1 * i, h.position.z},
                     rotation = Piles.handRot(h), smooth = false})
  end
end

-- Сброс → новая колода (ТЗ 2.3: колода кончилась — сброс перетасовывается)
function Piles.reshuffle()
  local objs = Piles.objects("discard")
  if #objs == 0 then return false end
  local n = 0
  for _, o in ipairs(objs) do n = n + Piles.size(o) end
  local pos = Board.centerZonePos("deck", 1)
  local rot = {0, Board.centerCardRot(), 180}
  for i, o in ipairs(objs) do
    o.setRotation(rot)
    o.setPosition({pos[1], pos[2] + i * 0.3, pos[3]})
  end
  if #objs > 1 then group(objs) end
  Wait.time(function()
    local d = Piles.pile("deck")
    if d and d.type == "Deck" then d.shuffle() end
  end, 0.5)
  Log.add(string.format("Колода кончилась — сброс перетасован в новую колоду (%d карт).", n))
  return true
end

-- Игрок берёт из колоды одну карту
function Piles.draw(color, retry)
  local deck = Piles.pile("deck")
  if not deck then
    if retry or not Piles.reshuffle() then
      Log.add(Log.who(color) .. ": колода и сброс пусты — карту взять неоткуда.")
      return false
    end
    Wait.time(function() Piles.draw(color, true) end, 1)
    return true
  end
  if deck.type == "Deck" then
    Piles.dealTo(deck, 1, color)
  else
    Piles.toHand(deck, color)
  end
  Log.add(Log.who(color) .. " берёт карту из колоды.")
  return true
end

-- Карту из колоды — под низ колоды. Своей команды у TTS нет: вынимаем карту,
-- кладём на место колоды, колоду — сверху, и склеиваем стопку.
function Piles.toBottom(deck, guid)
  local p = deck.getPosition()
  local rot = deck.getRotation()
  deck.takeObject({guid = guid, position = {p.x, p.y + 4, p.z}, smooth = false, callback_function = function(card)
    local d = Piles.pile("deck") or deck
    local dp = d.getPosition()
    card.setRotation(rot)
    card.setPosition({dp.x, dp.y, dp.z})
    d.setPosition({dp.x, dp.y + 1, dp.z})
    Wait.time(function() group({card, d}) end, 0.5)
  end})
end

-- Карту со стола — в сброс, лицом вверх, на верх стопки
function Piles.discard(card)
  local pile = Piles.pile("discard")
  local pos = Board.centerZonePos("discard", 1.5)
  card.setLock(false)
  card.setRotation({0, Board.centerCardRot(), 0})
  card.setPosition(pos)
  if pile and pile ~= card and pile.getGUID() ~= card.getGUID() then
    Wait.time(function() group({pile, card}) end, 0.3)
  end
end
