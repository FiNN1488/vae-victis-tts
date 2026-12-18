"""Сборка сохранения Tabletop Simulator.

Что делает:
  1. Склеивает Lua-модули из scripts/engine и scripts/global.lua в один скрипт.
  2. Вклеивает данные игры (data/*.json + assets/cards/sheets.json) таблицей VV_DATA.
  3. Добавляет на стол пол и шесть зон руки по цветам игроков.
  4. Пишет сохранение в build/VaeVictis.json и копирует в папку сохранений TTS.

Запуск из корня репозитория:
    python tools/build_save/build_save.py

Картинки берутся с диска (file:///...), если нет data/image_urls.json. Для игры
по сети в нём указывают base_url — откуда гости скачают картинки (публичный
репозиторий на GitHub), или ссылки на отдельные листы (см. README).
"""
import hashlib
import json
import math
import os
import shutil
import sys
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SAVE_NAME = "Горе Побеждённым"
FILE_NAME = "VaeVictis.json"

# Порядок склейки модулей важен: каждый следующий пользуется предыдущими
MODULES = ["util", "data", "state", "seats", "log", "resources", "board", "cards", "tokens", "patrons", "piles", "fx", "turn", "play", "changer", "codex", "vote", "throne", "war", "bots", "ui", "setup"]

# Номер листа в TTS (CardID = номер*100 + ячейка). Не менять: номера попадут в сохранения.
SHEET_KEYS = {"deck": 1, "spheres": 2, "class": 3, "law": 4, "portraits": 5}


def load(rel):
    with open(ROOT / rel, encoding="utf-8") as f:
        return json.load(f)


# ---------- Python -> Lua ----------

def lua_str(s):
    s = s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("\r", "")
    return '"' + s + '"'


def to_lua(v, indent=0):
    pad = "  " * indent
    if v is None:
        return "nil"
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return repr(v)
    if isinstance(v, str):
        return lua_str(v)
    if isinstance(v, list):
        if not v:
            return "{}"
        inner = ",\n".join(pad + "  " + to_lua(x, indent + 1) for x in v)
        return "{\n" + inner + "\n" + pad + "}"
    if isinstance(v, dict):
        items = [(k, x) for k, x in v.items() if not k.startswith("_")]
        if not items:
            return "{}"
        inner = ",\n".join(pad + "  [" + lua_str(k) + "] = " + to_lua(x, indent + 1) for k, x in items)
        return "{\n" + inner + "\n" + pad + "}"
    raise TypeError(f"не умею переводить в Lua: {type(v)}")


# ---------- данные ----------

def file_url(path):
    """Ссылка на картинку с диска. TTS запоминает картинку по имени файла и
    не перечитывает изменённый файл с тем же именем, поэтому кладём копию
    в build/img с отпечатком содержимого в имени: изменилась картинка —
    изменилось имя."""
    import hashlib
    import shutil
    path = Path(path)
    digest = hashlib.sha1(path.read_bytes()).hexdigest()[:8]
    img_dir = ROOT / "build" / "img"
    img_dir.mkdir(parents=True, exist_ok=True)
    rel = path.relative_to(ROOT).with_suffix("")
    target = img_dir / (("_".join(rel.parts)) + "-" + digest + path.suffix)
    if not target.exists():
        shutil.copyfile(path, target)
    return "file:///" + str(target).replace("\\", "/")


def web_url(base, path):
    """Ссылка на картинку в интернете (для игры по сети): base + путь в
    репозитории. В конце ?v=отпечаток — TTS кэширует картинки по ссылке,
    и изменённая картинка получает новую ссылку."""
    import hashlib
    path = Path(path)
    digest = hashlib.sha1(path.read_bytes()).hexdigest()[:8]
    rel = path.relative_to(ROOT).as_posix()
    return base.rstrip("/") + "/" + rel + "?v=" + digest


def build_data():
    rules = load("data/rules.json")
    resources = load("data/resources.json")["resources"]
    classes = load("data/classes.json")["classes"]
    layout = load("data/layout.json")
    cards_raw = load("data/cards.json")
    cards = cards_raw["cards"] if isinstance(cards_raw, dict) else cards_raw
    sheets_info = load("assets/cards/sheets.json")

    overrides = {}
    if (ROOT / "data/image_urls.json").exists():
        overrides = load("data/image_urls.json")
    # base_url — все картинки из интернета (репозиторий на GitHub), иначе с диска
    base = overrides.get("base_url") or ""

    def url(path):
        return web_url(base, path) if base else file_url(path)

    sheets = {}
    for name, sh in sheets_info["sheets"].items():
        if name not in SHEET_KEYS:
            sys.exit(f"Ошибка: у листа «{name}» нет номера в SHEET_KEYS (build_save.py).")
        ov = overrides.get(name, {})
        sheets[name] = {
            "key": SHEET_KEYS[name],
            "cols": sh["cols"],
            "rows": sh["rows"],
            "cards": sh["cards"],
            "face_url": ov.get("face") or url(ROOT / "assets/cards" / sh["file"]),
            "back_url": ov.get("back") or url(ROOT / "assets/cards" / sh["back"]),
        }

    tokens = {}
    names = ["base"] + [r["id"] for r in resources] + ["patron_" + r["id"] for r in resources if not r["hidden"]]
    for name in names:
        tokens[name] = overrides.get("tokens", {}).get(name) or url(ROOT / "assets/tokens" / ("plate.png" if name == "base" else f"{name}.png"))

    layout_text = json.dumps(layout, ensure_ascii=False, sort_keys=True)
    return {
        "rules": rules,
        "resources": resources,
        "classes": classes,
        "layout": layout,
        "layout_version": hashlib.sha1(layout_text.encode("utf-8")).hexdigest()[:10],
        "cards": cards,
        "sheets": sheets,
        "tokens": tokens,
    }, layout


def build_script(data):
    parts = ["-- Собрано tools/build_save/build_save.py. Не правьте этот текст в TTS:",
             "-- исходники лежат в scripts/ в репозитории.", ""]
    for m in MODULES:
        parts.append(f"-- ===== engine/{m}.lua =====")
        parts.append((ROOT / "scripts/engine" / f"{m}.lua").read_text(encoding="utf-8"))
    parts.append("-- ===== данные игры =====")
    parts.append("VV_DATA = " + to_lua(data))
    parts.append("")
    parts.append("-- ===== global.lua =====")
    parts.append((ROOT / "scripts/global.lua").read_text(encoding="utf-8"))
    return "\n".join(parts)


# ---------- объекты стола ----------

TTS_COLORS = {
    "White": (1.0, 1.0, 1.0), "Red": (0.86, 0.1, 0.09), "Yellow": (0.9, 0.9, 0.17),
    "Green": (0.19, 0.7, 0.17), "Blue": (0.12, 0.53, 1.0), "Purple": (0.63, 0.12, 0.94),
}


def seat_to_world(layout, angle, x, z):
    """Та же формула, что Board.seatToWorld в board.lua."""
    a = math.radians(angle)
    R = layout["seat_radius"]
    dx, dz = math.sin(a), -math.cos(a)
    rx, rz = math.cos(a), math.sin(a)
    return dx * (R - z) + rx * x, dz * (R - z) + rz * x


def transform(x, y, z, rot_y=0.0, sx=1.0, sy=1.0, sz=1.0):
    return {"posX": round(x, 4), "posY": round(y, 4), "posZ": round(z, 4),
            "rotX": 0.0, "rotY": round(rot_y, 4), "rotZ": 0.0,
            "scaleX": sx, "scaleY": sy, "scaleZ": sz}


def build_objects(layout):
    objs = []
    fl = layout["floor"]
    r, g, b = fl["color"]
    ty = layout.get("table_y", 0.0)
    objs.append({
        "GUID": "vv0001", "Name": "BlockSquare",
        "Transform": transform(0, ty - fl["thickness"] / 2, 0, 0, fl["size"], fl["thickness"], fl["size"]),
        "Nickname": "Стол", "Description": "", "ColorDiffuse": {"r": r, "g": g, "b": b},
        "Locked": True, "Grid": False, "Snap": False, "Tooltip": False, "Tags": ["vv_floor"],
    })
    h = layout["hand"]
    for i, seat in enumerate(layout["seats"]):
        x, z = seat_to_world(layout, seat["angle"], 0.0, h["z"])
        rot = (layout["rot_offset"] - seat["angle"]) % 360  # как Board.seatRot
        cr, cg, cb = TTS_COLORS.get(seat["color"], (1, 1, 1))
        objs.append({
            "GUID": f"vvh{i:03d}", "Name": "HandTrigger",
            "Transform": transform(x, ty + h["height"] / 2, z, rot, h["width"], h["height"], h["depth"]),
            "Nickname": "Рука: " + seat["name"], "ColorDiffuse": {"r": cr, "g": cg, "b": cb, "a": 0.4},
            "FogColor": seat["color"], "Locked": True,
        })
    return objs


def saves_dir():
    """Папка сохранений TTS (Документы могут быть перенесены в OneDrive)."""
    candidates = []
    try:
        import ctypes.wintypes
        buf = ctypes.create_unicode_buffer(ctypes.wintypes.MAX_PATH)
        ctypes.windll.shell32.SHGetFolderPathW(None, 5, None, 0, buf)  # 5 = «Документы»
        candidates.append(Path(buf.value))
    except Exception:
        pass
    candidates.append(Path.home() / "Documents")
    for docs in candidates:
        if docs.exists():
            return docs / "My Games" / "Tabletop Simulator" / "Saves"
    return None


def main():
    data, layout = build_data()
    script = build_script(data)
    save = {
        "SaveName": SAVE_NAME,
        "GameMode": SAVE_NAME,
        "Date": datetime.now().strftime("%m/%d/%Y %I:%M:%S %p"),
        "VersionNumber": "",
        "Table": "Table_None",
        "Sky": "Sky_Museum",
        "Note": "",
        "Rules": "",
        "XmlUI": "",
        "LuaScript": script,
        "LuaScriptState": "",
        "Gravity": 0.5,
        "PlayArea": 0.5,
        "Hands": {"Enable": True, "DisableUnused": False, "Hiding": 0},
        "ObjectStates": build_objects(layout),
        "TabStates": {},
    }
    out = ROOT / "build" / FILE_NAME
    out.parent.mkdir(exist_ok=True)
    out.write_text(json.dumps(save, ensure_ascii=False, indent=2), encoding="utf-8")
    (ROOT / "build" / "global_script.lua").write_text(script, encoding="utf-8")
    print(f"Готово: {out}")

    if "--no-copy" not in sys.argv:
        dst = saves_dir()
        if dst is None:
            print("Папку «Документы» не нашёл — скопируйте файл в сохранения TTS вручную.")
        else:
            dst.mkdir(parents=True, exist_ok=True)
            shutil.copy(out, dst / FILE_NAME)
            print(f"Скопировано в сохранения TTS: {dst / FILE_NAME}")


if __name__ == "__main__":
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    main()
