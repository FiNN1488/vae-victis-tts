-- Главный скрипт стола «Горе Побеждённым».
-- Модули из scripts/engine и данные VV_DATA вклеиваются выше этого файла
-- при сборке (tools/build_save/build_save.py).

function onLoad(saved)
  Data.init(VV_DATA)
  S = nil
  if saved and saved ~= "" then
    local ok, decoded = pcall(JSON.decode, saved)
    if ok and type(decoded) == "table" and decoded.version then S = decoded end
  end
  S = S or State.new()
  S.players = S.players or {}
  S.board_guids = S.board_guids or {}

  Board.drawLines()
  Board.build(false)
  UIx.build()
  Log.refreshNotebook()
end

function onSave()
  return JSON.encode(S)
end

-- Кто-то сел или пересел: обновить имена в сводке и на планшетах
function onPlayerChangeColor(color)
  UIx.refreshSummary()
  Board.refreshAll()
end

---------------------------------------------------------------------------
-- Обработчики кнопок интерфейса (имена указаны в XML, см. engine/ui.lua)
---------------------------------------------------------------------------

-- id вида b_<цвет>_<ресурс>_<m|p>
function vvResBtn(player, value, id)
  local color, rid, dir = id:match("^b_(%a+)_(%a+)_([mp])$")
  if not color then return end
  if player.color ~= color then
    Seats.tell(player, "Это не ваша панель.")
    return
  end
  if not (S.players[color] and S.players[color].res) then
    Seats.tell(player, "Ресурсы появятся, когда начнётся партия.")
    return
  end
  local old, new = Res.change(color, rid, dir == "p" and 1 or -1, "ручная правка")
  if old == new and dir == "m" then
    Seats.tell(player, "Меньше нуля нельзя.")
  end
end

-- id вида c_<цвет>_<класс>
function vvClassBtn(player, value, id)
  local color, classId = id:match("^c_(%a+)_(%a+)$")
  if color then Setup.chooseClass(player, color, classId) end
end

-- Сводку каждый скрывает и открывает для себя
local summaryHidden = {}
function vvSummaryBtn(player, value, id)
  summaryHidden[player.color] = not summaryHidden[player.color]
  local show = {}
  for _, c in ipairs(Player.getAvailableColors and Player.getAvailableColors() or {}) do
    if not summaryHidden[c] then table.insert(show, c) end
  end
  for _, c in ipairs({"Grey", "Black"}) do
    if not summaryHidden[c] then table.insert(show, c) end
  end
  if #show == 0 then
    UI.setAttribute("vvSummary", "active", "false")   -- пустая видимость = «всем»
  else
    UI.setAttribute("vvSummary", "visibility", table.concat(show, "|"))
    UI.setAttribute("vvSummary", "active", "true")
  end
end

function vvStartBtn(player) Setup.start(player) end
function vvEndBtn(player) Setup.finish(player) end

function vvRebuildBtn(player)
  if not player.host then
    Seats.tell(player, "Перерисовать стол может только хозяин стола.")
    return
  end
  Board.drawLines()
  Board.build(true)
  UIx.build()
end
