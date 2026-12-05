-- Создание карт и колод из листов картинок (assets/cards/sheets.json).
-- У каждого листа свой номер (key); номер карты в TTS = key*100 + ячейка.
Cards = {}

Cards.TAG = "vv_card"

local function customDeck(sheetName)
  local sh = Data.sheets[sheetName]
  return tostring(sh.key), {
    FaceURL = sh.face_url,
    BackURL = sh.back_url,
    NumWidth = sh.cols,
    NumHeight = sh.rows,
    BackIsHidden = true,
    UniqueBack = false,
    Type = 0,
  }
end

local function transform(pos, rotY, faceDown)
  return {
    posX = pos[1], posY = pos[2], posZ = pos[3],
    rotX = 0, rotY = rotY or 180, rotZ = faceDown and 180 or 0,
    scaleX = 1, scaleY = 1, scaleZ = 1,
  }
end

-- Данные одной карты для spawnObjectData. id — id карты или портрета.
function Cards.cardData(id, pos, rotY, faceDown)
  local slot = Data.cardSlot[id]
  assert(slot, "нет картинки для карты " .. tostring(id))
  local sh = Data.sheets[slot.sheet]
  local key, cd = customDeck(slot.sheet)
  local card = Data.card[id]
  local tags = {Cards.TAG}
  if card then table.insert(tags, "vv_" .. card.category) else table.insert(tags, "vv_portrait") end
  return {
    Name = "Card",
    Transform = transform(pos or {0, 2, 0}, rotY, faceDown),
    Nickname = card and card.name or "",
    Description = card and card.text or "",
    GMNotes = id,                         -- по нему скрипты узнают карту
    CardID = Util.int(sh.key) * 100 + slot.slot,
    CustomDeck = {[key] = cd},
    Tags = tags,
  }
end

-- Колода из списка id (с повторами). Одну карту TTS колодой не считает.
function Cards.deckData(ids, pos, rotY, faceDown, name)
  if #ids == 1 then return Cards.cardData(ids[1], pos, rotY, faceDown) end
  local deck = {
    Name = "Deck",
    Transform = transform(pos, rotY, faceDown),
    Nickname = name or "",
    DeckIDs = {},
    CustomDeck = {},
    ContainedObjects = {},
    Tags = {Cards.TAG},
  }
  for _, id in ipairs(ids) do
    local c = Cards.cardData(id, pos, rotY, faceDown)
    table.insert(deck.DeckIDs, c.CardID)
    for k, v in pairs(c.CustomDeck) do deck.CustomDeck[k] = v end
    table.insert(deck.ContainedObjects, c)
  end
  return deck
end

function Cards.spawn(data, callback)
  return spawnObjectData({data = data, callback_function = callback})
end

-- Состав общей колоды (ТЗ 4): карты колоды, общие действия и сферы,
-- по числу копий; без стартовых сфер выбранных классов.
function Cards.mainDeckIds(excludeIds)
  local skip = {}
  for _, id in ipairs(excludeIds or {}) do skip[id] = (skip[id] or 0) + 1 end
  local ids = {}
  for _, c in ipairs(Data.cards) do
    if c.category == "deck" or c.category == "common_action" or c.category == "sphere" then
      for _ = 1, Util.int(c.copies) do
        if skip[c.id] and skip[c.id] > 0 then
          skip[c.id] = skip[c.id] - 1
        else
          table.insert(ids, c.id)
        end
      end
    end
  end
  return ids
end

-- Id портрета класса (вариант base). Модули добавят свои варианты.
function Cards.portraitId(classId)
  return "portrait-" .. classId
end
