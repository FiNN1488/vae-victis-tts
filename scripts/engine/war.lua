-- Гражданская война (ТЗ 2.8, 6.5).
--
-- Война начинается сама: претензия на занятый трон (претендент против
-- Победителя) или вторая претензия на пустой трон (война претендентов).
-- Порядок:
--   1. «Делатель королей» — Аристократу с этим заговором предлагают раскрыть его;
--   2. взносы: каждый тайно выбирает сторону и сколько каждого ресурса вложить
--      (лимит 1 + по 1 за полную десятку, считая до вложения); пока взносы не
--      поданы, играются карты войны «до раскрытия казн»;
--   3. раскрытие: всем показываются только две суммы (Меч Бренна и щит уже в них);
--   4. окно «Перебежчика»: каждый жмёт «Дальше»;
--   5. итог: карты («Священная война», «Военные поставки»), трофеи защитникам,
--      кара проигравшему на выбор победителя войны, посадка на трон, «Услуга».
--
-- Состояние — S.war (сохраняется вместе со столом):
--   kind     — "throne" (претендент против Победителя) или "claimants";
--   a, d     — лидеры сторон: a — нападающий претендент, d — Победитель или
--              претендент, объявивший претензию первым (ничья — в его пользу);
--   phase    — "bids" (взносы), "after" (раскрыто, окно «Перебежчика»), "done";
--   bids[c]  — {side = "a"/"d"/nil, res = {rid = n}, ready = true};
--   paid[c]  — что реально списано при раскрытии (по сторонам — bids[c].side);
--   acked[c] — нажал «Дальше» после раскрытия;
--   double_army[side], church_back[side] — «Генеральное сражение», «Священная война»;
--   supplier — кто сыграл «Военные поставки»; everyone — «Кто не с нами…»;
--   kingmaker — Аристократ, раскрывший «Делателя королей»; defected[c] — «Перебежчик».
War = {}

local function U() return Data.rules.universal_resource end
local function W() return Data.rules.war or {} end

function War.active()
  return S.war ~= nil and S.war.phase ~= "done"
end

local function sideName(w, side)
  local c = side == "a" and w.a or w.d
  if w.kind == "throne" then
    return side == "d" and ("трон (" .. Seats.name(c) .. ")") or ("претендент (" .. Seats.name(c) .. ")")
  end
  return "претендент " .. Seats.name(c)
end
War.sideName = sideName

local function leaderOf(w, side) return side == "a" and w.a or w.d end
local function other(side) return side == "a" and "d" or "a" end

-- Лимит взноса одного ресурса: 1 + по 1 за каждую полную десятку (до вложения)
function War.limit(color, rid)
  local have = Res.get(color, rid)
  if have <= 0 then return 0 end
  local lim = Util.int(W().contribution_base or 1) + Util.int(W().contribution_per_ten or 1) * math.floor(have / 10)
  return math.min(lim, have)
end

-- Присягнувший по Клятве не идёт против Победителя, пока закон Клятвы наверху
function War.sworn(color)
  local top = Codex.top()
  return S.oath ~= nil and top ~= nil and top.uid == S.oath.uid and S.winner == S.oath.winner
    and Util.contains(S.oath.sworn or {}, color)
end

-- «Присяга войск»: автор не играет военные карты против Победителя
local function pledged(color)
  if not S.winner then return false end
  for _, e in ipairs(Fx.permanents()) do
    if e.card and e.card.id == "prisyaga-voysk" and e.info.author == color and e.info.holder == S.winner then return true end
  end
  return false
end
War.pledged = pledged

-- На какую сторону игрок может встать (список "a"/"d")
local function allowedSides(w, color)
  if color == w.a then return {"a"} end
  if color == w.d then return {"d"} end
  if w.kind == "throne" and War.sworn(color) then return {"d"} end
  return {"d", "a"}
end
War.allowedSides = allowedSides

---------------------------------------------------------------------------
-- Начало войны
---------------------------------------------------------------------------

function War.declare(attacker, defender, kind)
  if War.active() then return end
  local w = {kind = kind, a = attacker, d = defender, phase = "bids", bids = {}, paid = {}, acked = {},
             double_army = {}, church_back = {}, defected = {}, round = Util.int(S.round), turn = Util.int(S.turn)}
  S.war = w
  if kind == "throne" then
    Log.add(string.format("ГРАЖДАНСКАЯ ВОЙНА: %s идёт против Победителя %s.", Log.who(attacker), Log.who(defender)))
  else
    Log.add(string.format("ГРАЖДАНСКАЯ ВОЙНА между претендентами на пустой трон: %s и %s.", Log.who(defender), Log.who(attacker)))
  end
  broadcastToAll(string.format("Гражданская война: %s против %s! Каждый тайно решает, кому и сколько вложить. Карты войны — вне очереди, до раскрытия казн.",
    Seats.name(attacker), Seats.name(defender)), {1, 0.55, 0.35})
  Throne.precedent("war")
  Throne.refreshMarker()
  UIx.refreshAll()
  War.kingmaker(function() War.askAll() end)
end

-- «Делатель королей»: заговор отвечает на войну против Победителя.
-- Условие: у Победителя Склонность аристократии ниже, чем у раскрывшего.
function War.kingmaker(done)
  local w = S.war
  if not w or w.kind ~= "throne" then return done() end
  local list = Throne.plotters("war", w.a, w.d)
  local k = 0
  local function nextPlot()
    k = k + 1
    local p = list[k]
    if not p or w.kingmaker then return done() end
    local mine, his = Res.get(p.color, "aristocracy"), Res.get(w.d, "aristocracy")
    if his >= mine then return nextPlot() end
    UIx.ask(p.color, string.format("Война против Победителя %s. Раскрыть «%s»? Меч Бренна перейдёт претенденту %s (аристократия Победителя %d, ваша %d).",
      Seats.name(w.d), p.card.name, Seats.name(w.a), his, mine), {"Раскрыть", "Нет"}, function(i)
      if i ~= 1 or S.war ~= w then return nextPlot() end
      p.obj.setRotation({0, Board.cardRot(p.color), 0})
      w.kingmaker = p.color
      Log.add(string.format("%s раскрывает «%s»: Меч Бренна в этой войне — на стороне претендента %s.",
        Log.who(p.color), p.card.name, Log.who(w.a)))
      Log.add("Заговор вернётся Аристократу в зону классовых карт: перетащите его туда после войны.")
      done()
    end, nil, function() return S.war == w end)
  end
  nextPlot()
end

---------------------------------------------------------------------------
-- Взносы (тайно)
---------------------------------------------------------------------------

function War.askAll()
  local w = S.war
  if not w then return end
  for _, c in ipairs(S.order) do
    if not (w.bids[c] and w.bids[c].ready) then War.askBid(c) end
  end
  War.checkBids()
end

local function bidText(bid)
  local parts = {}
  for _, r in ipairs(Data.resources) do
    local n = Util.int(bid.res[r.id])
    if n > 0 then table.insert(parts, n .. " " .. r.short) end
  end
  return #parts > 0 and table.concat(parts, ", ") or "ничего"
end

local function bidTotal(bid)
  local t = 0
  for _, n in pairs(bid and bid.res or {}) do t = t + Util.int(n) end
  return t
end
War.bidTotal = bidTotal

function War.askBid(color)
  local w = S.war
  if not w or w.phase ~= "bids" then return end
  local bid = {res = {}}
  w.bids[color] = bid
  local valid = function() return S.war == w and w.phase == "bids" and w.bids[color] == bid and not bid.ready end
  local note = w.everyone and " Сыграно «Кто не с нами — тот против нас»: вложите хотя бы 2, иначе −3 Склонности народа." or ""

  local resList = {}
  local function finish()
    bid.ready = true
    Log.add(Log.who(color) .. " сделал тайный выбор в войне.",
      string.format("%s тайно: %s — %s.", Log.who(color), bid.side and sideName(w, bid.side) or "не участвует", bidText(bid)))
    War.checkBids()
  end
  local function confirm()
    UIx.ask(color, string.format("Ваш взнос: %s — %s. Подтвердить?%s",
      bid.side and sideName(w, bid.side) or "не участвуете", bidText(bid), note),
      {"Подтвердить", "Заново"}, function(i)
        if not valid() then return end
        if i == 2 then return War.askBid(color) end
        finish()
      end, nil, valid)
  end
  local k = 0
  local function nextRes()
    k = k + 1
    local r = resList[k]
    if not r then return confirm() end
    local lim = War.limit(color, r.id)
    local labels = {}
    for n = 0, lim do table.insert(labels, tostring(n)) end
    table.insert(labels, "Хватит — остальное 0")
    UIx.ask(color, string.format("Сколько %s вложить в казну: %s? (у вас %d, лимит %d)", r.short, sideName(w, bid.side), Res.get(color, r.id), lim),
      labels, function(i)
        if not valid() then return end
        if i > lim + 1 then return confirm() end
        bid.res[r.id] = i - 1
        nextRes()
      end, nil, valid)
  end
  local function chooseRes()
    resList = {}
    for _, r in ipairs(Data.resources) do
      if War.limit(color, r.id) > 0 then table.insert(resList, r) end
    end
    if #resList == 0 then
      Seats.tell(Player[color], "Вкладывать нечего: все ресурсы на нуле.")
      return confirm()
    end
    nextRes()
  end

  local sides = allowedSides(w, color)
  if #sides == 1 and (color == w.a or color == w.d) then
    bid.side = sides[1]
    return chooseRes()
  end
  local labels, acts = {}, {}
  for _, s in ipairs(sides) do
    table.insert(labels, "Вложиться за " .. sideName(w, s))
    table.insert(acts, s)
  end
  table.insert(labels, "Не участвовать")
  local title = "Гражданская война. Чью казну поддержите? Выбор тайный."
  if #sides == 1 then title = title .. " Вы присягнули Победителю — против него нельзя." end
  UIx.ask(color, title .. note, labels, function(i)
    if not valid() then return end
    local s = acts[i]
    if not s then return confirm() end
    bid.side = s
    chooseRes()
  end, nil, valid)
end

-- Все подали взносы — раскрытие
function War.checkBids()
  local w = S.war
  if not w or w.phase ~= "bids" then return end
  for _, c in ipairs(S.order) do
    if not (w.bids[c] and w.bids[c].ready) then return end
  end
  War.reveal()
end

---------------------------------------------------------------------------
-- Раскрытие
---------------------------------------------------------------------------

-- Вес казн: взносы (армия ×2 при «Генеральном сражении»), Меч Бренна, щит
function War.totals()
  local w = S.war
  local t = {a = 0, d = 0}
  for c, bid in pairs(w.paid) do
    local side = w.bids[c] and w.bids[c].side
    if side then
      for rid, n in pairs(bid) do
        local k = (rid == "army" and w.double_army[side]) and 2 or 1
        t[side] = t[side] + Util.int(n) * k
      end
    end
  end
  if w.kind == "throne" then
    t[w.kingmaker and "a" or "d"] = t[w.kingmaker and "a" or "d"] + Util.int(w.sword)
    t.d = t.d + Util.int(w.shield)
  end
  return t
end

-- Меч Бренна: законы в Кодексе, введённые самим текущим Победителем
function War.sword()
  if not S.winner then return 0 end
  local n = 0
  for _, rec in ipairs(Codex.list()) do
    if rec.winner_law and rec.author == S.winner and (rec.reign == nil or rec.reign == S.reign) then n = n + 1 end
  end
  return n
end

local function cursedHelpers(w, side)
  local leader = leaderOf(w, side)
  for _, e in ipairs(Fx.permanents()) do
    if e.card and e.card.id == "anafema" and e.info.holder == leader then return true end
  end
  return false
end

function War.reveal()
  local w = S.war
  w.phase = "after"
  -- списать взносы (сколько есть на самом деле)
  for _, c in ipairs(S.order) do
    local bid = w.bids[c]
    if bid and bid.side then
      local paid = {}
      for _, r in ipairs(Data.resources) do
        local n = math.min(Util.int(bid.res[r.id]), Res.get(c, r.id))
        if n > 0 then
          paid[r.id] = n
          War.quiet(c, r.id, -n, "взнос в Гражданскую войну")
        end
      end
      w.paid[c] = paid
    end
  end
  -- «Кто не с нами — тот против нас»
  if w.everyone then
    for _, c in ipairs(S.order) do
      local t = 0
      for _, n in pairs(w.paid[c] or {}) do t = t + n end
      if t < 2 then Res.change(c, "people", -3, "«Кто не с нами — тот против нас»: вложил меньше 2") end
    end
  end
  -- «Анафема»: кто поддержал проклятого, теряет 1 Склонности церкви
  for _, side in ipairs({"a", "d"}) do
    if cursedHelpers(w, side) then
      for _, c in ipairs(S.order) do
        local bid = w.bids[c]
        if c ~= leaderOf(w, side) and bid and bid.side == side and next(w.paid[c] or {}) then
          Res.change(c, "church", -1, "«Анафема»: поддержал проклятого в войне")
        end
      end
    end
  end
  if w.kind == "throne" then
    w.sword = War.sword()
    w.shield = #Throne.shield()
  end
  War.announce("Казны вскрыты")
  for _, c in ipairs(S.order) do War.askAck(c) end
end

-- Списание без подробностей в общем логе: там видны только суммы казн
function War.quiet(color, rid, delta, reason)
  local p = S.players[color]
  local old = Util.int(p.res[rid])
  local new = math.min(Res.cap(), math.max(0, old + delta))
  if new == old then return end
  p.res[rid] = new
  table.insert(S.log_full, Log.prefix() .. " " .. string.format("%s: %s — %s %d→%d.", Log.who(color), reason, Data.res[rid].short, old, new))
  Res.changed(color, rid)
end

function War.announce(what)
  local w = S.war
  local t = War.totals()
  local extra = ""
  if w.kind == "throne" then
    extra = string.format(" (в том числе Меч Бренна +%d — %s; щит +%d — трону)", Util.int(w.sword),
      w.kingmaker and "претенденту" or "трону", Util.int(w.shield))
  end
  local line = string.format("%s: %s — %d, %s — %d%s.", what, sideName(w, "d"), t.d, sideName(w, "a"), t.a, extra)
  Log.add(line)
  broadcastToAll(line, {1, 0.55, 0.35})
end

-- После раскрытия: окно «Перебежчика», каждый жмёт «Дальше»
function War.askAck(color)
  local w = S.war
  if not w or w.phase ~= "after" or w.acked[color] then return end
  local t = War.totals()
  local ver = Util.int(w.ver)
  local valid = function() return S.war == w and w.phase == "after" and not w.acked[color] and Util.int(w.ver) == ver end
  UIx.ask(color, string.format("Казны вскрыты: %s — %d, %s — %d. Сейчас можно сыграть «Перебежчика». Нажмите «Дальше», когда готовы к итогу.",
    sideName(w, "d"), t.d, sideName(w, "a"), t.a), {"Дальше"}, function()
      if not valid() then return end
      w.acked[color] = true
      War.checkAck()
    end, nil, valid)
end

function War.checkAck()
  local w = S.war
  if not w or w.phase ~= "after" then return end
  for _, c in ipairs(S.order) do
    if not w.acked[c] then return end
  end
  War.resolve()
end

---------------------------------------------------------------------------
-- Итог
---------------------------------------------------------------------------

local function addTo(tbl, c, rid, n)
  if n <= 0 then return end
  tbl[c] = tbl[c] or {}
  tbl[c][rid] = Util.int(tbl[c][rid]) + n
end

function War.resolve()
  local w = S.war
  local t = War.totals()
  local won = t.a > t.d and "a" or "d"
  local lost = other(won)
  w.result = {won = won, a = t.a, d = t.d}
  local winC, loseC = leaderOf(w, won), leaderOf(w, lost)
  Log.add(string.format("Итог войны: %s — %d, %s — %d. Побеждает %s%s.", sideName(w, "d"), t.d, sideName(w, "a"), t.a,
    sideName(w, won), t.a == t.d and " (ничья — в пользу " .. (w.kind == "throne" and "трона" or "первого претендента") .. ")" or ""))

  -- что осталось в казнах после карт: pool[c][rid]
  local pool = {}
  for c, paid in pairs(w.paid) do
    for rid, n in pairs(paid) do addTo(pool, c, rid, n) end
  end
  -- «Священная война»: церковь в казне выбранной стороны возвращается вкладчикам
  for _, c in ipairs(S.order) do
    local side = w.bids[c] and w.bids[c].side
    local n = pool[c] and Util.int(pool[c].church) or 0
    if side and w.church_back[side] and n > 0 then
      pool[c].church = 0
      Res.change(c, "church", n, "«Священная война»: церковь вернулась")
    end
  end
  -- «Военные поставки»: всё вложенное Богатство — сыгравшему
  if w.supplier then
    local sum = 0
    for c, res in pairs(pool) do
      sum = sum + Util.int(res.wealth)
      res.wealth = 0
    end
    if sum > 0 then Res.change(w.supplier, "wealth", sum, "«Военные поставки»: Богатство из казн") end
  end
  -- Трофеи защитникам: трон устоял — казна нападавших делится между союзниками Победителя
  if w.kind == "throne" and won == "d" then
    local allies = {}
    for _, c in ipairs(S.order) do
      local bid = w.bids[c]
      if c ~= w.d and bid and bid.side == "d" and next(w.paid[c] or {}) then table.insert(allies, c) end
    end
    if #allies > 0 then
      local spoils = {}
      for c, res in pairs(pool) do
        if w.bids[c] and w.bids[c].side == "a" then
          for rid, n in pairs(res) do spoils[rid] = Util.int(spoils[rid]) + Util.int(n) end
        end
      end
      for _, r in ipairs(Data.resources) do
        local n = Util.int(spoils[r.id])
        local each = math.floor(n / #allies)
        if each > 0 then
          for _, c in ipairs(allies) do Res.change(c, r.id, each, "трофеи защитникам трона") end
        end
        if n - each * #allies > 0 then
          Log.add(string.format("Остаток трофеев (%d %s) уходит в банк.", n - each * #allies, Data.res[r.id].short))
        end
      end
    else
      Log.add("У Победителя не было союзников — казна нападавших сгорает.")
    end
  else
    Log.add("Всё вложенное в войну сгорает.")
  end

  -- лидер проигравшей стороны: кара на выбор победителя войны
  local function seatAndFinish()
    if w.kind == "throne" and won == "a" then
      Throne.seat(w.a, nil)
      War.placeFavour(w)
    elseif w.kind == "claimants" then
      Throne.seat(winC, nil)
    end
    War.finish()
  end
  if w.kind == "throne" and won == "a" then
    Throne.coup(nil, " — проиграл Гражданскую войну", {no_death = true})
  end
  if w.kind == "claimants" then S.claim = nil end
  War.punish(winC, loseC, seatAndFinish)
end

-- Победитель войны выбирает одно для проигравшего (ТЗ 2.8 п. 8)
function War.punish(winC, loseC, done)
  local opts, acts = {}, {}
  local spheres = Fx.vulnerableSpheres(loseC)
  if #spheres > 0 then table.insert(opts, "Забрать у него 1 сферу") table.insert(acts, "sphere") end
  table.insert(opts, "Сменить ему класс (смерть персонажа)") table.insert(acts, "class")
  local half = math.floor(Res.get(loseC, U()) / 2)
  table.insert(opts, string.format("Забрать половину его Влияния (%s)", half > 0 and "есть что брать" or "у него почти нет"))
  table.insert(acts, "half")
  UIx.ask(winC, "Вы победили в войне. Что сделать с " .. Seats.name(loseC) .. "?", opts, function(i)
    local a = acts[i] or "half"
    if a == "sphere" then
      return Fx.askList(winC, "Какую сферу забрать у " .. Seats.name(loseC) .. "?", (function()
        local l = {}
        for _, s in ipairs(spheres) do
          local c = Data.card[s.getGMNotes()]
          table.insert(l, c and c.name or "?")
        end
        return l
      end)(), function(k)
        local s = spheres[k] or spheres[1]
        Log.add(string.format("Кара: %s забирает у %s сферу «%s».", Log.who(winC), Log.who(loseC),
          (Data.card[s.getGMNotes()] or {name = "?"}).name))
        Play.placeSphere(winC, s, function() Fx.followSphere(s); done() end)
      end)
    elseif a == "class" then
      local cl, ids = {}, {}
      for _, x in ipairs(Data.classes) do table.insert(cl, x.name) table.insert(ids, x.id) end
      return Fx.askList(winC, "Какой класс дать " .. Seats.name(loseC) .. "?", cl, function(k)
        local id = ids[k] or ids[1]
        Log.add(string.format("Кара: %s меняет класс %s на «%s».", Log.who(winC), Log.who(loseC), Data.class[id].name))
        if S.winner == loseC then
          Throne.coup(Data.class[id].resource, " — проиграл Гражданскую войну")
        else
          Throne.death(loseC, id, "кара за проигранную войну")
        end
        done()
      end)
    else
      local n = math.floor(Res.get(loseC, U()) / 2)
      Log.add(string.format("Кара: %s забирает половину Влияния %s.", Log.who(winC), Log.who(loseC)))
      if n > 0 then Res.transfer(loseC, winC, U(), n, "кара за проигранную войну:") end
      done()
    end
  end)
end

-- «Делатель королей» сработал, претендент (не сам Аристократ) сел — «Услуга»
function War.placeFavour(w)
  local km = w.kingmaker
  if not km or km == w.a or S.winner ~= w.a then return end
  local o
  for _, x in ipairs(getObjectsWithTag("vv_class")) do
    if x.getGMNotes() == "usluga" and Board.inSeatZone(km, "class", x.getPosition()) then o = x end
  end
  if not o then
    Log.add("«Услуга»: карты нет в зоне классовых карт " .. Log.who(km) .. " — положите её перед Победителем руками.")
    return
  end
  local c = Data.card["usluga"]
  o.setRotation({0, Board.cardRot(w.a), 0})
  o.setPosition(Board.seatToWorld(w.a, 2, 10.1, 1))
  S.permanents[o.getGUID()] = {author = km, id = "usluga", class = true, holder = w.a, seq = Fx.nextSeq()}
  Fx.addButtons(o, c)
  Log.add(string.format("Перед новым Победителем %s ложится «Услуга» %s. В свой ход Аристократ озвучивает требование кнопкой на карте.",
    Log.who(w.a), Log.who(km)))
end

function War.finish()
  local w = S.war
  if not w then return end
  w.phase = "done"
  S.war = nil
  for _, c in ipairs(S.order) do UIx.prune(c) end
  Log.add("Гражданская война окончена.")
  Throne.refreshMarker()
  UIx.refreshAll()
  -- Победитель мог вложить в войну последнее: переворот по нулю — теперь
  if S.winner and not (w.result and w.result.won == "a") then Throne.checkZero(S.winner) end
end

-- Хозяин стола прерывает войну (сбой, ошибка): взносы ещё не списаны — ничего не теряется
function War.cancel(why)
  local w = S.war
  if not w then return end
  if w.phase == "after" then
    for c, paid in pairs(w.paid) do
      for rid, n in pairs(paid) do War.quiet(c, rid, n, "возврат взноса: война прервана") end
    end
  end
  Log.add("Гражданская война прервана" .. (why or "") .. ". Взносы возвращены.")
  War.finish()
end

-- После загрузки сохранения окна пропадают: спросить заново
function War.resume()
  local w = S.war
  if not w then return end
  if w.phase == "bids" then
    for _, c in ipairs(S.order) do
      if not (w.bids[c] and w.bids[c].ready) then War.askBid(c) end
    end
  elseif w.phase == "after" then
    for _, c in ipairs(S.order) do War.askAck(c) end
  end
end

---------------------------------------------------------------------------
-- Карты войны (действия для fx.lua)
---------------------------------------------------------------------------

-- Выбор стороны картой: присягнувший войскам — только за трон
function War.chooseSide(color, prompt, cb)
  local w = S.war
  local sides = {"d", "a"}
  if w.kind == "throne" and pledged(color) then sides = {"d"} end
  local labels = {}
  for _, s in ipairs(sides) do table.insert(labels, sideName(w, s)) end
  Fx.askList(color, prompt, labels, function(i) cb(sides[i] or sides[1]) end)
end

-- «Кто не с нами»: кто уже не вложил хотя бы 2, выбирает заново
function War.everyone(by)
  local w = S.war
  w.everyone = true
  for _, c in ipairs(S.order) do
    local bid = w.bids[c]
    if bid and bid.ready and bidTotal(bid) < 2 then
      bid.ready = nil
      War.askBid(c)
    end
  end
end

-- «Перебежчик»: весь свой взнос — в казну другой стороны
function War.defect(color)
  local w = S.war
  local bid = w.bids[color]
  local to = other(bid.side)
  bid.side = to
  w.defected[color] = true
  Log.add(string.format("%s перебегает: весь его взнос теперь в казне — %s.", Log.who(color), sideName(w, to)))
  War.announce("После «Перебежчика»")
  -- окна «Дальше» со старыми суммами — заменить новыми
  w.ver = Util.int(w.ver) + 1
  for _, c in ipairs(S.order) do
    if not w.acked[c] then UIx.prune(c) War.askAck(c) end
  end
end
