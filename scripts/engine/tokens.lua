-- Ресурсы на столе — столбики жетонов перед каждым игроком (ТЗ 6.2).
-- Под каждым столбиком подставка с подписью «армия 6» и кнопками − и +.
-- Влияние и Богатство (подставка и столбик) видны только владельцу;
-- Богатство Победителя видно всем, пока он на троне.
-- Числа хранит Res; столбик показывает их и пересоздаётся при изменении.
-- Жетоны живые: игрок снимает жетоны со своего столбика рукой и
--   кладёт на такой же столбик другого игрока — это передача;
--   бросает на стол мимо столбиков — жетоны уходят в банк;
--   возвращает на свой столбик — ничего не меняется.
-- Брать жетоны с чужих столбиков нельзя: они сразу возвращаются.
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
local STACK_LIFT = 0.15          -- высота низа столбика над столом
local THICKNESS = 0.1            -- толщина одного жетона
local FLIP = {0, 180, 0}         -- без разворота надписи на кнопках вверх ногами
local BTN = {
  label = {pos = {0, 0.2, -0.68},    w = 0,   h = 0,   font = 200},
  minus = {pos = {1.12, 0.2, 0.16},  w = 420, h = 420, font = 380},
  plus  = {pos = {-1.12, 0.2, 0.16}, w = 420, h = 420, font = 380},
}

local SPECTATORS = {"Grey", "Black"}
local PLATE_HALF = {1.25, 0.85}  -- полуширина и полуглубина подставки (с запасом) в координатах места

local function key(color, rid) return color .. "_" .. rid end

-- Точка столбика ресурса номер i (по порядку resources.json)
function Tokens.pos(color, i, lift, dz)
  local t = Data.layout.tokens
  return Board.seatToWorld(color, t.x0 + (i - 1) * t.step, t.z + (dz or 0), lift or 0)
end

-- Кому не показывать предмет
function Tokens.hiddenFrom(color, rid)
  if Res.visibleToAll(color, rid) then return {} end
  local out = {}
  for _, s in ipairs(Data.seats) do
    if s.color ~= color then table.insert(out, s.color) end
  end
  for _, c in ipairs(SPECTATORS) do table.insert(out, c) end
  return out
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
    Locked = true,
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
  local n = Res.get(color, rid)
  if n <= 0 then return end
  local i = Tokens.index(rid)
  Cards.spawn(stackData(color, rid, i, n), function(o)
    S.token_stacks[k] = o.getGUID()
    o.setInvisibleTo(Tokens.hiddenFrom(color, rid))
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
      o.setInvisibleTo(Tokens.hiddenFrom(color, rid))
    end)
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
    base.setInvisibleTo(Tokens.hiddenFrom(color, rid))
  end
  Tokens.respawnStack(color, rid)
end

-- После загрузки: кнопки и скрытие не сохраняются игрой — вернуть их
function Tokens.restore()
  for guid, info in pairs(S.token_bases) do
    local o = getObj(guid)
    if o then
      Tokens.addButtons(o, info.color, info.rid)
      o.setInvisibleTo(Tokens.hiddenFrom(info.color, info.rid))
    end
  end
  for k, guid in pairs(S.token_stacks) do
    local o = getObj(guid)
    local color, rid = k:match("^(%a+)_(%a+)$")
    if o and color then o.setInvisibleTo(Tokens.hiddenFrom(color, rid)) end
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

function Tokens.onPickUp(playerColor, obj)
  if not obj.hasTag(Tokens.TAG_STACK) then return end
  local rid = Tokens.ridOf(obj)
  local color, plateRid = Tokens.plateAt(obj.getPosition())
  if not (rid and color and plateRid == rid) then return end
  if playerColor ~= color then
    -- чужие жетоны: вернуть на место
    obj.destruct()
    Tokens.respawnStack(color, rid)
    Seats.tell(Player[playerColor], "Это жетоны другого игрока — брать их нельзя.")
    return
  end
  pickedFrom[obj.getGUID()] = {color = color, rid = rid}
  obj.setInvisibleTo(Tokens.hiddenFrom(color, rid))
end

function Tokens.onDrop(playerColor, obj)
  local from = pickedFrom[obj.getGUID()]
  if not from then return end
  pickedFrom[obj.getGUID()] = nil
  local n = quantity(obj)
  local to, toRid = Tokens.plateAt(obj.getPosition())
  obj.destruct()                       -- дальше жетоны покажет пересозданный столбик
  if to == from.color and toRid == from.rid then
    Tokens.respawnStack(from.color, from.rid)            -- вернул на место
  elseif to and toRid == from.rid then
    Res.transfer(from.color, to, from.rid, n, "передаёт")
  else
    local old, new = Res.change(from.color, from.rid, -n, "сдал жетоны в банк")
    if old == new then Tokens.respawnStack(from.color, from.rid) end
  end
end
