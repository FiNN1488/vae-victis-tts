-- Ресурсы на столе — столбики жетонов перед каждым игроком (ТЗ 6.2).
-- Под каждым столбиком подставка с подписью «армия 6» и кнопками − и +.
-- Влияние и Богатство стоят в «скрытой зоне» TTS цвета владельца:
-- всё внутри неё видит только он. У Победителя зона Богатства убирается.
-- Числа хранит Res; столбик показывает их и пересоздаётся при изменении.
-- Со спрятанного столбика TTS снимать жетоны не даёт, поэтому у Влияния
-- и Богатства есть кнопка «Взять жетон»: она кладёт один жетон рядом,
-- на поле игрока (виден всем), дальше с ним обращаются как с любым жетоном.
-- Жетоны живые: игрок берёт свои жетоны рукой и кладёт
--   в рамки своего поля — ничего не меняется, жетоны лежат там и остаются его;
--   на поле другого игрока — жетоны уходят этому игроку;
--   сбоку от себя — уходят соседу с той стороны;
--   перед собой ближе к центру стола — уходят в банк;
--   за себя (к краю стола) — возвращаются в столбик.
-- Брать жетоны с чужого поля нельзя: они сразу возвращаются.
Tokens = {}

Tokens.TAG_BASE = "vv_token_base"
Tokens.TAG_STACK = "vv_token_stack"

-- Размеры подобраны в игре. Плашка при масштабе 1 — 3,08 × 2 (её ширина
-- задаётся пропорциями картинки plate.png), жетон при масштабе 1 — 3,6.
-- Координаты кнопок — в единицах плашки до масштаба: x от −1,54 до 1,54,
-- z от −1 (к игроку) до 1. У кнопок TTS ось x зеркальная: «+x» — слева.
local BASE_SCALE = {0.75, 1, 0.75}
local STACK_SCALE = {0.26, 1, 0.26}
local STACK_SHIFT = 0.12         -- столбик чуть дальше от игрока, чем середина плашки
local STACK_LIFT = 0.32          -- высота столбика над столом: выше подставки, чтобы мышь цепляла жетон, а не подставку
local THICKNESS = 0.1            -- толщина одного жетона
local FLIP = {0, 180, 0}         -- без разворота надписи на кнопках вверх ногами
local BTN = {
  label = {pos = {0, 0.2, -0.68},    w = 0,   h = 0,   font = 200},
  minus = {pos = {1.12, 0.2, 0.16},  w = 420, h = 420, font = 380},
  plus  = {pos = {-1.12, 0.2, 0.16}, w = 420, h = 420, font = 380},
  take  = {pos = {0, 0.2, 1.3},      w = 1300, h = 300, font = 190},
}
local TAKE_Z = -0.3   -- куда кнопка «Взять жетон» кладёт жетон: за подставками, вне скрытой зоны

local PLATE_HALF = {1.25, 0.85}
local ZONE_SIZE = {2.5, 4.0, 1.7}  -- скрытая зона над подставкой: ширина, высота, глубина  -- полуширина и полуглубина подставки (с запасом) в координатах места

local function key(color, rid) return color .. "_" .. rid end

-- Точка столбика ресурса номер i (по порядку resources.json)
function Tokens.pos(color, i, lift, dz)
  local t = Data.layout.tokens
  return Board.seatToWorld(color, t.x0 + (i - 1) * t.step, t.z + (dz or 0), lift or 0)
end

local function img(name) return Data.tokens[name] end

local function baseData(color, rid, i)
  local p = Tokens.pos(color, i, 0.05)
  return {
    Name = "Custom_Tile",
    Transform = {posX = p[1], posY = p[2], posZ = p[3], rotX = 0, rotY = Board.seatRot(color), rotZ = 0,
                 scaleX = BASE_SCALE[1], scaleY = BASE_SCALE[2], scaleZ = BASE_SCALE[3]},
    Nickname = Data.res[rid].name,
    Locked = true,
    Tooltip = false,
    CustomImage = {ImageURL = img("base"), ImageSecondaryURL = "", ImageScalar = 1, WidthScale = 0,
                   CustomTile = {Type = 0, Thickness = 0.1, Stackable = false, Stretch = true}},
    Tags = {Tokens.TAG_BASE},
  }
end

local function stackData(color, rid, i, n)
  local p = Tokens.pos(color, i, STACK_LIFT, STACK_SHIFT)
  local d = {
    -- несколько жетонов TTS хранит как один предмет «столбик» с числом Number
    Name = n > 1 and "Custom_Token_Stack" or "Custom_Token",
    Transform = {posX = p[1], posY = p[2], posZ = p[3], rotX = 0, rotY = Board.seatRot(color), rotZ = 0,
                 scaleX = STACK_SCALE[1], scaleY = STACK_SCALE[2], scaleZ = STACK_SCALE[3]},
    Nickname = Data.res[rid].name .. ": " .. n,
    -- с закреплённого столбика TTS даёт снимать жетоны по одному сверху;
    -- одиночный закреплённый жетон взять нельзя, поэтому его не закрепляем
    Locked = n > 1,
    CustomImage = {ImageURL = img(rid), ImageSecondaryURL = "", ImageScalar = 1, WidthScale = 0,
                   CustomToken = {Thickness = THICKNESS, MergeDistancePixels = 15, StandUp = false, Stackable = true}},
    -- метка ресурса переходит и на жетоны, снятые со столбика рукой
    Tags = {Tokens.TAG_STACK, "vv_res_" .. rid},
  }
  if n > 1 then d.Number = n end
  return d
end

local function labelText(color, rid)
  return Data.res[rid].short .. " " .. Res.get(color, rid)
end

-- Кнопки на подставке. Их надо создавать заново после каждой загрузки.
function Tokens.addButtons(base, color, rid)
  base.clearButtons()
  base.createButton({click_function = "vvTokenNoop", function_owner = Global, label = labelText(color, rid),
    position = BTN.label.pos, rotation = FLIP, width = BTN.label.w, height = BTN.label.h, font_size = BTN.label.font,
    font_color = {0.96, 0.93, 0.86}})
  base.createButton({click_function = "vvTokenMinus", function_owner = Global, label = "−",
    position = BTN.minus.pos, rotation = FLIP, width = BTN.minus.w, height = BTN.minus.h, font_size = BTN.minus.font,
    color = {0.23, 0.18, 0.13}, font_color = {0.96, 0.93, 0.86}, tooltip = "−1"})
  base.createButton({click_function = "vvTokenPlus", function_owner = Global, label = "+",
    position = BTN.plus.pos, rotation = FLIP, width = BTN.plus.w, height = BTN.plus.h, font_size = BTN.plus.font,
    color = {0.23, 0.18, 0.13}, font_color = {0.96, 0.93, 0.86}, tooltip = "+1"})
  if Data.res[rid].hidden then
    base.createButton({click_function = "vvTokenTake", function_owner = Global, label = "Взять жетон",
      position = BTN.take.pos, rotation = FLIP, width = BTN.take.w, height = BTN.take.h, font_size = BTN.take.font,
      color = {0.23, 0.18, 0.13}, font_color = {0.96, 0.93, 0.86},
      tooltip = "Положить один жетон рядом, чтобы передать или сдать его"})
  end
end

local function getObj(guid) return guid and getObjectFromGUID(guid) or nil end

-- Лежит ли точка pos на подставке ресурса i игрока color
function Tokens.inPlate(color, i, pos)
  local t = Data.layout.tokens
  local x, z = Board.worldToSeat(color, pos[1] or pos.x, pos[3] or pos.z)
  return math.abs(x - (t.x0 + (i - 1) * t.step)) <= PLATE_HALF[1] and math.abs(z - t.z) <= PLATE_HALF[2]
end

-- Чья подставка под точкой pos: цвет и ресурс (или nil)
function Tokens.plateAt(pos)
  for _, color in ipairs(S.order) do
    for i, r in ipairs(Data.resources) do
      if Tokens.inPlate(color, i, pos) then return color, r.id end
    end
  end
  return nil
end

-- Лежит ли точка на поле игрока
function Tokens.inField(color, pos)
  local f = Data.layout.field
  local x, z = Board.worldToSeat(color, pos[1] or pos.x, pos[3] or pos.z)
  return math.abs(x) <= f.half_x and z >= f.z_min and z <= f.z_max
end

-- Чьё поле под точкой (только участники партии)
function Tokens.fieldAt(pos)
  for _, color in ipairs(S.order) do
    if Tokens.inField(color, pos) then return color end
  end
  return nil
end

-- Жетоны ресурса, лежащие на поле игрока россыпью (не в столбике на подставке)
function Tokens.loose(color, rid)
  local i = Tokens.index(rid)
  local out = {}
  for _, o in ipairs(getObjectsWithTag("vv_res_" .. rid)) do
    if o.getGUID() ~= S.token_stacks[key(color, rid)] and not o.held_by_color then
      local pos = o.getPosition()
      if Tokens.inField(color, pos) and not Tokens.inPlate(color, i, pos) then table.insert(out, o) end
    end
  end
  return out
end

-- Ресурс жетона по метке vv_res_<id>
function Tokens.ridOf(obj)
  for _, r in ipairs(Data.resources) do
    if obj.hasTag("vv_res_" .. r.id) then return r.id end
  end
  return nil
end

local function quantity(obj)
  local q = obj.getQuantity()
  return (q and q > 0) and q or 1
end

-- Пересоздать столбик под текущее значение. Заодно убирает с подставки
-- все лежащие там жетоны этого ресурса (снятые и положенные рукой).
function Tokens.respawnStack(color, rid)
  local k = key(color, rid)
  local old = getObj(S.token_stacks[k])
  if old then old.destruct() end
  S.token_stacks[k] = nil
  local i0 = Tokens.index(rid)
  for _, o in ipairs(getObjectsWithTag("vv_res_" .. rid)) do
    if not o.held_by_color and Tokens.inPlate(color, i0, o.getPosition()) then o.destruct() end
  end
  -- жетоны россыпью на поле тоже считаются: в столбике — остальные
  local n = Res.get(color, rid)
  local loose = 0
  for _, o in ipairs(Tokens.loose(color, rid)) do
    local q = quantity(o)
    if loose + q > n then o.destruct() else loose = loose + q end
  end
  n = n - loose
  if n <= 0 then return end
  local i = Tokens.index(rid)
  Cards.spawn(stackData(color, rid, i, n), function(o)
    S.token_stacks[k] = o.getGUID()
  end)
end

function Tokens.index(rid)
  for i, r in ipairs(Data.resources) do
    if r.id == rid then return i end
  end
  return 1
end

-- Подставки и столбики игрока в начале партии
function Tokens.build(color)
  for i, r in ipairs(Data.resources) do
    local rid = r.id
    Cards.spawn(baseData(color, rid, i), function(o)
      S.token_bases[o.getGUID()] = {color = color, rid = rid}
      Tokens.addButtons(o, color, rid)
    end)
    Tokens.syncZone(color, rid)
    Tokens.respawnStack(color, rid)
  end
end

local function baseOf(color, rid)
  for guid, info in pairs(S.token_bases) do
    if info.color == color and info.rid == rid then return getObj(guid) end
  end
  return nil
end

-- Значение изменилось: подпись и столбик
function Tokens.refresh(color, rid)
  local base = baseOf(color, rid)
  if base then
    base.editButton({index = 0, label = labelText(color, rid)})
  end
  Tokens.syncZone(color, rid)
  Tokens.respawnStack(color, rid)
end

-- После загрузки: кнопки игра не сохраняет — создать заново
function Tokens.restore()
  for guid, info in pairs(S.token_bases) do
    local o = getObj(guid)
    if o then Tokens.addButtons(o, info.color, info.rid) end
  end
  for _, guid in pairs(S.token_zones or {}) do
    local z = getObj(guid)
    if z then z.interactable = false end
  end
end

-- Кто-то пересел: заново выложить скрытые столбики, чтобы TTS пересчитал,
-- кому их видно (сам он при смене цвета скрытые зоны не обновляет — замечено
-- FiNN 05.12.2026: после пересадки видны чужие Влияние и Богатство)
function Tokens.refreshHidden()
  for color in pairs(S.players or {}) do
    for _, r in ipairs(Data.resources) do
      if r.hidden then Tokens.refresh(color, r.id) end
    end
  end
end

-- Скрытая зона над подставкой скрытого ресурса: есть, пока ресурс скрыт
function Tokens.syncZone(color, rid)
  S.token_zones = S.token_zones or {}
  local k = key(color, rid)
  local zone = getObj(S.token_zones[k])
  local need = not Res.visibleToAll(color, rid)
  if need and not zone then
    local p = Tokens.pos(color, Tokens.index(rid), ZONE_SIZE[2] / 2)
    Cards.spawn({
      Name = "FogOfWarTrigger",
      Transform = {posX = p[1], posY = p[2], posZ = p[3], rotX = 0, rotY = Board.seatRot(color), rotZ = 0,
                   scaleX = ZONE_SIZE[1], scaleY = ZONE_SIZE[2], scaleZ = ZONE_SIZE[3]},
      FogColor = color,
      Locked = true,
      Tags = {"vv_hidden_zone"},
    }, function(o)
      S.token_zones[k] = o.getGUID()
      -- иначе хозяин стола (он видит зону) кликает в саму зону, а не в жетоны
      o.interactable = false
    end)
  elseif zone and not need then
    zone.destruct()
    S.token_zones[k] = nil
  end
end

-- Нажатие на − или + у подставки
function Tokens.click(obj, playerColor, delta)
  local info = S.token_bases[obj.getGUID()]
  if not info then return end
  if playerColor ~= info.color then
    Seats.tell(Player[playerColor], "Это не ваши жетоны.")
    return
  end
  local old, new = Res.change(info.color, info.rid, delta, "ручная правка")
  if old == new and delta < 0 then
    Seats.tell(Player[playerColor], "Меньше нуля нельзя.")
  end
end

---------------------------------------------------------------------------
-- Живые жетоны: игрок взял и положил жетоны рукой
---------------------------------------------------------------------------
local pickedFrom = {}   -- [guid жетона в руке] = {color, rid}

-- Убрать жетон из руки. Метку снимаем сразу: TTS удаляет предмет только
-- в конце кадра, и иначе его успели бы посчитать в пересчёте столбика.
local function consume(obj)
  for _, r in ipairs(Data.resources) do obj.removeTag("vv_res_" .. r.id) end
  obj.destruct()
end

function Tokens.onPickUp(playerColor, obj)
  if not obj.hasTag(Tokens.TAG_STACK) then return end
  local rid = Tokens.ridOf(obj)
  local color = Tokens.fieldAt(obj.getPosition())
  if not (rid and color) then return end
  if playerColor ~= color then
    -- жетоны с чужого поля: вернуть хозяину
    consume(obj)
    Tokens.respawnStack(color, rid)
    Seats.tell(Player[playerColor], "Это жетоны другого игрока — брать их нельзя.")
    return
  end
  pickedFrom[obj.getGUID()] = {color = color, rid = rid}
end

-- Сосед участника с той стороны: side = 1 — справа, −1 — слева
function Tokens.neighbor(color, side)
  local n = #S.order
  for i, c in ipairs(S.order) do
    if c == color then
      local j = ((i - 1 + side) % n) + 1
      if S.order[j] ~= color then return S.order[j] end
    end
  end
  return nil
end

-- Куда попали жетоны, брошенные игроком from в точку pos:
-- "own" — своё поле, "back" — за себя, "bank" — центр, или цвет получателя
function Tokens.dropTarget(from, pos)
  local owner = Tokens.fieldAt(pos)
  if owner == from then return "own" end
  if owner then return owner end
  local f = Data.layout.field
  local x, z = Board.worldToSeat(from, pos[1] or pos.x, pos[3] or pos.z)
  local wx, wz = pos[1] or pos.x, pos[3] or pos.z
  local fromCenter = math.sqrt(wx * wx + wz * wz)
  if fromCenter < Data.layout.seat_radius - f.z_max then return "bank" end   -- середина стола
  if math.abs(x) > f.half_x then
    return Tokens.neighbor(from, x > 0 and 1 or -1) or "bank"
  end
  if z > f.z_max then return "bank" end
  return "back"
end

function Tokens.onDrop(playerColor, obj)
  local from = pickedFrom[obj.getGUID()]
  if not from then return end
  pickedFrom[obj.getGUID()] = nil
  local n = quantity(obj)
  local pos = obj.getPosition()
  local target = Tokens.dropTarget(from.color, pos)
  if target == "own" then
    -- на своём поле: на свою подставку — в столбик, иначе пусть лежит
    if Tokens.inPlate(from.color, Tokens.index(from.rid), pos) then consume(obj) end
    Tokens.respawnStack(from.color, from.rid)   -- столбик = всего минус россыпь
    return
  end
  consume(obj)                       -- дальше жетоны покажут пересозданные столбики
  if target == "back" then
    Tokens.respawnStack(from.color, from.rid)
  elseif target == "bank" then
    local old, new = Res.change(from.color, from.rid, -n, "сдал жетоны в банк")
    if old == new then Tokens.respawnStack(from.color, from.rid) end
  else
    Res.transfer(from.color, target, from.rid, n, "передаёт")
  end
end

-- Кнопка «Взять жетон» у скрытого ресурса: один жетон из столбика ложится
-- на поле игрока рядом с подставкой. Ресурс не меняется — жетон всё ещё его.
function Tokens.take(obj, playerColor)
  local info = S.token_bases[obj.getGUID()]
  if not info then return end
  if playerColor ~= info.color then
    Seats.tell(Player[playerColor], "Это не ваши жетоны.")
    return
  end
  local color, rid = info.color, info.rid
  local inStack = Res.get(color, rid)
  for _, o in ipairs(Tokens.loose(color, rid)) do inStack = inStack - quantity(o) end
  if inStack <= 0 then
    Seats.tell(Player[playerColor], "В столбике не осталось жетонов.")
    return
  end
  local t = Data.layout.tokens
  local i = Tokens.index(rid)
  local p = Board.seatToWorld(color, t.x0 + (i - 1) * t.step, TAKE_Z, 0.6)
  local d = stackData(color, rid, i, 1)
  d.Transform.posX, d.Transform.posY, d.Transform.posZ = p[1], p[2], p[3]
  d.Locked = false
  Cards.spawn(d, function() Tokens.respawnStack(color, rid) end)
end
