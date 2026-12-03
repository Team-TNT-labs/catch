#!/usr/bin/env python3
"""captions.yaml + raw/<슬라이드>.png → out/<로케일>/NN-<슬라이드>.png (1398x2034, IPHONE_DUO).

로케일마다 appstore-shots 스킬이 읽는 shots.yaml 을 만들어 compose.py 를 돌린다.
    python3 store/shots/compose-all.py                  # 듀오 바깥 화면 (raw/ → out/)
    PROFILE=iphone python3 store/shots/compose-all.py   # 일반 아이폰 6.5" (raw-iphone/ → out-iphone/)
"""
import os, subprocess, sys, yaml
from pathlib import Path

HERE = Path(__file__).parent
COMPOSE = Path.home() / ".claude/skills/appstore-shots/scripts/compose.py"
cfg = yaml.safe_load((HERE / "captions.yaml").read_text())
locales = sys.argv[1:] or list(cfg["captions"])

# 6.5" 세트와 같은 검은 바탕. 바깥 화면은 466pt 폭이라 글자를 조금 줄인다.
# 화면은 D 모양(힌지 쪽 모서리는 작고 바깥쪽은 크게 둥글다). 검은 바탕이라 그림자는 쓰지 않는다.
DUO = {"background": "#000000", "text_color": "#FFFFFF",
       "headline_size": 0.050, "subhead_size": 0.043, "caption_top": 0.05, "image_top_gap": 0.045,
       "corner_radius": 0.025, "corner_radius_right": 0.12, "shadow_opacity": 0}

# 일반 아이폰 6.5"(1242x2688). 이미 올라가 있는 4장(Figma)의 글자 크기·기기 위치를 재어 맞춘 값.
IPHONE = {"background": "#000000", "text_color": "#FFFFFF",
          "headline_size": 0.060, "subhead_size": 0.054, "caption_top": 0.057,
          "image_width": 0.870, "image_top_gap": 0.040,
          "corner_radius": 0.082, "shadow_opacity": 0}

PROFILE = os.environ.get("PROFILE", "duo")
if PROFILE == "iphone":
    RAW, OUT, TARGET, SLIDES, STYLE = "raw-iphone", "out-iphone", "iphone65", cfg["iphone_slides"], IPHONE
else:
    RAW, OUT, TARGET, SLIDES, STYLE = "raw", "out", "duoOuter", cfg["slides"], DUO

for loc in locales:
    caps = cfg["captions"][loc]
    shots = []
    # 아이폰 세트의 01~04 는 이미 올라가 있는 Figma 슬라이드라 그대로 두고 뒤에 붙인다.
    first = 5 if PROFILE == "iphone" else 1
    for i, slide in enumerate(SLIDES, first):
        img = HERE / RAW / f"{slide}.png"
        if not img.exists():
            raise SystemExit(f"missing capture: {img}")
        shots.append({"image": f"{RAW}/{slide}.png", "name": f"{i:02d}-{slide}", **caps[slide]})
    plan = {"targets": [TARGET], "output_dir": f"{OUT}/{loc}", "style": STYLE, "screenshots": shots}
    plan_path = HERE / f"plan-{loc}.yaml"
    plan_path.write_text(yaml.safe_dump(plan, allow_unicode=True, sort_keys=False))
    subprocess.run([sys.executable, str(COMPOSE), str(plan_path)], check=True)
    plan_path.unlink()
    # compose.py 는 out/<loc>/duoOuter/ 에 쓴다. 한 단계 올려 평평하게 둔다.
    sub = HERE / OUT / loc / TARGET
    for f in sub.glob("*.png"):
        f.rename(sub.parent / f.name)
    sub.rmdir()
    if PROFILE == "iphone":
        # 합성기의 iphone65 는 1284x2778 로 내는데, 이미 올라가 있는 4장이 1242x2688 이다.
        # 한 세트의 크기는 같아야 하므로 맞춘다(가로세로비가 같아 그냥 줄이면 된다).
        from PIL import Image
        for f in (HERE / OUT / loc).glob("*.png"):
            im = Image.open(f)
            if im.size != (1242, 2688):
                im.resize((1242, 2688), Image.LANCZOS).save(f)
    print(f"{loc}: {len(shots)} slides → {OUT}/{loc}/")
