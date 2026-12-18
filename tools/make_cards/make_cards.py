# -*- coding: utf-8 -*-
"""
Генератор картинок карт из data/cards.json (ТЗ 9.1).

Что делает:
  1. Рисует каждую карту в assets/cards/<id>.png — без иллюстраций:
     название, тип, цена, Пост./Раз., «Вне очереди», текст эффекта.
     Рамка — по цвету типа; карты Победителя — чёрные с золотом.
  2. Рисует рубашки в assets/cards/backs/: общей колоды, классовых карт, закона.
  3. Собирает листы колод TTS в assets/cards/sheets/ (сетка до 10×7):
     колода (50 карт), сферы (24), классовые (7), закон (1).
     Последняя ячейка каждого листа — рубашка (TTS показывает её как
     «скрытую» карту). Опись листов — assets/cards/sheets.json.

Запуск:
    python tools/make_cards/make_cards.py              # все карты + рубашки + листы
    python tools/make_cards/make_cards.py id1 id2 ...  # только указанные карты
    python tools/make_cards/make_cards.py --sheets id1 id2 ...
        # перерисовать указанные карты и пересобрать листы; остальные карты
        # и рубашки берутся готовыми из assets/cards (не перерисовываются)
"""
import json
import math
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
CARDS = ROOT / "data" / "cards.json"
CLASSES = ROOT / "data" / "classes.json"
RESOURCES = ROOT / "data" / "resources.json"
RULES = ROOT / "data" / "rules.json"
OUTDIR = ROOT / "assets" / "cards"
BACKDIR = OUTDIR / "backs"
SHEETDIR = OUTDIR / "sheets"

W, H = 500, 700
MARGIN = 26
BORDER = 16
BG = "#f7f3e9"        # пергамент
INK = "#201a12"       # основной тёмный текст
MUTED = "#6b6256"     # приглушённый текст
GOLD = "#d4af37"      # золото (карты Победителя, рубашки)

# Arial (Windows); на Linux — Liberation Sans (метрики Arial), затем DejaVu Sans
REG = ["C:/Windows/Fonts/arial.ttf", "LiberationSans-Regular.ttf",
       "/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf", "DejaVuSans.ttf"]
BOLD = ["C:/Windows/Fonts/arialbd.ttf", "LiberationSans-Bold.ttf",
        "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf", "DejaVuSans-Bold.ttf"]


def load_font(names, size):
    """Шрифт с кириллицей. Если не найден — останавливаемся с понятной ошибкой
    (встроенный шрифт Pillow кириллицу не умеет, карты вышли бы пустыми)."""
    for n in names:
        try:
            return ImageFont.truetype(n, size)
        except OSError:
            continue
    sys.exit("ОШИБКА: не найден шрифт с кириллицей (Arial или DejaVu Sans). "
             "Установите один из них и запустите снова.")


def luminance(hex_color):
    h = hex_color.lstrip("#")
    r, g, b = (int(h[i:i + 2], 16) for i in (0, 2, 4))
    return (0.299 * r + 0.587 * g + 0.114 * b) / 255


def contrast_text(bg):
    return "#ffffff" if luminance(bg) < 0.6 else INK


def wrap(draw, text, font, max_w):
    lines = []
    for paragraph in text.split("\n"):
        cur = ""
        for w in paragraph.split(" "):
            trial = (cur + " " + w).strip()
            if draw.textlength(trial, font=font) <= max_w or not cur:
                cur = trial
            else:
                lines.append(cur)
                cur = w
        lines.append(cur)
    return lines


class Fonts:
    def __init__(self):
        self.title = load_font(BOLD, 34)
        self.tag = load_font(BOLD, 18)
        self.small = load_font(REG, 19)
        self.cost = load_font(BOLD, 30)
        # тело карты: от крупного к мелкому — берём первый, что влезает
        self.body = [(s, load_font(REG, s)) for s in (25, 23, 21, 19, 17)]
        self.back_title = load_font(BOLD, 46)
        self.back_sub = load_font(REG, 26)


# Карты, у которых текст пришлось уменьшить или он всё равно не влез
FIT_REPORT = []


def render(card, f):
    img = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(img)
    color = card["border_color"]
    winner = card["type"] == "Победитель"
    accent_text = GOLD if winner else contrast_text(color)

    # тонкая внешняя обводка (чтобы светлая рамка была видна) и рамка по типу
    d.rounded_rectangle((4, 4, W - 5, H - 5), 28, outline="#3a3326", width=2)
    d.rounded_rectangle((BORDER, BORDER, W - BORDER - 1, H - BORDER - 1),
                        22, outline=color, width=BORDER)
    if winner:  # «чёрный с золотом»: золотая линия по внутреннему краю рамки
        inset = BORDER * 2 - 2
        d.rounded_rectangle((inset, inset, W - inset - 1, H - inset - 1),
                            14, outline=GOLD, width=3)

    x0 = MARGIN + BORDER
    x1 = W - MARGIN - BORDER
    inner_w = x1 - x0
    y = MARGIN + BORDER + 6

    # --- Цена ---
    title_w = inner_w
    if card["cost"] and card["cost"] > 0:
        r = 30
        cx, cy = x1 - r, y + r
        d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=color,
                  outline=GOLD if winner else "#3a3326", width=3 if winner else 2)
        num = str(card["cost"])
        tw = d.textlength(num, font=f.cost)
        d.text((cx - tw / 2, cy - 20), num, font=f.cost, fill=accent_text)
        title_w = inner_w - 2 * r - 12

    # --- Название ---
    for line in wrap(d, card["name"], f.title, title_w):
        d.text((x0, y), line, font=f.title, fill=INK)
        y += 40
    y += 6

    # --- Теги: тип, Пост./Раз. (если есть), Вне очереди ---
    tags = [card["type"]]
    if card.get("short_label"):
        tags.append(card["short_label"])
    if card.get("out_of_turn"):
        tags.append("Вне очереди")
    tx = x0
    for i, t in enumerate(tags):
        tw = d.textlength(t, font=f.tag)
        pad = 10
        if tx + tw + 2 * pad > x1:
            tx = x0
            y += 34
        fill = color if i == 0 else "#e9e1cf"
        tcol = accent_text if i == 0 else MUTED
        d.rounded_rectangle((tx, y, tx + tw + 2 * pad, y + 26), 13, fill=fill)
        d.text((tx + pad, y + 3), t, font=f.tag, fill=tcol)
        tx += tw + 2 * pad + 8
    y += 42

    # --- Разделитель ---
    d.line((x0, y, x1, y), fill="#cdc3ab", width=2)
    y += 16

    # --- Текст эффекта: подбираем размер, чтобы не залезть на подпись внизу ---
    bottom = H - MARGIN - BORDER - 34
    chosen = None
    for size, font in f.body:
        lines = wrap(d, card["text"], font, inner_w)
        line_h = int(size * 1.28)
        if y + len(lines) * line_h <= bottom:
            chosen = (size, font, lines, line_h)
            break
    if chosen is None:
        size, font = f.body[-1]
        lines = wrap(d, card["text"], font, inner_w)
        chosen = (size, font, lines, int(size * 1.28))
        FIT_REPORT.append(f"{card['name']}: текст НЕ влез даже мелким шрифтом")
    elif chosen[0] != f.body[0][0]:
        FIT_REPORT.append(f"{card['name']}: шрифт текста уменьшен до {chosen[0]}")
    size, font, lines, line_h = chosen
    for line in lines:
        d.text((x0, y), line, font=font, fill=INK)
        y += line_h

    # --- Низ: механика ---
    if card.get("mechanic"):
        foot = card["mechanic"]
        fw = d.textlength(foot, font=f.small)
        d.text(((W - fw) / 2, H - MARGIN - BORDER - 22), foot, font=f.small, fill=MUTED)

    return img


def render_back(f, subtitle, bg, accent):
    """Рубашка: простая геометрия — рамка, ромб, название игры."""
    img = Image.new("RGB", (W, H), bg)
    d = ImageDraw.Draw(img)
    d.rounded_rectangle((4, 4, W - 5, H - 5), 28, outline="#000000", width=2)
    d.rounded_rectangle((BORDER, BORDER, W - BORDER - 1, H - BORDER - 1),
                        22, outline=accent, width=6)
    d.rounded_rectangle((BORDER + 14, BORDER + 14, W - BORDER - 15, H - BORDER - 15),
                        16, outline=accent, width=2)
    cx, cy = W // 2, H // 2
    for r, wdt in ((150, 4), (118, 2)):
        d.polygon([(cx, cy - r), (cx + r, cy), (cx, cy + r), (cx - r, cy)],
                  outline=accent, width=wdt)
    d.ellipse((cx - 14, cy - 14, cx + 14, cy + 14), fill=accent)
    # название над ромбом, подзаголовок под ним
    for i, word in enumerate(("Горе", "Побеждённым")):
        tw = d.textlength(word, font=f.back_title)
        d.text((cx - tw / 2, cy - 265 + i * 56), word, font=f.back_title, fill=accent)
    if subtitle:
        sw = d.textlength(subtitle, font=f.back_sub)
        d.text((cx - sw / 2, cy + 185), subtitle, font=f.back_sub, fill=accent)
    return img


BACKS = {
    "back_deck":  ("", "#2b2118", GOLD),                  # общая колода и сферы
    "back_class": ("Классовая карта", "#1f2a38", "#e6dcc8"),  # отдельная рубашка (ТЗ 9.1)
    "back_law":   ("Закон", "#22303c", GOLD),             # карты Кодекса
}

# Листы колод: имя -> (какие карты, какая рубашка)
SHEETS = [
    ("deck",    lambda c: c["category"] in ("deck", "common_action"), "back_deck"),
    ("spheres", lambda c: c["category"] == "sphere",                  "back_deck"),
    ("class",   lambda c: c["category"] == "class",                   "back_class"),
    ("law",     lambda c: c["category"] == "law",                     "back_law"),
    ("portraits", lambda c: c["category"] == "portrait",              "back_class"),
]


def portrait_cards(all_cards):
    """Портреты классов — карты-памятки из classes.json, resources.json и
    cards.json (стартовая сфера, классовые карты). В cards.json не пишутся."""
    classes = json.loads(CLASSES.read_text(encoding="utf-8"))["classes"]
    res = {r["id"]: r for r in json.loads(RESOURCES.read_text(encoding="utf-8"))["resources"]}
    threshold = json.loads(RULES.read_text(encoding="utf-8"))["throne_threshold"]
    out = []
    for cl in classes:
        sphere = next((c["name"] for c in all_cards
                       if c["category"] == "sphere" and c.get("starter_class") == cl["name"]), "—")
        own = [c for c in all_cards if c["category"] == "class" and c.get("owner_class") == cl["name"]]
        cards_txt = ", ".join(c["name"] + (f" ×{c['set_copies']}" if c["set_copies"] > 1 else "")
                              for c in own) or "—"
        rname = res[cl["resource"]]["name"]
        out.append({
            "id": f"portrait-{cl['id']}", "name": cl["name"], "type": "Портрет класса",
            "category": "portrait", "cost": 0, "short_label": "", "out_of_turn": False,
            "border_color": cl["color"], "mechanic": "",
            "text": (f"Опора: {rname}.\n"
                     f"Путь к трону: {rname} {threshold}+.\n"
                     f"Стартовая сфера: {sphere}.\n"
                     f"Классовые карты: {cards_txt}."),
        })
    return out


def build_sheet(name, cards, back_name, card_imgs, back_imgs):
    n = len(cards)
    slots = n + 1 if n > 1 else 1          # +1 ячейка под рубашку («скрытая» карта)
    cols = min(10, slots)
    rows = math.ceil(slots / cols)
    if rows > 7:
        sys.exit(f"ОШИБКА: лист «{name}» не помещается в 10×7 ({n} карт)")
    sheet = Image.new("RGB", (cols * W, rows * H), "#000000")
    for i, c in enumerate(cards):
        sheet.paste(card_imgs[c["id"]], ((i % cols) * W, (i // cols) * H))
    if slots > n:
        last = slots - 1
        sheet.paste(back_imgs[back_name], ((last % cols) * W, (last // cols) * H))
    path = SHEETDIR / f"{name}.png"
    sheet.save(path, optimize=True)
    return {
        "file": f"sheets/{name}.png",
        "back": f"backs/{back_name}.png",
        "cols": cols, "rows": rows,
        "cards": [c["id"] for c in cards],  # порядок = номер ячейки (с 0)
    }


def main():
    data = json.loads(CARDS.read_text(encoding="utf-8"))
    all_cards = data["cards"]
    all_cards = all_cards + portrait_cards(all_cards)
    args = sys.argv[1:]
    sheets_only = "--sheets" in args
    wanted = set(a for a in args if a != "--sheets")
    cards = [c for c in all_cards if c["id"] in wanted] if (wanted or sheets_only) else all_cards

    for p in (OUTDIR, BACKDIR, SHEETDIR):
        p.mkdir(parents=True, exist_ok=True)
    f = Fonts()

    card_imgs = {}
    for c in cards:
        img = render(c, f)
        img.save(OUTDIR / f"{c['id']}.png")
        card_imgs[c["id"]] = img
    print(f"Нарисовано карт: {len(cards)} -> {OUTDIR}")
    for line in FIT_REPORT:
        print("  " + line)

    if wanted and not sheets_only:
        print("Выбраны отдельные карты — рубашки и листы не пересобираю.")
        return

    back_imgs = {}
    if sheets_only:
        # остальные карты и рубашки — готовые картинки с диска
        for c in all_cards:
            if c["id"] not in card_imgs:
                card_imgs[c["id"]] = Image.open(OUTDIR / f"{c['id']}.png").convert("RGB")
        for name in BACKS:
            back_imgs[name] = Image.open(BACKDIR / f"{name}.png").convert("RGB")
    else:
        for name, (sub, bg, accent) in BACKS.items():
            img = render_back(f, sub, bg, accent)
            img.save(BACKDIR / f"{name}.png")
            back_imgs[name] = img
        print(f"Нарисовано рубашек: {len(back_imgs)} -> {BACKDIR}")

    manifest = {"card_size": [W, H], "sheets": {}}
    for name, pick, back in SHEETS:
        group = [c for c in all_cards if pick(c)]
        info = build_sheet(name, group, back, card_imgs, back_imgs)
        manifest["sheets"][name] = info
        print(f"  лист «{name}»: {len(group)} карт, сетка {info['cols']}×{info['rows']}")
    (OUTDIR / "sheets.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"Листы колод -> {SHEETDIR}, опись -> {OUTDIR / 'sheets.json'}")


if __name__ == "__main__":
    main()
