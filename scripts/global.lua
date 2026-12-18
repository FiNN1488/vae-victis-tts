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
  S.pending = S.pending or {}
  S.permanents = S.permanents or {}
  S.codex = S.codex or {}

  Board.drawLines()
  Board.build(false)
  UIx.build()
  Tokens.restore()
  Play.restore()
  Fx.restoreButtons()
  Log.refreshNotebook()
  if S.started then
    Codex.layout()
    Throne.refreshMarker()
    War.resume()
    Vote.resume()
    Bots.resume()
  end
end

function onSave()
  return JSON.encode(S)
end

-- Кто-то сел или пересел: обновить имена в сводке и на планшетах
function onPlayerChangeColor(color)
  UIx.refreshSummary()
  Board.refreshAll()
  if S.started then Tokens.refreshHidden() end
end

---------------------------------------------------------------------------
-- Обработчики кнопок интерфейса (имена указаны в XML, см. engine/ui.lua)
---------------------------------------------------------------------------

-- Живые жетоны (engine/tokens.lua) и карты, вытащенные из руки (engine/play.lua)
function onObjectPickUp(playerColor, obj)
  if not (S and S.started and not S.ended) then return end
  Tokens.onPickUp(playerColor, obj)
  Play.onPickUp(playerColor, obj)
end

-- Перевернули карту (F): раскрытие заговора (engine/play.lua)
function onObjectRotate(obj, spin, flip, playerColor, oldSpin, oldFlip)
  if not (S and S.started and not S.ended) then return end
  Play.onRotate(playerColor, obj, flip, oldFlip)
end

function onObjectDrop(playerColor, obj)
  if not (S and S.started and not S.ended) then return end
  Tokens.onDrop(playerColor, obj)
  Play.onDrop(playerColor, obj)
end

-- Ход (engine/turn.lua) и окна вопросов (engine/ui.lua)
function vvEndTurnBtn(player) Turn.finish(player, false) end
function vvSkipBtn(player) Turn.finish(player, true) end
function vvZeroBtn(player) Setup.toggleZeroPrice(player) end
function vvChangerBtn(player) Changer.toggle(player) end
function vvBuyBtn(player) Changer.buy(player) end
function vvSeatBtn(player) Seats.changeSeat(player) end
function vvBotsBtn(player) Bots.menu(player) end

-- Кнопки на лежащих постоянных картах (engine/fx.lua)
function vvCardBtn1(obj, playerColor) Fx.button(obj, playerColor, 1) end
function vvCardBtn2(obj, playerColor) Fx.button(obj, playerColor, 2) end
function vvCardBtn3(obj, playerColor) Fx.button(obj, playerColor, 3) end

-- id вида dlg_<цвет>_<номер кнопки>
function vvDlgBtn(player, value, id)
  local color, i = id:match("^dlg_(%a+)_(%d+)$")
  if color then UIx.answer(player, color, tonumber(i)) end
end

-- Поле ввода текста в окне вопроса: id вида dlgin_<цвет>
function vvDlgText(player, value, id)
  local color = id and id:match("^dlgin_(%a+)$")
  if color and player.color == color then UIx.typed(color, value) end
end

-- Трон и Кодекс (engine/throne.lua, engine/codex.lua)
function vvClaimBtn(player) Throne.claimBtn(player) end
function vvCodexBtn(player) Codex.menu(player) end
function vvThroneHostBtn(player) Throne.hostMenu(player) end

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
