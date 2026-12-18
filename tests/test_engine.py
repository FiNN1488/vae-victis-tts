"""Автотесты скрипта стола без запуска Tabletop Simulator.

Скрипт из build/global_script.lua запускается в Lua 5.2 (библиотека lupa),
а функции TTS (интерфейс, блокнот, создание объектов) заменены заглушками.

Запуск из корня репозитория:
    python tools/build_save/build_save.py --no-copy
    python tests/test_engine.py
"""
import json
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

from lupa import lua52

ROOT = Path(__file__).resolve().parents[1]

STUBS = r"""
_ui = {xml = "", values = {}, attrs = {}}
UI = {
  setXml = function(x) _ui.xml = x end,
  setValue = function(id, v) _ui.values[id] = v end,
  setAttribute = function(id, k, v) _ui.attrs[id .. "." .. k] = v end,
}
_chat = {}
function printToAll(t) table.insert(_chat, t) end
function broadcastToAll(t) table.insert(_chat, "!" .. t) end

_tabs = {}
Notes = {
  getNotebookTabs = function()
    local out = {}
    for i, t in ipairs(_tabs) do table.insert(out, {index = i - 1, title = t.title, body = t.body}) end
    return out
  end,
  addNotebookTab = function(p) table.insert(_tabs, {title = p.title, body = p.body}) end,
  editNotebookTab = function(p) _tabs[p.index + 1] = {title = p.title, body = p.body} end,
}

_lines = 0
Global = {setVectorLines = function(l) _lines = #l end}

_objects = {}
_guid = 0
local function newObj(kind)
  _guid = _guid + 1
  local o = {kind = kind, guid = "g" .. _guid, tags = {}, text = ""}
  o.TextTool = {setValue = function(v) o.text = v end, setFontSize = function() end}
  o.setLock = function() end
  o.addTag = function(t) table.insert(o.tags, t) end
  o.getGUID = function() return o.guid end
  o.destruct = function() _objects[o.guid] = nil end
  o.shuffle = function() o.shuffled = true end
  o.deal = function(n, color) _dealt[color] = (_dealt[color] or 0) + n end
  o.buttons = {}
  o.clearButtons = function() o.buttons = {} end
  o.createButton = function(b) table.insert(o.buttons, b) end
  o.editButton = function(b) for k, v in pairs(b) do if k ~= "index" then o.buttons[b.index + 1][k] = v end end end
  o.setInvisibleTo = function(list) o.hidden = list end
  o.setPosition = function(p) o.pos = {x = p[1] or p.x, y = p[2] or p.y, z = p[3] or p.z} end
  o.getPosition = function() return o.pos or {x = 0, y = 0, z = 0} end
  o.hasTag = function(t) for _, x in ipairs(o.tags) do if x == t then return true end end return false end
  o.getQuantity = function() return o.qty or -1 end
  o.removeTag = function(t) for i, x in ipairs(o.tags) do if x == t then table.remove(o.tags, i) return end end end
  o.setRotation = function(r) o.rot = r end
  o.type = kind
  o.getGMNotes = function() return o.data and o.data.GMNotes or "" end
  o.setLock = function(v) o.locked = v end
  o.setPositionSmooth = function(p) o.setPosition(p) end
  o.getRotation = function() return o.rot or {0, 0, 0} end
  o.getObjects = function()
    local out = {}
    for i, c in ipairs(o.data and o.data.ContainedObjects or {}) do
      table.insert(out, {index = i - 1, guid = "in" .. o.guid .. "_" .. i, gm_notes = c.GMNotes, name = c.Nickname})
    end
    return out
  end
  o.takeObject = function(p)
    local list = o.data.ContainedObjects
    local idx = 1
    for i, _ in ipairs(list) do if ("in" .. o.guid .. "_" .. i) == p.guid then idx = i end end
    local cd = table.remove(list, idx)
    if not cd then return nil end
    if #list == 0 then o.destruct() end   -- как в TTS: пустой колоды нет
    local c = spawnObjectData({data = cd})
    if p.position then c.setPosition(p.position) end
    if p.callback_function then p.callback_function(c) end
    return c
  end
  _objects[o.guid] = o
  return o
end
function getObjects()
  local out = {}
  for _, o in pairs(_objects) do table.insert(out, o) end
  return out
end
_grouped = 0
function group(list) _grouped = _grouped + 1 end
_timers = {}
function flushTimers()
  while #_timers > 0 do
    local f = table.remove(_timers, 1)
    f()
  end
end
_dealt = {}
_spawned = {}
function spawnObject(p)
  local o = newObj(p.type)
  if p.callback_function then p.callback_function(o) end
  return o
end
function spawnObjectData(p)
  table.insert(_spawned, p.data)
  local o = newObj(p.data.Name)
  o.data = p.data
  for _, t in ipairs(p.data.Tags or {}) do table.insert(o.tags, t) end
  local tr = p.data.Transform
  if tr then o.pos = {x = tr.posX, y = tr.posY, z = tr.posZ} end
  o.qty = p.data.Number
  if p.callback_function then p.callback_function(o) end
  return o
end
function getObjectsWithTag(tag)
  local out = {}
  for _, o in pairs(_objects) do
    for _, t in ipairs(o.tags) do if t == tag then table.insert(out, o) end end
  end
  return out
end
function getObjectFromGUID(g) return _objects[g] end
Wait = {frames = function(f) f() end, condition = function(f) f() end,
        time = function(f) table.insert(_timers, f) end}

_hands = {}
function handPos(color)
  return Board.seatToWorld(color, 0, Data.layout.hand.z, 1)
end
Player = {}
for i, c in ipairs({"White", "Red", "Yellow", "Green", "Blue", "Purple"}) do
  Player[c] = {seated = i <= 4, steam_name = "Игрок" .. i, color = c,
    getHandObjects = function()
      if _hands[c] then return _hands[c] end
      local out = {}
      for _, o in pairs(_objects) do
        if o.type == "Card" and o.pos and Play.handAt(o.getPosition()) == c then table.insert(out, o) end
      end
      table.sort(out, function(x, y) return x.guid < y.guid end)
      return out
    end,
    getHandTransform = function()
      local p = handPos(c)
      return {position = {x = p[1], y = p[2], z = p[3]}, rotation = {0, 0, 0}}
    end}
end
-- Карта id в руке игрока
function makeCard(id, color)
  return spawnObjectData({data = Cards.cardData(id, handPos(color), 0, false)})
end
-- Первая карта колоды нужного типа и вида (duration)
function findCard(cardType, duration)
  for _, c in ipairs(Data.cards) do
    if c.type == cardType and (not duration or c.duration == duration) and not c.out_of_turn
       and Util.int(c.cost) > 0 then return c.id end
  end
end
-- Игрок вытаскивает карту из руки и кладёт в точку места (x, z) места seatColor
function playCard(color, card, seatColor, x, z)
  card.held_by_color = color
  onObjectPickUp(color, card)
  card.pos = (function() local p = Board.seatToWorld(seatColor, x, z, 1) return {x = p[1], y = p[2], z = p[3]} end)()
  card.held_by_color = nil
  onObjectDrop(color, card)
end
function playToCenter(color, card, zoneId)
  card.held_by_color = color
  onObjectPickUp(color, card)
  local p = Board.centerZonePos(zoneId, 1)
  card.pos = {x = p[1], y = p[2], z = p[3]}
  card.held_by_color = nil
  onObjectDrop(color, card)
end
function dlg(color, i) vvDlgBtn(makePlayer(color), nil, "dlg_" .. color .. "_" .. i) end
function dlgButtons(color)
  local n = 0
  for i = 1, UIx.DLG_MAX do if _ui.attrs["dlg_" .. color .. "_" .. i .. ".active"] == "true" then n = n + 1 end end
  return n
end
function baseOf(color, rid)
  for guid, info in pairs(S.token_bases) do
    if info.color == color and info.rid == rid then return getObjectFromGUID(guid) end
  end
end
function stackOf(color, rid)
  local g = S.token_stacks[color .. "_" .. rid]
  return g and getObjectFromGUID(g)
end
function click(color, rid, sign, who)
  local b = baseOf(color, rid)
  if sign > 0 then vvTokenPlus(b, who or color) else vvTokenMinus(b, who or color) end
end
-- Игрок снимает n жетонов со своего столбика и бросает их в точку (x, z)
function handMove(who, color, rid, n, x, z)
  local st = stackOf(color, rid)
  local t = newObj("Custom_Token")
  t.tags = {"vv_token_stack", "vv_res_" .. rid}
  t.pos = st.getPosition()
  t.qty = n > 1 and n or nil
  t.held_by_color = who
  onObjectPickUp(who, t)
  t.pos = {x = x, y = 2, z = z}
  t.held_by_color = nil
  onObjectDrop(who, t)
end
function seatXZ(color, x, z)
  local p = Board.seatToWorld(color, x, z, 0)
  return p[1], p[3]
end
function plateXZ(color, rid)
  local p = Tokens.pos(color, Tokens.index(rid), 0, 0)
  return p[1], p[3]
end
function makePlayer(color, host)
  return {color = color, host = host or false,
          broadcast = function(t) table.insert(_chat, color .. ": " .. t) end}
end
"""

failures = []


def check(cond, msg):
    if cond:
        print("  ок  —", msg)
    else:
        print("  ОШИБКА —", msg)
        failures.append(msg)


def to_py(v):
    if lua52.lua_type(v) == "table":
        keys = list(v.keys())
        if keys and all(isinstance(k, int) for k in keys) and sorted(keys) == list(range(1, len(keys) + 1)):
            return [to_py(v[k]) for k in sorted(keys)]
        return {str(k): to_py(v[k]) for k in keys}
    return v


def new_lua():
    lua = lua52.LuaRuntime(unpack_returned_tuples=True)

    def to_lua(v):
        if isinstance(v, dict):
            return lua.table_from({k: to_lua(x) for k, x in v.items()})
        if isinstance(v, list):
            return lua.table_from([to_lua(x) for x in v])
        return v

    lua.globals().JSON = lua.table_from({
        "encode": lambda t: json.dumps(to_py(t), ensure_ascii=False),
        "decode": lambda s: to_lua(json.loads(s)),
    })
    lua.execute(STUBS)
    lua.execute((ROOT / "build/global_script.lua").read_text(encoding="utf-8"))
    return lua


def tab_body(lua, title):
    for t in to_py(lua.eval("_tabs")) or []:
        if t["title"] == title:
            return t["body"]
    return None


def last_logs(g, n=6):
    return list(to_py(g.S.log_public))[-n:]


def test_turns(lua, g):
    print("Начало первого хода")
    check(g.S.current is None, "до раздачи ход не начат")
    lua.execute("flushTimers()")
    first = g.S.current
    check(first in ("White", "Red", "Yellow"), f"первый игрок выбран: {first}")
    check(g.S.round == 1 and g.S.turn == 1, "круг 1, ход 1")
    check(any("Первым ходит" in l for l in last_logs(g, 20)), "в логе — кто ходит первым")
    check(to_py(lua.eval("_dealt"))[first] == 7, "первый игрок добрал 1 карту (6 + 1)")
    check(g._ui["values"]["vvTurnText"].startswith("Круг 1 · Ходит:"), "панель хода показывает, кто ходит")
    check(g._ui["attrs"]["vvEndTurn.visibility"] == first, "кнопка «Ход окончен» видна только ходящему")
    check(list(to_py(lua.eval("Turn.order()"))) == ["Yellow", "Red", "White"], "ход по часовой: Белый → Жёлтый → Красный")

    print("Доход в начале хода")
    a0, i0 = g.Res.get("White", "army"), g.Res.get("White", "influence")
    lua.execute('S.first = "Red"; Turn.begin("White")')
    pc = g.Patrons.count("White")   # после дохода сферы: жетоны считаются уже с ним
    check(g.Res.get("White", "army") == a0 + 1, "сфера «Казармы» дала Генералу +1 армии")
    check(g.Res.get("White", "influence") == i0 + pc, f"жетоны Покровителей: +{pc} Влияния")
    check(any("сфера «Казармы»" in l for l in last_logs(g, 10)), "доход сферы записан в лог")
    lua.execute('S.zero_price = true; S.players.Yellow.res.people = 0; S.players.Yellow.res.army = 0')
    yi = g.Res.get("Yellow", "influence")
    ypc = g.Patrons.count("Yellow")
    lua.execute('Turn.begin("Yellow")')
    check(g.Res.get("Yellow", "influence") == max(0, yi + ypc - 2), "«Цена нуля»: −1 Влияния за каждую Склонность на нуле")
    check(any("Цена нуля" in l for l in last_logs(g, 10)), "«Цена нуля» в логе")
    lua.execute('S.zero_price = false')

    print("Ход окончен")
    lua.execute('_hands.Yellow = {}; for i = 1, 11 do table.insert(_hands.Yellow, {type = "Card"}) end')
    lua.execute('vvEndTurnBtn(makePlayer("Red"))')
    check(g.S.current == "Yellow", "чужой игрок закончить ход не может")
    lua.execute('vvEndTurnBtn(makePlayer("Yellow"))')
    check(g.S.current == "Yellow", "на руке 11 карт — ход не передаётся (предел 10)")
    check(any("Сбросьте" in c or "Перетащите ещё 1" in c for c in to_py(lua.eval("_chat"))[-2:]), "игрок видит, сколько сбросить")
    lua.execute('table.remove(_hands.Yellow)')
    lua.execute('vvEndTurnBtn(makePlayer("Yellow"))')
    check(g.S.current == "Red", "10 карт — ход перешёл к следующему по часовой (Красному)")
    lua.execute('vvSkipBtn(makePlayer("Yellow", false))')
    check(g.S.current == "Red", "передать ход за другого может только хозяин стола")
    lua.execute('vvSkipBtn(makePlayer("White", true))')
    check(g.S.current == "White", "хозяин передал ход за Красного")

    print("Оплата карт")
    lua.execute('S.players.White.res.influence = 10; S.players.White.res.army = 10; S.players.White.res.wealth = 0')
    mil = "podderzhka-armii"   # постоянная, кладётся перед собой
    lua.execute(f'card1 = makeCard("{mil}", "White"); playCard("White", card1, "White", 2, 10)')
    check(g._ui["attrs"]["dlg_White.active"] == "true", "вытащил карту на стол — открылось окно оплаты")
    check(lua.eval('dlgButtons("White")') == 3, "своё сословие: Влияние, армия или отмена")
    check(lua.eval('card1.locked') == True, "пока идёт оплата, карта закреплена")
    lua.execute('dlg("White", 2); flushTimers()')
    cost = lua.eval(f'Data.card["{mil}"].cost')
    check(g.Res.get("White", "army") == 10 - cost, f"оплачено армией: 10 → {10 - cost}")
    check(g._ui["attrs"]["dlg_White.active"] == "false", "окно закрылось")
    check(lua.eval('S.permanents[card1.getGUID()] ~= nil'), "постоянная карта учтена за автором")
    check(any("разыгрывает" in l and "платит" in l for l in last_logs(g, 3)), "розыгрыш и оплата в логе")

    church = "greh-gordyni"   # разовая карта церкви (нужен Победитель — пусть им будет Красный)
    lua.execute('S.winner = "Red"')
    lua.execute(f'card2 = makeCard("{church}", "White"); playCard("White", card2, "White", 2, 10)')
    check(lua.eval('dlgButtons("White")') == 2, "чужое сословие: только Влияние (и отмена)")
    i1 = g.Res.get("White", "influence")
    lua.execute('dlg("White", 2)')
    check(g.Res.get("White", "influence") == i1, "отмена — ничего не списано")
    hp = lua.eval('Play.handAt(card2.getPosition())')
    check(hp == "White", "после отмены карта вернулась в руку")
    lua.execute('playCard("White", card2, "White", 2, 10); dlg("White", 1); flushTimers()')
    check(lua.eval('Piles.inCenter("discard", card2.getPosition())'), "разовая карта после оплаты ушла в сброс")
    lua.execute('S.winner = nil')

    fin = "hleba-i-zrelisch"
    opts = list(to_py(lua.eval(f'Pay.options("White", Data.card["{fin}"])')))
    check(opts == ["wealth"], f"финансовая карта для Генерала — только Богатство: {opts}")
    opts = list(to_py(lua.eval(f'Pay.options("Red", Data.card["{fin}"])')))
    check(opts == ["influence", "wealth"], "Патриций платит за финансовую Влиянием или Богатством")
    lua.execute('S.winner = "White"')
    opts = list(to_py(lua.eval(f'Pay.options("White", Data.card["{church}"])')))
    check(opts == ["influence", "church"], "Победитель платит за карту сословия Влиянием или Склонностью")
    lua.execute('S.winner = nil')
    lua.execute(f'card3 = makeCard("{fin}", "White"); playCard("White", card3, "White", 2, 10)')
    check(g._ui["attrs"]["dlg_White.active"] == "false" and lua.eval('Play.handAt(card3.getPosition())') == "White",
          "Богатства 0 — окно не открылось, карта вернулась в руку")
    check(any("Не хватает" in c for c in to_py(lua.eval("_chat"))[-2:]), "сообщение «Не хватает ресурсов»")

    lua.execute('card4 = makeCard("greh-gordyni", "Red"); playCard("Red", card4, "Red", 2, 10)')
    check(lua.eval('Play.handAt(card4.getPosition())') == "Red", "не в свой ход карту сыграть нельзя")
    win = lua.eval('findCard("Победитель")')
    lua.execute(f'card5 = makeCard("{win}", "White"); playCard("White", card5, "White", 2, 10)')
    check(lua.eval('Play.handAt(card5.getPosition())') == "White", "карту Победителя без трона не сыграть")

    print("Лимит постоянных карт")
    lua.execute(f'card6 = makeCard("{mil}", "White"); playCard("White", card6, "White", 0, 10); dlg("White", 1); flushTimers()')
    check(len(to_py(lua.eval('Play.permanentsOf("White")'))) == 2, "две постоянные карты — лимит не превышен")
    lua.execute(f'card7 = makeCard("{mil}", "White"); playCard("White", card7, "White", -2, 10); dlg("White", 1); flushTimers()')
    check(g._ui["attrs"]["dlg_White.active"] == "true", "третья постоянная — спрашивает, какую старую убрать")
    lua.execute('dlg("White", 1)')
    check(lua.eval('Piles.inCenter("discard", card1.getPosition())'), "выбранная старая карта ушла в сброс")
    check(len(to_py(lua.eval('Play.permanentsOf("White")'))) == 2, "постоянных карт снова 2")
    check(any("лимит" in l for l in last_logs(g, 3)), "вытеснение записано в лог")

    print("Сферы и сброс")
    # сферы того же ресурса (армия), что и стартовые «Казармы»
    army = to_py(lua.eval('(function() local t = {} for _, c in ipairs(Data.cards) do if c.category == "sphere" and c.resource == "Склонность армии" and c.id ~= "kazarmy" then table.insert(t, c.id) end end return t end)()'))
    lua.execute(f'sph2 = makeCard("{army[0]}", "White"); playCard("White", sph2, "White", -3, 2)')
    check(lua.eval('Tokens.inField("White", sph2.getPosition()) and Play.handAt(sph2.getPosition()) == nil'),
          "вторая сфера армии легла перед игроком бесплатно")
    check(len(to_py(lua.eval('Turn.spheres("White")'))) == 2, "у Генерала теперь 2 сферы")
    others = to_py(lua.eval('(function() local t = {} for _, c in ipairs(Data.cards) do if c.category == "sphere" and c.resource ~= "Склонность армии" and c.id ~= "cerkvi" and c.id ~= "bordeli" then table.insert(t, c.id) end end return t end)()'))
    for i in range(4):
        lua.execute(f'local s = makeCard("{others[i]}", "White"); playCard("White", s, "White", 0, 6)')
    check(len(to_py(lua.eval('Play.spheresOf("White")'))) == 6, "положено 6 сфер")
    xs = sorted(round(lua.eval(f'(function() local o = Play.spheresOf("White")[{k}] local x = Board.worldToSeat("White", o.getPosition().x, o.getPosition().z) return x end)()'), 2) for k in range(1, 7))
    check(len(set(xs)) == 6, f"сферы лежат в ряд, не друг на друге: {xs}")
    lua.execute(f'sph7 = makeCard("{others[4]}", "White"); playCard("White", sph7, "White", 0, 6)')
    check(g._ui["attrs"]["dlg_White.active"] == "true", "седьмая сфера — спрашивает, какую убрать")
    check(lua.eval('dlgButtons("White")') == 6, "на выбор — все 6 сфер")
    lua.execute('dlg("White", 1)')
    check(len(to_py(lua.eval('Play.spheresOf("White")'))) == 6, "после замены сфер снова 6")
    check(lua.eval('Tokens.inField("White", sph7.getPosition())'), "новая сфера легла на место старой")
    check(any("убирает в сброс сферу" in l for l in last_logs(g, 3)), "замена сферы в логе")
    lua.execute('UIx.refreshHost()')
    check(g._ui["attrs"]["vvZero.text"] == "«Цена нуля»: выкл", "надпись кнопки «Цена нуля» меняется через атрибут text")
    lua.execute(f'card8 = makeCard("{church}", "White"); playToCenter("White", card8, "discard")')
    check(any("сбрасывает" in l for l in last_logs(g, 2)), "карта, брошенная в «Сброс», — просто сброс")

    print("Перезагрузка во время оплаты")
    lua.execute(f'card9 = makeCard("{mil}", "White"); playCard("White", card9, "White", 2, 10)')
    check(g.S.pending["White"] is not None, "оплата ждёт ответа")
    lua.execute('Play.restore()')
    check(g.S.pending["White"] is None and lua.eval('Play.handAt(card9.getPosition())') == "White",
          "после загрузки незаконченный розыгрыш отменён, карта в руке")


def test_effects(lua, g):
    L = lua.execute
    E = lua.eval
    print("Эффекты: раскладка постоянных карт")
    L('_hands.Yellow = nil; S.current = "White"; S.pending = {}; S.permanents = {}')
    L('for _, c in ipairs(S.order) do for _, r in ipairs(Data.resources) do S.players[c].res[r.id] = 10 end end')
    L('d1 = makeCard("dezertirstvo", "White"); playCard("White", d1, "White", 2, 10)')
    check(E('Play.handAt(d1.getPosition())') == "White", "«Дезертирство» на своём поле — назад в руку")
    check(any("против которого" in c for c in to_py(E("_chat"))[-2:]), "подсказка: положите на поле цели")
    L('playCard("White", d1, "Red", 2, 10)')
    check(g._ui["attrs"]["dlg_White.active"] == "true", "на поле Красного — окно оплаты")
    L('dlg("White", 1); flushTimers()')
    check(E('S.permanents[d1.getGUID()].holder') == "Red", "карта учтена: лежит перед Красным, автор Белый")
    L('p1 = makeCard("prisyaga-voysk", "White"); playCard("White", p1, "Red", 0, 10)')
    check(E('Play.handAt(p1.getPosition())') == "White", "«Присяга войск» без трона не кладётся")

    print("Эффекты: начало хода")
    ra, wa = g.Res.get("Red", "army"), g.Res.get("White", "army")
    L('Turn.begin("Red")')
    check(g.Res.get("Red", "army") == ra - 1 + 0 and g.Res.get("White", "army") == wa + 1,
          "«Дезертирство»: у Красного −1 армии, у Белого +1")
    check(any("Срабатывает «Дезертирство»" in l for l in last_logs(g, 12)), "срабатывание в логе")
    L('S.current = "White"')

    print("Эффекты: разовые карты")
    L('S.players.Red.res.army = 10; S.players.White.res.wealth = 10')
    L('o1 = makeCard("obvineniya-v-korrupcii", "White"); playCard("White", o1, "White", 0, 6); dlg("White", 1); flushTimers()')
    check(g._ui["attrs"]["dlg_White.active"] == "true", "«Обвинения»: спрашивает цель")
    L('S.players.Red.res.people = 10; S.players.Red.res.influence = 10')
    L('dlg("White", 1)')   # Красный (первый из других по местам)
    check(E('dlgButtons("White")') == 2, "«Обвинения»: на выбор −3 народа или −3 Влияния")
    L('dlg("White", 1)')   # народ
    check(g.Res.get("Red", "people") == 7 and g.Res.get("Red", "army") == 10, "цель (Красный) теряет 3 народа")
    check(g.Res.get("White", "wealth") == 13, "Белый получает 3 Богатства")
    L('S.players.White.res.influence = 10')
    L('S.permanents = {}')
    L('l1 = makeCard("liturgiya", "White"); playCard("White", l1, "White", 0, 10); dlg("White", 1); flushTimers()')
    check(E('S.permanents[l1.getGUID()] ~= nil'), "«Литургия» — постоянная карта перед автором (конвертер)")
    i0, p0, c0 = g.Res.get("White", "influence"), g.Res.get("White", "people"), g.Res.get("White", "church")
    L('vvCardBtn1(l1, "White"); dlg("White", 2); dlg("White", 2); dlg("White", 1)')   # +2, +2, Готово
    check(g.Res.get("White", "influence") == i0 - 4 and g.Res.get("White", "people") == p0 + 2
          and g.Res.get("White", "church") == c0 + 2, "«Литургия»: 4 Влияния → +2 народа и +2 церкви")
    L('vvCardBtn1(l1, "White")')
    check(g._ui["attrs"]["dlg_White.active"] == "false", "«Литургия»: второй раз за ход — нельзя")
    dealt0 = to_py(E("_dealt")).get("White", 0)
    L('dn = makeCard("doneseniya", "White"); playCard("White", dn, "White", 0, 6); dlg("White", 1); flushTimers()')
    check(to_py(E("_dealt")).get("White", 0) == dealt0 + 2, "«Донесения»: взял 2 карты")
    L('S.players.White.res.influence = 20')
    L('for i = 1, 3 do makeCard("greh-gordyni", "Red") end')
    nred = len(to_py(E('Fx.hand("Red")')))
    L('ph = makeCard("perehvat", "White"); playCard("White", ph, "White", 0, 6); dlg("White", 1); flushTimers(); dlg("White", 1)')
    check(len(to_py(E('Fx.hand("Red")'))) == nred - 1, "«Перехват»: Красный сбросил случайную карту")
    L('sk = makeCard("smena-kursa", "White"); makeCard("greh-gordyni", "White"); makeCard("greh-gordyni", "White")')
    nh = len(to_py(E('Fx.hand("White")')))
    dealt1 = to_py(E("_dealt")).get("White", 0)
    L('playCard("White", sk, "White", 0, 6); dlg("White", 1); flushTimers(); dlg("White", 2); dlg("White", 3); dlg("White", 1); flushTimers()')
    check(to_py(E("_dealt")).get("White", 0) == dealt1 + 2, "«Смена курса»: сбросил 2 — взял 2")
    check(len(to_py(E('Fx.hand("White")'))) == nh - 1 - 2, "из руки ушли 2 карты и сама «Смена курса»")

    print("Эффекты: сферы")
    L('for _, c in ipairs(S.order) do for _, r in ipairs(Data.resources) do S.players[c].res[r.id] = 20 end end')
    red_sph = len(to_py(E('Play.spheresOf("Red")')))
    L('pz = makeCard("podzhog", "White"); playCard("White", pz, "White", 0, 6); dlg("White", 1); flushTimers()')
    L('dlg("White", 1); dlg("White", 1)')   # у кого: Красный; какую: первую
    check(len(to_py(E('Play.spheresOf("Red")'))) == red_sph - 1, "«Поджог»: у Красного одной сферой меньше")
    yel = len(to_py(E('Play.spheresOf("Yellow")')))
    wsp = len(to_py(E('Play.spheresOf("White")')))
    L('rq = makeCard("rekviziciya", "White"); playCard("White", rq, "White", 0, 6); dlg("White", 1); flushTimers()')
    L('dlg("White", 1)')   # какую сферу Жёлтого
    if wsp >= 6:
        check(g._ui["attrs"]["dlg_White.active"] == "true", "у Белого уже 6 сфер — спрашивает, какую свою сбросить")
        L('dlg("White", 1)')
    check(len(to_py(E('Play.spheresOf("Yellow")'))) == yel - 1, "«Реквизиция»: сфера ушла у Жёлтого")
    check(len(to_py(E('Play.spheresOf("White")'))) == min(6, wsp + 1), "и пришла к Белому")
    check(E('S.pending.White') is None, "розыгрыш закончен")
    L('S.current = "Red"; for _, s in ipairs(Play.spheresOf("Red")) do end')
    L('rz = makeCard("rodovye-zemli", "Red"); makeCard("kazarmy", "Red")')
    L('S.current = "White"')

    print("Эффекты: Десятина и Шантаж")
    L('S.players.Yellow.res.church = 10')
    ysph = to_py(E('#Play.spheresOf("Yellow")'))
    if ysph == 0:
        L('local s = makeCard("cerkvi", "Yellow"); s.setPosition(Play.sphereSpot("Yellow", 0))')
    L('ds = makeCard("desyatina", "White"); playCard("White", ds, "Yellow", 0, 6); dlg("White", 1); flushTimers()')
    check(g._ui["attrs"]["dlg_White.active"] == "true", "«Десятина»: спрашивает, на какую сферу")
    L('dlg("White", 1)')
    check(E('S.permanents[ds.getGUID()].on') is not None, "«Десятина» лежит на сфере Жёлтого")
    w0 = g.Res.get("White", "wealth")
    L('Turn.begin("Yellow")')
    check(g.Res.get("White", "wealth") == w0 + 1, "доход сферы Жёлтого принёс Белому +1 Богатства")
    L('S.current = "White"; S.pending = {}')
    L('sh = makeCard("shantazh", "White"); playCard("White", sh, "Red", 1, 10); dlg("White", 1); flushTimers()')
    check(g._ui["attrs"]["dlg_White.active"] == "true", "третья постоянная карта — спрашивает, какую убрать")
    L('dlg("White", 1)')   # убрать «Дезертирство»
    rw, ww = g.Res.get("Red", "wealth"), g.Res.get("White", "wealth")
    L('Turn.begin("Red")')
    check(g._ui["attrs"]["dlg_White.active"] == "true", "«Шантаж»: автор выбирает, чем платит жертва")
    check(E('dlgButtons("White")') == 4, "«Шантаж»: на выбор только 4 Склонности")
    rc, wc = g.Res.get("Red", "church"), g.Res.get("White", "church")
    L('dlg("White", 2)')   # вторая Склонность — церковь
    check(g.Res.get("Red", "church") == rc - 1 and g.Res.get("White", "church") == wc + 1
          and g.Res.get("Red", "wealth") == rw, "жертва заплатила 1 Склонности церкви")
    check(len(E('sh').buttons) == 1, "на «Шантаже» есть кнопка «Откупиться»")
    L('S.pending = {}; S.current = "Red"; vvCardBtn1(sh, "White")')
    check(E('S.permanents[sh.getGUID()] ~= nil'), "автор откупиться не может (кнопка для жертвы)")
    L('S.players.Red.res.influence = 10; S.players.Red.res.wealth = 10; vvCardBtn1(sh, "Red")')
    check(E('dlgButtons("Red")') == 3, "откуп: 6 Влияния или 6 Богатства (и отмена)")
    L('dlg("Red", 1); flushTimers()')
    check(E('S.permanents[sh.getGUID()] == nil') and g.Res.get("Red", "influence") == 4,
          "Красный откупился за 6 Влияния — «Шантаж» ушёл в сброс")
    L('S.current = "White"')

    print("Эффекты: Вето")
    L('dn2 = makeCard("doneseniya", "White")')
    dealt2 = to_py(E("_dealt")).get("White", 0)
    L('playCard("White", dn2, "White", 0, 6); dlg("White", 1); flushTimers()')
    check(E('S.react == nil'), "окна ожидания «Вето» нет")
    check(to_py(E("_dealt")).get("White", 0) > dealt2, "«Донесения» сработали сразу")
    check(E('Data.card.veto.automation') == "manual", "«Вето» пока вручную")

    print("Эффекты: Гвардия и Трибунал")
    # неразыгранная «Гвардия» просто лежит на поле Красного — не защищает
    L('gv0 = makeCard("gvardiya", "Red"); gv0.setPosition(Board.seatToWorld("Red", -6, 10, 1))')
    L('S.players.Red.res.people = 3')
    L('o0 = makeCard("obvineniya-v-korrupcii", "White"); playCard("White", o0, "White", 0, 6); dlg("White", 1); flushTimers(); dlg("White", 1); dlg("White", 1)')
    check(g.Res.get("Red", "people") == 0, f"неразыгранная «Гвардия» не защищает (народ {g.Res.get('Red', 'people')})")
    L('gv0.destruct()')
    L('gv = makeCard("gvardiya", "White"); playCard("White", gv, "Red", -6, 10)')
    check(E('S.permanents[gv.getGUID()] ~= nil and S.permanents[gv.getGUID()].class'), "«Гвардия» лежит перед Красным (вне лимита)")
    L('S.players.Red.res.people = 2')
    L('o2 = makeCard("obvineniya-v-korrupcii", "White"); playCard("White", o2, "White", 0, 6); dlg("White", 1); flushTimers(); dlg("White", 1); dlg("White", 1)')
    check(g.Res.get("Red", "people") == 1, "«Гвардия»: народ Красного не ниже 1 (2 → 1, а не 0)")
    before = len(to_py(E('Play.permanentsOf("White")')))
    L('tb = makeCard("voennyy-tribunal", "White"); playCard("White", tb, "White", 0, 6); dlg("White", 1); flushTimers(); dlg("White", 1)')
    check(len(to_py(E('Play.permanentsOf("White")'))) == before - 1, "«Военный трибунал» снял постоянную карту")

    print("Классовые карты из своей зоны")
    L('S.current = "White"; S.pending = {}')
    L('gz = makeCard("gvardiya", "White"); gz.setPosition(Board.seatZonePos("White", "class", 1))')
    L('gz.held_by_color = "White"; onObjectPickUp("White", gz); gz.held_by_color = nil')
    L('local p = Board.seatToWorld("Red", -6, 10, 1); gz.pos = {x = p[1], y = p[2], z = p[3]}; onObjectDrop("White", gz); flushTimers()')
    check(E('S.permanents[gz.getGUID()] ~= nil'), "«Гвардию» взяли из зоны классовых карт и положили перед Красным — разыграна")
    L('gz.held_by_color = "White"; onObjectPickUp("White", gz); gz.held_by_color = nil')
    L('local p = Board.seatZonePos("White", "class", 1); gz.pos = {x = p[1], y = p[2], z = p[3]}; onObjectDrop("White", gz)')
    check(E('#Fx.permanents() == 0 or S.permanents[gz.getGUID()] == nil'), "вернули «Гвардию» в свою зону — снята")
    L('gz.destruct()')
    L('pl1 = makeCard("yad-v-kubke", "White"); pl1.setPosition(Board.seatZonePos("White", "class", 1))')
    L('pl1.held_by_color = "White"; onObjectPickUp("White", pl1); pl1.held_by_color = nil')
    L('local p = Board.seatToWorld("White", 0, 6, 1); pl1.pos = {x = p[1], y = p[2], z = p[3]}; onObjectDrop("White", pl1); flushTimers()')
    rot = to_py(E('pl1.getRotation()'))
    check(rot and abs(float(rot[2] if isinstance(rot, list) else rot.get("3", rot.get("z", 0))) - 180) < 1, f"заговор лёг рубашкой вверх ({rot})")
    check(not any("Яд в кубке" in l for l in last_logs(g, 3)), "в логе нет названия заговора")
    L('pl2 = makeCard("delatel-koroley", "White"); pl2.setPosition(Board.seatZonePos("White", "class", 1))')
    L('pl2.held_by_color = "White"; onObjectPickUp("White", pl2); pl2.held_by_color = nil')
    L('local p = Board.seatToWorld("White", 2, 6, 1); pl2.pos = {x = p[1], y = p[2], z = p[3]}; onObjectDrop("White", pl2); flushTimers()')
    check(E('Board.inSeatZone("White", "class", pl2.getPosition())'), "второй заговор не выложить — вернулся в зону")
    L('onObjectRotate(pl1, 0, 0, "White", 0, 180)')
    check(any("раскрывает заговор «Яд в кубке»" in l for l in last_logs(g, 2)), "раскрытие заговора в логе")
    L('pl2.held_by_color = "White"; onObjectPickUp("White", pl2); pl2.held_by_color = nil')
    L('local p = Board.seatToWorld("White", 2, 6, 1); pl2.pos = {x = p[1], y = p[2], z = p[3]}; onObjectDrop("White", pl2); flushTimers()')
    check(E('Board.inSeatZone("White", "class", pl2.getPosition())'), "раскрытый заговор ещё на столе — второй не выложить")
    # заговор на краю зоны не засчитывается как выложенный
    L('local p = Board.seatZonePos("White", "class", 1); local q = Board.seatToWorld("White", Board.seatZone("White", "class").x + 2.2, Board.seatZone("White", "class").z, 1)')
    L('pl1.held_by_color = "White"; onObjectPickUp("White", pl1); pl1.held_by_color = nil')
    L('local p = Board.seatZonePos("White", "class", 1); pl1.pos = {x = p[1], y = p[2], z = p[3]}; onObjectDrop("White", pl1)')
    check(E('S.plots.White == nil and S.plot_wait.White == true'), "вернули заговор в зону — учтено, новый только в следующий ход")
    check(abs(float(to_py(E('pl1.getRotation()'))[2])) < 1, "вернувшийся заговор лицом вверх")
    L('pl2.held_by_color = "White"; onObjectPickUp("White", pl2); pl2.held_by_color = nil')
    L('local p = Board.seatToWorld("White", 2, 6, 1); pl2.pos = {x = p[1], y = p[2], z = p[3]}; onObjectDrop("White", pl2); flushTimers()')
    check(E('Board.inSeatZone("White", "class", pl2.getPosition())'), "в тот же ход новый заговор не выложить")
    L('Play.newTurn("White")')
    L('pl2.held_by_color = "White"; onObjectPickUp("White", pl2); pl2.held_by_color = nil')
    L('local p = Board.seatToWorld("White", 2, 6, 1); pl2.pos = {x = p[1], y = p[2], z = p[3]}; onObjectDrop("White", pl2); flushTimers()')
    check(E('S.plots.White == pl2.getGUID()'), "в следующий ход — можно")
    L('pl1.destruct(); pl2.destruct(); S.plots = {}; S.plot_wait = {}')

    print("Эффекты: остальные карты")
    L('for _, c in ipairs(S.order) do for _, r in ipairs(Data.resources) do S.players[c].res[r.id] = 20 end end')
    L('S.permanents = {}; S.pending = {}; S.current = "White"')
    # у Красного — сфера для выкупа
    L('rs = makeCard("trakt" .. "iry", "Red"); rs.setPosition(Play.sphereSpot("Red", 1))')
    rsph = len(to_py(E('Play.spheresOf("Red")')))
    L('vk = makeCard("vykup", "White"); playCard("White", vk, "White", 0, 6); dlg("White", 1); flushTimers()')
    L('while _ui.attrs["dlg_White.active"] == "true" do dlg("White", 1) end')   # у кого / какую / своя сфера на сброс
    check(g._ui["attrs"]["dlg_Red.active"] == "true", "«Выкуп»: владелец решает — отдать или откупиться")
    L('dlg("Red", 2)')
    check(g.Res.get("Red", "wealth") == 15 and len(to_py(E('Play.spheresOf("Red")'))) == rsph,
          "владелец отказался: заплатил 5 Богатства в банк, сфера осталась у него")
    L('S.players.Red.res.wealth = 3')
    L('vk2 = makeCard("vykup", "White"); playCard("White", vk2, "White", 0, 6); dlg("White", 1); flushTimers()')
    L('while _ui.attrs["dlg_White.active"] == "true" do dlg("White", 1) end')
    check(E('dlgButtons("Red")') == 1, "Богатства на отказ не хватает — только «Отдать»")
    w0 = g.Res.get("White", "wealth")
    L('dlg("Red", 1); while _ui.attrs["dlg_White.active"] == "true" do dlg("White", 1) end')
    check(g.Res.get("Red", "wealth") == 3 and g.Res.get("White", "wealth") == w0, "сфера отдана даром — Богатство ни у кого не изменилось")
    check(len(to_py(E('Play.spheresOf("Red")'))) == rsph - 1, "сфера ушла от Красного")

    L('S.players.White.res.wealth = 20')
    L('S.permanents = {}')
    L('hz = makeCard("hleba-i-zrelisch", "White"); playCard("White", hz, "White", 0, 10); dlg("White", 1); flushTimers()')
    w0, p0 = g.Res.get("White", "wealth"), g.Res.get("White", "people")
    L('vvCardBtn1(hz, "White"); dlg("White", 6); dlg("White", 1)')   # «Всё», «Готово»
    check(g.Res.get("White", "wealth") == w0 - 5 and g.Res.get("White", "people") == p0 + 5,
          "«Хлеба и зрелищ»: не больше 5 Богатства → +5 народа")

    a0 = g.Res.get("White", "aristocracy")
    n = len(to_py(E('Play.spheresOf("White")')))
    L('rd = makeCard("rodoslovnaya", "White"); playCard("White", rd, "White", 0, 6); dlg("White", 1); flushTimers()')
    check(g.Res.get("White", "aristocracy") == a0 + n, f"«Родословная»: +{n} аристократии за сферы")

    L('pt = makeCard("peticiya-naroda", "White"); playToCenter("White", pt, "center"); dlg("White", 1); flushTimers()')
    yp = g.Res.get("Yellow", "people")
    L('Turn.begin("Yellow")')
    check(g.Res.get("Yellow", "people") == yp - 1, "«Петиция народа» в центре: каждый в начале хода −1 народа")
    L('S.current = "White"; S.pending = {}')

    L('rv = makeCard("reviziya", "White"); playCard("White", rv, "Red", 2, 10); dlg("White", 1); flushTimers()')
    L('while _ui.attrs["dlg_White.active"] == "true" do dlg("White", 1) end')
    rw = g.Res.get("Red", "wealth")
    L('Turn.begin("Red")')
    check(g.Res.get("Red", "wealth") == rw - 1, "«Ревизия»: −1 Богатства")
    check(any("Ревизия" in c and "осталось" in c for c in to_py(E("_chat"))[-8:]), "автор видит остаток Богатства")
    L('S.current = "White"; S.pending = {}')

    L('pm = makeCard("pamflety", "White"); playCard("White", pm, "Yellow", 2, 10); dlg("White", 1); flushTimers()')
    L('while _ui.attrs["dlg_White.active"] == "true" do dlg("White", 1) end')
    yp = g.Res.get("Yellow", "people")
    L('S.current = "Red"; vvCardBtn1(pm, "Red"); dlg("Red", 1)')
    check(g.Res.get("Yellow", "people") == yp - 1, "«Памфлеты»: любой в свой ход платит 1 Влияния — цель −1 народа")
    L('S.current = "White"; S.pending = {}')

    L('S.permanents = {}')
    L('fm = makeCard("finansovye-mahinacii", "White"); playCard("White", fm, "White", 3, 10); dlg("White", 1); flushTimers()')
    L('makeCard("greh-gordyni", "White"); makeCard("greh-gordyni", "White")')
    w0 = g.Res.get("White", "wealth")
    L('vvCardBtn1(fm, "White"); dlg("White", 2); dlg("White", 3); dlg("White", 1)')
    check(g.Res.get("White", "wealth") == w0 + 2, "«Финансовые махинации»: сбросил 2 карты — +2 Богатства")
    L('vvCardBtn1(fm, "White")')
    check(g._ui["attrs"]["dlg_White.active"] == "false", "второй раз за ход — нельзя")

    L('rz = makeCard("rodovye-zemli", "White"); playCard("White", rz, "White", 3, 6); dlg("White", 1); flushTimers()')
    check(g._ui["attrs"]["dlg_White.active"] == "true", "«Родовые земли»: спрашивает, на какую свою сферу")
    L('dlg("White", 1)')
    protected = E('S.permanents[rz.getGUID()].on')
    check(E(f'Fx.protected("{protected}")'), "сфера под «Родовыми землями» защищена")
    check(E(f'(function() for _, o in ipairs(Fx.vulnerableSpheres("White")) do if o.getGUID() == "{protected}" then return false end end return true end)()'),
          "её нельзя забрать или уничтожить")

    L('S.current = "White"; S.pending = {}')
    L('ig = makeCard("indulgenciya", "White"); playCard("White", ig, "White", 0, 6)')
    check(E('Play.handAt(ig.getPosition())') == "White", "«Индульгенция» без чужих карт на столе — назад в руку")
    L('S.current = "Yellow"')
    L('ig2 = makeCard("indulgenciya", "Yellow"); playCard("Yellow", ig2, "Yellow", 0, 6); dlg("Yellow", 1); flushTimers()')
    yw = g.Res.get("Yellow", "wealth")
    L('(function() local l = {} for _, e in ipairs(Fx.permanents()) do if e.info.author ~= "Yellow" and not e.info.class then table.insert(l, e) end end for i, e in ipairs(l) do if e.guid == pm.getGUID() then dlg("Yellow", i) end end end)()')
    check(E('S.permanents[pm.getGUID()] == nil'), "«Индульгенция»: Жёлтый снял с себя «Памфлеты»")
    check(g.Res.get("Yellow", "wealth") == yw, "с себя — без платы")
    L('S.current = "White"; S.pending = {}')

    L('ar = makeCard("arhiv", "White"); playCard("White", ar, "White", 0, 6); dlg("White", 1); flushTimers()')
    L('while _ui.attrs["dlg_White.active"] == "true" do dlg("White", 1) end')
    check(any("берёт из сброса" in l for l in last_logs(g, 3)), "«Архив»: карта из сброса взята в руку")
    L('sc = makeCard("razvedka", "White"); playCard("White", sc, "White", 0, 6); dlg("White", 1); flushTimers()')
    check(g._ui["values"]["dlgt_White"].startswith("Верх колоды"), "«Разведка»: показаны 3 верхние карты")
    L('dlg("White", 1); dlg("White", 2); flushTimers(); dlg("White", 1); flushTimers()')
    check(any("под колоду" in l for l in last_logs(g, 3)), "одну карту положил под колоду")
    hw, hr = len(to_py(E('Fx.hand("White")'))), len(to_py(E('Fx.hand("Red")')))
    L('pp = makeCard("podmetnoe-pismo", "White"); playCard("White", pp, "White", 0, 6); dlg("White", 1); flushTimers(); dlg("White", 1)')
    check(len(to_py(E('Fx.hand("Red")'))) == hr, "«Подмётное письмо»: у Красного столько же карт")
    check(any("обмениваются" in l for l in last_logs(g, 3)), "обмен в логе (без названий в общем логе)")

    print("Эффекты: снятие и присвоение чужих карт")
    L('S.permanents = {}; S.pending = {}')
    L('for _, c in ipairs(S.order) do for _, r in ipairs(Data.resources) do S.players[c].res[r.id] = 20 end end')
    L('S.current = "Red"; dz = makeCard("dezertirstvo", "Red"); playCard("Red", dz, "Yellow", 2, 10); dlg("Red", 1); flushTimers()')
    L('while _ui.attrs["dlg_Red.active"] == "true" do dlg("Red", 1) end')
    check(E('S.permanents[dz.getGUID()] ~= nil'), "Красный положил «Дезертирство» перед Жёлтым")
    L('S.current = "White"')
    ra = g.Res.get("Red", "aristocracy")
    L('ss = makeCard("skandal-v-svete", "White"); playCard("White", ss, "White", 0, 6); dlg("White", 1); flushTimers(); dlg("White", 1)')
    check(E('S.permanents[dz.getGUID()] == nil'), "«Скандал в свете» снял чужую карту")
    check(g.Res.get("Red", "aristocracy") == ra - 2, "автор снятой карты (Красный) −2 аристократии")
    L('S.current = "Red"; dz2 = makeCard("dezertirstvo", "Red"); playCard("Red", dz2, "Yellow", 2, 10); dlg("Red", 1); flushTimers()')
    L('while _ui.attrs["dlg_Red.active"] == "true" do dlg("Red", 1) end')
    L('S.current = "White"')
    L('su = makeCard("samoupravstvo", "White"); playCard("White", su, "White", 0, 6); dlg("White", 1); flushTimers(); dlg("White", 1)')
    check(E('S.permanents[dz2.getGUID()].author') == "White", "«Самоуправство»: автор карты теперь Белый")
    check(E('S.permanents[dz2.getGUID()].holder') == "Yellow", "карта осталась перед Жёлтым")
    wa, ya = g.Res.get("White", "army"), g.Res.get("Yellow", "army")
    L('Turn.begin("Yellow")')
    check(g.Res.get("White", "army") == wa + 1 and g.Res.get("Yellow", "army") == ya - 1,
          "присвоенное «Дезертирство» работает на Белого")
    L('S.current = "Red"; S.pending = {}; pm2 = makeCard("pamflety", "Red"); playCard("Red", pm2, "Yellow", 2, 10); dlg("Red", 1); flushTimers()')
    L('while _ui.attrs["dlg_Red.active"] == "true" do dlg("Red", 1) end')
    L('S.current = "White"')
    rw = g.Res.get("Red", "wealth")
    L('pk = makeCard("perekup", "White"); playCard("White", pk, "White", 0, 6); dlg("White", 1); flushTimers(); dlg("White", 1)')
    check(E('S.permanents[pm2.getGUID()] == nil'), "«Перекуп» снял чужие «Памфлеты»")
    check(E('Play.handAt(pm2.getPosition())') == "White", "«Памфлеты» ушли Белому в руку")
    check(g.Res.get("Red", "wealth") == rw + 2, "автор (Красный) получил 2 Богатства")
    L('ig3 = makeCard("indulgenciya", "Yellow"); S.current = "Yellow"; playCard("Yellow", ig3, "Yellow", 0, 6); dlg("Yellow", 1); flushTimers()')
    L('S.players.Red.res.wealth = 20; S.players.Red.res.influence = 20')
    # единственная чужая для Жёлтого карта — «Дезертирство» Белого перед ним самим: снимает с себя, без платы
    yw = g.Res.get("Yellow", "wealth")
    L('dlg("Yellow", 1)')
    check(E('S.permanents[dz2.getGUID()] == nil'), "«Индульгенция» сняла присвоенное «Дезертирство»")
    check(g.Res.get("Yellow", "wealth") == yw, "сняла с себя — платы нет")
    L('S.current = "Red"; S.pending = {}; dz3 = makeCard("dezertirstvo", "Red"); playCard("Red", dz3, "Yellow", 2, 10); dlg("Red", 1); flushTimers()')
    L('while _ui.attrs["dlg_Red.active"] == "true" do dlg("Red", 1) end')
    L('S.current = "White"; S.players.Yellow.res.wealth = 5')
    ww = g.Res.get("White", "wealth")
    L('ig4 = makeCard("indulgenciya", "White"); playCard("White", ig4, "White", 0, 6); dlg("White", 1); flushTimers(); dlg("White", 1)')
    check(E('S.permanents[dz3.getGUID()] == nil'), "«Индульгенция» сняла карту Красного с Жёлтого")
    check(g.Res.get("Yellow", "wealth") == 3 and g.Res.get("White", "wealth") == ww + 2,
          "сняла с другого — он (Жёлтый) платит разыгравшему 2 Богатства")
    L('S.current = "White"; S.pending = {}; S.permanents = {}')

    print("Классовые карты: содержание Гвардии и доход с Долга")
    # сферы Богатства Белого на время убраны со стола, чтобы доход не мешал счёту
    L('_away = {} for _, o in ipairs(Play.spheresOf("White")) do if Data.card[o.getGMNotes()].resource == "Богатство" then table.insert(_away, {o, o.getPosition()}) o.setPosition({0, 1, -40}) end end')
    L('S.players.White.res.wealth = 2')
    L('gu = makeCard("gvardiya", "White"); playCard("White", gu, "Red", -6, 10)')
    check(E('S.permanents[gu.getGUID()] ~= nil'), "«Гвардия» лежит перед Красным")
    L('Turn.begin("White")')
    check(g.Res.get("White", "wealth") == 1, "в начале хода Генерал (автор) платит 1 Богатства за Гвардию")
    L('S.players.White.res.wealth = 0; S.pending = {}')
    L('Turn.begin("White")')
    check(E('S.permanents[gu.getGUID()] == nil'), "нечем платить — Гвардия распускается")
    L('S.current = "White"; S.pending = {}; gu.destruct()')
    L('S.players.Red.res.influence = 10')
    L('dg = makeCard("dolg", "Red"); dg.setPosition(Board.seatToWorld("Yellow", 2, 10, 1))')
    L('S.permanents[dg.getGUID()] = {id = "dolg", author = "Red", holder = "Yellow", class = true, seq = Fx.nextSeq()}')
    L('Turn.begin("Red")')
    check(any("Долг" in l and "Влияние +1" in l for l in last_logs(g, 14)), "«Долг» перед должником: Патриций +1 Влияния в начале своего хода")
    L('S.permanents[dg.getGUID()] = nil; dg.destruct(); S.current = "White"; S.pending = {}')
    L('for _, a in ipairs(_away) do a[1].setPosition(a[2]) end')

    print("Потолок ресурса 59")
    L('S.players.White.res.church = 58')
    L('Res.change("White", "church", 5, "тест")')
    check(g.Res.get("White", "church") == 59, "излишек сверх 59 сгорает")
    L('S.players.White.res.church = 20')

    print("Меняла и коробка")
    L('S.current = "White"; S.pending = {}; S.changer_off = false')
    L('for _, r in ipairs(Data.resources) do S.players.White.res[r.id] = 10 end')
    L('mc = makeCard("dezertirstvo", "White"); playToCenter("White", mc, "changer")')
    check(g.Res.get("White", "army") == 11, "военная карта у Менялы — +1 армии")
    L('mc2 = makeCard("reviziya", "White"); playToCenter("White", mc2, "changer")')
    check(g.Res.get("White", "wealth") == 11, "финансовая карта у Менялы — +1 Богатства")
    L('mc3 = makeCard("doneseniya", "White"); playToCenter("White", mc3, "changer")')
    check(g.Res.get("White", "influence") == 11, "общее действие у Менялы — +1 Влияния")
    L('S.current = "Red"; mc4 = makeCard("pamflety", "White"); playToCenter("White", mc4, "changer")')
    check(E('Play.handAt(mc4.getPosition())') == "White" and g.Res.get("White", "people") == 10, "в чужой ход Меняла карту не берёт")
    L('S.current = "White"')
    L('bx = makeCard("pamflety", "White"); playToCenter("White", bx, "box")')
    check(g.Res.get("White", "wealth") == 12, "продажа в коробку — +1 Богатства")
    check(E('Piles.inCenter("box", bx.getPosition())'), "проданная карта лежит в коробке")
    dealt0 = to_py(E("_dealt")).get("White", 0)
    L('vvBuyBtn(makePlayer("White"))')
    check(to_py(E("_dealt")).get("White", 0) == dealt0 + 1 and g.Res.get("White", "influence") == 8,
          "«Купить карту»: 3 Влияния — 1 карта")
    L('S.changer_off = true; mc5 = makeCard("pamflety", "White"); playToCenter("White", mc5, "changer")')
    check(E('Play.handAt(mc5.getPosition())') == "White", "Менялу убрали законом — карту не берёт")
    L('vvBuyBtn(makePlayer("White"))')
    check(g.Res.get("White", "influence") == 8, "и платного добора нет")
    L('S.changer_off = false; S.permanents = {}')

    print("Эффекты: ручные карты")
    L('S.players.White.res.influence = 20')
    L('mn = makeCard("veto", "White"); playCard("White", mn, "White", 0, 6); dlg("White", 1); flushTimers()')
    check(any("вручную" in l for l in last_logs(g, 4)), "у ручной карты в логе — «применяется вручную»")

def test_war(lua, g):
    L = lua.execute
    E = lua.eval
    shorts = {r: E(f'Data.res["{r}"].short') for r in ["influence", "wealth", "army", "church", "aristocracy", "people"]}

    def logs(n=12):
        return last_logs(g, n)

    def title(color):
        return g._ui["values"][f"dlgt_{color}"] or ""

    def active(color):
        return g._ui["attrs"][f"dlg_{color}.active"] == "true"

    def pick(color, sub):
        for i in range(1, 11):
            if g._ui["attrs"][f"dlg_{color}_{i}.active"] == "true" and sub in (g._ui["attrs"][f"dlg_{color}_{i}.text"] or ""):
                L(f'dlg("{color}", {i})')
                return True
        return False

    def bid(color, side=None, amounts=None):
        amounts = amounts or {}
        for _ in range(20):
            if not active(color):
                return
            t = title(color)
            if t.startswith("Гражданская война. Чью"):
                if side is None:
                    pick(color, "Не участвовать")
                else:
                    pick(color, "трон" if side == "d" else "претендент")
            elif t.startswith("Сколько"):
                rid = next(r for r, sh in shorts.items() if t.startswith("Сколько " + sh + " "))
                L(f'dlg("{color}", {amounts.get(rid, 0) + 1})')
            elif t.startswith("Ваш взнос"):
                L(f'dlg("{color}", 1)')
                return
            else:
                return

    def reset(winner="Red"):
        L('if S.war then S.war = nil end')
        L('for _, c in ipairs(S.order) do UIx.clearDialogs(c) end')
        L('S.permanents = {}; S.pending = {}; S.current = "White"; S.claim = nil; S.codex = {}; S.vote = nil; S.oath = nil; S.plots = {}; S.vote_turn = {}')
        L(f'S.winner = {"nil" if winner is None else repr(winner).replace(chr(39), chr(34))}; S.reign = 5')
        L('for _, c in ipairs(S.order) do for _, r in ipairs(Data.resources) do S.players[c].res[r.id] = 10 end end')
        L('S.players.White.class = "general"; S.players.Red.class = "patrician"; S.players.Yellow.class = "bishop"')
        L('S.players.White.res.army = 30; S.turn = S.turn + 1')

    print("Гражданская война: трон устоял, трофеи защитникам")
    reset()
    L('local r = Codex.newRecord("Red", "Старый указ", "free"); r.reign = 4; Codex.push(r)')
    L('Codex.push(Codex.newRecord("Red", "Указ о войске", "free")); Codex.top().supporters = {"Yellow"}')
    check(E('War.sword()') == 1, "Меч Бренна: только законы этого правления Победителя (1 из 2)")
    L('vvClaimBtn(makePlayer("White"))')
    check(E('S.war ~= nil') and E('S.war.kind') == "throne" and E('S.war.a') == "White" and E('S.war.d') == "Red", "претензия на занятый трон — война против Победителя")
    check(E('S.unlocked.war') == True, "прецедент: карты войны замешаны")
    check(E('War.limit("White", "army")') == 4 and E('War.limit("Red", "army")') == 2, "лимит взноса: 30 армии → 4, 10 → 2")
    L('vvEndTurnBtn(makePlayer("White"))')
    check(E('S.current') == "White", "пока идёт война, ход не закончить")
    bid("White", amounts={"army": 4, "influence": 2})
    check(E('S.war.phase') == "bids" and any("тайный выбор" in l for l in logs(3)), "взнос подан тайно, в общем логе без сумм")
    check(not any("армия" in l and "30→26" in l for l in g.S.log_public.values()), "списания до раскрытия нет")
    bid("Red", amounts={"army": 2, "influence": 1})
    bid("Yellow", side="d", amounts={"wealth": 2, "church": 2})
    check(E('S.war.phase') == "after", "все подали — казны вскрыты")
    check(any("Казны вскрыты" in l and "— 9" in l and "— 6" in l for l in logs(4)), "видны только суммы: трон 9 (взносы 7 + меч 1 + щит 1), претендент 6")
    check(g.Res.get("White", "army") == 26 and g.Res.get("Red", "army") == 8, "взносы списаны при раскрытии")
    L('dlg("White", 1); dlg("Red", 1)')
    check(E('S.war.phase') == "after", "ждём, пока «Дальше» нажмут все")
    L('dlg("Yellow", 1)')
    check(g.Res.get("Yellow", "army") == 14 and g.Res.get("Yellow", "influence") == 12, "трофеи: казна претендента (4 армии, 2 Влияния) — союзнику трона")
    check(active("Red") and "Что сделать" in title("Red"), "Победитель войны выбирает кару")
    wi = g.Res.get("White", "influence")
    pick("Red", "половину")
    check(g.Res.get("White", "influence") == wi - wi // 2 and E('S.war') is None, "кара: половина Влияния; война окончена")
    check(E('S.winner') == "Red", "трон устоял")

    print("Гражданская война: «Делатель королей», карты войны, «Перебежчик», «Услуга»")
    reset()
    L('S.players.Yellow.class = "aristocrat"; S.players.Yellow.res.aristocracy = 15')
    L('dk = makeCard("delatel-koroley", "Yellow"); S.plots = {Yellow = dk.getGUID()}')
    L('us = makeCard("usluga", "Yellow"); us.setPosition(Board.seatZonePos("Yellow", "class"))')
    L('Codex.push(Codex.newRecord("Red", "Указ", "free"))')
    L('vvClaimBtn(makePlayer("White"))')
    check(active("Yellow") and "Делатель" in title("Yellow"), "Аристократу предложено раскрыть «Делателя королей»")
    L('dlg("Yellow", 1)')
    check(E('S.war.kingmaker') == "Yellow", "«Делатель королей» раскрыт: Меч Бренна — претенденту")
    L('S.players.White.res.influence = 10; gs = makeCard("generalnoe-srazhenie", "White"); playCard("White", gs, "White", 0, 6); dlg("White", 1)')
    pick("White", "претендент")
    check(E('S.war.double_army.a') == True, "«Генеральное сражение»: армия претендента весит вдвое")
    bid("White", amounts={"army": 4})
    bid("Red", amounts={"army": 2, "influence": 2})
    bid("Yellow", side="a", amounts={"aristocracy": 2})
    check(E('War.totals().a') == 11 and E('War.totals().d') == 4, "претендент 4×2 + 2 + меч 1 = 11, трон 4")
    L('pb = makeCard("perebezhchik", "Red"); S.players.Red.res.influence = 10; playCard("Red", pb, "Red", 0, 6)')
    check(any("Лидер стороны" in c for c in g._chat.values()), "лидер стороны перебежать не может")
    L('pb2 = makeCard("perebezhchik", "Yellow"); playCard("Yellow", pb2, "Yellow", 0, 6); dlg("Yellow", 1)')
    check(E('War.totals().a') == 9 and E('War.totals().d') == 6, "«Перебежчик»: взнос Жёлтого ушёл к трону (9 : 6)")
    L('dlg("White", 1); dlg("Red", 1); dlg("Yellow", 1)')
    check(E('S.winner') is None or E('S.winner') == "White", "претендент победил")
    pick("White", "половину")
    check(E('S.winner') == "White" and E('S.players.Red.class') == "patrician", "претендент сел на трон, бывший Победитель жив (класс тот же)")
    L('dlg("White", 2)')   # без бесплатного закона
    check(E('S.permanents[us.getGUID()] ~= nil') and E('S.permanents[us.getGUID()].holder') == "White", "перед новым Победителем — «Услуга» Аристократа")
    wi, wa = g.Res.get("White", "influence"), g.Res.get("White", "aristocracy")
    L('Fx.turnStart("White", function() end)')
    check(g.Res.get("White", "influence") == wi, "требование не озвучено — потерь нет")
    L('S.current = "Yellow"; Fx.button(us, "Yellow", 1)')
    L('vvDlgText(makePlayer("Yellow"), "Отдай мне Бальные залы", "dlgin_Yellow"); dlg("Yellow", 1)')
    check(E('S.permanents[us.getGUID()].demand') == "Отдай мне Бальные залы", "Аристократ озвучил требование")
    L('Fx.turnStart("White", function() end)')
    check(g.Res.get("White", "influence") == wi - 1 and g.Res.get("White", "aristocracy") == wa - 1, "пока не выполнено: −1 Влияния и −1 аристократии в начале хода Победителя")
    L('Fx.button(us, "Yellow", 2)')
    check(E('S.permanents[us.getGUID()]') is None and E('Board.inSeatZone("Yellow", "class", us.getPosition())') == True, "«Выполнено» — «Услуга» вернулась к Аристократу")

    print("Гражданская война: Клятва, «Кто не с нами», «Военные поставки», смена класса")
    reset()
    L('Codex.push(Codex.newRecord("Red", "Клятвенный указ", "free")); S.oath = {uid = Codex.top().uid, winner = "Red", sworn = {"Yellow"}}')
    L('S.current = "Yellow"; S.players.Yellow.res.church = 30; vvClaimBtn(makePlayer("Yellow"))')
    check(E('S.war') is None, "присягнувший не объявляет войну Победителю")
    L('S.current = "White"; vvClaimBtn(makePlayer("White"))')
    check(E('dlgButtons("Yellow")') == 2, "присягнувший может вложиться только за трон")
    bid("Yellow")   # не участвует
    L('kn = makeCard("kto-ne-s-nami-tot-protiv-nas", "Red"); playCard("Red", kn, "Red", 0, 6); dlg("Red", 1)')
    check(active("Yellow") and "Чью казну" in title("Yellow"), "«Кто не с нами»: не вложивший выбирает заново")
    L('vp = makeCard("voennye-postavki", "White"); playCard("White", vp, "White", 0, 6); dlg("White", 1)')
    check(E('S.war.supplier') == "White", "«Военные поставки» у Белого")
    bid("Yellow", side="d", amounts={"wealth": 2})
    bid("White", amounts={"army": 1})
    bid("Red", amounts={"army": 1, "wealth": 2})
    ww = g.Res.get("White", "wealth")
    wp = g.Res.get("White", "people")
    L('dlg("White", 1); dlg("Red", 1); dlg("Yellow", 1)')
    check(g.Res.get("White", "wealth") == ww + 4, "«Военные поставки»: всё вложенное Богатство (4) — Белому")
    check(wp == 7 and any("вложил меньше 2" in l and "Игрок1" in l for l in g.S.log_public.values()), "Белый вложил 1 < 2 — −3 Склонности народа")
    check(g.Res.get("Yellow", "army") == 11, "трофеи: армия претендента — союзнику трона")
    pick("Red", "Сменить ему класс")
    pick("Red", "Патриций")
    check(E('S.players.White.class') == "patrician" and E('S.war') is None, "кара: смена класса (смерть персонажа)")

    print("Гражданская война претендентов: ничья — первому претенденту")
    reset(None)
    L('S.claim = {color = "Red"}; vvClaimBtn(makePlayer("White"))')
    check(E('S.war.kind') == "claimants" and E('S.war.d') == "Red", "вторая претензия — война претендентов")
    for c in ("White", "Red", "Yellow"):
        bid(c, side=None)
    L('dlg("White", 1); dlg("Red", 1); dlg("Yellow", 1)')
    pick("Red", "половину")
    check(E('S.winner') == "Red" and E('S.claim') is None, "ничья 0 : 0 — садится первый претендент")
    L('dlg("Red", 2)')

    print("Гражданская война: Победитель вложил последнее")
    reset()
    L('S.players.Red.res.church = 1; vvClaimBtn(makePlayer("White"))')
    bid("White", amounts={"army": 4})
    bid("Red", amounts={"church": 1})
    bid("Yellow")
    check(E('S.winner') == "Red", "во время войны переворота по нулю нет")
    L('dlg("White", 1); dlg("Red", 1); dlg("Yellow", 1)')
    pick("White", "половину")
    L('dlg("White", 2); flushTimers()')
    check(E('S.winner') == "White", "претендент победил и сел")
    L('for _, c in ipairs(S.order) do UIx.clearDialogs(c) end; S.winner = nil; S.war = nil')


def test_throne(lua, g):
    L = lua.execute
    E = lua.eval

    def logs(n=12):
        return last_logs(g, n)

    def text(color, t):
        L(f'vvDlgText(makePlayer("{color}"), "{t}", "dlgin_{color}")')

    print("Трон: претензия и посадка")
    L('for _, c in ipairs(S.order) do UIx.clearDialogs(c) end')
    L('S.permanents = {}; S.pending = {}; S.current = "White"; S.winner = nil; S.claim = nil; S.codex = {}; S.unlocked = {}; S.vote = nil; S.oath = nil')
    L('for _, c in ipairs(S.order) do for _, r in ipairs(Data.resources) do S.players[c].res[r.id] = 10 end end')
    L('S.players.White.class = "general"; S.players.Red.class = "patrician"; S.players.Yellow.class = "bishop"')
    L('S.players.White.res.army = 25')
    L('vvClaimBtn(makePlayer("White"))')
    check(E('S.claim') is None, "армии 25 — претензию объявить нельзя")
    L('S.players.White.res.army = 30')
    L('vvClaimBtn(makePlayer("Red"))')
    check(E('S.claim') is None, "не в свой ход претензию не объявить")
    L('vvClaimBtn(makePlayer("White"))')
    check(E('S.claim and S.claim.color') == "White", "армия 30 — претензия объявлена")
    check(any("объявляет претензию" in l for l in logs(4)), "претензия в логе")
    L('Turn.begin("White")')
    check(g._ui["attrs"]["dlg_White.active"] == "true" and E('dlgButtons("White")') == 2, "в начале хода: сесть или отозвать")
    L('dlg("White", 1)')
    check(E('S.winner') == "White", "Белый сел на трон")
    check(E('S.unlocked.winner') == True, "прецедент: карты Победителя и Совета замешаны в колоду")
    check(E('S.patrons.army.holder') != "White", "Победитель отдал жетон армии")
    check(g._ui["values"]["s_White_wealth"] != "скрыто", "Богатство Победителя видно в сводке")
    check(g._ui["attrs"]["dlgin_White.active"] == "true", "окно бесплатного закона с полем для текста")
    L('dlg("White", 1)')   # «Готово» без текста
    check(g._ui["attrs"]["dlgin_White.active"] == "true" and E('Codex.count()') == 0, "пустой закон не принимается")
    text("White", "Налог на соль")
    L('dlg("White", 1)')
    check(E('Codex.count()') == 1 and E('Codex.top().text') == "Налог на соль", "бесплатный закон лёг в Кодекс")
    check(E('Codex.top().author') == "White", "автор закона — Победитель")
    check(E('S.unlocked.law') == True, "прецедент: карты Кодекса замешаны")
    check(g._ui["attrs"]["dlg_Red.active"] == "true", "другим предложено присягнуть (Клятва)")
    ri = g.Res.get("Red", "influence")
    L('dlg("Red", 1); dlg("Yellow", 2)')
    check(g.Res.get("Red", "influence") == ri - 1 and list(to_py(E('S.oath.sworn'))) == ["Red"], "Красный присягнул за 1 Влияния")
    check(list(to_py(E('Throne.shield()'))) == ["Red"], "щит трона: Красный")
    L('flushTimers()')
    check("Налог на соль" in tab_body(lua, "Кодекс"), "вкладка блокнота «Кодекс»")

    print("Голосование закона Победителя")
    L('vvCodexBtn(makePlayer("White")); dlg("White", 1)')
    text("White", "Пошлина на вино")
    L('dlg("White", 1)')
    check(E('S.vote ~= nil') and E('S.vote.kind') == "law", "голосование началось")
    check(sorted(to_py(E('S.vote.voters'))) == ["Red", "Yellow"], "голосуют все, кроме Победителя")
    L('vvEndTurnBtn(makePlayer("White"))')
    check(E('S.current') == "White", "пока идёт голосование, ход не закончить")
    L('dlg("Red", 1); dlg("Yellow", 2); flushTimers()')
    check(E('S.vote') is None and E('Codex.count()') == 1, "1 голос «за» из 2 — не принят")
    check(E('S.unlocked.vote') == True, "прецедент: карты голосования замешаны")
    L('vvCodexBtn(makePlayer("White")); dlg("White", 1)')
    check(E('S.vote') is None, "второе голосование в тот же ход нельзя")
    L('UIx.closeDialog("White"); S.turn = S.turn + 1')
    L('vvCodexBtn(makePlayer("White")); dlg("White", 1)')
    text("White", "Пошлина на вино")
    L('dlg("White", 1); dlg("Red", 1); dlg("Yellow", 1); flushTimers()')
    check(E('Codex.count()') == 2 and E('Codex.top().text') == "Пошлина на вино", "2 из 2 — закон принят и лёг наверх")
    check(sorted(to_py(E('Codex.top().supporters'))) == ["Red", "Yellow"], "поддержавшие записаны (для щита)")

    print("Отмена закона Победителем по лестнице")
    L('S.turn = S.turn + 1')
    wi = g.Res.get("White", "influence")
    L('vvCodexBtn(makePlayer("White")); dlg("White", 2); dlg("White", 2)')   # 2-й сверху: над ним 1 закон
    check(g.Res.get("White", "influence") == wi - 4, "закон под одним законом стоит 3 + 1 = 4 Влияния")
    check(E('Codex.count()') == 1 and E('Codex.top().text') == "Пошлина на вино", "нижний закон отменён")
    check(any("в коробку" in l for l in logs(4)), "отменённый закон ушёл в коробку")
    check(E('S.oath') is None, "закон Клятвы отменён — Клятва больше не действует")

    print("Забвение и закон из прошлого")
    L('for i = 1, 6 do Codex.push(Codex.newRecord("White", "Указ " .. i, "emergency")) end')
    check(E('Codex.count()') == 6, "больше 2 законов на игрока (6 на троих) не бывает")
    check(E('Codex.list()[1].text') == "Указ 1", "нижний закон («Пошлина на вино») ушёл в забвение")
    arch = E('(function() for g in pairs(S.law_archive) do return g end end)()')
    check(arch is not None and E(f'Piles.inCenter("discard", getObjectFromGUID("{arch}").getPosition())'), "забытый закон лежит в сбросе")
    L(f'_past = getObjectFromGUID("{arch}"); _past.setPosition(handPos("Red")); S.current = "Red"; S.pending = {{}}')
    ri = g.Res.get("Red", "influence")
    L('playCard("Red", _past, "Red", 0, 6); dlg("Red", 1)')
    check(g.Res.get("Red", "influence") == ri - 2, "закон из прошлого стоит 2 Влияния")
    check(E('Codex.top().text') == "Пошлина на вино" and E('Codex.top().author') == "White", "закон вернулся наверх, автор прежний")
    check(E('Codex.count()') == 6, "снова забвение нижнего")

    print("Созыв Совета: отмена голосованием")
    L('S.players.Red.res.influence = 10; S.players.Yellow.res.influence = 10')
    L('sz = makeCard("sozyv-soveta", "Red"); playCard("Red", sz, "Red", 0, 6); dlg("Red", 1); flushTimers()')
    check(g._ui["attrs"]["dlg_Red.active"] == "true", "«Созыв Совета»: выбор закона")
    L('dlg("Red", 3)')   # 3-й сверху: над ним 2 закона, надбавка 2
    check(E('S.vote.kind') == "cancel" and sorted(to_py(E('S.vote.voters'))) == ["Red", "Yellow"], "автор закона (Белый) не голосует")
    L('dlg("Yellow", 1); flushTimers()')
    check(E('Codex.count()') == 5, "единогласно — закон отменён")
    check(g.Res.get("Red", "influence") == 10 - 3 - 1 and g.Res.get("Yellow", "influence") == 9,
          "надбавку 2 делят двое: по 1; инициатор ещё 3 за карту")
    L('S.turn = S.turn + 1; sz2 = makeCard("sozyv-soveta", "Red"); playCard("Red", sz2, "Red", 0, 6); dlg("Red", 1); flushTimers(); dlg("Red", 1)')
    L('dlg("Yellow", 2); flushTimers()')
    check(E('Codex.count()') == 5, "один «против» — отмена не прошла")

    print("Карты голосования и Кодекса")
    L('S.current = "White"; S.turn = S.turn + 1; S.players.White.res.influence = 20')
    L('vvCodexBtn(makePlayer("White")); dlg("White", 1)')
    text("White", "Закон о шляпах")
    L('dlg("White", 1)')
    L('S.players.Yellow.res.influence = 10; lb = makeCard("lobbi", "Yellow"); playCard("Yellow", lb, "Yellow", 0, 6)')
    check(g._ui["attrs"]["dlg_Yellow.active"] == "true", "«Лобби» вне очереди: окно оплаты")
    L('dlg("Yellow", 1); flushTimers()')
    check(E('S.vote.weight.Yellow') == 2, "«Лобби»: голос Жёлтого за два")
    L('dlg("Red", 1); dlg("Yellow", 2); flushTimers()')
    check(E('Codex.top().text') != "Закон о шляпах", "1 голос «за» против 2 «против» — не принят")
    L('S.turn = S.turn + 1; vvCodexBtn(makePlayer("White")); dlg("White", 1)')
    text("White", "Закон о шляпах")
    L('dlg("White", 1)')
    L('vs = makeCard("verhovnyy-sud", "Red"); S.players.Red.res.influence = 10; playCard("Red", vs, "Red", 0, 6); dlg("Red", 1); flushTimers()')
    check(E('S.vote') is None and E('Codex.top().text') != "Закон о шляпах", "«Верховный суд» сорвал голосование")
    n0 = E('Codex.count()')
    L('S.players.White.res.people = 10; sg = makeCard("sozhzhenie-ukazov", "White"); playCard("White", sg, "White", 0, 6); dlg("White", 1); flushTimers()')
    check(E('Codex.count()') == n0 - 1 and g.Res.get("White", "people") == 8, "«Сожжение указов»: верхний закон снят, −2 народа")
    top = E('Codex.top().uid')
    L('pr = makeCard("precedent", "White"); playCard("White", pr, "White", 0, 6); dlg("White", 1); flushTimers(); dlg("White", 1); dlg("White", 3)')
    check(E('Codex.list()[Codex.count() - 2].uid') == top, "«Прецедент»: верхний закон стал 3-м сверху")
    ch = g.Res.get("White", "church")
    n = E('Codex.count()')
    L('gg = makeCard("greh-gordyni", "Red"); S.current = "Red"; playCard("Red", gg, "Red", 0, 6); dlg("Red", 1); flushTimers()')
    check(g.Res.get("White", "church") == ch - n, f"«Грех гордыни»: Победитель −{n} церкви")
    L('S.current = "White"; S.players.White.res.church = 10')
    L('tu = makeCard("taynyy-ukaz", "White"); playCard("White", tu, "White", 0, 6); dlg("White", 1); flushTimers()')
    text("White", "Тайный налог")
    L('dlg("White", 1)')
    check(E('Codex.top().hidden') == True, "«Тайный указ» лёг наверх рубашкой вверх")
    check("Тайный налог" not in tab_body(lua, "Кодекс") and "Тайный налог" not in "\n".join(to_py(g.S.log_public)),
          "текст тайного указа не виден")
    L('Turn.begin("White")')
    check(E('Codex.top().hidden') == False and E('Codex.top().text') == "Тайный налог", "тайный указ раскрыт в начале хода автора")
    L('flushTimers(); UIx.closeDialog("White"); S.pending = {}')

    print("Переворот и смерть персонажа")
    L('S.current = "Red"; S.players.Red.res.influence = 10; bs = makeCard("brachnyy-soyuz", "Red"); playCard("Red", bs, "White", 2, 10); dlg("Red", 1); flushTimers()')
    check(E('S.permanents[bs.getGUID()] ~= nil'), "«Брачный союз» лежит перед Победителем")
    n = E('Codex.count()')
    ri = g.Res.get("Red", "influence")
    L('S.players.White.res.church = 1; Res.change("White", "church", -1, "тест"); flushTimers()')
    check(E('S.winner') is None, "церковь Победителя на нуле — переворот")
    check(E('S.players.White.class') == "bishop", "бывший Победитель стал Епископом")
    check(g.Res.get("White", "church") == 6 and g.Res.get("White", "army") == 3, "смерть персонажа: ресурсы стартовые")
    check(E('Codex.count()') == n, "законы остались в Кодексе")
    check(g.Res.get("Red", "influence") == ri + 5, "«Брачный союз»: трон пал — автор +5 Влияния")
    check(E('S.permanents[bs.getGUID()]') is None, "карты поддержки трона сгорели")
    check(any("Смерть персонажа" in l for l in logs(40)), "смерть персонажа в логе")

    print("Сел с нулём, две претензии, «Яд в кубке»")
    L('for _, c in ipairs(S.order) do UIx.clearDialogs(c) end')
    L('S.current = "Yellow"; S.pending = {}; S.players.Yellow.res.church = 30; S.players.Yellow.res.wealth = 0')
    L('vvClaimBtn(makePlayer("Yellow")); Turn.begin("Yellow"); dlg("Yellow", 1); dlg("Yellow", 2); flushTimers()')
    check(E('S.winner') is None and E('S.players.Yellow.class') == "patrician", "сел с нулём Богатства — тут же переворот, стал Патрицием")
    L('S.current = "White"; S.pending = {}; S.claim = {color = "Red"}; S.players.White.res.church = 30')
    L('vvClaimBtn(makePlayer("White"))')
    check(E('S.claim.color') == "Red" and any("вторую претензию" in l for l in logs(4)), "вторая претензия — Гражданская война претендентов")
    check(E('S.war ~= nil') and E('S.war.kind') == "claimants", "война претендентов началась в модуле")
    L('War.cancel(" (тест)"); for _, c in ipairs(S.order) do UIx.clearDialogs(c) end')
    L('S.claim = nil; yd = makeCard("yad-v-kubke", "Red"); S.plots = {Red = yd.getGUID()}')
    L('vvClaimBtn(makePlayer("White")); dlg("Red", 1)')
    check(E('S.claim') is None and g.Res.get("White", "church") == 25, "«Яд в кубке»: претензия отменена, претендент −5")
    L('S.plots = {}')

    print("Канцелярия, Благословение, Спонсорство, Конфискация")
    L('for _, c in ipairs(S.order) do UIx.clearDialogs(c) end')
    L('S.current = "Yellow"; S.pending = {}; S.winner = "White"; S.players.White.class = "general"; Patrons.updateAll()')
    L('S.players.Yellow.class = "official"; kc = makeCard("kancelyariya", "Yellow"); playCard("Yellow", kc, "Yellow", 2, 10)')
    check(E('S.permanents[kc.getGUID()] ~= nil'), "«Канцелярия» лежит перед Чиновником")
    L('S.current = "White"; S.turn = S.turn + 1; S.players.White.res.influence = 20; for _, r in ipairs(Data.resources) do S.players.White.res[r.id] = math.max(S.players.White.res[r.id], 5) end')
    n = E('Codex.count()')
    L('cm = makeCard("chrezvychaynaya-mera", "White"); playCard("White", cm, "White", 0, 6); dlg("White", 1); flushTimers()')
    text("White", "Закон о дорогах")
    L('dlg("White", 1)')
    check(g._ui["attrs"]["dlg_Yellow.active"] == "true", "Чиновника спрашивают: положить закон в «Канцелярию»?")
    L('dlg("Yellow", 1)')
    check(E('Codex.count()') == n and E('S.chancery.law.text') == "Закон о дорогах", "закон ждёт в «Канцелярии»")
    L('Turn.begin("Yellow"); flushTimers()')
    check(E('S.chancery') is None and E('Codex.top().text') == "Закон о дорогах", "в начале хода Чиновника закон вступил в силу")
    L('for _, c in ipairs(S.order) do UIx.clearDialogs(c) end; S.pending = {}')
    L('S.players.Yellow.class = "bishop"; bl = makeCard("blagoslovenie", "Yellow"); playCard("Yellow", bl, "Yellow", 2, 10); dlg("Yellow", 1)')
    check(E('Codex.blessed(Codex.top())') == True, "«Благословение» лежит на верхнем законе")
    top = E('Codex.top().uid')
    L('S.current = "White"; S.players.White.res.people = 10; sg2 = makeCard("sozhzhenie-ukazov", "White"); playCard("White", sg2, "White", 0, 6); dlg("White", 1); flushTimers()')
    check(E('Codex.top().uid') == top and E(f'Codex.index({top})') is not None, "«Сожжение указов» обходит благословлённый закон")
    L('S.current = "Red"; S.players.Red.res.wealth = 10; sp = makeCard("sponsorstvo", "Red"); playCard("Red", sp, "White", 2, 10); dlg("Red", 1); flushTimers()')
    check(E('S.permanents[sp.getGUID()] ~= nil'), "«Спонсорство» перед Победителем")
    L('S.current = "White"; S.players.White.res.influence = 10; kf = makeCard("konfiskaciya", "White"); playCard("White", kf, "White", 0, 6); dlg("White", 1); flushTimers()')
    L('while _ui.attrs["dlg_White.active"] == "true" do dlg("White", 1) end')
    check(len(to_py(E('Throne.spheres()'))) == 1, "«Конфискация»: сфера в собственности трона")
    wi = g.Res.get("White", "influence")
    L('Throne.coup("army", " — тест")')
    check(E('S.permanents[sp.getGUID()].holder') == "throne", "«Спонсорство» ждёт у трона")
    check(len(to_py(E('Throne.spheres()'))) == 0, "сфера трона ушла в сброс")
    L('for _, c in ipairs(S.order) do UIx.clearDialogs(c) end; S.pending = {}')
    L('Throne.seat("Red"); dlg("Red", 2)')
    check(E('S.permanents[sp.getGUID()].holder') == "Red", "«Спонсорство» перешло к новому Победителю")
    L('for _, c in ipairs(S.order) do UIx.clearDialogs(c) end; S.pending = {}; S.current = "White"')

    print("Долг и голос должника")
    L('S.current = "Red"; S.players.Red.class = "patrician"; S.players.Red.res.wealth = 10; S.players.Yellow.res.wealth = 0')
    L('dg = makeCard("dolg", "Red"); playCard("Red", dg, "Yellow", 2, 10)')
    L('dlg("Red", 2); dlg("Red", 1)')   # 3 → 4, «Готово»
    L('dlg("Yellow", 1)')
    check(g.Res.get("Yellow", "wealth") == 4 and g.Res.get("Red", "wealth") == 6, "заём 4 Богатства")
    check(E('Vote.controller("Yellow")') == "Red", "голос должника подаёт Патриций")
    L('S.current = "Yellow"; S.players.Yellow.res.wealth = 6; vvCardBtn1(dg, "Yellow")')
    check(g.Res.get("Red", "wealth") == 12 and E('S.permanents[dg.getGUID()]') is None, "погашение: сумма +2, «Долг» вернулся")
    L('S.current = "White"; S.pending = {}')



def test_bots():
    """Боты: меню хозяина, партия человека с ботами, партия из одних ботов."""
    print("Боты: меню хозяина")
    lua = new_lua()
    g = lua.globals()
    lua.execute("math.randomseed(7)")
    g.onLoad("")
    check("vvBots" in g._ui.xml, "кнопка «Боты» есть на панели хозяина")
    # за столом сидит только Белый (хозяин), остальные места пустые
    lua.execute('for _, c in ipairs({"Red", "Yellow", "Green", "Blue", "Purple"}) do Player[c].seated = false end')
    host = 'makePlayer("White", true)'
    lua.execute(f'vvBotsBtn(makePlayer("Red", false))')
    check(not g.S.bots, "не хозяин ботов не сажает")
    lua.execute(f'vvBotsBtn({host})')
    first = to_py(lua.eval('_ui.values["dlgt_White"]'))
    check(first and first.startswith("Боты."), "открылось меню ботов")
    lua.execute(f'dlg("White", 1)')     # Посадить бота: Красный
    lua.execute(f'dlg("White", 2)')     # класс: Патриций
    lua.execute(f'dlg("White", 3)')     # характер: Мститель
    check(g.S.bots and g.S.bots["Red"] and g.S.bots["Red"]["arch"] == "avenger", "Красный — бот-Мститель")
    check(g.S.players["Red"]["class"] == "patrician", "у бота класс Патриций")
    check(g.Seats.name("Red") == "Красный · Мститель", f"имя бота за столом: {g.Seats.name('Red')}")
    lua.execute(f'vvBotsBtn({host})')
    labels = [to_py(lua.eval(f'_ui.attrs["dlg_White_{i}.text"]')) for i in range(1, 11)]
    k = labels.index("Заполнить ботами все свободные места") + 1
    lua.execute(f'dlg("White", {k})')
    bots = sorted(to_py(g.S.bots).keys())
    check(bots == ["Blue", "Green", "Purple", "Red", "Yellow"], f"боты на всех свободных местах: {bots}")
    # пятерых хватит: Фиолетового убираем, чтобы проверить партию человека с 4 ботами
    lua.execute('S.bots.Purple = nil; S.players.Purple = nil')
    lua.execute('vvClassBtn(makePlayer("White"), nil, "c_White_general")')

    print("Боты: партия человека с ботами")
    lua.execute('S.bots_max_round = 6; S.bots_quiet = true')
    lua.execute(f'vvStartBtn({host})')
    check(g.S.started and len(to_py(g.S.order)) == 5, "партия началась: человек и 4 бота")
    hands = {c: lua.eval(f'#Fx.hand("{c}")') for c in ["Red", "Yellow", "Green", "Blue"]}
    check(all(h == 6 for h in hands.values()), f"боты получили по 6 карт на пустые места: {hands}")
    # человек: отвечает на окна первым вариантом и сразу заканчивает ход
    lua.execute("""
      _steps = 0
      function humanStep()
        if UIx.hasDialog("White") then dlg("White", 1) return true end
        if S.current == "White" and not Play.busy("White") and not Vote.active() and not War.active() then
          for i = 11, #Fx.hand("White") do Piles.discard(Fx.hand("White")[1]) end
          vvEndTurnBtn(makePlayer("White"))
          return true
        end
        return false
      end
      function runAll(limit)
        while _steps < limit do
          _steps = _steps + 1
          if UIx.hasDialog("White") then
            dlg("White", 1)
          elseif #_timers > 0 then
            local f = table.remove(_timers, 1)
            f()
          elseif not humanStep() then
            break
          end
        end
      end
      runAll(20000)
    """)
    check(g.S.round >= 6, f"партия дошла до круга {g.S.round} (шагов {g._steps})")
    full = list(to_py(g.S.log_full))
    public = list(to_py(g.S.log_public))
    for c in ["Red", "Yellow", "Green", "Blue"]:
        nm = g.Seats.name(c)
        check(any(nm in l and ("разыгрывает" in l or "кладёт сферу" in l) for l in full), f"{nm} сыграл карты")
        check(lua.eval(f'#Fx.hand("{c}")') <= 10, f"у {nm} на руке не больше 10 карт")
    check(any(l.split("] ", 1)[1].startswith("[бот]") for l in full), "рассуждения ботов — в полном логе")
    check(not any("[бот]" in l for l in public), "в общем логе рассуждений ботов нет")
    check(not any("не понял окна" in l or "ошибка решения" in l for l in full), "боты поняли все окна")

    print("Боты: сохранение посреди партии")
    lua.execute('S.bots_max_round = 8')
    saved = g.onSave()
    lua2 = new_lua()
    g2 = lua2.globals()
    lua2.execute('for _, c in ipairs({"Red", "Yellow", "Green", "Blue", "Purple"}) do Player[c].seated = false end')
    g2.onLoad(saved)
    check(lua2.eval('Bots.is("Red")') and g2.S.bots["Red"]["arch"] == "avenger", "после загрузки боты на местах")

    print("Боты: партия из одних ботов")
    for n, seed in ((3, 3), (6, 6)):
        lua = new_lua()
        g = lua.globals()
        lua.execute(f"math.randomseed({seed})")
        g.onLoad("")
        lua.execute('for _, c in ipairs({"White", "Red", "Yellow", "Green", "Blue", "Purple"}) do Player[c].seated = false end')
        cols = ["White", "Red", "Yellow", "Green", "Blue", "Purple"][:n]
        cls = ["general", "patrician", "official", "bishop", "aristocrat", "general"]
        arch = ["ambitious", "schemer", "avenger", "merchant", "legalist", "opportunist"]
        for i, c in enumerate(cols):
            lua.execute(f'Bots.add("{c}", "{cls[i]}", "{arch[i]}")')
        lua.execute('S.bots_max_round = 25; S.bots_quiet = true')
        lua.execute('vvStartBtn(makePlayer("White", true))')
        lua.execute("""
          _steps = 0
          while #_timers > 0 and _steps < 60000 do
            _steps = _steps + 1
            local f = table.remove(_timers, 1)
            f()
          end""")
        full = list(to_py(g.S.log_full))
        check(g.S.round > 25 and lua.eval("#_timers") == 0, f"{n} бота доиграли 25 кругов без зависаний (шагов {g._steps})")
        check(not any("не понял окна" in l or "ошибка решения" in l for l in full), f"{n} бота: все окна поняты")
        played = sum(1 for l in full if "разыгрывает" in l or "кладёт сферу" in l)
        check(played > 25 * n // 2, f"{n} бота: сыграно карт и сфер — {played}")

    print("Боты: перезагрузка стола посреди голосования и в любой момент")
    lua = new_lua()
    g = lua.globals()
    lua.execute("math.randomseed(11)")
    g.onLoad("")
    lua.execute('for _, c in ipairs({"White", "Red", "Yellow", "Green", "Blue", "Purple"}) do Player[c].seated = false end')
    for c, cl, ar in (("White", "general", "ambitious"), ("Red", "patrician", "schemer"),
                      ("Yellow", "official", "opportunist"), ("Green", "bishop", "legalist")):
        lua.execute(f'Bots.add("{c}", "{cl}", "{ar}")')
    lua.execute('S.bots_max_round = 40; S.bots_quiet = true; S.bot_speed = 1')
    lua.execute('vvStartBtn(makePlayer("White", true))')
    reloads, votes, stuck = 0, 0, []
    steps = 0
    while steps < 200000 and g.S.round <= 40:
        lua.execute("""_n = 0
          while #_timers > 0 and _n < 37 do
            _n = _n + 1; local f = table.remove(_timers, 1); f()
            if Vote.active() and S.vote and not S.vote._seen then S.vote._seen = true; break end
          end""")
        steps += 37
        if lua.eval("#_timers") == 0:
            if g.S.round > 40:
                break
            stuck.append(f"круг {g.S.round}, ход {g.S.current}")
            break
        in_vote = bool(lua.eval("Vote.active() and true or false"))
        if (in_vote and votes < 15) or (votes > 0 and steps % (37 * 6) == 0):
            # как «Перемотка назад» в TTS: таймеры и окна пропадают, состояние остаётся
            saved = g.onSave()
            round_before = g.S.round
            lua = new_lua()
            g = lua.globals()
            lua.execute(f"math.randomseed({100 + reloads})")
            lua.execute('for _, c in ipairs({"White", "Red", "Yellow", "Green", "Blue", "Purple"}) do Player[c].seated = false end')
            g.onLoad(saved)
            reloads += 1
            votes += 1 if in_vote else 0
            check_round = g.S.round == round_before
            if not check_round:
                stuck.append("круг изменился при загрузке")
    check(not stuck and g.S.round > 40, f"после {reloads} перезагрузок (из них {votes} посреди голосования) партия дошла до круга {g.S.round} {stuck}")
    check(votes > 0, "перезагрузка посреди голосования была проверена")


def main():
    lua = new_lua()
    g = lua.globals()
    print("Загрузка стола")
    g.onLoad("")
    check(g._lines > 0, "нарисованы линии зон")
    labels = len(to_py(lua.eval("getObjectsWithTag('vv_layout')")) or [])
    check(labels == 6 * 4 + 9, f"подписи зон созданы ({labels})")
    xml = g._ui.xml
    try:
        ET.fromstring("<root>" + xml + "</root>")
        check(True, "XML интерфейса читается без ошибок")
    except ET.ParseError as e:
        check(False, f"XML интерфейса битый: {e}")
    check('visibility="Red"' in xml, "панель выбора класса Красного видна только Красному")

    print("Пересесть")
    lua.execute('_moved = nil; _hp = makePlayer("White", true); _hp.changeColor = function(c) _moved = c end')
    lua.execute('vvSeatBtn(makePlayer("Red", false))')
    check(g._moved is None, "не хозяин кнопкой не пересаживается")
    lua.execute('vvSeatBtn(_hp)')
    lua.execute('vvDlgBtn(_hp, nil, "dlg_White_1")')
    check(g._moved == "Blue" or g._moved == "Purple", f"хозяин пересел на свободное место ({g._moved})")
    check("vvSeat" in xml, "кнопка «Пересесть» есть на панели")

    print("Прецедентное право")
    E = lua.eval
    ids = to_py(E('Cards.mainDeckIds({})'))
    names = {to_py(E(f'Data.card["{i}"].mechanic')) for i in ids}
    check(not (names & {"Война", "Голосование", "Кодекс", "Поддержка трона"}), "на старте в колоде нет поздних карт")
    check("veto" not in ids and "konfiskaciya" not in ids, "нет карт Совета и Победителя")
    check("obvineniya-v-korrupcii" in ids, "обычные карты на месте")
    check(len(to_py(E('Cards.groupIds("war")'))) == 15, "карт войны ждут 15")

    print("Выбор классов")
    lua.execute('vvClassBtn(makePlayer("White"), nil, "c_White_general")')
    lua.execute('vvClassBtn(makePlayer("Red"), nil, "c_Red_patrician")')
    lua.execute('vvClassBtn(makePlayer("Yellow"), nil, "c_Yellow_bishop")')
    lua.execute('vvClassBtn(makePlayer("Green"), nil, "c_White_official")')  # чужой цвет
    check(g.S.players["White"]["class"] == "general", "Белый выбрал Генерала")
    check(g.S.players["Green"] is None, "за чужой цвет класс не выбирается")

    print("Начало партии")
    lua.execute('vvStartBtn(makePlayer("Red", false))')
    check(not g.S.started, "не хозяин стола начать не может")
    lua.execute('vvStartBtn(makePlayer("White", true))')
    check(g.S.started, "хозяин начал партию")
    check(list(to_py(g.S.order)) == ["White", "Red", "Yellow"], "порядок игроков по местам")
    check(g.Res.get("White", "army") == 6 and g.Res.get("White", "church") == 3,
          "Генерал: армия 3+3=6, остальное по 3")
    check(g.Res.get("Red", "wealth") == 6, "Патриций: Богатство 6")

    spawned = to_py(lua.eval("_spawned"))
    deck = [o for o in spawned if o.get("Nickname") == "Колода"][0]
    check(len(deck["ContainedObjects"]) == 166 - 76 - 3, f"в колоде 166 − 76 поздних − 3 стартовые сферы = {len(deck['ContainedObjects'])}")
    ids = [c["GMNotes"] for c in deck["ContainedObjects"]]
    check("kazarmy" not in ids and "cerkvi" not in ids, "стартовые сферы Генерала и Епископа убраны из колоды")
    laws = [o for o in spawned if o.get("Nickname") == "Запас законов"][0]
    check(len(laws["ContainedObjects"]) == 20, "запас законов — 20 карт")
    portraits = [o for o in spawned if o.get("GMNotes", "").startswith("portrait-")]
    check(len(portraits) == 3, "три портрета классов на столе")
    dolg = [o for o in spawned if o.get("GMNotes") == "dolg"]
    check(len(dolg) == 2, "у Патриция 2 карты «Долг», каждая отдельно")
    zones = [o for o in spawned if o.get("Name") == "FogOfWarTrigger" and "vv_hidden_zone" in (o.get("Tags") or []) and o.get("Transform", {}).get("scaleY") == 3]
    check(len(zones) == 3, f"над классовыми картами — скрытые зоны ({len(zones)})")
    dealt = to_py(lua.eval("_dealt"))
    check(dealt == {"White": 6, "Red": 6, "Yellow": 6}, f"роздано по 6 карт: {dealt}")
    ids_ok = all(c["CardID"] // 100 in (1, 2) for c in deck["ContainedObjects"])
    check(ids_ok, "номера карт колоды — с листов колоды и сфер")

    print("Жетоны ресурсов")
    bases = to_py(lua.eval("S.token_bases"))
    check(len(bases) == 3 * 6, f"у каждого игрока 6 подставок ({len(bases)})")
    st = lua.eval('stackOf("White", "army")')
    check(st is not None and st.data["Number"] == 6, "у Генерала столбик армии из 6 жетонов")
    zone = lua.eval('getObjectFromGUID(S.token_zones.Red_wealth)')
    check(zone is not None and zone.data["FogColor"] == "Red" and zone.data["Name"] == "FogOfWarTrigger",
          "над Богатством Патриция скрытая зона его цвета")
    check(lua.eval('S.token_zones.Red_influence') is not None, "над Влиянием тоже скрытая зона")
    check(lua.eval('S.token_zones.Red_army') is None, "над Склонностями зон нет — видны всем")
    check(lua.eval('stackOf("White", "army").data.Locked') == True, "столбик закреплён (снимать по одному)")
    lua.execute('S.players.White.res.church = 1; Tokens.respawnStack("White", "church")')
    check(lua.eval('stackOf("White", "church").data.Locked') == False, "одиночный жетон не закреплён — его можно взять")
    lua.execute('S.players.White.res.church = 3; Tokens.respawnStack("White", "church")')
    lua.execute('S.winner = "Red"; Tokens.syncZone("Red", "wealth")')
    check(lua.eval('S.token_zones.Red_wealth') is None, "у Победителя зона над Богатством убирается")
    lua.execute('S.winner = nil; Tokens.syncZone("Red", "wealth")')
    check(lua.eval('S.token_zones.Red_wealth') is not None, "трон потерян — зона возвращается")

    print("Ручная правка ресурсов")
    lua.execute('click("Red", "wealth", 1)')
    check(g.Res.get("Red", "wealth") == 7, "Богатство Патриция 6→7")
    check(lua.eval('stackOf("Red", "wealth")').data["Number"] == 7, "столбик Богатства пересоздан: 7 жетонов")
    check(lua.eval('baseOf("Red", "wealth").buttons[1].label') == "Богатство 7", "подпись на подставке: «Богатство 7»")
    pub = list(to_py(g.S.log_public))[-1]
    full = list(to_py(g.S.log_full))[-1]
    check("+1" in pub and "7" not in pub, f"общий лог не выдаёт остаток: «{pub}»")
    check("6→7" in full, f"полный лог со значениями: «{full}»")
    lua.execute('click("Red", "wealth", 1, "White")')
    check(g.Res.get("Red", "wealth") == 7, "чужие жетоны поменять нельзя")
    lua.execute('click("White", "army", 1)')
    check("армия 6→7" in list(to_py(g.S.log_public))[-1], "Склонность в общем логе — со значением")
    for _ in range(10):
        lua.execute('click("Yellow", "people", -1)')
    check(g.Res.get("Yellow", "people") == 0, "ресурс не уходит ниже нуля")
    check(lua.eval('stackOf("Yellow", "people")') is None, "при нуле столбика нет")
    check(g._ui["values"]["s_Red_wealth"] == "скрыто", "в сводке Богатство Патриция скрыто")
    check(g._ui["values"]["s_Red_throne"] == "скрыто", "в сводке «до 30» у Патриция скрыто")
    check(g._ui["values"]["s_White_throne"] == "23", "Генералу до трона 30 − 7 = 23")
    board = lua.eval("getObjectFromGUID(S.board_guids.White)").text
    check(board == "Игрок1 — Генерал", f"табличка Белого: {board!r}")
    check(g.Util.xml('Скл<о>нн"ость&') == "Скл&lt;о&gt;нн&quot;ость&amp;", "экранирование текста для интерфейса")

    print("Живые жетоны")
    # места: White, Red, Yellow; справа от Белого — Красный, слева — Жёлтый
    w0, r0, y0 = g.Res.get("White", "army"), g.Res.get("Red", "army"), g.Res.get("Yellow", "army")
    lua.execute('local x, z = seatXZ("Red", 0, 6); handMove("White", "White", "army", 2, x, z)')
    check(g.Res.get("White", "army") == w0 - 2 and g.Res.get("Red", "army") == r0 + 2,
          "положил 2 жетона на поле Красного — они у Красного")
    last = list(to_py(g.S.log_public))
    check(any("передаёт армия 2" in l for l in last[-2:]), "передача в логе")
    lua.execute('local x, z = seatXZ("White", 11, 4); handMove("White", "White", "army", 1, x, z)')
    check(g.Res.get("Red", "army") == r0 + 3, "положил сбоку справа — жетон ушёл соседу справа (Красному)")
    lua.execute('local x, z = seatXZ("White", -11, 4); handMove("White", "White", "army", 1, x, z)')
    check(g.Res.get("Yellow", "army") == y0 + 1, "положил сбоку слева — жетон ушёл соседу слева (Жёлтому)")
    w1 = g.Res.get("White", "army")
    lua.execute('handMove("White", "White", "army", 1, 0, 0)')
    check(g.Res.get("White", "army") == w1 - 1, "положил перед собой к центру — ушёл в банк")
    check(any("сдал жетоны в банк" in l for l in list(to_py(g.S.log_public))[-2:]), "сдача в банк в логе")
    w2 = g.Res.get("White", "army")
    lua.execute('local x, z = seatXZ("White", 4, 8); handMove("White", "White", "army", 1, x, z)')
    check(g.Res.get("White", "army") == w2, "положил в рамки своего поля — ничего не изменилось")
    loose = lua.eval('#Tokens.loose("White", "army")')
    check(loose == 1, "жетон лежит на поле россыпью")
    sq = lua.eval('(function() local o = stackOf("White", "army") if not o then return 0 end local q = o.getQuantity() return q < 1 and 1 or q end)()')
    check(sq == w2 - 1, f"в столбике на один меньше: остальное — россыпь ({sq} из {w2})")
    lua.execute('click("White", "army", 1)')
    sq = lua.eval('stackOf("White", "army").getQuantity()')
    check(sq == w2, f"после «+» россыпь учтена, столбик верный ({sq})")
    lua.execute('local x, z = seatXZ("White", 0, -3); handMove("White", "White", "army", 1, x, z)')
    check(g.Res.get("White", "army") == w2 + 1, "бросил за себя — жетон вернулся в столбик")
    infl = g.Res.get("Red", "influence")
    lua.execute('local x, z = seatXZ("Red", 0, 6); handMove("White", "White", "influence", 1, x, z)')
    pub, full = list(to_py(g.S.log_public))[-1], list(to_py(g.S.log_full))[-1]
    check(g.Res.get("Red", "influence") == infl + 1, "Влияние передаётся так же")
    check("→" not in pub.split("(")[-1] and "+1" in pub, f"в общем логе без остатков: «{pub}»")
    check("→" in full.split("(")[-1], "в полном логе с остатками")
    before = g.Res.get("Red", "army")
    lua.execute('local x, z = seatXZ("White", 0, 6); handMove("White", "Red", "army", 1, x, z)')
    check(g.Res.get("Red", "army") == before, "чужие жетоны брать нельзя")
    print("Кнопка «Взять жетон» у Влияния")
    infl = g.Res.get("White", "influence")
    check(lua.eval('#baseOf("White", "influence").buttons') == 4, "у Влияния есть кнопка «Взять жетон»")
    check(lua.eval('#baseOf("White", "army").buttons') == 3, "у Склонностей её нет")
    lua.execute('vvTokenTake(baseOf("White", "influence"), "White")')
    check(g.Res.get("White", "influence") == infl, "взял жетон — Влияние не изменилось, жетон ещё ваш")
    check(lua.eval('#Tokens.loose("White", "influence")') == 1, "жетон лежит рядом на поле")
    sq = lua.eval('(function() local o = stackOf("White", "influence") if not o then return 0 end local q = o.getQuantity() return q < 1 and 1 or q end)()')
    check(sq == infl - 1, "в столбике на один меньше")
    lua.execute('vvTokenTake(baseOf("White", "influence"), "Red")')
    check(lua.eval('#Tokens.loose("White", "influence")') == 1, "чужой игрок взять не может")
    # тот же жетон руками на поле Красного
    lua.execute('''local t = Tokens.loose("White", "influence")[1]
      t.held_by_color = "White"; onObjectPickUp("White", t)
      local x, z = seatXZ("Red", 0, 6); t.pos = {x = x, y = 2, z = z}; t.held_by_color = nil
      onObjectDrop("White", t)''')
    check(g.Res.get("White", "influence") == infl - 1, "отложенный жетон передан Красному")

    lua.execute('S.players.White.res.army = 7; Tokens.respawnStack("White", "army")')
    lua.execute('S.players.Red.res.army = 3; S.players.Yellow.res.army = 3; Tokens.respawnStack("Red", "army"); Tokens.respawnStack("Yellow", "army"); Patrons.updateAll()')

    print("Покровители сословий")
    def holder(rid):
        return lua.eval(f'S.patrons.{rid}.holder')
    check(holder("army") == "White" and holder("church") == "Yellow",
          "на старте Генерал держит армию, Епископ — церковь")
    check(holder("aristocracy") == "center" and holder("people") == "center",
          "жетоны сословий, которых нет за столом, — в центре")
    check(lua.eval("S.patrons.wealth") is None, "жетона за Богатство нет")
    lua.execute('click("Red", "aristocracy", 1)')
    check(holder("aristocracy") == "Red", "Патриций обогнал всех по аристократии — жетон у него")
    check("Покровитель: аристократия переходит" in list(to_py(g.S.log_public))[-1], "переход записан в лог")
    lua.execute('click("White", "aristocracy", 1)')
    check(holder("aristocracy") == "Red", "при равенстве жетон остаётся у прежнего владельца")
    lua.execute('click("White", "aristocracy", 1)')
    check(holder("aristocracy") == "White", "обогнал — жетон переходит")
    check(g.Patrons.count("White") == 2, "у Белого 2 жетона")
    lua.execute('S.players.Red.res.army = 5; S.winner = "White"; Patrons.updateAll()')
    check(holder("army") == "Red", "Победитель отдаёт жетон армии следующему (Красный, армия 5)")
    lua.execute('click("Yellow", "army", 1); click("Yellow", "army", 1); Patrons.moveTo("army", "White", true); Patrons.updateAll()')
    check(holder("army") == "center", "у остальных равенство — жетон Победителя уходит в центр")
    check(holder("aristocracy") == "Red", "жетон Победителя уходит следующему по Склонности")
    lua.execute('S.winner = nil')

    test_turns(lua, g)
    test_effects(lua, g)
    test_throne(lua, g)
    test_war(lua, g)

    print("Лог")
    body = tab_body(lua, "Лог партии")
    check(body and body.startswith("Партия «Горе Побеждённым»"), "общий лог в блокноте начинается с шапки")
    check("[Подготовка]" in body, "записи до первого хода помечены [Подготовка]")
    check("Богатство 6→7" not in body, "в общем логе нет скрытых значений")

    print("Сохранение и загрузка")
    saved = g.onSave()
    rw = g.Res.get("Red", "wealth")
    lua2 = new_lua()
    lua2.globals().onLoad(saved)
    check(lua2.globals().Res.get("Red", "wealth") == rw, f"после перезагрузки Богатство Патриция = {rw}")
    check(lua2.globals().S.current == g.S.current and lua2.globals().S.round == g.S.round,
          "после перезагрузки тот же ход и круг")
    # та же игра перезагружена: предметы на месте, а кнопки игра не хранит
    lua.execute("for _, o in pairs(_objects) do o.buttons = {} end")
    g.onLoad(saved)
    check(lua.eval('#baseOf("Red", "wealth").buttons') == 4, "после загрузки кнопки на подставках созданы заново")

    print("Конец партии")
    lua.execute('vvEndBtn(makePlayer("White", true))')
    full_body = tab_body(lua, "Полный лог")
    check(full_body and "6→7" in full_body and "Итог партии" in full_body, "полный лог со значениями и итогом")

    test_bots()

    print()
    if failures:
        print(f"Не прошло проверок: {len(failures)}")
        sys.exit(1)
    print("Все проверки прошли.")


if __name__ == "__main__":
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    main()
