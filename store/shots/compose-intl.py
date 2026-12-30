#!/usr/bin/env python3
"""captions-intl.yaml + 캡처 → out-intl/<iphone|duo>/<로케일>/NN-<슬라이드>.png

    uv run --with pillow --with pyyaml store/shots/compose-intl.py

한국어 세트는 compose-all.py 가 만든다. 6.5" 의 hero·camera 는 실기기 원본이 저장소에 없고
앱 화면에 글자가 없어서, 스토어에 올라가 있는 한국어 이미지(base-iphone/)의 문구 자리만 다시 쓴다.
나머지는 raw/intl/<65|duo>/ 의 캡처를 쓴다: jar, grid, hero(duo), cal-<언어>, spread-<언어>(duo).
"""
import glob
from pathlib import Path
import yaml
from PIL import Image, ImageDraw, ImageFont

HERE = Path(__file__).parent
cfg = yaml.safe_load((HERE / "captions-intl.yaml").read_text())
LIME, BLACK, WHITE = (227, 251, 133), (0, 0, 0), (255, 255, 255)
PING = next(iter(glob.glob("/System/Library/AssetsV2/com_apple_MobileAsset_Font*/*/AssetData/PingFang.ttc")), "")
USER = str(Path.home() / "Library/Fonts/Pretendard-%s.otf")
FONTS = {  # (굵게, 보통) = (경로, ttc 번호)
    "latin": ((USER % "Bold", 0), (USER % "Regular", 0)),
    "ja": (("/System/Library/Fonts/ヒラギノ角ゴシック W6.ttc", 0), ("/System/Library/Fonts/ヒラギノ角ゴシック W3.ttc", 0)),
    "sc": ((PING, 11), (PING, 3)),
    "tc": ((PING, 10), (PING, 2)),
}


def text(im, y, line, spec, px, color):
    """가운데 정렬 한 줄. 좌우 여백 7%를 넘으면 글자를 줄인다."""
    d = ImageDraw.Draw(im)
    while True:
        f = ImageFont.truetype(spec[0], px, index=spec[1])
        if d.textlength(line, font=f) <= im.width * 0.86:
            break
        px -= 1
    d.text((im.width / 2, y), line, font=f, fill=color, anchor="ma")


def captioned(size, cap, font, head, sub, top):
    im = Image.new("RGB", size, BLACK)
    text(im, top, cap[0], font[0], head, WHITE)
    y = top + int(head * 1.55)
    for line in cap[1].split("\n"):
        text(im, y, line, font[1], sub, WHITE)
        y += int(sub * 1.3)
    return im, y


def place(im, shot, width, y, right=0.0):
    """right: 오른쪽 모서리 반지름(폭 비율). Duo 캡처는 둥근 테두리 바깥에도 화면이 찍혀 잘라 낸다."""
    s = Image.open(shot).convert("RGB")
    w = int(im.width * width)
    s = s.resize((w, round(s.height * w / s.width)), Image.LANCZOS)
    mask = Image.new("L", s.size, 255)
    if right:
        mask = Image.new("L", s.size, 0)
        ImageDraw.Draw(mask).rounded_rectangle((0, 0, w - 1, s.height - 1), int(w * right), fill=255,
                                               corners=(False, True, True, False))
    im.paste(s, ((im.width - w) // 2, y), mask)


for loc, o in cfg["locales"].items():
    font, copy = FONTS[o["font"]], cfg["copy"][o["copy"]]
    raw = lambda kind, slide: HERE / "raw/intl" / kind / {
        "calendar": f"cal-{o['capture']}.png", "spread": f"spread-{o['capture']}.png"}.get(slide, f"{slide}.png")

    out = HERE / "out-intl/iphone" / loc
    out.mkdir(parents=True, exist_ok=True)
    for i, (slide, cap) in enumerate(copy["iphone"].items(), 1):
        if slide == "hero":
            im = Image.open(HERE / "base-iphone/hero.png").convert("RGB")
            im.paste(LIME, (0, 440, im.width, 600))
            text(im, 460, cap[0], font[0], 74, BLACK)
        else:
            im, _ = captioned((1242, 2688), cap, font, 74, 67, 145)
            if slide == "camera":
                base = Image.open(HERE / "base-iphone/camera.png").convert("RGB")
                im.paste(base.crop((0, 440, 1242, 2688)), (0, 440))
            else:
                place(im, raw("65", slide), 0.870, 453)
        im.save(out / f"{i:02d}-{slide}.png")

    out = HERE / "out-intl/duo" / loc
    out.mkdir(parents=True, exist_ok=True)
    for i, (slide, cap) in enumerate(copy["duo"].items(), 1):
        im, y = captioned((1398, 2034), cap, font, 69, 60, 101)
        place(im, raw("duo", slide), 0.855, y + 80, right=0.112)
        im.save(out / f"{i:02d}-{slide}.png")
