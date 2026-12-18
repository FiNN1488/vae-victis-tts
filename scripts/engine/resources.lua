-- Учёт шести ресурсов (ТЗ 2.1, 6.2).
-- Ни один ресурс не опускается ниже 0 и не поднимается выше потолка (59).
-- Любое изменение пишется в лог.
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

-- Потолок любого ресурса (ТЗ 2.1, FiNN 11.12.2026): всё сверх него сгорает
function Res.cap()
  local c = Util.int(Data.rules.resource_cap)
  return c > 0 and c or math.huge
end

-- Изменить ресурс на delta. reason — причина для лога
-- («ручная правка», «оплата «Дезертирства»» и т.п.).
-- Возвращает старое и новое значение (или nil, если игрока нет в партии).
function Res.change(color, rid, delta, reason)
  local p = S.players[color]
  if not (p and p.res) then return nil end
  local old = Util.int(p.res[rid])
  local new = math.min(Res.cap(), math.max(0, old + Util.int(delta)))
  if new == old then return old, new end
  p.res[rid] = new
  if Bots and new < old then Bots.hurt(color, new - old) end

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

-- Как значение выглядит в логе: «армия 6→4» для всех или «Влияние −2»,
-- если остаток скрыт (полный лог всегда со значениями)
local function shown(color, rid, old, new, public)
  local r = Data.res[rid]
  if public and not Res.visibleToAll(color, rid) then
    local diff = new - old
    return string.format("%s %s%d", r.short, diff > 0 and "+" or "−", math.abs(diff))
  end
  return string.format("%s %d→%d", r.short, old, new)
end

-- Передать n ресурса от одного игрока другому (одна строка в логе).
-- Нельзя отдать больше, чем есть. Возвращает, сколько передано.
function Res.transfer(from, to, rid, n, reason)
  local pf, pt = S.players[from], S.players[to]
  if not (pf and pf.res and pt and pt.res) then return 0 end
  n = math.min(Util.int(n), Res.get(from, rid))
  if n <= 0 then return 0 end
  local fo, to_old = Res.get(from, rid), Res.get(to, rid)
  if Bots then Bots.hurt(from, -n) end
  pf.res[rid] = fo - n
  local to_new = math.min(Res.cap(), to_old + n)   -- сверх потолка сгорает
  pt.res[rid] = to_new
  local head = string.format("%s → %s: %s %s %d", Log.who(from), Log.who(to), reason or "передаёт",
    Data.res[rid].short, n)
  Log.add(
    string.format("%s (%s; %s).", head, shown(from, rid, fo, fo - n, true), shown(to, rid, to_old, to_new, true)),
    string.format("%s (%s; %s).", head, shown(from, rid, fo, fo - n, false), shown(to, rid, to_old, to_new, false)))
  Res.changed(from, rid)
  Res.changed(to, rid)
  return n
end

-- Сюда подписываются интерфейс и планшет на столе
function Res.changed(color, rid)
  if rid and Tokens and Tokens.refresh then Tokens.refresh(color, rid) end
  if rid and not Data.res[rid].hidden and Patrons then Patrons.update(rid) end
  if UIx and UIx.refreshPlayer then UIx.refreshPlayer(color) end
  if UIx and UIx.refreshSummary then UIx.refreshSummary() end
  if Board and Board.refreshSeat then Board.refreshSeat(color) end
  if rid and Throne and Throne.checkZero then Throne.checkZero(color) end
end

-- Сколько не хватает до трона (ТЗ 2.6): порог из rules.json
function Res.toThrone(color)
  local p = S.players[color]
  if not (p and p.class) then return nil end
  local rid = Data.class[p.class].resource
  return math.max(0, Util.int(Data.rules.throne_threshold) - Res.get(color, rid)), rid
end
