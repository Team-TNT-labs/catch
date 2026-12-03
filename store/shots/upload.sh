#!/bin/bash
# out/<로케일>/ 의 Duo 슬라이드를 해당 버전의 IPHONE_DUO 세트로 올린다.
# 6.5" 세트는 건드리지 않는다(--device-type 으로 Duo 세트만 교체).
#   VER=1.3 store/shots/upload.sh          # captions.yaml 의 모든 로케일(지금은 ko)
#   VER=1.3 store/shots/upload.sh ko
# 편집 가능한(=심사 전) 버전이 ASC 에 먼저 있어야 한다.
set -uo pipefail
cd "$(dirname "$0")"
APP=6783378379; VER=${VER:?버전을 지정하세요. 예: VER=1.3 store/shots/upload.sh}
LOCS=("$@"); [ ${#LOCS[@]} -gt 0 ] || LOCS=(ko)
VID=$(asc versions list --app $APP --output json | python3 -c "import json,sys;d=json.load(sys.stdin);d=d.get('data',d);print(next(v['id'] for v in d if v['attributes']['versionString']=='$VER'))")
ids=$(asc versions localizations list --version "$VID" --output json)
idof() { echo "$ids" | python3 -c "import json,sys;d=json.load(sys.stdin);d=d.get('data',d);print(next(l['id'] for l in d if l['attributes']['locale']=='$1'))"; }
for loc in "${LOCS[@]}"; do
    [ -d "out/$loc" ] || { echo "!! out/$loc 없음" >&2; continue; }
    v=$(asc screenshots validate --path "out/$loc" --device-type IPHONE_DUO --output json | python3 -c "import json,sys;d=json.load(sys.stdin);print(d['readyFiles'],d['totalFiles'],d['errorCount'])")
    echo "==> $loc  ready/total/errors: $v"
    asc screenshots upload --version-localization "$(idof "$loc")" --path "out/$loc" --device-type IPHONE_DUO --replace --confirm --output json \
        | python3 -c "import json,sys;d=json.load(sys.stdin);r=d.get('results') or d.get('uploads') or [];print('   ',sum(1 for x in r if x.get('state')=='COMPLETE'),'uploaded')"
done
