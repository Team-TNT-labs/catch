#!/usr/bin/env python3
"""captions.yaml + raw/<슬라이드>.png → out/<로케일>/NN-<슬라이드>.png (1398x2034, IPHONE_DUO).

로케일마다 appstore-shots 스킬이 읽는 shots.yaml 을 만들어 compose.py 를 돌린다.
    python3 store/shots/compose-all.py        # captions.yaml 의 모든 로케일
    python3 store/shots/compose-all.py ko     # 일부
"""
import subprocess, sys, yaml
from pathlib import Path

HERE = Path(__file__).parent
COMPOSE = Path.home() / ".claude/skills/appstore-shots/scripts/compose.py"
cfg = yaml.safe_load((HERE / "captions.yaml").read_text())
locales = sys.argv[1:] or list(cfg["captions"])

# 6.5" 세트와 같은 검은 바탕. 바깥 화면은 466pt 폭이라 글자를 조금 줄인다.
# 화면은 D 모양(힌지 쪽 모서리는 작고 바깥쪽은 크게 둥글다). 검은 바탕이라 그림자는 쓰지 않는다.
STYLE = {"background": "#000000", "text_color": "#FFFFFF",
         "headline_size": 0.050, "subhead_size": 0.043, "caption_top": 0.05, "image_top_gap": 0.045,
         "corner_radius": 0.025, "corner_radius_right": 0.12, "shadow_opacity": 0}

for loc in locales:
    caps = cfg["captions"][loc]
    shots = []
    for i, slide in enumerate(cfg["slides"], 1):
        img = HERE / "raw" / f"{slide}.png"
        if not img.exists():
            raise SystemExit(f"missing capture: {img}")
        shots.append({"image": f"raw/{slide}.png", "name": f"{i:02d}-{slide}", **caps[slide]})
    plan = {"targets": ["duoOuter"], "output_dir": f"out/{loc}", "style": STYLE, "screenshots": shots}
    plan_path = HERE / f"plan-{loc}.yaml"
    plan_path.write_text(yaml.safe_dump(plan, allow_unicode=True, sort_keys=False))
    subprocess.run([sys.executable, str(COMPOSE), str(plan_path)], check=True)
    plan_path.unlink()
    # compose.py 는 out/<loc>/duoOuter/ 에 쓴다. 한 단계 올려 평평하게 둔다.
    sub = HERE / "out" / loc / "duoOuter"
    for f in sub.glob("*.png"):
        f.rename(sub.parent / f.name)
    sub.rmdir()
    print(f"{loc}: {len(shots)} slides → out/{loc}/")
