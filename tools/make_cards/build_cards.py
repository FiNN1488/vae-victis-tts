# -*- coding: utf-8 -*-
"""
Сборка data/cards.json из data/catalog.csv.

Берёт из каталога строки слоя «База» (55 карт колоды) и «Классовая»
(классовые карты), добавляет 24 сферы влияния из data/spheres.csv и
пустой шаблон закона. Строки слоёв «Модуль», «Расширение», «Убрана»
в базовую колоду не идут. Печатные поля карты берутся как есть; поля движка
эффектов (automation, on_play и т.п.) берутся из data/effects.json; карта,
которой там нет, остаётся в ручном режиме ("automation": "manual").

Запуск:  python tools/make_cards/build_cards.py
"""
import csv
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CATALOG = ROOT / "data" / "catalog.csv"
OUT = ROOT / "data" / "cards.json"
EFFECTS = ROOT / "data" / "effects.json"

# --- Цвета рамок по типу карты (ТЗ 9.1). Церковь — светлое серебро, чтобы
#     белая рамка была видна на светлой карте. ---
TYPE_COLORS = {
    "Военное":       "#c0392b",  # красный
    "Политическое":  "#8e44ad",  # фиолетовый
    "Финансовое":    "#c9a227",  # золотой
    "Церковное":     "#b8c0c8",  # белый/серебро
    "Народное":      "#27ae60",  # зелёный
    "Совет":         "#7f8c8d",  # серый
    "Победитель":    "#1c1c1c",  # чёрный с золотом
    "Общее":         "#2980b9",  # голубой
}

# --- Цвета ресурсов (для сфер) по ключевому слову в строке дохода ---
RESOURCE_BY_KEYWORD = [
    ("армии",        ("Склонность армии",        "#c0392b")),
    ("народа",       ("Склонность народа",       "#27ae60")),
    ("церкви",       ("Склонность церкви",       "#b8c0c8")),
    ("аристократии", ("Склонность аристократии", "#8e44ad")),
    ("богатства",    ("Богатство",               "#c9a227")),
    ("влияния",      ("Влияние",                 "#2980b9")),
]


def resource_of_income(income):
    low = (income or "").lower()
    for kw, val in RESOURCE_BY_KEYWORD:
        if kw in low:
            return val  # (подпись ресурса, цвет рамки)
    return ("", "#555555")

# --- Цвета классов (для классовых карт) ---
CLASS_COLORS = {
    "Генерал":    "#c0392b",
    "Патриций":   "#c9a227",
    "Чиновник":   "#27ae60",
    "Епископ":    "#b8c0c8",
    "Аристократ": "#8e44ad",
    "Все":        "#7f8c8d",  # «Крайняя мера» — у каждого игрока любого класса
}

SPHERES_CSV = ROOT / "data" / "spheres.csv"

# Транслитерация для id
_TRANSLIT = {
    'а':'a','б':'b','в':'v','г':'g','д':'d','е':'e','ё':'e','ж':'zh','з':'z',
    'и':'i','й':'y','к':'k','л':'l','м':'m','н':'n','о':'o','п':'p','р':'r',
    'с':'s','т':'t','у':'u','ф':'f','х':'h','ц':'c','ч':'ch','ш':'sh','щ':'sch',
    'ъ':'','ы':'y','ь':'','э':'e','ю':'yu','я':'ya',' ':'-',
}


def slug(name):
    s = name.strip().lower()
    out = []
    for ch in s:
        if ch in _TRANSLIT:
            out.append(_TRANSLIT[ch])
        elif ch.isalnum():
            out.append(ch)
        else:
            out.append('-')
    res = re.sub(r'-+', '-', ''.join(out)).strip('-')
    return res


def duration_of(raw):
    raw = (raw or "").strip()
    if raw == "Постоянная":
        return "permanent"
    if raw == "Заговор":
        return "plot"
    return "instant"


def short_label(duration):
    return {"permanent": "Пост.", "plot": "Заговор", "instant": "Раз."}[duration]


def blank_effects():
    """Поля движка эффектов — заполняются на этапе 4."""
    return {
        "timing": "own_turn",
        "automation": "manual",
        "on_play": [],
        "on_turn_start": [],
        "while_active": [],
        "on_leave": [],
    }


def timing_of(mechanic, text, out_of_turn):
    """Момент розыгрыша (ТЗ 7.2) по механике и тексту карты."""
    if not out_of_turn:
        return "own_turn"
    if mechanic == "Война":
        return "war_after_reveal" if "после раскрытия" in text.lower() else "war_before_reveal"
    if mechanic == "Голосование":
        return "vote"
    return "immediate"


def make_card(**kw):
    out_of_turn = kw.get("out_of_turn", False)
    card = {
        "id": kw["id"],
        "name": kw["name"],
        "type": kw["type"],
        "mechanic": kw.get("mechanic", ""),
        "category": kw["category"],
        "cost": kw["cost"],
        "copies": kw["copies"],
        "duration": kw["duration"],
        # Сферы и законы — не «разыгранные постоянные карты» (лимит 2 на них
        # не распространяется), поэтому пометку Пост./Раз. им не печатаем.
        "short_label": kw.get("label", short_label(kw["duration"])),
        "out_of_turn": out_of_turn,
        "text": kw["text"],
        "border_color": kw["border_color"],
        "note": kw.get("note", ""),
    }
    card.update(kw.get("extra", {}))
    card.update(blank_effects())
    card["timing"] = timing_of(card["mechanic"], card["text"], out_of_turn)
    if card["duration"] == "plot":
        # Заговор (ТЗ, раздел 5 и 7.2): общий вид карты, не только классовый.
        # Условие и эффекты заполняются на этапе 4. Куда карта уходит после
        # раскрытия, задаёт класс/модуль: у Аристократа (классовые) — к владельцу;
        # для заговоров из колоды пока не задано.
        card.update({
            "face_down": True,
            "reveal_timing": "",
            "condition": [],
            "on_success": [],
            "on_fail": [],
            "after_reveal": "return_to_owner" if card["category"] == "class" else "",
        })
    return card


def int_or(v, default=0):
    v = (v or "").strip()
    try:
        return int(v)
    except ValueError:
        return default


def main():
    cards = []
    seen = set()

    with open(CATALOG, encoding="utf-8-sig", newline="") as f:
        reader = csv.DictReader(f)
        for row in reader:
            name = (row.get("Название") or "").strip()
            layer = (row.get("Слой") or "").strip()
            if not name:
                continue

            note = (row.get("Заметки") or "").strip()
            effect = (row.get("Эффект") or "").strip()
            # «Вне очереди» пишется в начале текста карты (раздел 5 ТЗ),
            # у старых строк — в заметках; учитываем оба места
            out_of_turn = effect.startswith("Вне очереди") or "Вне очереди" in note
            duration = duration_of(row.get("Длительность"))

            if layer == "База":
                ctype = (row.get("Тип") or "").strip()
                color = TYPE_COLORS.get(ctype, "#555555")
                category = "common_action" if ctype == "Общее" else "deck"
                cid = slug(name)
                if cid in seen:
                    cid = f"{cid}-{len(seen)}"
                seen.add(cid)
                cards.append(make_card(
                    id=cid, name=name, type=ctype,
                    mechanic=(row.get("Механика") or "").strip(),
                    category=category,
                    cost=int_or(row.get("Стоимость"), 3),
                    copies=int_or(row.get("Копий в колоде"), 0),
                    duration=duration, out_of_turn=out_of_turn,
                    text=(row.get("Эффект") or "").strip(),
                    border_color=color, note=note,
                ))

            elif layer == "Классовая":
                ctype_raw = (row.get("Тип") or "").strip()  # "Классовая · Генерал"
                cls = ctype_raw.split("·")[-1].strip() if "·" in ctype_raw else ""
                color = CLASS_COLORS.get(cls, "#555555")
                cid = slug(name)
                if cid in seen:
                    cid = f"{cid}-{len(seen)}"
                seen.add(cid)
                # Сколько штук в комплекте класса: «2 шт.» в заметках, иначе 1
                m = re.search(r"(\d+)\s*шт", note)
                set_copies = int(m.group(1)) if m else 1
                cards.append(make_card(
                    id=cid, name=name, type=ctype_raw,
                    mechanic=(row.get("Механика") or "").strip(),
                    category="class",
                    cost=int_or(row.get("Стоимость"), 0),
                    copies=0,  # в общую колоду не входят
                    duration=duration, out_of_turn=out_of_turn,
                    text=(row.get("Эффект") or "").strip(),
                    border_color=color,
                    note=(f"Класс: {cls}. " + note).strip(),
                    extra={"owner_class": cls, "set_copies": set_copies},
                ))

    # --- Сферы влияния (из data/spheres.csv) ---
    with open(SPHERES_CSV, encoding="utf-8-sig", newline="") as f:
        for row in csv.DictReader(f):
            sph_name = (row.get("Сфера") or "").strip()
            if not sph_name:
                continue
            income = (row.get("Доход за ход") or "").strip()
            owner = (row.get("Класс-владелец на старте") or "").strip()
            resource, color = resource_of_income(income)
            cid = slug(sph_name)
            if cid in seen:
                cid = f"{cid}-sfera"
            seen.add(cid)
            starter = "" if owner in ("", "—") else f" Стартовая сфера класса {owner}."
            cards.append(make_card(
                id=cid, name=sph_name, type="Сфера",
                mechanic="Сфера влияния", category="sphere",
                cost=0, copies=int_or(row.get("Копий в колоде"), 1),
                duration="permanent", label="",
                text=f"В начале вашего хода: {income}.",
                border_color=color,
                note=(f"Ресурс: {resource}.{starter}").strip(),
                extra={"resource": resource,
                       "starter_class": "" if owner in ("", "—") else owner},
            ))

    # --- Пустой шаблон закона ---
    cards.append(make_card(
        id="zakon-shablon", name="Закон", type="Закон",
        mechanic="Кодекс", category="law",
        cost=0, copies=0, duration="permanent", label="",
        text="(Пустая карта. Текст закона вписывает Победитель.)",
        border_color="#2c3e50",
        note="Шаблон для карт Кодекса. Нужно не меньше 20 штук.",
    ))

    # --- Эффекты для движка (этап 4): data/effects.json поверх пустых полей ---
    effects = json.loads(EFFECTS.read_text(encoding="utf-8"))
    known = {c["id"] for c in cards}
    for cid, fx in effects.items():
        if cid.startswith("_"):
            continue
        if cid not in known:
            raise SystemExit(f"effects.json: нет карты с id {cid}")
        for c in cards:
            if c["id"] == cid:
                c.update(fx)

    data = {
        "game": "Горе Побеждённым",
        "source": "собрано из data/catalog.csv (слой «База» и «Классовая») + data/spheres.csv + шаблон закона",
        "note": "Поля движка (automation, place, on_play, on_turn_start, buttons и др.) берутся из data/effects.json.",
        "cards": cards,
    }

    OUT.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")

    # --- Короткий отчёт ---
    from collections import Counter
    by_cat = Counter(c["category"] for c in cards)
    total_copies = sum(c["copies"] for c in cards)
    print(f"Записано карт (уникальных): {len(cards)} -> {OUT}")
    for cat, n in by_cat.items():
        print(f"  {cat}: {n}")
    print(f"Всего копий в колоде (сумма 'copies'): {total_copies}")

    # --- Самопроверка против ТЗ (раздел 4) ---
    problems = []
    n_action = by_cat["deck"] + by_cat["common_action"]
    if n_action != 55:
        problems.append(f"карт колоды без сфер {n_action}, по ТЗ 55")
    if by_cat["sphere"] != 24:
        problems.append(f"сфер {by_cat['sphere']}, по ТЗ 24")
    if total_copies != 166:
        problems.append(f"копий в колоде {total_copies}, по ТЗ 166")
    if problems:
        print("ВНИМАНИЕ, расхождение с ТЗ: " + "; ".join(problems))
    else:
        print("Проверка: состав колоды совпадает с ТЗ (55 + 24 сферы = 166 копий).")


if __name__ == "__main__":
    main()
