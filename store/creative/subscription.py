#!/usr/bin/env python3
"""구독 홍보 이미지(1024×1024, 글자 없음) 두 장을 그린다. 월간은 스티커 하나, 연간은 여러 개.

    uv run --with numpy --with opencv-python-headless --with pillow --with resvg-py store/creative/subscription.py

스토어 검색에서는 왼쪽 아래에 앱 아이콘이 겹치므로 그 자리를 비운다.
"""
import cv2
import numpy as np
from render import BLUE, HERE, LIME, MINT, PINK, PURPLE, YELLOW, load, put, shape_rgba, sticker

SHOTS = {  # 배경색, [(그림, x, y, 너비, 기울기°)]
    "monthly": (PURPLE, [("cat", 512, 500, 560, -4)]),
    "yearly": (BLUE, [
        (("heart", PINK), 215, 215, 250, -14), (("star", YELLOW), 820, 205, 270, 12),
        (("circle", MINT), 850, 520, 210, 0), (("hexagon", LIME), 190, 510, 210, -10),
        ("cat", 512, 450, 430, -4), ("bowl", 700, 800, 430, 6)]),
}

(HERE / "out").mkdir(exist_ok=True)
for name, (bg, items) in SHOTS.items():
    im = np.full((1024, 1024, 3), np.array(bg, np.float32) / 255, np.float32)
    for n, x, y, w, r in items:
        put(im, sticker(load(n, w) if isinstance(n, str) else shape_rgba(*n, w), 14), x, y, 1, r)
    out = (im.clip(0, 1) * 255 + 0.5).astype(np.uint8)
    cv2.imwrite(str(HERE / f"out/sub-{name}.png"), cv2.cvtColor(out, cv2.COLOR_RGB2BGR))
