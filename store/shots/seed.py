#!/usr/bin/env python3
"""스토어 샷용 채집 데이터를 시뮬레이터에 깐다.

stickers/ 의 알파 컷아웃을 앱이 쓰는 형식(원본 + _body 축소본)으로 써 넣고,
mine.json 을 한 달에 고르게 흩어 놓는다. 한 날(6일)만 3장이라 캘린더에 +2 배지가 뜬다.
    python3 store/shots/seed.py <시뮬레이터 UDID>
"""
import json, subprocess, sys, uuid, datetime
from pathlib import Path
from PIL import Image

HERE = Path(__file__).parent
BUNDLE = "com.tntlabs.catch"
UID = "76443555-0c0d-4ef7-a72a-ed7d7b7e3b59"   # 로컬 사용자 폴더 이름 — 아무 값이어도 되지만 고정해 둔다
REF = datetime.datetime(2001, 1, 1, tzinfo=datetime.timezone.utc)

# (파일, 채집 날짜). 9일에 세 장 → 달력에 +2. 같은 날 첫 줄이 그날의 대표로 뜬다.
PLAN = [("keyboard.png", 2), ("cybertruck.png", 5),
        ("cat.png", 9), ("bowl.png", 9), ("key.png", 9),
        ("badge.png", 12), ("actioncam.png", 16),
        ("delorean.png", 20), ("airpods.png", 24)]

# 항아리·격자에 함께 뜨는 폴더. 기존 리스팅과 같은 모양·색으로 둔다.
# shape: 0 원 1 사각 2 삼각 3 별 4 육각 5 하트 / color: FolderPalette.hexes 인덱스
FOLDERS = [("\U0001F422", 0, 1), ("\U0001F42D", 2, 2), ("\u270C\uFE0F", 5, 6)]

def resized(im, m):
    s = m / max(im.size)
    return im if s >= 1 else im.resize((max(1, round(im.width * s)), max(1, round(im.height * s))), Image.LANCZOS)

udid = sys.argv[1]
container = Path(subprocess.run(["xcrun", "simctl", "get_app_container", udid, BUNDLE, "data"],
                                capture_output=True, text=True, check=True).stdout.strip())
images = container / "Library/Application Support/catchimages"
images.mkdir(parents=True, exist_ok=True)
for old in images.glob("*.png"):
    old.unlink()

entries, names = [], []
for name, day in PLAN:
    cid = str(uuid.uuid5(uuid.NAMESPACE_URL, "catch-shots/" + name)).lower()   # 파일마다 늘 같은 id
    im = Image.open(HERE / "stickers" / name).convert("RGBA")
    resized(im, 1024).save(images / f"catches_{UID}_{cid}.png")
    resized(im, 256).save(images / f"catches_{UID}_{cid}_body.png")
    at = datetime.datetime(2026, 12, day, 3, tzinfo=datetime.timezone.utc)
    entries.append({"synced": False, "cloud": {
        "id": cid.upper(), "owner_id": UID.upper(), "image_path": f"catches/{UID}/{cid}.png",
        "body_path": f"catches/{UID}/{cid}_body.png", "is_public": True,
        "caught_at": (at - REF).total_seconds()}})
    names.append(f"{name}→12/{day}")

(container / "Documents" / "mine.json").write_text(json.dumps(entries))

folders = [{"id": str(uuid.uuid5(uuid.NAMESPACE_URL, "catch-shots/folder/" + name)).upper(),
            "name": name, "is_public": False, "sort": i, "shape": shape, "color": color,
            "label_color": 0}
           for i, (name, shape, color) in enumerate(FOLDERS)]
(container / "Documents" / "folders.json").write_text(json.dumps(folders))
print(f"스티커 {len(entries)}장: " + ", ".join(names))
print("폴더 %d개: %s" % (len(folders), " ".join(f[0] for f in FOLDERS)))
print("hero(상세 샷) cat.png id:", next(e["cloud"]["id"] for e, (n, _) in zip(entries, PLAN) if n == "cat.png"))
