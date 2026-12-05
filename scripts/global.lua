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
  S.token_bases = S.token_bases or {}
  S.token_stacks = S.token_stacks or {}
  S.patrons = S.patrons or {}
  S.token_zones = S.token_zones or {}

  Board.drawLines()
  Board.build(false)
  UIx.build()
  Tokens.restore()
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

-- Живые жетоны: взяли и положили рукой (engine/tokens.lua)
function onObjectPickUp(playerColor, obj)
  if S and S.started then Tokens.onPickUp(playerColor, obj) end
end

function onObjectDrop(playerColor, obj)
  if S and S.started then Tokens.onDrop(playerColor, obj) end
end

-- Кнопки на подставках жетонов (engine/tokens.lua)
function vvTokenMinus(obj, playerColor) Tokens.click(obj, playerColor, -1) end
function vvTokenPlus(obj, playerColor) Tokens.click(obj, playerColor, 1) end
function vvTokenNoop() end
function vvTokenTake(obj, playerColor) Tokens.take(obj, playerColor) end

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
