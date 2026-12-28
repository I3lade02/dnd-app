#!/usr/bin/env python3
# split_portraits.py – rozstříhá mřížky 2x2 z Meshy (4 portréty v jednom obrázku = čtvrtina ceny) na jednotlivé portréty.
#   python3 tools/split_portraits.py <složka> <výstup>   složka: grids.json [[id, id, id, id], …] + o/NN.png
# Najde okraj (bílý papír kolem) i čáry mezi čtvrtinami a uřízne je. Potom tools/make_portraits.gd --src=<výstup>.
import json
import os
import sys

from PIL import Image


def content_box(im):
    # Obdélník bez skoro bílého okraje a stínu kolem.
    g = im.convert("L")
    w, h = g.size
    px = g.load()

    def light(vals):
        return sum(v > 170 for v in vals) > len(vals) * 0.9

    x0, y0, x1, y1 = 0, 0, w - 1, h - 1
    while x0 < w // 4 and light([px[x0, y] for y in range(h // 5, h - h // 5, 7)]):
        x0 += 1
    while x1 > w - w // 4 and light([px[x1, y] for y in range(h // 5, h - h // 5, 7)]):
        x1 -= 1
    while y0 < h // 4 and light([px[x, y0] for x in range(w // 5, w - w // 5, 7)]):
        y0 += 1
    while y1 > h - h // 4 and light([px[x, y1] for x in range(w // 5, w - w // 5, 7)]):
        y1 -= 1
    pad = 6      # i tenká linka po obvodu
    return x0 + pad, y0 + pad, x1 + 1 - pad, y1 + 1 - pad


def split(path, ids, out):
    im = Image.open(path).convert("RGB")
    x0, y0, x1, y1 = content_box(im)
    cx, cy = (x0 + x1) // 2, (y0 + y1) // 2
    gap = 14     # čára mezi čtvrtinami i s jejím rozmazáním (bývá o pár bodů mimo střed)
    boxes = [(x0, y0, cx - gap, cy - gap), (cx + gap, y0, x1, cy - gap), (x0, cy + gap, cx - gap, y1), (cx + gap, cy + gap, x1, y1)]
    for pid, (a, b, c, d) in zip(ids, boxes):
        s = min(c - a, d - b)
        a += (c - a - s) // 2
        b += (d - b - s) // 2
        im.crop((a, b, a + s, b + s)).save(os.path.join(out, pid + ".png"))
    return s, (x0, y0, x1, y1)


if __name__ == "__main__":
    src, out = sys.argv[1], sys.argv[2]
    os.makedirs(out, exist_ok=True)
    for n, ids in enumerate(json.load(open(os.path.join(src, "grids.json")))):
        p = os.path.join(src, "o", "%02d.png" % n)
        if os.path.exists(p):
            s, box = split(p, ids, out)
            print("%02d" % n, s, box if box != (0, 0, 1024, 1024) else "")
