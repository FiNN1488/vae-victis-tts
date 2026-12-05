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

-- Личная панель одного цвета
local function playerPanel(color)
  local seat = Data.seat[color]
  local p = S.players[color] or {}
  local rows = {}
  table.insert(rows, string.format(
    '<Text id="pt_%s" fontSize="18" fontStyle="Bold" color="#d4af37">%s</Text>',
    color, esc(UIx.panelTitle(color))))

  -- выбор класса: только до начала партии
  local classBtns = {}
  for _, cl in ipairs(Data.classes) do
    table.insert(classBtns, string.format(
      '<Button id="c_%s_%s" onClick="vvClassBtn" textColor="%s" fontSize="13">%s</Button>',
      color, cl.id, cl.color, esc(cl.name)))
  end
  table.insert(rows, string.format(
    '<HorizontalLayout id="cl_%s" active="%s" spacing="3" preferredHeight="30">%s</HorizontalLayout>',
    color, tostring(not S.started), table.concat(classBtns)))

  for _, r in ipairs(Data.resources) do
    local value = p.res and tostring(Res.get(color, r.id)) or "—"
    table.insert(rows, string.format([[
<HorizontalLayout spacing="4" preferredHeight="30">
  <Text alignment="MiddleLeft" preferredWidth="190" color="%s">%s%s</Text>
  <Button id="b_%s_%s_m" onClick="vvResBtn" preferredWidth="34">−</Button>
  <Text id="v_%s_%s" preferredWidth="44" fontSize="18" fontStyle="Bold">%s</Text>
  <Button id="b_%s_%s_p" onClick="vvResBtn" preferredWidth="34">+</Button>
</HorizontalLayout>]],
      r.hidden and "#e8c872" or "#e6dcc8", esc(r.name), r.hidden and " (скрыто)" or "",
      color, r.id, color, r.id, esc(value), color, r.id))
  end
  table.insert(rows, txt("pthr_" .. color, UIx.throneLine(color), 'fontSize="14" color="#bfb39b"'))

  return string.format([[
<Panel id="pp_%s" visibility="%s" rectAlignment="LowerRight" offsetXY="-12 150"
       width="360" height="330" color="rgba(0.10,0.08,0.06,0.92)" outline="#d4af37" outlineSize="1 1">
  <VerticalLayout padding="10 10 8 8" spacing="4" childForceExpandHeight="false">%s</VerticalLayout>
</Panel>]], color, color, table.concat(rows, "\n"))
end

function UIx.panelTitle(color)
  local p = S.players[color]
  local seat = Data.seat[color]
  if p and p.class then
    return "Вы: " .. Data.class[p.class].name .. " (" .. seat.name .. ")"
  end
  if S.started then return "Вы не участвуете в этой партии" end
  return "Выберите класс (" .. seat.name .. ")"
end

function UIx.throneLine(color)
  local left = Res.toThrone(color)
  if not left then return "" end
  return "До трона (" .. Data.rules.throne_threshold .. "): " .. left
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
<Panel id="vvSummary" active="true" rectAlignment="UpperLeft" offsetXY="12 -50" width="%d" height="200"
       color="rgba(0.10,0.08,0.06,0.92)" outline="#d4af37" outlineSize="1 1">
  <VerticalLayout padding="10 10 6 6" spacing="2" childForceExpandHeight="false">%s</VerticalLayout>
</Panel>]], width, table.concat(rows, "\n"))
end

-- Кнопки ведущего: видны всем, но нажать может только хозяин стола
local function hostPanel()
  return [[
<Panel id="vvHost" rectAlignment="UpperRight" offsetXY="-12 -12" width="200" height="140"
       color="rgba(0.10,0.08,0.06,0.85)">
  <VerticalLayout padding="6 6 6 6" spacing="4">
    <Button id="vvStart" onClick="vvStartBtn" fontSize="15">Начать партию</Button>
    <Button id="vvEnd" onClick="vvEndBtn" fontSize="15">Конец партии</Button>
    <Button id="vvRebuild" onClick="vvRebuildBtn" fontSize="13">Перерисовать стол</Button>
  </VerticalLayout>
</Panel>]]
end

function UIx.xml()
  local parts = {'<Defaults><Text color="#e6dcc8" fontSize="15" alignment="MiddleCenter"/>'
    .. '<Button colors="#3a2e22|#5a4632|#2b2118|#222222" textColor="#e6dcc8"/></Defaults>'}
  table.insert(parts, summaryPanel())
  table.insert(parts, hostPanel())
  for _, s in ipairs(Data.seats) do table.insert(parts, playerPanel(s.color)) end
  return table.concat(parts, "\n")
end

function UIx.build()
  UI.setXml(UIx.xml())
end

-- Обновить личную панель игрока
function UIx.refreshPlayer(color)
  UI.setValue("pt_" .. color, UIx.panelTitle(color))
  for _, r in ipairs(Data.resources) do
    local p = S.players[color]
    UI.setValue("v_" .. color .. "_" .. r.id, (p and p.res) and tostring(Res.get(color, r.id)) or "—")
  end
  UI.setValue("pthr_" .. color, UIx.throneLine(color))
  UI.setAttribute("cl_" .. color, "active", tostring(not S.started))
end

function UIx.refreshSummary()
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
end
