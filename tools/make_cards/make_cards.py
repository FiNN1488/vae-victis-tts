# -*- coding: utf-8 -*-
"""
Генератор картинок карт из data/cards.json.

Рисует для каждой карты PNG в assets/cards/ (без иллюстраций, как в ТЗ 9.1):
название, тип, цена, пометка Пост./Раз., «Вне очереди», текст эффекта.
Рамка — по цвету типа карты.

Запуск:
    python tools/make_cards/make_cards.py              # все карты
    python tools/make_cards/make_cards.py id1 id2 ...  # только указанные id
"""
import json
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
CARDS = ROOT / "data" / "cards.json"
OUTDIR = ROOT / "assets" / "cards"

W, H = 500, 700
MARGIN = 26
BORDER = 16
BG = "#f7f3e9"        # пергамент
INK = "#201a12"       # основной тёмный текст
MUTED = "#6b6256"     # приглушённый текст


def load_font(names, size):
    for n in names:
        try:
            return ImageFont.truetype(n, size)
        except OSError:
            continue
    return ImageFont.load_default()


REG = ["C:/Windows/Fonts/arial.ttf", "DejaVuSans.ttf"]
BOLD = ["C:/Windows/Fonts/arialbd.ttf", "DejaVuSans-Bold.ttf"]


def luminance(hex_color):
    h = hex_color.lstrip("#")
    r, g, b = (int(h[i:i+2], 16) for i in (0, 2, 4))
    return (0.299 * r + 0.587 * g + 0.114 * b) / 255


def wrap(draw, text, font, max_w):
    lines = []
    for paragraph in text.split("\n"):
        words = paragraph.split(" ")
        cur = ""
        for w in words:
            trial = (cur + " " + w).strip()
            if draw.textlength(trial, font=font) <= max_w or not cur:
                cur = trial
            else:
                lines.append(cur)
                cur = w
        lines.append(cur)
    return lines


def rounded(draw, box, radius, **kw):
    draw.rounded_rectangle(box, radius=radius, **kw)


def render(card, draw_fonts):
    f_title, f_tag, f_body, f_small, f_cost = draw_fonts
    img = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(img)
    color = card["border_color"]

    # тонкая внешняя обводка (чтобы светлая рамка была видна)
    rounded(d, (4, 4, W - 5, H - 5), 28, outline="#3a3326", width=2)
    # основная рамка по цвету типа
    rounded(d, (BORDER, BORDER, W - BORDER - 1, H - BORDER - 1),
            22, outline=color, width=BORDER)

    x0 = MARGIN + BORDER
    x1 = W - MARGIN - BORDER
    inner_w = x1 - x0
    y = MARGIN + BORDER + 6

    # --- Цена (бейдж) ---
    has_cost = card["cost"] and card["cost"] > 0
    title_w = inner_w
    if has_cost:
        r = 30
        cx, cy = x1 - r, y + r
        d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=color, outline="#3a3326", width=2)
        tcol = "#ffffff" if luminance(color) < 0.6 else "#201a12"
        num = str(card["cost"])
        tw = d.textlength(num, font=f_cost)
        d.text((cx - tw / 2, cy - 20), num, font=f_cost, fill=tcol)
        title_w = inner_w - 2 * r - 12

    # --- Название ---
    for line in wrap(d, card["name"], f_title, title_w):
        d.text((x0, y), line, font=f_title, fill=INK)
        y += 40
    y += 6

    # --- Теги: тип, Пост./Раз., Вне очереди ---
    tags = [card["type"], card["short_label"]]
    if card.get("out_of_turn"):
        tags.append("Вне очереди")
    tx = x0
    for i, t in enumerate(tags):
        tw = d.textlength(t, font=f_tag)
        pad = 10
        fill = color if i == 0 else "#e9e1cf"
        tcol = ("#ffffff" if luminance(color) < 0.6 else "#201a12") if i == 0 else MUTED
        if tx + tw + 2 * pad > x1:
            tx = x0
            y += 34
        rounded(d, (tx, y, tx + tw + 2 * pad, y + 26), 13, fill=fill)
        d.text((tx + pad, y + 3), t, font=f_tag, fill=tcol)
        tx += tw + 2 * pad + 8
    y += 42

    # --- Разделитель ---
    d.line((x0, y, x1, y), fill="#cdc3ab", width=2)
    y += 16

    # --- Текст эффекта ---
    for line in wrap(d, card["text"], f_body, inner_w):
        d.text((x0, y), line, font=f_body, fill=INK)
        y += 32

    # --- Низ: механика ---
    if card.get("mechanic"):
        foot = card["mechanic"]
        fw = d.textlength(foot, font=f_small)
        d.text(((W - fw) / 2, H - MARGIN - BORDER - 22), foot, font=f_small, fill=MUTED)

    return img


def main():
    data = json.loads(CARDS.read_text(encoding="utf-8"))
    cards = data["cards"]
    wanted = set(sys.argv[1:])
    if wanted:
        cards = [c for c in cards if c["id"] in wanted]

    OUTDIR.mkdir(parents=True, exist_ok=True)
    fonts = (
        load_font(BOLD, 34),  # title
        load_font(BOLD, 18),  # tag
        load_font(REG, 25),   # body
        load_font(REG, 19),   # small
        load_font(BOLD, 30),  # cost
    )

    n = 0
    for c in cards:
        img = render(c, fonts)
        img.save(OUTDIR / f"{c['id']}.png")
        n += 1
    print(f"Нарисовано карт: {n} -> {OUTDIR}")


if __name__ == "__main__":
    main()
