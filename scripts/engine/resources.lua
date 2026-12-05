-- Учёт шести ресурсов (ТЗ 2.1, 6.2).
-- Ни один ресурс не опускается ниже 0. Любое изменение пишется в лог.
Res = {}

function Res.get(color, rid)
  local p = S.players[color]
  if not (p and p.res) then return 0 end
  return Util.int(p.res[rid])
end

-- Видно ли значение всем: Склонности — да; Влияние и Богатство — только
-- владельцу, но Богатство Победителя открыто, пока он на троне.
function Res.visibleToAll(color, rid)
  local r = Data.res[rid]
  if not r.hidden then return true end
  return rid == "wealth" and S.winner == color
end

-- Изменить ресурс на delta. reason — причина для лога
-- («ручная правка», «оплата «Дезертирства»» и т.п.).
-- Возвращает старое и новое значение (или nil, если игрока нет в партии).
function Res.change(color, rid, delta, reason)
  local p = S.players[color]
  if not (p and p.res) then return nil end
  local old = Util.int(p.res[rid])
  local new = math.max(0, old + Util.int(delta))
  if new == old then return old, new end
  p.res[rid] = new

  local r = Data.res[rid]
  local who = Log.who(color)
  local full = string.format("%s: %s — %s %d→%d.", who, reason, r.short, old, new)
  local public = full
  if not Res.visibleToAll(color, rid) then
    -- в общем логе — только на сколько изменилось, без остатка
    local diff = new - old
    local sign = diff > 0 and "+" or "−"
    public = string.format("%s: %s — %s %s%d.", who, reason, r.short, sign, math.abs(diff))
  end
  Log.add(public, full)
  Res.changed(color, rid)
  return old, new
end

-- Сюда подписываются интерфейс и планшет на столе
function Res.changed(color, rid)
  if rid and Tokens and Tokens.refresh then Tokens.refresh(color, rid) end
  if rid and not Data.res[rid].hidden and Patrons then Patrons.update(rid) end
  if UIx and UIx.refreshPlayer then UIx.refreshPlayer(color) end
  if UIx and UIx.refreshSummary then UIx.refreshSummary() end
  if Board and Board.refreshSeat then Board.refreshSeat(color) end
end

-- Сколько не хватает до трона (ТЗ 2.6): порог из rules.json
function Res.toThrone(color)
  local p = S.players[color]
  if not (p and p.class) then return nil end
  local rid = Data.class[p.class].resource
  return math.max(0, Util.int(Data.rules.throne_threshold) - Res.get(color, rid)), rid
end
