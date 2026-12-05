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
  _objects[o.guid] = o
  return o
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
Wait = {frames = function(f) f() end, condition = function(f) f() end}

Player = {}
for i, c in ipairs({"White", "Red", "Yellow", "Green", "Blue", "Purple"}) do
  Player[c] = {seated = i <= 4, steam_name = "Игрок" .. i, color = c}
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


def main():
    lua = new_lua()
    g = lua.globals()
    print("Загрузка стола")
    g.onLoad("")
    check(g._lines > 0, "нарисованы линии зон")
    labels = len(to_py(lua.eval("getObjectsWithTag('vv_layout')")) or [])
    check(labels == 6 * 4 + 7, f"подписи зон созданы ({labels})")
    xml = g._ui.xml
    try:
        ET.fromstring("<root>" + xml + "</root>")
        check(True, "XML интерфейса читается без ошибок")
    except ET.ParseError as e:
        check(False, f"XML интерфейса битый: {e}")
    check('visibility="Red"' in xml, "панель выбора класса Красного видна только Красному")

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
    check(len(deck["ContainedObjects"]) == 154 - 3, f"в колоде 154 − 3 стартовые сферы = {len(deck['ContainedObjects'])}")
    ids = [c["GMNotes"] for c in deck["ContainedObjects"]]
    check("kazarmy" not in ids and "cerkvi" not in ids, "стартовые сферы Генерала и Епископа убраны из колоды")
    laws = [o for o in spawned if o.get("Nickname") == "Запас законов"][0]
    check(len(laws["ContainedObjects"]) == 20, "запас законов — 20 карт")
    portraits = [o for o in spawned if o.get("GMNotes", "").startswith("portrait-")]
    check(len(portraits) == 3, "три портрета классов на столе")
    dolg = [o for o in spawned if o.get("Nickname") == "Классовые карты: Патриций"]
    check(dolg and len(dolg[0]["ContainedObjects"]) == 2, "у Патриция 2 карты «Долг»")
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

    print("Лог")
    body = tab_body(lua, "Лог партии")
    check(body and body.startswith("Партия «Горе Побеждённым»"), "общий лог в блокноте начинается с шапки")
    check("[Подготовка]" in body, "записи до первого хода помечены [Подготовка]")
    check("Богатство 6→7" not in body, "в общем логе нет скрытых значений")

    print("Сохранение и загрузка")
    saved = g.onSave()
    lua2 = new_lua()
    lua2.globals().onLoad(saved)
    check(lua2.globals().Res.get("Red", "wealth") == 7, "после перезагрузки Богатство Патриция = 7")
    # та же игра перезагружена: предметы на месте, а кнопки игра не хранит
    lua.execute("for _, o in pairs(_objects) do o.buttons = {} end")
    g.onLoad(saved)
    check(lua.eval('#baseOf("Red", "wealth").buttons') == 4, "после загрузки кнопки на подставках созданы заново")

    print("Конец партии")
    lua.execute('vvEndBtn(makePlayer("White", true))')
    full_body = tab_body(lua, "Полный лог")
    check(full_body and "6→7" in full_body and "Итог партии" in full_body, "полный лог со значениями и итогом")

    print()
    if failures:
        print(f"Не прошло проверок: {len(failures)}")
        sys.exit(1)
    print("Все проверки прошли.")


if __name__ == "__main__":
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    main()
