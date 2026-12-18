-- Голосования (ТЗ 2.6.2–2.6.3, 6.6).
--   * Победитель выносит свой закон сам (кнопка «Кодекс»), остальные —
--     картами Совета: «Законопроект» (свой закон), «Созыв Совета» (отмена).
--   * Одно голосование за ход на игрока; отмена Победителем занимает его место.
--   * Закон Победителя: «за» больше половины остальных игроков.
--     Пустой трон: голосуют все, автор тоже, нужно больше половины всех.
--   * «Созыв Совета»: автор отменяемого закона не голосует, остальные —
--     единогласно; надбавку за глубину делят все поддержавшие.
--   * Голос должника подаёт Патриций («Долг» перед должником).
--   * Пока идёт голосование, можно играть карты голосования вне очереди:
--     «Солдаты у дверей», «Лобби», «С амвона», «Референдум», «Верховный суд».
-- Голоса открытые: кто как голосовал, пишется в общий лог.
Vote = {}

local function turnKey() return Util.int(S.round) .. ":" .. Util.int(S.turn) end

function Vote.used(color)
  return (S.vote_turn or {})[color] == turnKey()
end

function Vote.markUsed(color)
  S.vote_turn = S.vote_turn or {}
  S.vote_turn[color] = turnKey()
end

function Vote.active()
  return S.vote ~= nil and not S.vote.closed
end

-- Кто подаёт голос игрока: Патриций, если перед игроком лежит его «Долг»
function Vote.controller(color)
  for _, e in ipairs(Fx.permanents()) do
    if e.card and e.card.debt and e.info.holder == color and e.info.author ~= color and e.info.loan then
      return e.info.author
    end
  end
  return color
end

local function others(color)
  local out = {}
  for _, c in ipairs(S.order) do
    if c ~= color then table.insert(out, c) end
  end
  return out
end

local function names(list)
  local out = {}
  for _, c in ipairs(list) do table.insert(out, Seats.name(c)) end
  return #out > 0 and table.concat(out, ", ") or "никто"
end

---------------------------------------------------------------------------
-- Начать голосование
---------------------------------------------------------------------------

-- Победитель или автор «Законопроекта» пишет закон и выносит его.
-- done(accepted) — по итогу (или сразу, если игрок передумал).
function Vote.proposeLaw(color, cardName, done)
  if Vote.active() then
    Seats.tell(Player[color], "Уже идёт голосование.")
    return done and done(false)
  end
  UIx.askText(color, "Текст закона для голосования" .. (cardName and (" («" .. cardName .. "»)") or "") .. ". Впишите в поле и нажмите «Готово».",
    function(text)
      if not text then
        Log.add(Log.who(color) .. " передумал выносить закон.")
        return done and done(false)
      end
      Vote.start({kind = "law", initiator = color, text = text, card = cardName, done = done})
    end)
end

-- «Созыв Совета»: выбрать закон для отмены (цена — надбавка за глубину, делится)
function Vote.proposeCancel(color, cardName, done)
  if Vote.active() then
    Seats.tell(Player[color], "Уже идёт голосование.")
    return done and done(false)
  end
  if Codex.count() == 0 then
    Log.add("В Кодексе нет законов — отменять нечего.")
    return done and done(false)
  end
  local labels, idx = Codex.choices()
  for k, i in ipairs(idx) do
    labels[k] = labels[k] .. " — надбавка " .. Vote.surcharge(i)
  end
  Fx.askList(color, "Какой закон вынести на отмену? Надбавку за глубину (+1 за каждый закон над ним) делят все поддержавшие, каждый платит не меньше 1 Влияния.",
    labels, function(k)
      local i = idx[k]
      if not i then return done and done(false) end
      local rec = Codex.list()[i]
      Vote.start({kind = "cancel", initiator = color, law_uid = rec.uid, author = rec.author, card = cardName, done = done})
    end)
end

-- Надбавка за глубину при отмене «Созывом Совета» (карта сама стоит cancel_base)
function Vote.surcharge(idx)
  return Util.int((Data.rules.law or {}).cancel_step or 1) * Codex.depth(idx)
end

function Vote.start(spec)
  local v = {kind = spec.kind, initiator = spec.initiator, text = spec.text, law_uid = spec.law_uid,
             author = spec.author, card = spec.card, ballots = {}, excluded = {}, weight = {},
             queue = {}, asked = {}}
  local ini = spec.initiator
  if v.kind == "cancel" then
    v.rule = "unanimous"
    v.voters = {}
    for _, c in ipairs(S.order) do
      if c ~= v.author then table.insert(v.voters, c) end
    end
  elseif S.winner then
    v.rule = "majority"
    v.voters = others(ini)
  else
    v.rule = "majority"
    v.voters = {}
    for _, c in ipairs(S.order) do table.insert(v.voters, c) end
  end
  S.vote = v
  Vote.markUsed(ini)
  local what
  if v.kind == "cancel" then
    local i = Codex.index(v.law_uid)
    what = "отмену закона " .. Codex.title(Codex.list()[i])
  else
    what = "закон «" .. tostring(v.text) .. "»"
  end
  local how = v.kind == "cancel" and "автор закона не голосует, нужно единогласие"
    or (S.winner and "нужно больше половины голосующих" or "трон пуст: голосуют все, нужно больше половины")
  Log.add(string.format("%s выносит на голосование %s%s. Голосуют: %s (%s).", Log.who(ini), what,
    v.card and (" («" .. v.card .. "»)") or "", names(v.voters), how))
  broadcastToAll("Голосование: " .. what .. ". Пока оно идёт, можно играть карты голосования вне очереди.", {0.83, 0.69, 0.22})
  v.done_cb_id = spec.done and Vote.keepCallback(spec.done) or nil

  -- инициатор голосует «за» сам
  for _, c in ipairs(v.voters) do
    if c == ini then v.ballots[c] = true end
  end
  for _, c in ipairs(v.voters) do
    if v.ballots[c] == nil then
      local ctrl = Vote.controller(c)
      v.queue[ctrl] = v.queue[ctrl] or {}
      table.insert(v.queue[ctrl], c)
    end
  end
  for _, s in ipairs(S.order) do
    if v.queue[s] then Vote.askNext(s) end
  end
  Vote.checkComplete()
end

-- Колбэки окон не сохраняются в S (функции), держим их отдельно
local callbacks = {}
function Vote.keepCallback(f)
  local id = #callbacks + 1
  callbacks[id] = f
  return id
end

-- Спросить у controller голос следующего игрока из его очереди
function Vote.askNext(ctrl)
  local v = S.vote
  if not v or v.closed then return end
  local q = v.queue[ctrl]
  local who = q and table.remove(q, 1)
  if not who then return end
  local title
  if v.kind == "cancel" then
    local i = Codex.index(v.law_uid)
    title = "Отменить закон " .. (i and Codex.title(Codex.list()[i]) or "?") .. "? Поддержавший платит долю надбавки (не меньше 1 Влияния)."
  else
    title = "Закон: «" .. tostring(v.text) .. "». Ваш голос?"
  end
  if who ~= ctrl then title = "Голос должника " .. Seats.name(who) .. " (по «Долгу» подаёте вы). " .. title end
  UIx.ask(ctrl, title, {"За", "Против"}, function(i)
    if S.vote ~= v or v.closed then return end
    v.ballots[who] = (i == 1)
    Log.add(string.format("%s голосует %s%s.", Log.who(who), i == 1 and "«за»" or "«против»",
      who ~= ctrl and (" (голос подаёт " .. Seats.name(ctrl) .. " по «Долгу»)") or ""))
    Vote.askNext(ctrl)
    Vote.checkComplete()
  end, nil, function() return S.vote == v and not v.closed and v.ballots[who] == nil and not v.excluded[who] end)
end

-- После загрузки стола (и «Перемотки» TTS) окна пропали: спросить заново
-- тех, кто ещё не голосовал; если голоса все — подвести итог.
-- Колбэк инициатора не сохраняется: карта, вынесшая закон, уже сыграна.
function Vote.resume()
  local v = S.vote
  if not v or v.closed then return end
  v.closing = nil
  v.queue = {}
  for _, c in ipairs(v.voters or {}) do
    if v.ballots[c] == nil and not v.excluded[c] then
      local ctrl = Vote.controller(c)
      v.queue[ctrl] = v.queue[ctrl] or {}
      table.insert(v.queue[ctrl], c)
    end
  end
  for _, s in ipairs(S.order) do
    if v.queue[s] then Vote.askNext(s) end
  end
  Vote.checkComplete()
end

-- Все проголосовали — окно для карт голосования, потом итог
function Vote.checkComplete()
  local v = S.vote
  if not v or v.closed or v.closing then return end
  for _, c in ipairs(v.voters) do
    if v.ballots[c] == nil and not v.excluded[c] then return end
  end
  v.closing = true
  local secs = Util.int(Data.rules.vote_window or 0)
  if secs > 0 then
    broadcastToAll(string.format("Голоса поданы. %d с на карты голосования, потом итог.", secs), {0.83, 0.69, 0.22})
  end
  Wait.time(function() if S.vote == v then Vote.tally() end end, math.max(secs, 0.1))
end

---------------------------------------------------------------------------
-- Итог
---------------------------------------------------------------------------

local function finish(v, accepted)
  v.closed = true
  S.vote = nil
  for _, c in ipairs(S.order) do UIx.prune(c) end
  Throne.precedent("vote")
  local cb = v.done_cb_id and callbacks[v.done_cb_id]
  if v.done_cb_id then callbacks[v.done_cb_id] = nil end
  if cb then cb(accepted) end
end

-- «Кулуарный сговор»: закон принят, но хотя бы один другой голосовал против
local function plotters(v, accepted)
  if not accepted or v.kind ~= "law" then return {} end
  local out = {}
  local start = 1
  for i, c in ipairs(S.order) do if c == v.initiator then start = i end end
  for k = 0, #S.order - 1 do
    local c = S.order[(start - 1 + k) % #S.order + 1]
    local g = S.plots and S.plots[c]
    local o = g and getObjectFromGUID(g)
    local pc = o and Data.card[o.getGMNotes()]
    if pc and pc.plot_trigger == "vote_passed" then
      local against = false
      for who, b in pairs(v.ballots) do
        if b == false and who ~= c and not v.excluded[who] then against = true end
      end
      if against then table.insert(out, {color = c, obj = o, card = pc}) end
    end
  end
  return out
end

function Vote.tally()
  local v = S.vote
  if not v or v.closed then return end
  if v.cancelled then
    Log.add("Голосование сорвано: закон отменён «Верховным судом».")
    return finish(v, false)
  end
  local yes, no = {}, {}
  local yesW, totalW = 0, 0
  for _, c in ipairs(v.voters) do
    if not v.excluded[c] and v.ballots[c] ~= nil then
      local w = Util.int(v.weight[c] or 1)
      totalW = totalW + w
      if v.ballots[c] then
        table.insert(yes, c)
        yesW = yesW + w
      else
        table.insert(no, c)
      end
    end
  end
  local accepted
  local how
  if v.referendum then
    local sy, sn = 0, 0
    for _, c in ipairs(yes) do sy = sy + Res.get(c, "people") end
    for _, c in ipairs(no) do sn = sn + Res.get(c, "people") end
    accepted = sy > sn
    how = string.format("«Референдум»: Склонность народа «за» %d, «против» %d", sy, sn)
  elseif v.rule == "unanimous" then
    accepted = #no == 0
    how = string.format("нужно единогласие: «за» %d, «против» %d", #yes, #no)
  else
    accepted = yesW * 2 > totalW
    how = string.format("«за» %d из %d", yesW, totalW)
  end
  -- «С амвона»: кто проголосовал иначе, −2 Склонности церкви
  if v.pulpit then
    for _, c in ipairs(v.voters) do
      if not v.excluded[c] and v.ballots[c] ~= nil and v.ballots[c] ~= v.pulpit.side then
        Res.change(c, "church", -2, "«С амвона»: голосовал иначе")
      end
    end
  end
  Log.add(string.format("Итог голосования: %s. За — %s; против — %s%s.", how, names(yes), names(no),
    next(v.excluded) and ("; не голосовал(и) — " .. names((function() local l = {} for c in pairs(v.excluded) do table.insert(l, c) end return l end)())) or ""))

  local list = plotters(v, accepted)
  local k = 0
  local function nextPlot()
    k = k + 1
    local p = list[k]
    if not p then return Vote.apply(v, accepted, yes) end
    UIx.ask(p.color, "Закон принят, но кто-то голосовал против. Раскрыть «" .. p.card.name .. "» и отклонить закон?",
      {"Раскрыть — закон отклонён", "Нет"}, function(i)
        if i == 1 then
          p.obj.setRotation({0, Board.cardRot(p.color), 0})
          Log.add(string.format("%s раскрывает заговор «%s»: закон отклонён. Карта вернётся Аристократу в зону классовых карт.",
            Log.who(p.color), p.card.name))
          return Vote.apply(v, false, yes)
        end
        nextPlot()
      end)
  end
  nextPlot()
end

function Vote.apply(v, accepted, yes)
  Log.add(accepted and "Решение принято." or "Решение не принято.")
  if not accepted then return finish(v, false) end
  if v.kind == "law" then
    local rec = Codex.newRecord(v.initiator, v.text, "vote", yes)
    Codex.add(rec, {chancery = true}, function() finish(v, true) end)
    return
  end
  -- отмена «Созывом Совета»: надбавку делят все поддержавшие (ТЗ 2.6.3)
  local idx = Codex.index(v.law_uid)
  if not idx then
    Log.add("Этого закона в Кодексе уже нет.")
    return finish(v, false)
  end
  Vote.payCouncil(v.initiator, yes, Vote.surcharge(idx))
  Codex.remove(idx, "отменён «Созывом Совета»")
  finish(v, true)
end

-- Делёж надбавки: каждому поровну, но не меньше council_min_share; остаток —
-- инициатор (он заплатил ещё и за саму карту). Нечем платить — платит сколько есть.
function Vote.payCouncil(initiator, supporters, surcharge)
  local U = Data.rules.universal_resource
  local list = {}
  local hasIni = false
  for _, c in ipairs(supporters) do
    table.insert(list, c)
    if c == initiator then hasIni = true end
  end
  if not hasIni then table.insert(list, initiator) end
  local n = #list
  local minShare = Util.int((Data.rules.law or {}).council_min_share or 1)
  local share = math.max(minShare, math.floor(surcharge / n))
  local rest = math.max(0, surcharge - share * n)
  for _, c in ipairs(list) do
    local pay = share + (c == initiator and rest or 0)
    local have = Res.get(c, U)
    if have < pay then
      Log.add(string.format("%s должен %d, но платит сколько есть (%s).", Log.who(c), pay, Data.res[U].short))
    end
    Res.change(c, U, -math.min(pay, have), "доля «Созыва Совета»")
  end
end
