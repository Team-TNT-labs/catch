#!/usr/bin/env python3
"""Catch ASO 현황을 수집해 tntworks 앱(catch-aso) 페이지에 올린다.

    python3 aso.py              # 수집 → HTML 생성 → tntworks 에 요약·페이지 업로드
    python3 aso.py --no-collect # 이미 있는 기록으로 생성·업로드만
    python3 aso.py --dry-run    # 업로드하지 않고 요약 JSON 을 summary.json 으로 저장

환경변수
    TNTWORKS_URL    https://api.tntlabs.dev
    TNTWORKS_TOKEN  앱 토큰 (twk_…). 없으면 업로드를 건너뛴다
    ASO_SLUG        앱 slug, 기본 catch-aso
    ASO_DATA_DIR    기록·결과를 둘 폴더, 기본 이 폴더. 저장소 밖에 둔다 (맥미니: ~/catch-aso)
    CATCH_IOS_DIR    catch-ios 저장소, 기본 이 파일이 든 저장소 (이름·부제·키워드를 기록)
    ASC_KEY_ID · ASC_ISSUER_ID · ASC_PRIVATE_KEY_B64
                    App Store Connect 키 (역할 Sales and Reports). 있으면 노출·조회·다운로드도 모은다

순위는 Apple 공개 검색 API(상위 200개), 평점은 공개 lookup API 로 잰다. 실제 App Store
검색 화면과 다를 수 있으니 절대값보다 변화로 읽는다. API 는 분당 약 20회 제한이라
요청 사이에 3초 넘게 쉰다.
"""
import csv
import datetime as dt
import gzip
import io
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
DATA = Path(os.environ.get("ASO_DATA_DIR") or HERE).expanduser()
HISTORY = DATA / "history"
STORE = DATA / "store"  # App Store 전환 지표, 이벤트 날짜별 파일
UA = {"User-Agent": "aso-snapshot"}
OUT = 201  # 200위 밖을 계산할 때 쓰는 값
NAMES = {"kr": "한국", "us": "미국", "jp": "일본", "gb": "영국", "ca": "캐나다", "au": "호주",
         "de": "독일", "fr": "프랑스", "es": "스페인", "cn": "중국", "tw": "대만", "mx": "멕시코"}
SUMMARY_MAX = 250_000   # 서버 상한 256KiB 보다 조금 작게
PAGE_MAX = 2_000_000    # 서버 상한 2MB 보다 조금 작게
SUMMARY_ITEMS = 12      # 서버 상한: 요약 전체의 attributes 합계, charts 합계 각각


def get_json(url: str) -> dict:
    last = None
    for attempt in range(3):
        try:
            return json.load(urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=30))
        except Exception as e:  # 403·429 는 잠깐 쉬면 풀린다
            last = e
            time.sleep(20 * (attempt + 1))
    raise last


def search_rank(term: str, country: str, app_id: int) -> dict:
    url = "https://itunes.apple.com/search?" + urllib.parse.urlencode(
        {"term": term, "country": country, "entity": "software", "limit": 200})
    try:
        res = get_json(url)["results"]
    except Exception as e:
        return {"rank": None, "results": 0, "top": [], "error": str(e)[:200]}
    ids = [r["trackId"] for r in res]
    return {"rank": ids.index(app_id) + 1 if app_id in ids else None,
            "results": len(ids), "top": [r["trackName"] for r in res[:5]]}


def store_info(app_id: int, country: str) -> dict:
    try:
        res = get_json(f"https://itunes.apple.com/lookup?id={app_id}&country={country}")["results"]
    except Exception as e:
        return {"error": str(e)[:200]}
    if not res:
        return {}
    r = res[0]
    return {"avg": round(r.get("averageUserRating") or 0, 2), "count": r.get("userRatingCount") or 0,
            "name": r.get("trackName") or "", "version": r.get("version") or ""}


def repo_metadata() -> dict | None:
    """저장소에 준비된 문구. 아직 스토어에 나가지 않았을 수 있다. 실제 스토어의 이름·버전은 ratings 에 남는다."""
    ios_dir = os.environ.get("CATCH_IOS_DIR") or HERE.parent.parent
    md = Path(ios_dir) / "store/metadata"
    if not md.is_dir():
        return None
    vdir = max((p for p in (md / "version").iterdir() if p.is_dir()),
               key=lambda p: tuple(int(x) for x in p.name.split(".") if x.isdigit()))
    ios = {}
    for f in sorted((md / "app-info").glob("*.json")):
        info = json.loads(f.read_text())
        ver = json.loads((vdir / f.name).read_text()) if (vdir / f.name).exists() else {}
        ios[f.stem] = {"name": info.get("name") or "", "subtitle": info.get("subtitle") or "",
                       "keywords": ver.get("keywords") or ""}
    return {"ios_version": vdir.name, "ios": ios}


def collect(cfg: dict) -> Path:
    app_id, countries = cfg["app_id"], cfg["countries"]
    total, n, ranks, ratings = sum(map(len, countries.values())), 0, {}, {}
    for country, terms in countries.items():
        ranks[country] = {}
        for term in terms:
            n += 1
            ranks[country][term] = r = search_rank(term, country, app_id)
            print(f"[{n}/{total}] {country} {term}: {r['rank'] or '200위 밖'}", flush=True)
            time.sleep(3.2)
        ratings[country] = store_info(app_id, country)
        time.sleep(3.2)
    snap = {"date": dt.date.today().isoformat(),
            "taken_at": dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds"),
            "ranks": ranks, "ratings": ratings, "metadata": repo_metadata()}
    HISTORY.mkdir(exist_ok=True)
    path = HISTORY / f"{snap['date']}.json"  # 같은 날 다시 돌리면 덮어쓴다
    path.write_text(json.dumps(snap, ensure_ascii=False, indent=1) + "\n")
    return path


# ---------- App Store 전환 지표 (App Store Connect 분석 리포트) ----------
# 이미 있는 ONGOING 요청을 읽기만 한다. Sales and Reports 역할 키는 요청을 만들 수 없다.
ASC_REQUEST = "ff135207-0044-4cfe-8389-ccf8b2a30fba"
ASC_REPORTS = {"discovery": "r14", "downloads": "r3"}  # Discovery and Engagement · App Downloads (Standard)
STORE_KEYS = ("impressions", "impressions_search", "page_views", "downloads", "redownloads")


def asc(*args) -> str:
    exe = shutil.which("asc") or "/opt/homebrew/bin/asc"  # launchd 의 PATH 에는 homebrew 가 없다
    r = subprocess.run([exe, *args], capture_output=True, text=True, timeout=300)
    if r.returncode:
        raise RuntimeError(f"asc {' '.join(args[:2])}: {(r.stderr or r.stdout).strip()[-300:]}")
    return r.stdout


def daily_instances(kind: str) -> dict[str, str]:
    out = asc("api", "GET", f"/v1/analyticsReports/{ASC_REPORTS[kind]}-{ASC_REQUEST}/instances",
              "--query", "filter[granularity]=DAILY", "--query", "limit=200", "--paginate")
    return {x["attributes"]["processingDate"]: x["id"] for x in json.loads(out[out.index("{"):])["data"]}


def report_rows(instance_id: str) -> list[dict]:
    with tempfile.TemporaryDirectory() as d:
        f = Path(d) / "r.csv.gz"
        asc("analytics", "download", "--request-id", ASC_REQUEST, "--instance-id", instance_id, "--output", str(f))
        text = gzip.decompress(f.read_bytes()).decode("utf-8-sig")
    return list(csv.DictReader(io.StringIO(text), delimiter="\t"))


def tally(rows: list[dict], kind: str) -> dict:
    """{이벤트 날짜: {나라: {지표: 합계}}}"""
    out = {}
    for x in rows:
        if kind == "discovery":
            keys = {"Impression": ["impressions"], "Page view": ["page_views"]}.get(x["Event"], [])
            if keys and x["Event"] == "Impression" and x["Source Type"] == "App Store search":
                keys = keys + ["impressions_search"]
        else:
            keys = {"First-time download": ["downloads"], "Redownload": ["redownloads"]}.get(x["Download Type"], [])
        for k in keys:
            t = out.setdefault(x["Date"], {}).setdefault(x["Territory"], {})
            t[k] = t.get(k, 0) + int(x["Counts"] or 0)
    return out


def collect_store():
    """일간 리포트는 최근 사흘 치를 담고 다음 날 고쳐서 다시 나온다. 처리일이 늦은 쪽으로 덮어쓴다."""
    if not os.environ.get("ASC_KEY_ID"):
        print("App Store 전환 지표: ASC 키가 없어 건너뜀")
        return
    STORE.mkdir(exist_ok=True)
    err = STORE / "error.txt"
    try:
        for kind in ASC_REPORTS:
            seen_path = STORE / f"processed-{kind}.json"
            seen = set(json.loads(seen_path.read_text())) if seen_path.exists() else set()
            inst = daily_instances(kind)
            for p in sorted(set(inst) - seen)[-30:]:
                for date, terr in tally(report_rows(inst[p]), kind).items():
                    f = STORE / f"{date}.json"
                    day = json.loads(f.read_text()) if f.exists() else {"date": date}
                    if day.get(f"{kind}_processed", "") <= p:
                        day[kind], day[f"{kind}_processed"] = terr, p
                        f.write_text(json.dumps(day, ensure_ascii=False, indent=1) + "\n")
                seen.add(p)
                seen_path.write_text(json.dumps(sorted(seen)[-90:]))
                print(f"App Store 전환 지표: {kind} {p}")
        err.unlink(missing_ok=True)
    except Exception as e:  # 순위 수집은 계속한다. 요약 상태에 경고로 보인다
        err.write_text(str(e)[:500])
        print("App Store 전환 지표 실패:", e)


def store_days() -> list[dict]:
    # 두 리포트가 모두 들어온 날만 쓴다 (한쪽만 있으면 전환율이 틀린다)
    days = [json.loads(p.read_text()) for p in sorted(STORE.glob("2*.json"))]
    return [d for d in days if "discovery" in d and "downloads" in d]


def store_sum(days: list[dict], terr: str | None = None) -> dict:
    s = dict.fromkeys(STORE_KEYS, 0)
    for d in days:
        for kind in ASC_REPORTS:
            for t, v in (d.get(kind) or {}).items():
                if terr in (None, t):
                    for k, n in v.items():
                        s[k] += n
    return s


def conversion(s: dict) -> float | None:
    return round(100 * s["downloads"] / s["impressions"], 2) if s["impressions"] else None


# ---------- 요약 ----------

def rank(s, c, t):
    return ((s or {}).get("ranks", {}).get(c, {}).get(t) or {}).get("rank")


def measured(s, c, t):
    """그 기록이 이 키워드를 쟀는지. 키워드를 새로 넣은 날 '밖 → N위' 로 잘못 보이지 않게."""
    return t in ((s or {}).get("ranks", {}).get(c) or {})


def rank_delta(prev, last, c, t):
    """양수 = 순위가 올라감. 이전 기록이 없거나 그때 재지 않은 키워드면 None."""
    if not measured(prev, c, t):
        return None
    return (rank(prev, c, t) or OUT) - (rank(last, c, t) or OUT)


def rating(s, c):
    r = ((s or {}).get("ratings") or {}).get(c) or {}
    return r if "count" in r else None


def counts(s, cfg):
    terms = [(c, t) for c, ts in cfg["countries"].items() for t in ts]
    in200 = sum(1 for c, t in terms if rank(s, c, t) is not None)
    in50 = sum(1 for c, t in terms if (rank(s, c, t) or OUT) <= 50)
    return len(terms), in200, in50


def metric(label, value, now, before, hint=None, higher_is_better=True):
    m = {"label": label, "value": value}
    if before is not None:
        d = now - before
        m["delta"] = "0" if d == 0 else f"{d:+d}" if isinstance(d, int) else f"{d:+.2f}"
        m["direction"] = "up" if d > 0 else "down" if d < 0 else "flat"
        m["higherIsBetter"] = higher_is_better
    if hint:
        m["hint"] = hint
    return m


def changes(snaps, cfg) -> list[dict]:
    if len(snaps) < 2:
        return []
    prev, last = snaps[-2], snaps[-1]
    out = []
    # 실제 스토어에 새 버전·이름이 나간 날. 출시 전후를 비교하는 기준이다
    # 버전은 모든 나라에 같이 나가므로 나라를 한 줄로 묶는다
    store = {}
    for c in cfg["countries"]:
        for f, lbl in [("version", "버전"), ("name", "이름")]:
            new = (rating(last, c) or {}).get(f)
            # 조회가 실패한 날은 건너뛰고 마지막으로 확인된 값과 비교한다
            old = next((v for s in reversed(snaps[:-1]) if (v := (rating(s, c) or {}).get(f))), None)
            if old and new and old != new:
                store.setdefault((lbl, old, new), []).append(NAMES.get(c, c))
    for (lbl, old, new), where in store.items():
        out.append({"subject": f"스토어 {lbl} 변경: {', '.join(where)}", "body": f"`{old}` → `{new}`"})
    pm, lm = prev.get("metadata") or {}, last.get("metadata") or {}
    for loc, m in (lm.get("ios") or {}).items():
        o = (pm.get("ios") or {}).get(loc)
        for f, lbl in [("name", "이름"), ("subtitle", "부제"), ("keywords", "키워드")]:
            if o and o.get(f) != m.get(f):
                out.append({"subject": f"저장소 문구 {loc} {lbl} 변경", "body": f"`{o.get(f)}` → `{m.get(f)}`"})
    for c, terms in cfg["countries"].items():
        for t in terms:
            if not measured(prev, c, t):
                continue
            a, b = rank(prev, c, t), rank(last, c, t)
            if (a is None) != (b is None) or (a and b and abs(a - b) >= 20):
                out.append({"subject": f"{NAMES.get(c, c)} '{t}' {a or '밖'} → {b or '밖'}"})
    return out


def summary(snaps: list[dict], cfg: dict) -> dict:
    last = snaps[-1]
    prev = snaps[-2] if len(snaps) > 1 else None
    tracked, in200, in50 = counts(last, cfg)
    # 추적 키워드가 바뀐 날은 개수 비교가 무의미하니 증감을 빼고 보여 준다
    same = prev is not None and all(measured(prev, c, t) for c, ts in cfg["countries"].items() for t in ts)
    p = counts(prev, cfg) if same else (None, None, None)
    total = sum(r["count"] for c in cfg["countries"] if (r := rating(last, c)))
    ptotal = sum(r["count"] for c in cfg["countries"] if (r := rating(prev, c))) if prev else None
    kr, us = rating(last, "kr"), rating(last, "us")
    pus = rating(prev, "us")
    errors = sum(1 for c in last["ranks"].values() for v in c.values() if v.get("error"))
    errors += sum(1 for v in (last.get("ratings") or {}).values() if v.get("error"))

    metrics = [
        metric("200위 안 키워드", f"{in200}/{tracked}", in200, p[1]),
        metric("50위 안 키워드", f"{in50}/{tracked}", in50, p[2]),
        metric("전체 평점 수", f"{total:,}", total, ptotal, hint="추적 중인 나라 합계"),
    ]
    if kr:
        metrics.append({"label": "한국 평균 평점", "value": f"{kr['avg']:.2f}", "hint": f"평점 {kr['count']:,}개"})
    if us:
        metrics.append(metric("미국 평점 수", str(us["count"]), us["count"], pus and pus["count"],
                              hint=f"평균 {us['avg']:.2f}"))
        metrics.append({"label": "스토어 버전 (미국)", "value": us["version"] or "-", "hint": us["name"]})

    sd = store_days()
    week, pweek = sd[-7:], (sd[-14:-7] if len(sd) >= 14 else None)
    if week:
        a, b = store_sum(week), pweek and store_sum(pweek)
        upto = f"{week[0]['date'][5:]}~{week[-1]['date'][5:]}"
        metrics += [
            metric("7일 노출", f"{a['impressions']:,}", a["impressions"], b and b["impressions"],
                   hint=f"App Store 전체 나라 · {upto}"),
            metric("7일 첫 다운로드", f"{a['downloads']:,}", a["downloads"], b and b["downloads"],
                   hint=f"재다운로드 {a['redownloads']:,}"),
        ]
        if (cv := conversion(a)) is not None:
            metrics.append(metric("노출 → 첫 다운로드", f"{cv:.1f}%", cv, b and conversion(b),
                                  hint="첫 다운로드 ÷ 노출"))

    msgs = changes(snaps, cfg)
    if len(msgs) > 10:
        msgs = msgs[:9] + [{"subject": f"그 밖의 변화 {len(msgs) - 9}건은 자세히 보기에서"}]

    sections = []
    for c, terms in cfg["countries"].items():
        rows = []
        for t in terms:
            best = min((r for s in snaps if (r := rank(s, c, t)) is not None), default=None)
            top = ((last["ranks"].get(c) or {}).get(t) or {}).get("top") or []
            rows.append({"term": t, "rank": rank(last, c, t), "delta": rank_delta(prev, last, c, t),
                         "best": best, "top": " · ".join(top[:3])[:200] or None})
        sec = {"tab": NAMES.get(c, c.upper()), "attributes": []}
        r = rating(last, c)
        if r:
            sec["attributes"].append({"name": "평점", "value": f"{r['avg']:.2f} · {r['count']:,}개"})
        if not sec["attributes"]:
            del sec["attributes"]
        sec["tables"] = [{
            "title": "키워드 순위",
            "columns": [
                {"key": "term", "label": "키워드"},
                {"key": "rank", "label": "순위", "align": "right", "format": "number", "nullLabel": "200위 밖"},
                {"key": "delta", "label": "변화", "align": "right", "format": "delta"},
                {"key": "best", "label": "최고", "align": "right", "format": "number"},
                {"key": "top", "label": "상위 앱"},
            ],
            "rows": rows,
            "defaultSort": {"key": "rank", "dir": "asc"},
        }]
        sections.append(sec)

    def with_charts(days):
        for sec, (c, terms) in zip(sections, cfg["countries"].items()):
            sec["charts"] = [{
                "title": "순위 추이", "type": "line", "invertY": True, "yMin": 1, "yMax": 200,
                "nullLabel": "200위 밖",
                "series": [{"name": t, "points": [[s["date"], rank(s, c, t)] for s in snaps[-days:]]}
                           for t in terms],
            }]
        if store_sec:
            store_sec["charts"] = [{
                "title": "노출·다운로드 (전체 나라, 일별)", "type": "line", "yMin": 0,
                "series": [{"name": n, "points": [[d["date"], store_sum([d])[k]] for d in sd[-days:]]}
                           for k, n in (("impressions", "노출"), ("page_views", "페이지 조회"),
                                        ("downloads", "첫 다운로드"))],
            }]

    # 지표는 나라별 탭이 아니라 탭 하나에 모은다: 서버가 요약 전체의 속성·차트를 각 12개로 제한한다 (CAT-5)
    store_sec = None
    if week:
        rows = []
        for c in cfg["countries"]:
            w = store_sum(week, c.upper())
            cv = conversion(w)
            rows.append({"country": NAMES.get(c, c.upper()), "impressions": w["impressions"],
                         "search": w["impressions_search"], "views": w["page_views"],
                         "downloads": w["downloads"], "conv": f"{cv:.1f}%" if cv is not None else None})
        store_sec = {"tab": "App Store 지표", "tables": [{
            "title": f"나라별 7일 ({week[0]['date'][5:]}~{week[-1]['date'][5:]}, Apple 집계 2~3일 늦음)",
            "columns": [
                {"key": "country", "label": "나라"},
                {"key": "impressions", "label": "노출", "align": "right", "format": "number"},
                {"key": "search", "label": "검색 노출", "align": "right", "format": "number"},
                {"key": "views", "label": "페이지 조회", "align": "right", "format": "number"},
                {"key": "downloads", "label": "첫 다운로드", "align": "right", "format": "number"},
                {"key": "conv", "label": "전환", "align": "right", "nullLabel": "-"},
            ],
            "rows": rows,
            "defaultSort": {"key": "impressions", "dir": "desc"},
        }]}
        sections.append(store_sec)

    stale = sd and sd[-1]["date"] < (dt.date.today() - dt.timedelta(days=5)).isoformat()
    store_err = (STORE / "error.txt").exists()
    status = ({"label": f"일부 실패 {errors}건", "tone": "warning"} if errors
              else {"label": "App Store 지표 수집 실패", "tone": "warning"} if store_err
              else {"label": f"App Store 지표가 {sd[-1]['date'][5:]}에서 멈춤", "tone": "warning"} if stale
              else {"label": f"정상 · {last['date'][5:]} 수집", "tone": "success"})
    out = {
        "title": "Catch ASO 현황",
        "status": status,
        "metrics": metrics,
        "attributes": [
            {"name": "기준", "value": "Apple 공개 검색 API 상위 200개. 실제 검색 화면과 다를 수 있어 변화로 읽는다"},
            {"name": "기록", "value": f"{len(snaps)}일 ({snaps[0]['date']} ~ {last['date']})"},
        ],
        "sections": sections,
    }
    if msgs:
        out["messages"] = msgs
    for days in (200, 120, 90, 60, 30):  # 크기 상한에 맞을 때까지 차트 기간을 줄인다
        with_charts(days)
        if len(json.dumps(out, ensure_ascii=False).encode()) <= SUMMARY_MAX:
            break
    n_attr = len(out["attributes"]) + sum(len(x.get("attributes", [])) for x in sections)
    n_chart = sum(len(x.get("charts", [])) for x in sections)
    if n_attr > SUMMARY_ITEMS or n_chart > SUMMARY_ITEMS:
        raise SystemExit(f"요약 속성 {n_attr}개·차트 {n_chart}개: 서버 한도(각 {SUMMARY_ITEMS}개)를 넘는다")
    return out


# ---------- HTML 페이지 ----------

def page(snaps: list[dict], cfg: dict) -> str:
    # 마지막 기록만 상위 앱 목록을 남겨 크기를 줄인다
    slim = []
    for i, s in enumerate(snaps):
        s = json.loads(json.dumps(s))
        if i < len(snaps) - 1:
            for terms in s["ranks"].values():
                for v in terms.values():
                    v.pop("top", None)
        slim.append(s)
    tpl = (HERE / "template.html").read_text()
    while True:
        data = json.dumps({"snapshots": slim, "keywords": cfg["countries"], "store": store_days()[-120:]},
                          ensure_ascii=False)
        html = tpl.replace("/*__DATA__*/null", data.replace("</", "<\\/"))
        if len(html.encode()) <= PAGE_MAX or len(slim) == 1:
            return html
        slim = slim[1:]  # 넘치면 오래된 기록부터 뺀다


# ---------- 업로드 ----------

def put(path: str, body: bytes, ctype: str):
    base, token = os.environ["TNTWORKS_URL"].rstrip("/"), os.environ["TNTWORKS_TOKEN"]
    req = urllib.request.Request(base + path, data=body, method="PUT", headers={
        **UA, "Authorization": f"Bearer {token}", "Content-Type": ctype})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            return r.status
    except urllib.error.HTTPError as e:
        raise SystemExit(f"PUT {path} → {e.code}: {e.read().decode()[:500]}")


def main():
    cfg = json.loads((HERE / "keywords.json").read_text())
    if "--no-collect" not in sys.argv and "--dry-run" not in sys.argv:
        collect_store()
        print("snapshot:", collect(cfg))
    snaps = [json.loads(p.read_text()) for p in sorted(HISTORY.glob("*.json"))]
    if not snaps:
        raise SystemExit("기록이 없다")
    s = summary(snaps, cfg)
    html = page(snaps, cfg)
    (DATA / "aso.html").write_text(html)
    sbytes = json.dumps(s, ensure_ascii=False).encode()
    print(f"summary {len(sbytes):,} bytes · page {len(html.encode()):,} bytes · 기록 {len(snaps)}일")
    if "--dry-run" in sys.argv or not os.environ.get("TNTWORKS_TOKEN"):
        (DATA / "summary.json").write_text(json.dumps(s, ensure_ascii=False, indent=1))
        print("업로드 건너뜀 (summary.json 저장)")
        return
    slug = os.environ.get("ASO_SLUG", "catch-aso")
    print("summary:", put(f"/api/apps/{slug}/summary", sbytes, "application/json"))
    print("page:", put(f"/api/apps/{slug}/page", html.encode(), "text/html; charset=utf-8"))


if __name__ == "__main__":
    main()
