"""Картинки жетонов ресурсов и подставок под столбики.

Стиль — простой геометрический: цветной круг, золотой ободок, значок из фигур.
Цвета и значки берутся из data/resources.json (поля color и icon).

Запуск из корня репозитория:
    python tools/make_cards/make_tokens.py
Результат: assets/tokens/<ресурс>.png и assets/tokens/plate.png
"""
import json
import math
import sys
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets" / "tokens"
SIZE = 256
GOLD = (212, 175, 55, 255)
LIGHT = (245, 238, 220, 255)


def hex_rgba(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4)) + (255,)


def star(cx, cy, r_out, r_in, n=5, rot=-90):
    pts = []
    for i in range(n * 2):
        r = r_out if i % 2 == 0 else r_in
        a = math.radians(rot + i * 180 / n)
        pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return pts


def draw_icon(d, icon, c):
    """Значок в середине жетона. c — центр."""
    if icon == "sword":       # армия: меч остриём вверх
        d.polygon([(c, 58), (c + 14, 86), (c + 10, 150), (c - 10, 150), (c - 14, 86)], fill=LIGHT)
        d.rectangle([c - 36, 150, c + 36, 164], fill=LIGHT)
        d.rectangle([c - 8, 164, c + 8, 196], fill=LIGHT)
    elif icon == "cross":     # церковь: крест
        d.rectangle([c - 12, 58, c + 12, 198], fill=LIGHT)
        d.rectangle([c - 48, 92, c + 48, 116], fill=LIGHT)
    elif icon == "crown":     # аристократия: корона
        d.polygon([(c - 62, 170), (c - 62, 86), (c - 31, 128), (c, 72), (c + 31, 128),
                   (c + 62, 86), (c + 62, 170)], fill=LIGHT)
        d.rectangle([c - 62, 178, c + 62, 192], fill=LIGHT)
    elif icon == "people":    # народ: три фигурки
        for dx, s in ((-46, 0.8), (46, 0.8), (0, 1.0)):
            r = 20 * s
            d.ellipse([c + dx - r, 92 - r * 0.3 - r, c + dx + r, 92 - r * 0.3 + r], fill=LIGHT)
            d.pieslice([c + dx - 38 * s, 122, c + dx + 38 * s, 122 + 76 * s * 1.4], 180, 360, fill=LIGHT)
    elif icon == "coin":      # богатство: ромб-монета
        d.polygon([(c, 60), (c + 64, 128), (c, 196), (c - 64, 128)], fill=LIGHT)
        d.polygon([(c, 92), (c + 32, 128), (c, 164), (c - 32, 128)], fill=GOLD)
    elif icon == "star":      # влияние: звезда
        d.polygon(star(c, 132, 74, 30), fill=LIGHT)
    else:
        d.ellipse([c - 30, 98, c + 30, 158], fill=LIGHT)


def token(res):
    img = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.ellipse([4, 4, SIZE - 5, SIZE - 5], fill=GOLD)
    d.ellipse([16, 16, SIZE - 17, SIZE - 17], fill=hex_rgba(res["color"]))
    draw_icon(d, res.get("icon", ""), SIZE // 2)
    return img


def patron(res):
    """Жетон Покровителя сословия: щит цвета сословия с тем же значком."""
    img = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    def shield(m):
        return [(m, m), (SIZE - m, m), (SIZE - m, 140), (SIZE // 2, SIZE - m), (m, 140)]

    d.polygon(shield(6), fill=GOLD)
    d.polygon(shield(20), fill=hex_rgba(res["color"]))
    small = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    draw_icon(ImageDraw.Draw(small), res.get("icon", ""), SIZE // 2)
    small = small.resize((int(SIZE * 0.72), int(SIZE * 0.72)))
    img.alpha_composite(small, (int(SIZE * 0.14), int(SIZE * 0.04)))
    return img


def base():
    # широкая плашка: слева «−», в середине столбик, справа «+», снизу подпись
    w, h = 400, 260
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([2, 2, w - 3, h - 3], radius=22, fill=(43, 33, 24, 255), outline=GOLD, width=5)
    return img


def main():
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    OUT.mkdir(parents=True, exist_ok=True)
    resources = json.loads((ROOT / "data/resources.json").read_text(encoding="utf-8"))["resources"]
    for r in resources:
        token(r).save(OUT / f"{r['id']}.png")
        if not r["hidden"]:      # Покровители есть только у открытых Склонностей
            patron(r).save(OUT / f"patron_{r['id']}.png")
    base().save(OUT / "plate.png")
    print(f"Готово: {len(resources)} жетонов и подставка в {OUT}")


if __name__ == "__main__":
    main()
