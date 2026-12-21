#!/bin/bash
# Rebuild from source with a local Apple identity. No identity is auto-selected.
set -euo pipefail
cd "$(dirname "$0")"
case "${1:-}" in
    --check|"") ;;
    *) echo 'Usage: bash Sign-Spotlight.command [--check]' >&2; exit 2 ;;
esac

if ! available=$(/usr/bin/security find-identity -v -p codesigning); then
    echo '키체인에서 코드 서명 인증서를 조회할 수 없습니다.' >&2
    exit 1
fi
ids=()
names=()
count=0
while read -r index hash name; do
    case "$name" in
        '"Apple Development: '*) ;;
        *) continue ;;
    esac
    [[ "$hash" =~ ^[a-fA-F0-9]{40}$ ]] || continue
    ids[$count]="$hash"
    names[$count]="$name"
    count=$((count+1))
done <<< "$available"

if (( count == 0 )); then
    echo '사용 가능한 Apple Development 서명 항목을 찾지 못했습니다.' >&2
    echo 'Xcode → Settings → Apple Accounts → 계정과 팀 선택 → Manage Certificates에서 인증서와 개인 키를 확인하세요.' >&2
    echo '필요하면 + → Apple Development로 인증서를 생성한 후 다시 실행하세요.' >&2
    exit 1
fi
echo "사용 가능한 서명 항목 $count개"
if [[ "${1:-}" == --check ]]; then exit 0; fi
if /usr/bin/pgrep -x TeXwing >/dev/null; then
    echo '실행 중인 TeXwing을 메뉴 막대에서 종료한 후 다시 실행하세요.' >&2
    exit 1
fi
echo '아래 인증서로 현재 폴더의 소스를 빌드하고 dist/TeXwing.app에 서명합니다.'
for ((i=0;i<count;i++)); do
    printf '%d) %s [%s]\n' "$((i+1))" "${names[$i]}" "${ids[$i]:0:8}"
done
read -r -p '사용할 인증서 번호를 입력하세요. 취소하려면 Return을 누르세요. ' selected
if [[ -z "$selected" ]]; then exit 0; fi
if ! [[ "$selected" =~ ^[1-9][0-9]{0,3}$ ]] || (( selected > count )); then
    echo '목록에 없는 번호입니다.' >&2
    exit 2
fi
SIGN_IDENTITY="${ids[$((selected-1))]}" /bin/bash ./build.sh
echo '서명 검증 완료. dist/TeXwing.app을 열고 Spotlight 동작에서 TeXwing 수식 미리보기를 검색하세요.'
