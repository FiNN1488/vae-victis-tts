-- Разметка стола (ТЗ 6.1): места игроков, центр, планшеты ресурсов.
-- Зоны рисуются линиями (Global.setVectorLines), подписи — 3D-текстом.
-- Все размеры — в data/layout.json, здесь только геометрия.
Board = {}

Board.TAG = "vv_layout"       -- подписи разметки (пересоздаются при смене раскладки)
Board.TAG_SEAT = "vv_seatboard"

local function rad(deg) return deg * math.pi / 180 end

-- Мировые координаты точки места.
-- x — вправо от игрока, z — от края стола к центру.
function Board.seatToWorld(color, x, z, y)
  local L = Data.layout
  local a = rad(Data.seat[color].angle)
  local R = L.seat_radius
  local dx, dz = math.sin(a), -math.cos(a)    -- от центра к игроку
  local rx, rz = math.cos(a), math.sin(a)     -- вправо от игрока
  local wx = dx * (R - z) + rx * x
  local wz = dz * (R - z) + rz * x
  return {wx, (L.table_y or 0) + (y or 0), wz}
end

-- Поворот предметов места «лицом к игроку»
function Board.seatRot(color)
  return (Data.layout.rot_offset - Data.seat[color].angle) % 360
end

-- Мировые координаты зоны центра
function Board.centerToWorld(x, z, y)
  return {x, (Data.layout.table_y or 0) + (y or 0), z}
end

function Board.seatZone(color, zoneId)
  for _, z in ipairs(Data.layout.seat_zones) do
    if z.id == zoneId then return z end
  end
  return nil
end

function Board.centerZone(zoneId)
  for _, z in ipairs(Data.layout.center_zones) do
    if z.id == zoneId then return z end
  end
  return nil
end

-- Точка середины зоны места/центра (чуть над столом, чтобы карты не провалились)
function Board.seatZonePos(color, zoneId, lift)
  local z = Board.seatZone(color, zoneId)
  return Board.seatToWorld(color, z.x, z.z, lift or 1)
end

function Board.centerZonePos(zoneId, lift)
  local z = Board.centerZone(zoneId)
  return Board.centerToWorld(z.x, z.z, lift or 1)
end

-- Прямоугольник зоны → замкнутая ломаная
local function rectLine(toWorld, zone, color)
  local hw, hh = zone.w / 2, zone.h / 2
  local corners = {
    {zone.x - hw, zone.z - hh}, {zone.x + hw, zone.z - hh},
    {zone.x + hw, zone.z + hh}, {zone.x - hw, zone.z + hh},
    {zone.x - hw, zone.z - hh},
  }
  local pts = {}
  for _, c in ipairs(corners) do table.insert(pts, toWorld(c[1], c[2])) end
  return {points = pts, color = color, thickness = 0.06}
end

-- Линии всех зон. Вызывается при каждой загрузке.
function Board.drawLines()
  local lines = {}
  local gold = {0.83, 0.69, 0.22}
  for _, s in ipairs(Data.seats) do
    local col = s.color
    local seatColor = Color and Color.fromString and Color.fromString(col) or {1, 1, 1}
    for _, zone in ipairs(Data.layout.seat_zones) do
      table.insert(lines, rectLine(function(x, z)
        return Board.seatToWorld(col, x, z, 0.02)
      end, zone, seatColor))
    end
  end
  for _, zone in ipairs(Data.layout.center_zones) do
    table.insert(lines, rectLine(function(x, z)
      return Board.centerToWorld(x, z, 0.02)
    end, zone, gold))
  end
  Global.setVectorLines(lines)
end

-- 3D-текст, лежащий на столе
local function spawnText(pos, rotY, text, size, tags, callback)
  spawnObject({
    type = "3DText",
    position = pos,
    rotation = {90, rotY, 0},
    callback_function = function(o)
      o.TextTool.setValue(text)
      o.TextTool.setFontSize(size)
      o.setLock(true)
      for _, t in ipairs(tags) do o.addTag(t) end
      if callback then callback(o) end
    end,
  })
end

local function destroyTagged(tag)
  for _, o in ipairs(getObjectsWithTag(tag)) do o.destruct() end
end

-- Подписи зон и планшеты мест. Пересоздаются, только если раскладка
-- в data/layout.json изменилась (иначе остаются из сохранения).
function Board.build(force)
  if not force and S.layout_version == Data.layout_version then
    Board.refreshAll()
    return
  end
  destroyTagged(Board.TAG)
  destroyTagged(Board.TAG_SEAT)
  S.board_guids = {}

  for _, s in ipairs(Data.seats) do
    local col = s.color
    local rot = Board.seatRot(col)
    for _, zone in ipairs(Data.layout.seat_zones) do
      -- подпись у ближнего к игроку края зоны
      local pos = Board.seatToWorld(col, zone.x, zone.z - zone.h / 2 - 0.35, 0.05)
      spawnText(pos, rot, zone.label, 22, {Board.TAG})
    end
    local sb = Data.layout.seat_board
    spawnText(Board.seatToWorld(col, sb.x, sb.z, 0.05), rot, Board.seatText(col), 26,
      {Board.TAG_SEAT}, function(o) S.board_guids[col] = o.getGUID() end)
  end
  for _, zone in ipairs(Data.layout.center_zones) do
    local pos = Board.centerToWorld(zone.x, zone.z - zone.h / 2 - 0.35, 0.05)
    spawnText(pos, 0, zone.label, 22, {Board.TAG})
  end
  S.layout_version = Data.layout_version
end

-- Текст планшета: открытые всем значения игрока
function Board.seatText(color)
  local p = S.players[color]
  local seat = Data.seat[color]
  if not (p and p.res) then
    return seat.name .. " — место свободно"
  end
  local cls = p.class and Data.class[p.class]
  local head = Seats.name(color) .. (cls and (" — " .. cls.name) or "")
  local vals = {}
  for _, r in ipairs(Data.resources) do
    if Res.visibleToAll(color, r.id) then
      table.insert(vals, r.short .. " " .. Res.get(color, r.id))
    end
  end
  local text = head .. "\n" .. table.concat(vals, " · ")
  local left, rid = Res.toThrone(color)
  if left then
    if Res.visibleToAll(color, rid) then
      text = text .. "\nДо трона: " .. left
    else
      text = text .. "\nДо трона: скрыто"
    end
  end
  return text
end

function Board.refreshSeat(color)
  local guid = S.board_guids[color]
  local o = guid and getObjectFromGUID(guid)
  if o and o.TextTool then o.TextTool.setValue(Board.seatText(color)) end
end

function Board.refreshAll()
  for _, s in ipairs(Data.seats) do Board.refreshSeat(s.color) end
end
