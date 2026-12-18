-- Экранный интерфейс (ТЗ 6.2).
-- Личная панель каждого цвета видна только игроку этого цвета: там его
-- шесть ресурсов с кнопками ±1 и выбор класса до начала партии.
-- «Сводка стола» видна всем: Склонности и сколько кому до трона.
-- Названия модуля UIx, чтобы не путать со встроенным UI в TTS.
UIx = {}

local esc = Util.xml

-- Цвет надписи класса
local function classColor(classId)
  local c = classId and Data.class[classId]
  return c and c.color or "#e6dcc8"
end

local function txt(id, value, extra)
  return string.format('<Text id="%s" %s>%s</Text>', id, extra or "", esc(value))
end

-- Личная панель цвета: выбор класса до начала партии.
-- После начала она прячется — ресурсы показывают жетоны на столе.
local function playerPanel(color)
  local classBtns = {}
  for _, cl in ipairs(Data.classes) do
    table.insert(classBtns, string.format(
      '<Button id="c_%s_%s" onClick="vvClassBtn" textColor="%s" fontSize="14">%s</Button>',
      color, cl.id, cl.color, esc(cl.name)))
  end
  return string.format([[
<Panel id="pp_%s" visibility="%s" active="%s" rectAlignment="LowerRight" offsetXY="-12 150"
       width="520" height="96" color="rgba(0.10,0.08,0.06,0.92)" outline="#d4af37" outlineSize="1 1">
  <VerticalLayout padding="10 10 8 8" spacing="6">
    <Text id="pt_%s" fontSize="18" fontStyle="Bold" color="#d4af37">%s</Text>
    <HorizontalLayout spacing="4">%s</HorizontalLayout>
  </VerticalLayout>
</Panel>]], color, color, tostring(not S.started), color, esc(UIx.panelTitle(color)), table.concat(classBtns))
end

function UIx.panelTitle(color)
  local p = S.players[color]
  local seat = Data.seat[color]
  if p and p.class then
    return "Ваш класс: " .. Data.class[p.class].name .. " (" .. seat.name .. ") — можно сменить до начала"
  end
  if S.started then return "Вы не участвуете в этой партии" end
  return "Выберите класс (" .. seat.name .. ")"
end

-- Колонки сводки
local function summaryColumns()
  local cols = {{id = "name", title = "Игрок", w = 130}, {id = "class", title = "Класс", w = 100}}
  for _, r in ipairs(Data.resources) do
    if not r.hidden then table.insert(cols, {id = r.id, title = r.short, w = 90}) end
  end
  table.insert(cols, {id = "wealth", title = Data.res.wealth.short, w = 85})
  table.insert(cols, {id = "throne", title = "До " .. Data.rules.throne_threshold, w = 70})
  return cols
end

-- Значение ячейки сводки
function UIx.summaryCell(color, colId)
  local p = S.players[color]
  if colId == "name" then return Seats.name(color) end
  if not (p and p.class) then return colId == "class" and "—" or "" end
  if colId == "class" then return Data.class[p.class].name end
  if colId == "throne" then
    local left, rid = Res.toThrone(color)
    if not left then return "" end
    return Res.visibleToAll(color, rid) and tostring(left) or "скрыто"
  end
  if not p.res then return "" end
  if Res.visibleToAll(color, colId) then return tostring(Res.get(color, colId)) end
  return "скрыто"
end

local function summaryPanel()
  local cols = summaryColumns()
  local head = {}
  for _, c in ipairs(cols) do
    table.insert(head, string.format(
      '<Text preferredWidth="%d" fontStyle="Bold" color="#d4af37">%s</Text>', c.w, esc(c.title)))
  end
  local rows = {string.format('<HorizontalLayout preferredHeight="24">%s</HorizontalLayout>', table.concat(head))}
  for _, s in ipairs(Data.seats) do
    local cells = {}
    for _, c in ipairs(cols) do
      table.insert(cells, string.format('<Text id="s_%s_%s" preferredWidth="%d">%s</Text>',
        s.color, c.id, c.w, esc(UIx.summaryCell(s.color, c.id))))
    end
    table.insert(rows, string.format(
      '<HorizontalLayout id="sr_%s" preferredHeight="24" active="%s">%s</HorizontalLayout>',
      s.color, tostring(S.players[s.color] ~= nil), table.concat(cells)))
  end
  local width = 20
  for _, c in ipairs(cols) do width = width + c.w end
  return string.format([[
<Button id="vvSummaryToggle" onClick="vvSummaryBtn" rectAlignment="UpperLeft" offsetXY="12 -12"
        width="170" height="32" fontSize="15">Сводка стола</Button>
<Panel id="vvSummary" active="true" rectAlignment="UpperLeft" offsetXY="12 -50" width="%d" height="%d"
       color="rgba(0.10,0.08,0.06,0.92)" outline="#d4af37" outlineSize="1 1">
  <VerticalLayout padding="10 10 6 6" spacing="2" childForceExpandHeight="false" childAlignment="UpperLeft">%s</VerticalLayout>
</Panel>]], width, UIx.summaryHeight(), table.concat(rows, "\n"))
end

-- Кнопки ведущего: видны всем, но нажать может только хозяин стола.
-- Панель стоит справа посередине: правый верхний угол занимает список игроков TTS
-- (там меню «Изменить цвет») — раньше панель его закрывала.
function UIx.zeroLabel()
  return "«Цена нуля»: " .. (S.zero_price and "вкл" or "выкл")
end

local function hostPanel()
  return string.format([[
<Panel id="vvHost" rectAlignment="MiddleRight" offsetXY="-12 80" width="210" height="390"
       color="rgba(0.10,0.08,0.06,0.85)">
  <VerticalLayout padding="6 6 6 6" spacing="4">
    <Button id="vvStart" onClick="vvStartBtn" fontSize="15">Начать партию</Button>
    <Button id="vvZero" onClick="vvZeroBtn" fontSize="14" tooltip="Правило игры (ТЗ 2.1): в начале хода −1 Влияния за каждую Склонность на нуле. Выключить можно до начала партии — если стол играет по закону, который её отменил.">%s</Button>
    <Button id="vvChanger" onClick="vvChangerBtn" fontSize="14" tooltip="Убрать Менялу может только закон Победителя (ТЗ 2.5.2): нет обмена карт и платного добора.">%s</Button>
    <Button id="vvThroneHost" onClick="vvThroneHostBtn" fontSize="14" tooltip="Ручная правка трона: посадить игрока или снять Победителя (итог войны, пока она ведётся вручную, и исправление ошибок).">Трон вручную</Button>
    <Button id="vvSkip" onClick="vvSkipBtn" fontSize="14" tooltip="Если игрок отошёл: закончить ход за него">Передать ход</Button>
    <Button id="vvBots" onClick="vvBotsBtn" fontSize="14" tooltip="Посадить ботов на свободные места, пауза и скорость ботов">Боты</Button>
    <Button id="vvSeat" onClick="vvSeatBtn" fontSize="14" tooltip="Пересесть на свободное место — удобно проверять игру за нескольких игроков">Пересесть</Button>
    <Button id="vvEnd" onClick="vvEndBtn" fontSize="15">Конец партии</Button>
    <Button id="vvRebuild" onClick="vvRebuildBtn" fontSize="13">Перерисовать стол</Button>
  </VerticalLayout>
</Panel>]], esc(UIx.zeroLabel()), esc(Changer.label()))
end

-- Надпись на кнопке: в TTS у кнопки это атрибут text (UI.setValue её не меняет —
-- проверено в игре 05.12.2026)
function UIx.setButtonText(id, text)
  UI.setAttribute(id, "text", text)
end

function UIx.refreshHost()
  UIx.setButtonText("vvZero", UIx.zeroLabel())
  UIx.setButtonText("vvChanger", Changer.label())
end

---------------------------------------------------------------------------
-- Чей ход и кнопка «Ход окончен» (видна только тому, кто ходит)
---------------------------------------------------------------------------
function UIx.turnText()
  if not (S.started and not S.ended and S.current) then return "" end
  local t = string.format("Круг %d · Ходит: %s", Util.int(S.round), Log.who(S.current))
  if S.winner then t = t .. " · Трон: " .. Seats.name(S.winner) end
  return t
end

local function turnActive()
  return S.started and not S.ended and S.current ~= nil
end

local function turnPanel()
  return string.format([[
<Panel id="vvTurn" active="%s" rectAlignment="UpperCenter" offsetXY="0 -90" width="720" height="84"
       color="rgba(0.10,0.08,0.06,0.88)" outline="#d4af37" outlineSize="1 1">
  <VerticalLayout padding="8 8 6 6" spacing="4">
    <Text id="vvTurnText" fontSize="18" fontStyle="Bold" color="#d4af37">%s</Text>
    <HorizontalLayout spacing="6" preferredHeight="34">
      <Button id="vvEndTurn" onClick="vvEndTurnBtn" visibility="%s" fontSize="16">Ход окончен</Button>
      <Button id="vvBuy" onClick="vvBuyBtn" visibility="%s" fontSize="14" tooltip="Добор сверх бесплатной карты. Сдать карту Меняле — перетащите её на «Менялу»; продать — в «Коробку».">%s</Button>
      <Button id="vvClaim" onClick="vvClaimBtn" visibility="%s" fontSize="14" tooltip="Претензия на трон: 30 и больше ресурса своего класса (ТЗ 2.6). Сядете в начале следующего своего хода.">Претензия на трон</Button>
      <Button id="vvCodex" onClick="vvCodexBtn" fontSize="14" tooltip="Законы Кодекса по порядку; Победитель здесь выносит закон на голосование и отменяет законы.">Кодекс</Button>
    </HorizontalLayout>
  </VerticalLayout>
</Panel>]], tostring(turnActive()), esc(UIx.turnText()), S.current or "Black", S.current or "Black", esc(UIx.buyLabel()), S.current or "Black")
end

-- Надпись кнопки платного добора у Менялы (ТЗ 2.5.2)
function UIx.buyLabel()
  if S.changer_off then return "Менялы нет" end
  local ch = Data.rules.changer or {}
  return string.format("Купить карту — %d %s", Util.int(ch.paid_draw_cost or 3),
    Data.res[ch.paid_draw_resource or Data.rules.universal_resource].short)
end

function UIx.refreshTurn()
  UI.setAttribute("vvTurn", "active", tostring(turnActive()))
  UI.setValue("vvTurnText", UIx.turnText())
  if S.current then
    UI.setAttribute("vvEndTurn", "visibility", S.current)
    UI.setAttribute("vvBuy", "visibility", S.current)
    UI.setAttribute("vvClaim", "visibility", S.current)
  end
  UIx.setButtonText("vvBuy", UIx.buyLabel())
end

---------------------------------------------------------------------------
-- Окно вопроса игроку (оплата, выбор карты). Видно только этому игроку.
-- Ответ приходит в callback номером выбранной кнопки.
---------------------------------------------------------------------------
UIx.DLG_MAX = 10
local dialogs = {}   -- [цвет] = callback (окна не переживают перезагрузку)
-- Окна не теряются: если игроку задают новый вопрос, пока открыт старый
-- (например, он платит за «Лобби», не успев проголосовать), старый ждёт
-- в стопке и возвращается, когда новый закрыт.
local shown = {}     -- [цвет] = {show = функция показа, valid = ещё нужен ли ответ}
local askSeq = {}    -- [цвет] = номер последнего окна (бот отвечает только на своё, ещё открытое)
local textAsk = {}   -- [цвет] = true: открыто окно с полем для текста
local waiting = {}   -- [цвет] = стопка таких окон

local function dialogPanel(color)
  local btns = {}
  for i = 1, UIx.DLG_MAX do
    table.insert(btns, string.format(
      '<Button id="dlg_%s_%d" onClick="vvDlgBtn" active="false" fontSize="15" preferredHeight="34"> </Button>', color, i))
  end
  return string.format([[
<Panel id="dlg_%s" visibility="%s" active="false" rectAlignment="LowerCenter" offsetXY="0 300"
       width="580" height="200" color="rgba(0.10,0.08,0.06,0.95)" outline="#d4af37" outlineSize="2 2">
  <VerticalLayout padding="12 12 10 10" spacing="6" childForceExpandHeight="false">
    <Text id="dlgt_%s" fontSize="17" color="#d4af37" preferredHeight="48"> </Text>
    <InputField id="dlgin_%s" onEndEdit="vvDlgText" active="false" lineType="MultiLineNewline"
                fontSize="15" preferredHeight="90" characterLimit="400"
                placeholder="Текст закона…"></InputField>
    %s
  </VerticalLayout>
</Panel>]], color, color, color, color, table.concat(btns, "\n    "))
end

-- reshow — как показать окно снова (по умолчанию — тем же вызовом);
-- valid() — нужен ли ещё ответ (голос в законченном голосовании — уже нет)
function UIx.ask(color, title, options, callback, reshow, valid)
  if dialogs[color] and shown[color] then
    waiting[color] = waiting[color] or {}
    table.insert(waiting[color], shown[color])
  end
  dialogs[color] = callback
  shown[color] = {show = reshow or function() UIx.ask(color, title, options, callback, nil, valid) end, valid = valid}
  UI.setAttribute("dlgin_" .. color, "active", "false")
  UI.setValue("dlgt_" .. color, title)
  for i = 1, UIx.DLG_MAX do
    local id = "dlg_" .. color .. "_" .. i
    UI.setAttribute(id, "active", tostring(options[i] ~= nil))
    if options[i] then UIx.setButtonText(id, options[i]) end
  end
  UI.setAttribute("dlg_" .. color, "height", tostring(80 + 40 * math.min(#options, UIx.DLG_MAX)))
  UI.setAttribute("dlg_" .. color, "active", "true")
  textAsk[color] = nil
  askSeq[color] = (askSeq[color] or 0) + 1
  -- место ведёт бот: он ответит сам (engine/bots.lua)
  if Bots and Bots.is(color) then Bots.onAsk(color, title, options, askSeq[color]) end
end

-- Номер открытого окна игрока (nil — окна нет)
function UIx.askId(color)
  if not dialogs[color] then return nil end
  return askSeq[color]
end

-- Открыто ли окно с полем для текста
function UIx.isTextAsk(color)
  return textAsk[color] == true and dialogs[color] ~= nil
end

-- Окно с полем для текста (текст закона). Ответ — cb(текст) или cb(nil) при отмене.
-- Текст приходит из поля событием onEndEdit (vvDlgText) и хранится до нажатия «Готово».
local typed = {}   -- [цвет] = текст из поля ввода

function UIx.typed(color, value)
  typed[color] = value
end

function UIx.askText(color, title, callback, initial)
  typed[color] = initial or ""
  UIx.ask(color, title, {"Готово", "Отмена"}, function(i)
    local t = (typed[color] or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if i == 1 and t == "" then
      Seats.tell(Player[color], "Сначала впишите текст в поле, потом нажмите «Готово».")
      return UIx.askText(color, title, callback, initial)
    end
    callback(i == 1 and t or nil)
  end, function() UIx.askText(color, title, callback, typed[color]) end)
  UI.setValue("dlgin_" .. color, initial or "")
  UI.setAttribute("dlgin_" .. color, "text", initial or "")
  UI.setAttribute("dlgin_" .. color, "active", "true")
  UI.setAttribute("dlg_" .. color, "height", "260")
  textAsk[color] = true
end

-- Открыто ли у игрока окно вопроса
function UIx.hasDialog(color)
  return dialogs[color] ~= nil
end

local function hide(color)
  dialogs[color] = nil
  textAsk[color] = nil
  shown[color] = nil
  UI.setAttribute("dlg_" .. color, "active", "false")
end

-- Вернуть отложенное окно, если сейчас ничего не открыто
local function restore(color)
  if dialogs[color] then return end
  local st = waiting[color] or {}
  while #st > 0 do
    local w = table.remove(st)
    if not w.valid or w.valid() then return w.show() end
  end
end

-- Убрать окна, ответ на которые больше не нужен (закончилось голосование)
function UIx.prune(color)
  local cur = shown[color]
  if cur and cur.valid and not cur.valid() then
    hide(color)
    restore(color)
  end
end

-- Новый ход: отложенные окна прошлых ходов больше не ждут
function UIx.dropWaiting()
  waiting = {}
end

function UIx.closeDialog(color)
  hide(color)
  restore(color)
end

-- Закрыть все окна игрока, в том числе отложенные
function UIx.clearDialogs(color)
  waiting[color] = nil
  hide(color)
end

function UIx.answer(player, color, i)
  if player.color ~= color then return end
  local cb = dialogs[color]
  hide(color)
  if cb then cb(i) end
  restore(color)
end

function UIx.xml()
  local parts = {'<Defaults><Text color="#e6dcc8" fontSize="15" alignment="MiddleCenter"/>'
    .. '<Button colors="#3a2e22|#5a4632|#2b2118|#222222" textColor="#e6dcc8"/></Defaults>'}
  table.insert(parts, summaryPanel())
  table.insert(parts, hostPanel())
  table.insert(parts, turnPanel())
  for _, s in ipairs(Data.seats) do
    table.insert(parts, playerPanel(s.color))
    table.insert(parts, dialogPanel(s.color))
  end
  return table.concat(parts, "\n")
end

function UIx.build()
  UI.setXml(UIx.xml())
end

-- Обновить личную панель игрока
function UIx.refreshPlayer(color)
  UI.setValue("pt_" .. color, UIx.panelTitle(color))
  UI.setAttribute("pp_" .. color, "active", tostring(not S.started))
end

-- Высота сводки: заголовок + строка на каждого игрока
function UIx.summaryHeight()
  local n = 0
  for _, s in ipairs(Data.seats) do
    if S.players[s.color] then n = n + 1 end
  end
  return 40 + 26 * math.max(n, 1)
end

function UIx.refreshSummary()
  UI.setAttribute("vvSummary", "height", tostring(UIx.summaryHeight()))
  local cols = summaryColumns()
  for _, s in ipairs(Data.seats) do
    UI.setAttribute("sr_" .. s.color, "active", tostring(S.players[s.color] ~= nil))
    for _, c in ipairs(cols) do
      UI.setValue("s_" .. s.color .. "_" .. c.id, UIx.summaryCell(s.color, c.id))
    end
  end
end

function UIx.refreshAll()
  for _, s in ipairs(Data.seats) do UIx.refreshPlayer(s.color) end
  UIx.refreshSummary()
  UIx.refreshTurn()
end
