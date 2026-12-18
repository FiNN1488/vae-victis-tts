-- Покровители сословий (ТЗ 2.1.1, 6.2).
-- Жетон есть у каждой открытой Склонности (у Богатства нет — оно скрыто).
-- Лежит у игрока, чья Склонность выше всех; переходит, только когда
-- владельца обогнали. Нет владельца и лидеров несколько — жетон в центре.
-- Победитель жетонов не держит и в споре не участвует.
-- Доход «+1 Влияния за жетон» начисляется в начале хода (этап 3).
Patrons = {}

Patrons.TAG = "vv_patron"
local SCALE = {0.34, 1, 0.34}     -- жетон ≈ 1,2 по ширине
local CENTER = "center"           -- holder для жетона в центре стола

-- Сословия с жетонами: открытые ресурсы, по порядку resources.json
function Patrons.estates()
  local out = {}
  for _, r in ipairs(Data.resources) do
    if not r.hidden then table.insert(out, r.id) end
  end
  return out
end

local function estateIndex(rid)
  for i, id in ipairs(Patrons.estates()) do
    if id == rid then return i end
  end
  return 1
end

-- Где лежит жетон: своё место у игрока или ячейка в центре
function Patrons.spot(holder, rid)
  local i = estateIndex(rid)
  if holder == CENTER then
    local z = Board.centerZone("patrons")
    local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
    return Board.centerToWorld(z.x - 0.65 + col * 1.3, z.z + 0.9 - row * 1.8, 0.2), 0
  end
  -- у игрока щит лежит над столбиком жетонов своего сословия
  local t = Data.layout.tokens
  local x = t.x0 + (Tokens.index(rid) - 1) * t.step
  return Board.seatToWorld(holder, x, Data.layout.patrons.z, 0.2), Board.seatRot(holder)
end

local function label(rid)
  return "Покровитель: " .. Data.res[rid].short
end

-- Кто сейчас участвует в споре за жетоны
local function candidates()
  local out = {}
  for _, color in ipairs(S.order) do
    if color ~= S.winner then table.insert(out, color) end
  end
  return out
end

-- Единственный лидер среди list (или nil при равенстве)
local function soleLeader(list, rid)
  local best, who, tie = -1, nil, false
  for _, c in ipairs(list) do
    local v = Res.get(c, rid)
    if v > best then best, who, tie = v, c, false
    elseif v == best then tie = true end
  end
  if tie then return nil end
  return who
end

-- Новый владелец жетона по правилам (без перемещения)
function Patrons.decide(rid)
  local cur = S.patrons[rid] and S.patrons[rid].holder or CENTER
  local list = candidates()
  local holderValid = cur ~= CENTER and Util.contains(list, cur)
  if not holderValid then
    return soleLeader(list, rid) or CENTER
  end
  -- владелец остаётся, пока его не обогнали
  local hv = Res.get(cur, rid)
  local ahead = {}
  for _, c in ipairs(list) do
    if c ~= cur and Res.get(c, rid) > hv then table.insert(ahead, c) end
  end
  if #ahead == 0 then return cur end
  return soleLeader(ahead, rid) or CENTER
end

local function whoText(holder)
  if holder == CENTER then return "центр стола" end
  return Log.who(holder)
end

-- Переложить жетон к holder и записать в лог
function Patrons.moveTo(rid, holder, quiet)
  local st = S.patrons[rid]
  if not st or st.holder == holder then return end
  local from = st.holder
  st.holder = holder
  local o = st.guid and getObjectFromGUID(st.guid)
  if o then
    local pos, rot = Patrons.spot(holder, rid)
    o.setPosition(pos)
    o.setRotation({0, rot, 0})
  end
  if not quiet then
    Log.add(string.format("%s переходит: %s → %s.", label(rid), whoText(from), whoText(holder)))
  end
end

-- Пересчитать один жетон (после изменения Склонности)
function Patrons.update(rid)
  if not (S.started and S.patrons[rid]) then return end
  if S.patrons_frozen then return end   -- фаза дохода: проверка после неё (ТЗ 2.1.1)
  Patrons.moveTo(rid, Patrons.decide(rid))
end

function Patrons.updateAll()
  for _, rid in ipairs(Patrons.estates()) do Patrons.update(rid) end
end

-- Подготовка (ТЗ 2.2, п.4): каждый класс получает жетон своего сословия.
-- Если класс сословия взяли двое или никто — жетон в центре.
function Patrons.setup()
  S.patrons = {}
  for _, rid in ipairs(Patrons.estates()) do
    local owners = {}
    for _, color in ipairs(S.order) do
      if Data.class[S.players[color].class].resource == rid then table.insert(owners, color) end
    end
    local holder = (#owners == 1) and owners[1] or CENTER
    S.patrons[rid] = {holder = holder}
    local pos, rot = Patrons.spot(holder, rid)
    Cards.spawn({
      Name = "Custom_Token",
      Transform = {posX = pos[1], posY = pos[2], posZ = pos[3], rotX = 0, rotY = rot, rotZ = 0,
                   scaleX = SCALE[1], scaleY = SCALE[2], scaleZ = SCALE[3]},
      Nickname = label(rid),
      Description = "Лежит у игрока с самой высокой Склонностью сословия. +1 Влияния в начале хода.",
      Locked = true,
      CustomImage = {ImageURL = Data.tokens["patron_" .. rid], ImageSecondaryURL = "", ImageScalar = 1,
                     WidthScale = 0,
                     CustomToken = {Thickness = 0.15, MergeDistancePixels = 15, StandUp = false, Stackable = false}},
      Tags = {Patrons.TAG},
    }, function(o) S.patrons[rid].guid = o.getGUID() end)
    Log.add(label(rid) .. " — " .. whoText(holder) .. ".")
  end
end

-- Сколько жетонов у игрока (для дохода на этапе 3)
function Patrons.count(color)
  local n = 0
  for _, st in pairs(S.patrons or {}) do
    if st.holder == color then n = n + 1 end
  end
  return n
end
