#!/usr/bin/env python3
"""App Store 헤더(21:9)와 검색 결과(3:2)에 넣을 9초 반복 동영상을 언어별로 그린다.

    U="uv run --with numpy --with opencv-python-headless --with pillow --with resvg-py"
    $U store/creative/render.py                     # out/<언어>-header.mp4, out/<언어>-search.mp4
    LANGS=ko,ja PREVIEW=1 $U store/creative/render.py    # 고른 언어만, 1/4 크기, 15fps

사진 찰칵 → 고양이가 스티커가 됨 → Catch! 로고와 부제, 다른 스티커가 모임 → 떨어지고 처음으로.
부제는 store/metadata/app-info 의 문구다. 아래 BREAKS 는 줄을 나눌 자리만 정한다.
ar-SA, pt-BR, ru, vi 는 스토어 설명이 영어라 스크린샷과 같이 en-US 영상을 쓴다.
규격: https://developer.apple.com/help/app-store-connect/reference/app-information/creative-assets-specifications
"""
import glob
import io
import json
import math
import os
import subprocess
from multiprocessing import Pool
from pathlib import Path
import cv2
import numpy as np
import resvg_py
from PIL import Image, ImageDraw, ImageFont

HERE = Path(__file__).parent
SRC = HERE.parent / "shots/stickers"
PREVIEW = bool(os.environ.get("PREVIEW"))
K, FPS, T = (0.25, 15, 9.0) if PREVIEW else (1.0, 60, 9.0)
LIME = (0xE3, 0xFB, 0x85)
PURPLE, YELLOW, PINK, BLUE, MINT, ORANGE = (  # 앱의 폴더 색(FolderPalette)
    (0xC4, 0xB0, 0xFF), (0xF6, 0xE5, 0x8D), (0xFF, 0xB6, 0xE1), (0x9A, 0xD0, 0xFF), (0xB5, 0xEA, 0xD7), (0xFF, 0xD8, 0xA8))

PRETENDARD = (str(Path.home() / "Library/Fonts/Pretendard-Bold.otf"), 0)
PING = next(iter(glob.glob("/System/Library/AssetsV2/com_apple_MobileAsset_Font*/*/AssetData/PingFang.ttc")), "")
FONTS = {"ja": ("/System/Library/Fonts/ヒラギノ角ゴシック W6.ttc", 0), "zh-Hans": (PING, 11), "zh-Hant": (PING, 10)}
# 두 번째 줄이 시작되는 글자
BREAKS = {"ko": "스티커", "en-US": "in a", "en-GB": "& Memory", "es-ES": "y colecciona", "es-MX": "y calendario",
          "fr-FR": "collectionner", "ja": "ステッカー", "zh-Hans": "收集", "zh-Hant": "收集"}

# (이름, x, y, 너비, 기울기°) 화면 중앙 기준. 뒤에 있는 것부터.
# cat = (사진일 때 높이, 스티커가 된 뒤 y, 그때 크기 배율), text = (로고 너비, 부제 글자 크기, 부제 최대 너비)
FORMATS = {
    "header": dict(size=(3840, 1646), cat=(590, -455, 0.70), text=(900, 100, 1300), items=[
        (("hexagon", BLUE), -1560, -420, 340, -10), (("square", ORANGE), 1580, 420, 320, 12),
        (("star", PINK), -1560, 390, 340, 14), (("circle", MINT), 1570, -450, 310, 0),
        (("heart", PINK), -800, -540, 310, -14), (("triangle", YELLOW), 820, -540, 320, 12),
        (("circle", PURPLE), -660, 560, 330, 0), ("airpods", 640, 560, 430, 9),
        ("bowl", -1010, -10, 500, -7), ("cybertruck", 1040, -10, 580, 5)]),
    "search": dict(size=(3840, 2560), cat=(980, -665, 0.68), text=(1200, 132, 1700), items=[
        (("hexagon", BLUE), -1480, -770, 520, -10), (("square", ORANGE), 1490, 810, 500, 12),
        (("star", PINK), -1470, 830, 540, 14), (("circle", MINT), 1490, -790, 480, 0),
        (("heart", PINK), -760, -890, 470, -14), (("triangle", YELLOW), 780, -890, 480, 12),
        (("circle", PURPLE), -530, 880, 480, 0), ("airpods", 520, 870, 600, 9),
        ("bowl", -1290, 30, 720, -7), ("cybertruck", 1310, 10, 760, 5)]),
}


def clamp(x): return min(1.0, max(0.0, x))
def ease(x): x = clamp(x); return x * x * (3 - 2 * x)
def spring(x): return 0.0 if x <= 0 else 1 - math.exp(-6.5 * x) * math.cos(11 * x)


def shape_rgba(kind, color, w):
    s, c = 4, w * 2
    m = np.zeros((w * s, w * s), np.uint8)
    n, r = w * s, w * s / 2
    if kind == "circle":
        cv2.circle(m, (n // 2, n // 2), int(r), 255, -1)
    elif kind == "square":
        q = int(n * 0.18)
        cv2.rectangle(m, (q, 0), (n - q, n), 255, -1); cv2.rectangle(m, (0, q), (n, n - q), 255, -1)
        for x in (q, n - q):
            for y in (q, n - q): cv2.circle(m, (x, y), q, 255, -1)
    else:
        if kind == "heart":
            t = np.linspace(0, 2 * np.pi, 400)
            p = np.stack([16 * np.sin(t) ** 3, -(13 * np.cos(t) - 5 * np.cos(2 * t) - 2 * np.cos(3 * t) - np.cos(4 * t))], 1) / 17 * r + r
            p[:, 1] -= r * 0.12
        elif kind == "triangle":
            p = np.array([[r, 0], [n, n], [0, n]], float)
        else:
            k, inner = (6, 1) if kind == "hexagon" else (5, 0.46)
            a = [(-math.pi / 2 + i * math.pi / k, r * (1 if i % 2 == 0 or inner == 1 else inner)) for i in range(0, 2 * k, 2 if inner == 1 else 1)]
            p = np.array([[r + math.cos(t) * q, r + math.sin(t) * q] for t, q in a])
        cv2.fillPoly(m, [p.astype(np.int32)], 255)
    a = cv2.resize(m, (w, w), interpolation=cv2.INTER_AREA)
    return np.dstack([np.full((w, w, 3), color, np.uint8), a])


def load(name, w):
    im = cv2.cvtColor(cv2.imread(str(SRC / f"{name}.png"), cv2.IMREAD_UNCHANGED), cv2.COLOR_BGRA2RGBA)
    # 가장자리에 남은 책상 색을 깎고(erode), 튀어나온 조각을 없앤다(open)
    disk = lambda n: cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (n, n))
    cut, smooth = {"airpods": (33, 301), "cat": (3, 61)}.get(name, (3, 1))
    a = cv2.copyMakeBorder(im[..., 3], 200, 200, 200, 200, cv2.BORDER_CONSTANT, value=0)
    a = cv2.morphologyEx(cv2.erode(a, disk(cut)), cv2.MORPH_OPEN, disk(smooth))[200:-200, 200:-200]
    im[..., 3] = cv2.GaussianBlur(a, (0, 0), 0.8)
    h = round(im.shape[0] * w / im.shape[1])
    f = im.astype(np.float32); f[..., :3] *= f[..., 3:] / 255
    f = cv2.resize(f, (w, h), interpolation=cv2.INTER_AREA if w < im.shape[1] else cv2.INTER_CUBIC).clip(0, 255)
    f[..., :3] = f[..., :3] * 255 / np.maximum(f[..., 3:], 1)
    return f.clip(0, 255).astype(np.uint8)


def sticker(im, border, shadow=True):
    """흰 테두리와 옅은 그림자를 두른 프리멀티플라이드 RGBA(0~1)."""
    p = int(border * 2.6) + 4
    im = cv2.copyMakeBorder(im, p, p, p, p, cv2.BORDER_CONSTANT, value=(0, 0, 0, 0)).astype(np.float32) / 255
    a = im[..., 3]
    # 테두리는 물체에서의 거리로 만든다. 가장자리가 부드럽게 이어진다.
    d = cv2.distanceTransform((a < 0.5).astype(np.uint8), cv2.DIST_L2, cv2.DIST_MASK_PRECISE)
    b = np.maximum(a, np.clip(border - cv2.GaussianBlur(d, (0, 0), max(0.6, border * 0.12)) + 0.5, 0, 1)) if border > 0.5 else a
    out = np.zeros_like(im)
    if shadow:
        sh = cv2.GaussianBlur(np.roll(b, int(border * 0.55), 0), (0, 0), max(1, border * 0.6)) * 0.22
        out[..., 3] = sh
    out[..., :3] = (im[..., :3] * a[..., None] + (1 - a[..., None])) * b[..., None]
    out[..., 3] = b + out[..., 3] * (1 - b)
    return out


def put(canvas, sp, x, y, scale=1.0, rot=0.0, alpha=1.0):
    """sp 를 (x, y) 중심에 놓는다. 소수 좌표를 살려 느린 움직임도 떨리지 않는다."""
    if scale <= 0.01 or alpha <= 0: return
    h, w = sp.shape[:2]; H, W = canvas.shape[:2]
    c, s = math.cos(math.radians(rot)) * scale, math.sin(math.radians(rot)) * scale
    bw, bh = (abs(c) * w + abs(s) * h) / 2 + 2, (abs(s) * w + abs(c) * h) / 2 + 2
    x0, x1, y0, y1 = max(0, int(x - bw)), min(W, int(x + bw) + 1), max(0, int(y - bh)), min(H, int(y + bh) + 1)
    if x1 <= x0 or y1 <= y0: return
    M = np.array([[c, -s, x - x0 - c * w / 2 + s * h / 2], [s, c, y - y0 - s * w / 2 - c * h / 2]], np.float32)
    r = cv2.warpAffine(sp, M, (x1 - x0, y1 - y0), flags=cv2.INTER_LINEAR)
    if alpha < 1: r *= alpha
    v = canvas[y0:y1, x0:x1]; v *= 1 - r[..., 3:]; v += r[..., :3]


def black(mask):
    """마스크(0~255)를 검은 글자 스프라이트로 바꾼다. 튀어나올 때 가장자리가 잘리지 않게 여백을 둔다."""
    out = np.zeros((*mask.shape, 4), np.float32)
    out[..., 3] = mask.astype(np.float32) / 255
    return cv2.copyMakeBorder(out, 4, 4, 4, 4, cv2.BORDER_CONSTANT, value=(0, 0, 0, 0))


def title(spec, lang):
    """로고 글자와 부제 줄을 [(스프라이트, 중심 x, 중심 y, 나타나는 순서)] 로 만든다."""
    lw, px, maxw = (v * K for v in spec)
    svg = (HERE.parents[1] / "Catch/Assets.xcassets/CatchLogo.imageset/logo.svg").read_text()
    logo = Image.open(io.BytesIO(bytes(resvg_py.svg_to_bytes(svg_string=svg, width=round(lw)))))
    m = np.array(logo.convert("RGBA"))[..., 3]
    sub = json.loads((HERE.parent / f"metadata/app-info/{lang}.json").read_text())["subtitle"]
    k = sub.index(BREAKS[lang]); lines = [sub[:k].strip(), sub[k:].strip()]
    path, face = FONTS.get(lang, PRETENDARD)
    while True:
        f = ImageFont.truetype(path, px, index=face)
        if max(f.getlength(s) for s in lines) <= maxw: break
        px -= 1
    gap, lh = px * 0.62, px * 1.3
    top = -(m.shape[0] + gap + lh * 2) / 2
    on = np.flatnonzero(m.max(0) > 0); parts = np.split(on, np.flatnonzero(np.diff(on) > 1) + 1)
    mid = (on[0] + on[-1] + 1) / 2                # 로고의 실제 잉크를 화면 정가운데에 맞춘다
    out = [(black(m[:, c[0]:c[-1] + 1]), (c[0] + c[-1] + 1) / 2 - mid, top + m.shape[0] / 2, i * 0.07) for i, c in enumerate(parts)]
    for i, s in enumerate(lines):
        w, h = math.ceil(f.getlength(s)) + 8, round(px * 1.5)
        im = Image.new("L", (w, h)); ImageDraw.Draw(im).text((4, h / 2), s, font=f, fill=255, anchor="lm")
        out.append((black(np.array(im)), 0, top + m.shape[0] + gap + lh * (i + 0.5), 0.6 + i * 0.12))
    return out


def rounded(w, h, r):
    s = 4; m = np.zeros((h * s, w * s), np.uint8); r *= s
    cv2.rectangle(m, (r, 0), (w * s - r, h * s), 255, -1); cv2.rectangle(m, (0, r), (w * s, h * s - r), 255, -1)
    for x in (r, w * s - r):
        for y in (r, h * s - r): cv2.circle(m, (x, y), r, 255, -1)
    return cv2.resize(m, (w, h), interpolation=cv2.INTER_AREA).astype(np.float32) / 255


def scene(name, lang):
    f = FORMATS[name]; W, H = (round(v * K) for v in f["size"]); C = f["cat"][0] * K
    u = C / 640                                   # 고양이 크기에 맞춘 단위
    bg = np.full((H, W, 3), np.array(LIME, np.float32) / 255, np.float32)      # 그러데이션은 압축 뒤 띠가 보여 단색으로 둔다
    cat_raw = load("cat", round(C * 700 / 843))
    B = 17 * u
    cats = [sticker(cat_raw, B * i / 12, shadow=i > 0) for i in range(13)]      # 테두리가 자라는 단계
    cw = round(C * 1.02); wall = np.zeros((cw, cw, 4), np.float32); m = rounded(cw, cw, round(cw * 0.12))
    wall[..., :3] = np.array((0x8D, 0xB9, 0xD6), np.float32) / 255
    wall[int(cw * 0.62):, :, :3] = np.array((0xE9, 0xD9, 0xC0), np.float32) / 255
    cv2.ellipse(wall, (cw // 2, int(cw * 0.86)), (int(cw * 0.42), int(cw * 0.085)), 0, 0, 360, (0.80, 0.71, 0.58, 0), -1, cv2.LINE_AA)
    wall[..., 3] = 1; wall *= m[..., None]
    flash = np.repeat(m[..., None], 4, 2)
    vw = round(cw * 1.2); vf = np.zeros((vw, vw, 4), np.float32); L, th = int(vw * 0.17), max(2, round(15 * u)); e = th
    for sx in (0, 1):
        for sy in (0, 1):
            x, y = (e, vw - e)[sx], (e, vw - e)[sy]
            for q in ((x + (L, -L)[sx], y), (x, y + (L, -L)[sy])):
                cv2.line(vf, (x, y), q, (0.07, 0.07, 0.07, 1), th, cv2.LINE_AA)
    items = []
    for i, (n, x, y, w, r) in enumerate(f["items"]):
        w = round(w * K); im = load(n, w) if isinstance(n, str) else shape_rgba(*n, w)
        items.append((sticker(im, B * 0.95), x * K, y * K, r))
    return dict(W=W, H=H, u=u, C=C, bg=bg, cats=cats, wall=wall, flash=flash, vf=vf, items=items,
                cat_y=f["cat"][1] * K, cat_s=f["cat"][2], title=title(f["text"], lang))


def frame(S, t):
    im = S["bg"].copy(); cx, cy, u, H = S["W"] / 2, S["H"] / 2, S["u"], S["H"]
    card_in = spring((t - 8.05) / 0.95 * 1.0) if t > 8.05 else 1.0          # 끝에서 카드가 다시 들어와 첫 장면과 이어진다
    if t > 8.9: card_in += (1 - card_in) * ease((t - 8.9) / 0.1)
    gone = ease((t - 1.12) / 0.35) if t < 8.05 else 0.0
    # 모였던 스티커: 가운데에서 튀어나와 자리 잡고, 살짝 흔들리다, 아래로 떨어진다
    n = len(S["items"])
    for i, (sp, x, y, r) in enumerate(S["items"]):
        order = (n - 1 - i) * 0.11
        p = spring((t - 2.2 - order) * 0.95)
        if t < 2.2 + order: continue
        sway = ease((t - 3.7) / 0.6) * math.sin((t - 3.7) * 2.2 + i * 1.7)
        f = max(0.0, t - 7.15 - (i % 5) * 0.07)
        go = clamp(p * 1.0) if p < 1 else p
        dy = -140 * u * f + 0.5 * 6200 * u * f * f if f else 0
        put(im, sp, cx + x * (0.6 + 0.4 * go), cy + y * (0.6 + 0.4 * go) + sway * 7 * u + dy, max(0, p), r + sway * 2.2 + f * (70 if i % 2 else -70))
    for sp, x, y, order in S["title"]:
        p = spring((t - 1.95 - order) * 1.1)
        f = max(0.0, t - 7.05 - (0.14 + order * 0.3 if order < 0.6 else (0.72 - order) * 0.5))   # 아래 줄부터 떨어져 글자가 겹치지 않는다
        put(im, sp, cx + x, cy + y + (1 - p) * 60 * u - 200 * u * f + 0.5 * 6200 * u * f * f, 0.5 + 0.5 * p, 0, clamp((t - 1.95 - order) / 0.12))
    if t < 1.5 or t > 8.05:
        s = card_in * (1 - 0.12 * gone)
        put(im, S["wall"], cx, cy, s, 0, 1 - gone)
    # 고양이: 사진 속(0.84배, 테두리 없음) → 스티커(테두리, 살짝 들썩)
    if t < 8.05:
        k = clamp((t - 1.12) / 0.38); b = S["cats"][round(12 * ease(k))]
        pop = spring((t - 1.12) * 1.15)
        go = ease((t - 1.55) / 0.5); s = (0.84 + 0.16 * pop) * (1 + (S["cat_s"] - 1) * go)
        w = ease((t - 2.6) / 0.6)
        f = max(0.0, t - 7.3); dy = -260 * u * f + 0.5 * 6200 * u * f * f if f else 0
        put(im, b, cx, cy + S["cat_y"] * go + (1 - clamp(pop)) * 0.02 * S["C"] + dy + w * math.sin((t - 2.6) * 1.9) * 5 * u, s, -4 * clamp(pop) + w * math.sin((t - 2.6) * 1.9) * 1.8 + f * 25)
    else:
        put(im, S["cats"][0], cx, cy + 0.02 * S["C"], 0.84 * card_in)
    # 뷰파인더와 플래시
    if t < 1.3:
        a = ease(t / 0.3) * (1 - ease((t - 1.05) / 0.2))
        put(im, S["vf"], cx, cy, 1.14 - 0.14 * ease((t - 0.25) / 0.5) - 0.03 * math.exp(-((t - 0.95) / 0.06) ** 2), 0, a)
    if 0.92 < t < 1.4:
        put(im, S["flash"], cx, cy, 1, 0, 0.95 * (ease((t - 0.92) / 0.06) if t < 0.98 else 1 - ease((t - 0.98) / 0.38)))
    return (im.clip(0, 1) * 255 + 0.5).astype(np.uint8)


def chunk(a):
    name, lang, i, k, total = a; S = scene(name, lang); p = HERE / f"out/{lang}-{name}-{i:02d}.mkv"
    e = subprocess.Popen(["ffmpeg", "-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{S['W']}x{S['H']}", "-r", str(FPS), "-i", "-",
                          "-c:v", "libx264", "-qp", "0", "-preset", "ultrafast", "-threads", "2", str(p)], stdin=subprocess.PIPE)
    for j in range(total * i // k, total * (i + 1) // k): e.stdin.write(frame(S, j / FPS).tobytes())
    e.stdin.close(); assert e.wait() == 0
    return p


if __name__ == "__main__":
    (HERE / "out").mkdir(exist_ok=True); cv2.setNumThreads(1); total = int(FPS * T); k = 8
    langs = os.environ.get("LANGS", ",".join(BREAKS)).split(",")
    with Pool(k) as pool:
        for lang in langs:
            for name in FORMATS:
                parts = pool.map(chunk, [(name, lang, i, k, total) for i in range(k)], 1)
                lst = HERE / f"out/{lang}-{name}.txt"; lst.write_text("".join(f"file '{p.name}'\n" for p in parts))
                subprocess.run(["ffmpeg", "-y", "-v", "error", "-f", "concat", "-i", str(lst), "-vf", "scale=out_color_matrix=bt709:out_range=tv,format=yuv420p",
                                "-c:v", "libx264", "-crf", "16", "-preset", "medium", "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709",
                                "-r", str(FPS), "-movflags", "+faststart", "-an", str(HERE / f"out/{lang}-{name}{'-preview' if PREVIEW else ''}.mp4")], check=True)
                for p in [*parts, lst]: p.unlink()
