-- Доступ к данным игры. Сами данные (VV_DATA) вклеивает tools/build_save
-- из data/*.json и assets/cards/sheets.json. Код не знает ни одной карты,
-- класса или ресурса по имени — всё берётся отсюда.
Data = {}

function Data.init(raw)
  Data.raw = raw
  Data.rules = raw.rules
  Data.layout = raw.layout
  Data.layout_version = raw.layout_version
  Data.images = raw.images or {}
  Data.sheets = raw.sheets or {}
  Data.tokens = raw.tokens or {}     -- картинки жетонов: base и по id ресурса

  Data.resources = raw.resources            -- по порядку, как в resources.json
  Data.res = Util.byId(raw.resources)
  Data.classes = raw.classes
  Data.class = Util.byId(raw.classes)
  Data.cards = raw.cards
  Data.card = Util.byId(raw.cards)

  Data.seats = raw.layout.seats
  Data.seat = {}
  for _, s in ipairs(Data.seats) do Data.seat[s.color] = s end

  -- Где лежит картинка каждой карты: лист и номер ячейки
  Data.cardSlot = {}
  for name, sh in pairs(Data.sheets) do
    for i, id in ipairs(sh.cards) do
      Data.cardSlot[id] = {sheet = name, slot = i - 1}
    end
  end
end

-- Класс по названию (в cards.json классовые карты и сферы ссылаются на имя класса)
function Data.classByName(name)
  for _, c in ipairs(Data.classes) do
    if c.name == name then return c end
  end
  return nil
end

-- Ресурс по полному названию («Склонность армии»): так сферы указывают свой доход
function Data.resourceByName(name)
  for _, r in ipairs(Data.resources) do
    if r.name == name or r.short == name then return r end
  end
  return nil
end

-- Ресурс сословия по типу карты («Военное» → армия) или nil
function Data.estateResource(cardType)
  for _, r in ipairs(Data.resources) do
    if r.estate ~= "" and r.estate == cardType then return r end
  end
  return nil
end

-- Классовые карты класса: список id с повторами по числу в комплекте.
-- Карты с классом «Все» («Крайняя мера», ТЗ 2.5.4) получает игрок любого класса.
Data.ALL_CLASSES = "Все"
function Data.classCardIds(classId)
  local cl = Data.class[classId]
  local ids = {}
  for _, c in ipairs(Data.cards) do
    if c.category == "class" and (c.owner_class == cl.name or c.owner_class == Data.ALL_CLASSES) then
      for _ = 1, Util.int(c.set_copies or 1) do table.insert(ids, c.id) end
    end
  end
  return ids
end

-- Стартовая сфера класса (id карты) или nil
function Data.starterSphereId(classId)
  local cl = Data.class[classId]
  for _, c in ipairs(Data.cards) do
    if c.category == "sphere" and c.starter_class == cl.name then return c.id end
  end
  return nil
end
