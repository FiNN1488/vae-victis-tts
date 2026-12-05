-- Общие помощники. Никаких правил игры здесь нет.
Util = {}

-- Список -> таблица по полю id
function Util.byId(list)
  local m = {}
  for _, v in ipairs(list or {}) do m[v.id] = v end
  return m
end

function Util.contains(list, value)
  for _, v in ipairs(list or {}) do
    if v == value then return true end
  end
  return false
end

-- Целое число (JSON в TTS отдаёт числа как дробные)
function Util.int(x)
  return math.floor((tonumber(x) or 0) + 0.5)
end

-- "#c0392b" -> {r, g, b} в долях от 1
function Util.hexToColor(hex)
  local h = (hex or "#ffffff"):gsub("#", "")
  return {
    tonumber(h:sub(1, 2), 16) / 255,
    tonumber(h:sub(3, 4), 16) / 255,
    tonumber(h:sub(5, 6), 16) / 255,
  }
end

-- Безопасная дата (на случай, если os недоступен)
function Util.now()
  local ok, s = pcall(function() return os.date("%d.%m.%Y %H:%M") end)
  if ok and s then return s end
  return "дата неизвестна"
end

-- Экранирование текста для XML интерфейса TTS
function Util.xml(s)
  s = tostring(s or "")
  s = s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;")
  return s
end
