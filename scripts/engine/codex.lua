-- Кодекс — стопка законов (ТЗ 2.6.1–2.6.5).
-- Закон — пустая карта «Закон» с текстом и автором. Порядок законов хранится
-- в S.codex (снизу вверх: последний — верхний), карты лежат в зоне «Кодекс»
-- лесенкой: верхний закон в середине зоны, старые выглядывают из-под него.
--
--   * Новый закон ложится наверх. При противоречии действует верхний.
--   * Закон переживает свержение автора (FiNN 16.12.2026).
--   * Забвение: законов не больше laws_per_player на игрока за столом; лишний
--     выталкивает нижний в сброс — потом его можно сыграть как закон из прошлого.
--   * Отмена — по лестнице цены: верхний закон cancel_base, +cancel_step за
--     каждый закон над нужным. Отменённый или сожжённый закон — в коробку.
--   * «Канцелярия» Чиновника может придержать принятый закон до его хода.
Codex = {}

Codex.LAW_ID = "zakon-shablon"

local function rules() return Data.rules.law or {} end

local function short(text, n)
  n = n or 60
  text = tostring(text or ""):gsub("%s+", " ")
  if #text <= n then return text end
  -- не резать посреди буквы (UTF-8)
  local cut = n
  while cut > 0 and text:byte(cut + 1) and text:byte(cut + 1) >= 0x80 and text:byte(cut + 1) < 0xC0 do cut = cut - 1 end
  return text:sub(1, cut) .. "…"
end
Codex.short = short

function Codex.list()
  S.codex = S.codex or {}
  return S.codex
end

function Codex.count()
  return #Codex.list()
end

-- Номер закона в стопке по uid (1 — нижний)
function Codex.index(uid)
  for i, rec in ipairs(Codex.list()) do
    if rec.uid == uid then return i end
  end
  return nil
end

function Codex.top()
  local l = Codex.list()
  return l[#l]
end

-- Сколько законов лежит над законом номер idx
function Codex.depth(idx)
  return Codex.count() - idx
end

-- Цена отмены закона номер idx (ТЗ 2.6.3)
function Codex.cancelPrice(idx)
  return Util.int(rules().cancel_base or 3) + Util.int(rules().cancel_step or 1) * Codex.depth(idx)
end

-- Предел Кодекса: законов на каждого игрока за столом (ТЗ 2.6.1, «Забвение»)
function Codex.limit()
  local per = Util.int(rules().laws_per_player)
  if per <= 0 then return math.huge end
  return per * math.max(1, #(S.order or {}))
end

-- «№3 «Налог на соль…» (автор Петя)»
function Codex.title(rec, withAuthor)
  if rec.hidden then return "№" .. rec.uid .. " — тайный указ (рубашкой вверх)" end
  local t = "№" .. rec.uid .. " «" .. short(rec.text, 50) .. "»"
  if withAuthor ~= false then t = t .. " (автор " .. (rec.author_name or "?") .. ")" end
  return t
end

-- Подписи законов сверху вниз (для окон выбора); idx[] — номера в стопке
function Codex.choices(filter)
  local labels, idx = {}, {}
  local l = Codex.list()
  for i = #l, 1, -1 do
    if not filter or filter(l[i], i) then
      table.insert(labels, string.format("%d сверху: %s", #l - i + 1, Codex.title(l[i])))
      table.insert(idx, i)
    end
  end
  return labels, idx
end

---------------------------------------------------------------------------
-- Карты законов на столе
---------------------------------------------------------------------------

local function lawName(rec)
  if rec.hidden then return "Тайный указ" end
  return "Закон №" .. rec.uid .. ": " .. short(rec.text, 40)
end

local function lawDescription(rec)
  if rec.hidden then return "Тайный указ Победителя. Раскроется в начале его следующего хода." end
  return "Автор: " .. (rec.author_name or "?") .. "\n\n" .. tostring(rec.text or "")
end

-- Точка закона номер i в стопке (верхний — в середине зоны)
function Codex.spot(i, n)
  local z = Board.centerZone("codex")
  return Board.centerToWorld(z.x, z.z + (n - i) * 0.45, 0.6 + 0.08 * i)
end

-- Создать карту закона (если её ещё нет) и подписать
function Codex.ensureCard(rec, pos)
  local o = rec.guid and getObjectFromGUID(rec.guid)
  if o then
    if o.setName then o.setName(lawName(rec)) end
    if o.setDescription then o.setDescription(lawDescription(rec)) end
    return o
  end
  local data = Cards.cardData(Codex.LAW_ID, pos or Codex.spot(1, 1), Board.centerCardRot(), rec.hidden)
  data.Nickname = lawName(rec)
  data.Description = lawDescription(rec)
  o = Cards.spawn(data)
  rec.guid = o and o.getGUID()
  if o then o.addTag("vv_law_card") end
  return o
end

-- Разложить законы по порядку
function Codex.layout()
  local l = Codex.list()
  for i, rec in ipairs(l) do
    local o = Codex.ensureCard(rec)
    if o then
      o.setLock(true)
      o.setRotation({0, Board.centerCardRot(), rec.hidden and 180 or 0})
      o.setPosition(Codex.spot(i, #l))
    end
  end
  -- карты, лежащие на законах («Благословение», «Привилегия»), — следом
  for _, e in ipairs(Fx.permanents()) do
    local on = e.info.on_law and Codex.index(e.info.on_law)
    if on then
      local p = Codex.spot(on, #l)
      e.obj.setPosition({p[1] + 1.6, p[2] + 0.1, p[3]})
    end
  end
  Codex.refreshNotebook()
end

---------------------------------------------------------------------------
-- Вкладка блокнота «Кодекс»
---------------------------------------------------------------------------

Codex.TAB = "Кодекс"

function Codex.text()
  local lines = {"Кодекс — законы сверху вниз (верхний сильнее при противоречии).", ""}
  local l = Codex.list()
  if #l == 0 then table.insert(lines, "Законов пока нет.") end
  for i = #l, 1, -1 do
    local rec = l[i]
    local marks = {}
    if Codex.blessed(rec) then table.insert(marks, "благословлён") end
    if S.oath and S.oath.uid == rec.uid then table.insert(marks, "Клятва: " .. #(S.oath.sworn or {})) end
    local head = string.format("%d. Закон №%d — автор %s, цена отмены %d Влияния%s",
      #l - i + 1, rec.uid, rec.author_name or "?", Codex.cancelPrice(i),
      #marks > 0 and (" (" .. table.concat(marks, ", ") .. ")") or "")
    table.insert(lines, head)
    table.insert(lines, rec.hidden and "   Тайный указ: текст скрыт до раскрытия." or ("   " .. tostring(rec.text)))
  end
  if S.chancery then
    table.insert(lines, "")
    table.insert(lines, "В «Канцелярии» (" .. Log.who(S.chancery.owner) .. "): " .. Codex.title(S.chancery.law))
  end
  table.insert(lines, "")
  table.insert(lines, string.format("Предел Кодекса: %d законов (по %d на игрока); лишний выталкивает нижний в сброс.",
    Codex.limit(), Util.int(rules().laws_per_player)))
  return table.concat(lines, "\n")
end

function Codex.refreshNotebook()
  local tabs = Notes.getNotebookTabs() or {}
  for _, t in ipairs(tabs) do
    if t.title == Codex.TAB then
      Notes.editNotebookTab({index = t.index, title = Codex.TAB, body = Codex.text(), color = "Grey"})
      return
    end
  end
  Notes.addNotebookTab({title = Codex.TAB, body = Codex.text(), color = "Grey"})
end

---------------------------------------------------------------------------
-- Благословение и Привилегия: карты, лежащие на законе
---------------------------------------------------------------------------

function Codex.attached(rec)
  local out = {}
  for _, e in ipairs(Fx.permanents()) do
    if e.info.on_law == rec.uid then table.insert(out, e) end
  end
  return out
end

function Codex.blessed(rec)
  for _, e in ipairs(Codex.attached(rec)) do
    if e.card and e.card.blesses then return true end
  end
  return false
end

-- Закон ушёл из Кодекса: карты на нём — классовые к хозяину, остальные в сброс
local function detach(rec)
  for _, e in ipairs(Codex.attached(rec)) do
    S.permanents[e.guid] = nil
    e.obj.clearButtons()
    if e.info.class then
      Fx.returnClassCard(e)
      Log.add(string.format("%s возвращается к %s: её закон ушёл из Кодекса.", "«" .. e.card.name .. "»", Log.who(e.info.author)))
    else
      Piles.discard(e.obj)
      Log.add(string.format("%s уходит в сброс: её закон ушёл из Кодекса.", "«" .. e.card.name .. "»"))
    end
  end
end

---------------------------------------------------------------------------
-- Новый закон
---------------------------------------------------------------------------

-- Запись нового закона. how: free, vote, emergency, secret, past
function Codex.newRecord(author, text, how, supporters)
  S.law_seq = Util.int(S.law_seq) + 1
  return {uid = S.law_seq, text = text, author = author, author_name = Seats.name(author),
          how = how, supporters = supporters or {}, round = Util.int(S.round), winner_law = author == S.winner,
          reign = author == S.winner and S.reign or nil}
end

-- Где лежит свободная «Канцелярия» (запись реестра) или nil
local function freeChancery()
  if S.chancery then return nil end
  for _, e in ipairs(Fx.permanents()) do
    if e.card and e.card.chancery then return e end
  end
  return nil
end

-- Положить закон. opts.chancery — можно придержать в «Канцелярии»;
-- done(rec, where) — where = "codex" или "chancery".
function Codex.add(rec, opts, done)
  opts = opts or {}
  local ch = opts.chancery and freeChancery()
  if ch then
    return UIx.ask(ch.info.author, string.format("Принят закон %s. Положить его в «Канцелярию»? Он вступит в силу в начале вашего следующего хода.",
      Codex.title(rec)), {"Да, в «Канцелярию»", "Нет, сразу в Кодекс"}, function(i)
      if i == 1 then
        S.chancery = {owner = ch.info.author, law = rec, guid = ch.guid}
        local p = ch.obj.getPosition()
        local o = Codex.ensureCard(rec, {(p.x or p[1]), (p.y or p[2]) + 0.4, (p.z or p[3])})
        if o then o.setLock(true) end
        Log.add(string.format("%s кладёт закон %s в «Канцелярию»: вступит в силу в начале его следующего хода.",
          Log.who(ch.info.author), Codex.title(rec)))
        Codex.refreshNotebook()
        return done and done(rec, "chancery")
      end
      Codex.push(rec)
      if done then done(rec, "codex") end
    end)
  end
  Codex.push(rec)
  if done then done(rec, "codex") end
end

-- Закон ложится наверх Кодекса
function Codex.push(rec)
  table.insert(Codex.list(), rec)
  Codex.ensureCard(rec)
  local how = {free = "бесплатный закон нового Победителя", vote = "принят голосованием",
               emergency = "введён без голосования", secret = "тайный указ", past = "закон из прошлого",
               chancery = "из «Канцелярии»"}
  Log.add(string.format("В Кодекс наверх ложится закон %s — %s.", Codex.title(rec), how[rec.how] or rec.how or ""))
  if not rec.hidden then
    printToAll("Текст закона: " .. tostring(rec.text), {0.83, 0.69, 0.22})
  end
  Codex.forget()
  Codex.layout()
  Throne.precedent("law")
end

-- «Забвение»: лишние законы снизу — в сброс (ТЗ 2.6.1)
function Codex.forget()
  local lim = Codex.limit()
  while Codex.count() > lim do
    local rec = table.remove(Codex.list(), 1)
    detach(rec)
    local o = rec.guid and getObjectFromGUID(rec.guid)
    if o then
      o.setLock(false)
      Piles.discard(o)
    end
    S.law_archive = S.law_archive or {}
    if rec.guid then S.law_archive[rec.guid] = rec end
    if S.oath and S.oath.uid == rec.uid then S.oath = nil end
    Log.add(string.format("Забвение: в Кодексе больше %d законов — нижний закон %s уходит в сброс. Вытянувший его потом сможет сыграть его как закон из прошлого.",
      lim, Codex.title(rec)))
  end
end

-- Убрать закон номер idx: отмена, «Сожжение указов» и т.п. — в коробку, из игры
function Codex.remove(idx, why)
  local rec = table.remove(Codex.list(), idx)
  if not rec then return nil end
  detach(rec)
  local o = rec.guid and getObjectFromGUID(rec.guid)
  if o then
    o.setLock(false)
    Changer.toBox(o)
  end
  if S.oath and S.oath.uid == rec.uid then
    S.oath = nil
    Log.add("Клятва больше не действует: её закон ушёл из Кодекса.")
  end
  Log.add(string.format("Закон %s уходит из Кодекса в коробку (%s).", Codex.title(rec), why or "отмена"))
  Codex.layout()
  return rec
end

-- Переложить закон с места from на место to (1 — нижний), «Прецедент»
function Codex.move(from, to)
  local l = Codex.list()
  local rec = table.remove(l, from)
  if not rec then return end
  to = math.max(1, math.min(to, #l + 1))
  table.insert(l, to, rec)
  Log.add(string.format("Закон %s теперь %d-й сверху.", Codex.title(rec), #l - to + 1))
  Codex.layout()
end

-- Верхний закон без «Благословения» (для «Сожжения указов»), номер или nil
function Codex.topUnblessed()
  local l = Codex.list()
  for i = #l, 1, -1 do
    if not Codex.blessed(l[i]) then return i end
  end
  return nil
end

---------------------------------------------------------------------------
-- Тайный указ и Канцелярия: в начале хода
---------------------------------------------------------------------------

-- Начало хода color: раскрыть свой тайный указ, ввести закон из «Канцелярии».
-- Тайный указ раскрывается раньше постоянных карт (FiNN 10.12.2026).
function Codex.turnStart(color)
  for _, rec in ipairs(Codex.list()) do
    if rec.hidden and rec.author == color then
      rec.hidden = false
      local o = rec.guid and getObjectFromGUID(rec.guid)
      Codex.ensureCard(rec)
      if o then o.setRotation({0, Board.centerCardRot(), 0}) end
      Log.add(string.format("%s раскрывает тайный указ: закон %s вступает в силу.", Log.who(color), Codex.title(rec)))
      printToAll("Текст закона: " .. tostring(rec.text), {0.83, 0.69, 0.22})
    end
  end
  if S.chancery and S.chancery.owner == color then
    local rec = S.chancery.law
    S.chancery = nil
    rec.how = "chancery"
    Codex.push(rec)
  end
  Codex.layout()
end

-- Переворот снимает нераскрытый тайный указ (ТЗ 5)
function Codex.dropSecrets()
  local l = Codex.list()
  for i = #l, 1, -1 do
    if l[i].hidden then
      local rec = Codex.remove(i, "переворот снял тайный указ нераскрытым")
      if rec then Log.add("Текст тайного указа так и остался неизвестным.") end
    end
  end
end

---------------------------------------------------------------------------
-- Закон из прошлого: забытый закон вытянули из колоды (ТЗ 2.6.4)
---------------------------------------------------------------------------

function Codex.isLawCard(obj)
  local c = obj and Data.card[obj.getGMNotes()]
  return c and c.category == "law"
end

-- Игрок вытащил карту закона из руки на стол
function Codex.playFromPast(color, obj, back)
  local rec = S.law_archive and S.law_archive[obj.getGUID()]
  if not rec then
    return back(obj, color, "Это пустая карта закона: законы пишутся через кнопку «Кодекс» или картами.")
  end
  if S.current ~= color then return back(obj, color, "Закон из прошлого разыгрывают только в свой ход.") end
  if Play.busy(color) then return back(obj, color, "Сначала закончите розыгрыш предыдущей карты.") end
  local cost = Util.int(rules().from_past_cost or 2)
  local U = Data.rules.universal_resource
  if Res.get(color, U) < cost then
    return back(obj, color, string.format("Закон из прошлого стоит %d %s.", cost, Data.res[U].short))
  end
  S.pending[color] = obj.getGUID()
  UIx.ask(color, string.format("Закон из прошлого %s. Ввести его за %d %s, без голосования? Автор останется прежним; если закон называет игрока-бенефициара, впишите себя (объявите в чате).",
    Codex.title(rec), cost, Data.res[U].short), {"Ввести закон", "Отмена"}, function(i)
    S.pending[color] = nil
    if i ~= 1 then return back(obj, color) end
    Res.change(color, U, -cost, "закон из прошлого")
    S.law_archive[obj.getGUID()] = nil
    rec.how = "past"
    rec.revived_by = color
    Log.add(string.format("%s вводит закон из прошлого %s.", Log.who(color), Codex.title(rec)))
    Codex.push(rec)
  end)
end

---------------------------------------------------------------------------
-- Кнопка «Кодекс»
---------------------------------------------------------------------------

-- Показать Кодекс игроку в чате
function Codex.show(color)
  local pl = Player[color]
  local text = Codex.text()
  if pl and pl.print then pl.print(text, {0.86, 0.80, 0.68}) else printToAll(text) end
end

function Codex.menu(player)
  local color = player.color
  if not (S.started and not S.ended) then return Seats.tell(player, "Партия ещё не идёт.") end
  Codex.show(color)
  if not S.players[color] then return end
  if Play.busy(color) or UIx.hasDialog(color) then return end
  local opts, acts = {}, {}
  if S.winner == color and S.current == color then
    if War.active() then
      table.insert(opts, "Идёт Гражданская война — законы после неё")
      table.insert(acts, false)
    elseif Vote.used(color) then
      table.insert(opts, "Голосование в этот ход уже было")
      table.insert(acts, false)
    else
      table.insert(opts, "Вынести свой закон на голосование")
      table.insert(acts, "propose")
      if Codex.count() > 0 then
        table.insert(opts, "Отменить закон (без голосования, по лестнице цены)")
        table.insert(acts, "cancel")
      end
    end
  end
  if #opts == 0 then return end
  table.insert(opts, "Закрыть")
  UIx.ask(color, "Кодекс: " .. Codex.count() .. " законов (полный текст — в чате и в блокноте, вкладка «Кодекс»).",
    opts, function(i)
      local a = acts[i]
      if a == "propose" then return Vote.proposeLaw(color, nil, function() end) end
      if a == "cancel" then return Codex.winnerCancel(color) end
    end)
end

-- Победитель отменяет закон без голосования: платит лестницу (ТЗ 2.6.3),
-- отмена занимает место его голосования в этот ход
function Codex.winnerCancel(color)
  local U = Data.rules.universal_resource
  local labels, idx = Codex.choices()
  for k, i in ipairs(idx) do labels[k] = labels[k] .. " — " .. Codex.cancelPrice(i) .. " " .. Data.res[U].short end
  Fx.askList(color, "Какой закон отменить? Цена по лестнице: верхний — " .. Util.int(rules().cancel_base or 3)
    .. ", +" .. Util.int(rules().cancel_step or 1) .. " за каждый закон над ним.", labels, function(k)
    local i = idx[k]
    if not i then return end
    local price = Codex.cancelPrice(i)
    if Res.get(color, U) < price then
      return Seats.tell(Player[color], string.format("Не хватает: отмена стоит %d %s.", price, Data.res[U].short))
    end
    Res.change(color, U, -price, "отмена закона")
    Vote.markUsed(color)
    Codex.remove(i, "отменил Победитель " .. Seats.name(color))
  end)
end
