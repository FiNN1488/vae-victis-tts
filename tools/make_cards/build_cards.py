# -*- coding: utf-8 -*-
"""
Сборка data/cards.json из data/catalog.csv.

Берёт из каталога строки слоя «База» (50 карт колоды) и «Классовая»
(классовые карты), добавляет 24 сферы влияния (их нет в каталоге) и
пустой шаблон закона. Печатные поля карты берутся как есть; поля движка
эффектов (on_play и т.п.) пока пустые — они заполняются на этапе 4,
все карты по умолчанию в ручном режиме ("automation": "manual").

Запуск:  python tools/make_cards/build_cards.py
"""
import csv
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CATALOG = ROOT / "data" / "catalog.csv"
OUT = ROOT / "data" / "cards.json"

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

# --- Цвета ресурсов (для сфер) ---
RESOURCE_COLORS = {
    "Склонность армии":        "#c0392b",
    "Склонность народа":       "#27ae60",
    "Склонность церкви":       "#b8c0c8",
    "Склонность аристократии": "#8e44ad",
    "Богатство":               "#c9a227",
    "Влияние":                 "#2980b9",
}

# --- Цвета классов (для классовых карт) ---
CLASS_COLORS = {
    "Генерал":    "#c0392b",
    "Патриций":   "#c9a227",
    "Чиновник":   "#27ae60",
    "Епископ":    "#b8c0c8",
    "Аристократ": "#8e44ad",
}

# --- Сферы влияния (ТЗ раздел 4). Первая в каждом ряду — стартовая для класса. ---
SPHERES = {
    "Склонность армии":        ["Казармы", "Арсенал", "Военный лагерь", "Военная администрация"],
    "Склонность народа":       ["Школы", "Больница", "Площадь", "Рынок"],
    "Склонность церкви":       ["Церкви", "Монастыри", "Кладбище", "Храмы"],
    "Склонность аристократии": ["Бальные залы", "Оперные театры", "Кулуары", "Сады"],
    "Богатство":               ["Бордели", "Трактиры", "Ломбарды", "Игральные дома"],
    "Влияние":                 ["Триумфальная арка", "Библиотека", "Дворец", "Дороги"],
}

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


def make_card(**kw):
    card = {
        "id": kw["id"],
        "name": kw["name"],
        "type": kw["type"],
        "mechanic": kw.get("mechanic", ""),
        "category": kw["category"],
        "cost": kw["cost"],
        "copies": kw["copies"],
        "duration": kw["duration"],
        "short_label": short_label(kw["duration"]),
        "out_of_turn": kw.get("out_of_turn", False),
        "text": kw["text"],
        "border_color": kw["border_color"],
        "note": kw.get("note", ""),
    }
    card.update(blank_effects())
    if kw.get("out_of_turn"):
        card["timing"] = kw.get("timing", "immediate")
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
            out_of_turn = "Вне очереди" in note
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
                cards.append(make_card(
                    id=cid, name=name, type=ctype_raw,
                    mechanic=(row.get("Механика") or "").strip(),
                    category="class",
                    cost=int_or(row.get("Стоимость"), 0),
                    copies=0,
                    duration=duration, out_of_turn=out_of_turn,
                    text=(row.get("Эффект") or "").strip(),
                    border_color=color,
                    note=(f"Класс: {cls}. " + note).strip(),
                ))

    # --- Сферы влияния (не из каталога) ---
    for resource, names in SPHERES.items():
        color = RESOURCE_COLORS[resource]
        for i, sph_name in enumerate(names):
            starter = " Стартовая сфера класса." if i == 0 else ""
            cid = slug(sph_name)
            if cid in seen:
                cid = f"{cid}-sfera"
            seen.add(cid)
            cards.append(make_card(
                id=cid, name=sph_name, type="Сфера",
                mechanic="Сфера влияния", category="sphere",
                cost=0, copies=1, duration="permanent",
                text=f"В начале вашего хода: +1 ({resource}).",
                border_color=color,
                note=(f"Ресурс: {resource}.{starter}").strip(),
            ))

    # --- Пустой шаблон закона ---
    cards.append(make_card(
        id="zakon-shablon", name="Закон", type="Закон",
        mechanic="Кодекс", category="law",
        cost=0, copies=0, duration="permanent",
        text="(Пустая карта. Текст закона вписывает Победитель.)",
        border_color="#2c3e50",
        note="Шаблон для карт Кодекса. Нужно не меньше 20 штук.",
    ))

    data = {
        "game": "Горе Побеждённым",
        "source": "собрано из data/catalog.csv (слой «База» и «Классовая») + сферы и шаблон закона",
        "note": "Поля движка (on_play, on_turn_start, while_active, on_leave) заполняются на этапе 4; пока automation=manual.",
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


if __name__ == "__main__":
    main()
