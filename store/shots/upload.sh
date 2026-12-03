#!/bin/bash
# out/<로케일>/ 의 Duo 슬라이드를 해당 버전의 IPHONE_DUO 세트로 올린다.
#   VER=1.3 store/shots/upload.sh                  # Duo 세트(IPHONE_DUO)
#   PROFILE=iphone VER=1.3 store/shots/upload.sh   # 일반 아이폰 6.5" 세트(out-iphone/, 5장 전체)
# --replace 는 그 기기 타입의 세트를 통째로 바꾸므로, 아이폰 쪽은 기존 4장까지 함께 올린다.
# 편집 가능한(=심사 전) 버전이 ASC 에 먼저 있어야 한다.
set -uo pipefail
cd "$(dirname "$0")"
APP=6783378379; VER=${VER:?버전을 지정하세요. 예: VER=1.3 store/shots/upload.sh}
if [ "${PROFILE:-duo}" = iphone ]; then OUT=out-iphone; DT=IPHONE_65; else OUT=out; DT=IPHONE_DUO; fi
LOCS=("$@"); [ ${#LOCS[@]} -gt 0 ] || LOCS=(ko)
VID=$(asc versions list --app $APP --output json | python3 -c "import json,sys;d=json.load(sys.stdin);d=d.get('data',d);print(next(v['id'] for v in d if v['attributes']['versionString']=='$VER'))")
ids=$(asc versions localizations list --version "$VID" --output json)
idof() { echo "$ids" | python3 -c "import json,sys;d=json.load(sys.stdin);d=d.get('data',d);print(next(l['id'] for l in d if l['attributes']['locale']=='$1'))"; }
for loc in "${LOCS[@]}"; do
    [ -d "$OUT/$loc" ] || { echo "!! $OUT/$loc 없음" >&2; continue; }
    v=$(asc screenshots validate --path "$OUT/$loc" --device-type $DT --output json | python3 -c "import json,sys;d=json.load(sys.stdin);print(d['readyFiles'],d['totalFiles'],d['errorCount'])")
    echo "==> $loc  ready/total/errors: $v"
    asc screenshots upload --version-localization "$(idof "$loc")" --path "$OUT/$loc" --device-type $DT --replace --confirm --output json \
        | python3 -c "import json,sys;d=json.load(sys.stdin);r=d.get('results') or d.get('uploads') or [];print('   ',sum(1 for x in r if x.get('state')=='COMPLETE'),'uploaded')"
done
