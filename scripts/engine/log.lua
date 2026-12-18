-- Лог партии (ТЗ раздел 8).
-- Два лога:
--   общий  — виден всем во время игры, без скрытых значений;
--   полный — со всеми значениями, открывается кнопкой «Конец партии».
-- Каждая запись: Log.add(текст_для_всех, полный_текст).
Log = {}

Log.TAB_PUBLIC = "Лог партии"
Log.TAB_FULL = "Полный лог"

-- [К3·Х2] во время партии, [Подготовка] до первого хода
function Log.prefix()
  if Util.int(S.round) == 0 then return "[Подготовка]" end
  return string.format("[К%d·Х%d]", Util.int(S.round), Util.int(S.turn))
end

-- «Петя (Генерал)»
function Log.who(color)
  local p = S.players[color]
  local name = Seats.name(color)
  if p and p.class and Data.class[p.class] then
    return name .. " (" .. Data.class[p.class].name .. ")"
  end
  return name
end

function Log.add(public, full)
  local pre = Log.prefix()
  table.insert(S.log_public, pre .. " " .. public)
  table.insert(S.log_full, pre .. " " .. (full or public))
  printToAll(pre .. " " .. public, {0.86, 0.80, 0.68})
  Log.refreshNotebook()
end

-- Запись только в полный лог (рассуждения ботов и т.п.)
function Log.private(full)
  table.insert(S.log_full, Log.prefix() .. " " .. full)
end

-- Строки шапки (дата, игроки, классы, стартовые значения) — без префикса
function Log.header(line)
  table.insert(S.log_header, line)
  Log.refreshNotebook()
end

local function findTab(title)
  for _, t in ipairs(Notes.getNotebookTabs() or {}) do
    if t.title == title then return t.index end
  end
  return nil
end

local function writeTab(title, body)
  local idx = findTab(title)
  if idx then
    Notes.editNotebookTab({index = idx, title = title, body = body, color = "Grey"})
  else
    Notes.addNotebookTab({title = title, body = body, color = "Grey"})
  end
end

function Log.publicText()
  local parts = {}
  for _, l in ipairs(S.log_header) do table.insert(parts, l) end
  for _, l in ipairs(S.log_public) do table.insert(parts, l) end
  return table.concat(parts, "\n")
end

-- Общий лог — во вкладке блокнота TTS, оттуда его можно скопировать целиком
function Log.refreshNotebook()
  writeTab(Log.TAB_PUBLIC, Log.publicText())
end

-- Итог в конце полного лога: ресурсы всех игроков
function Log.footer()
  local lines = {"", "Итог партии:"}
  for _, color in ipairs(S.order or {}) do
    local p = S.players[color]
    if p and p.res then
      local vals = {}
      for _, r in ipairs(Data.resources) do
        table.insert(vals, r.short .. " " .. Util.int(p.res[r.id]))
      end
      table.insert(lines, "— " .. Log.who(color) .. ": " .. table.concat(vals, ", ") .. ".")
    end
  end
  table.insert(lines, "")
  table.insert(lines, Codex.text())
  return lines
end

-- Полный лог: шапка + все записи со скрытыми значениями + итог
function Log.exportFull()
  local parts = {}
  for _, l in ipairs(S.log_header) do table.insert(parts, l) end
  for _, l in ipairs(S.log_full) do table.insert(parts, l) end
  for _, l in ipairs(Log.footer()) do table.insert(parts, l) end
  local body = table.concat(parts, "\n")
  writeTab(Log.TAB_FULL, body)
  return body
end
