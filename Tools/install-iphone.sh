#!/bin/bash
# 연결된 iPhone에 앱을 빌드해서 설치하고 실행한다. 지우지 않고 덮어쓰므로 학습 데이터는 남는다.
# 무료 Apple ID로 서명한 앱은 7일 뒤 안 열리니, 그때 다시 실행하면 된다.
#
# 사용: Tools/install-iphone.sh [--debug] [기기 이름 | 기기 ID]
#   --debug     Debug 빌드 (PERF 로그, 디버그 실행 인자). 기본은 Release(최적화, 더 빠름)
#   TEAM=…      서명 팀 ID를 직접 줄 때. 기본은 키체인의 Apple Development 인증서에서 읽는다
set -euo pipefail

cd "$(dirname "$0")/.."

CONFIG=Release
WANT_DEVICE=""
for arg in "$@"; do
    case "$arg" in
        --debug) CONFIG=Debug ;;
        -h|--help) sed -n '2,7p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) WANT_DEVICE="$arg" ;;
    esac
done

BUNDLE_ID=com.mark.projectc.flashcards
DERIVED=build/DerivedData
LOG=build/install-iphone.log
APP="$DERIVED/Build/Products/$CONFIG-iphoneos/Flashcards.app"
PBX=Flashcards.xcodeproj/project.pbxproj

step() { printf '\n▶︎ %s\n' "$1"; }
fail() { printf '\n✗ %s\n' "$1" >&2; exit 1; }
mkdir -p build

# 1. 기기 찾기 (USB나 같은 Wi-Fi로 연결돼 있고 페어링된 iPhone)
step "iPhone 찾는 중"
DEVICES_JSON=$(mktemp -t flashcards-devices)
trap 'rm -f "$DEVICES_JSON"' EXIT
xcrun devicectl list devices --json-output "$DEVICES_JSON" >/dev/null 2>&1 || fail "기기 목록을 읽지 못했습니다 (Xcode가 설치돼 있나요?)"
DEVICE_INFO=$(/usr/bin/python3 -I - "$DEVICES_JSON" "$WANT_DEVICE" <<'PY'
import json, sys
path, want = sys.argv[1], sys.argv[2]
devices = json.load(open(path))["result"]["devices"]
phones = [d for d in devices if d.get("hardwareProperties", {}).get("platform") == "iOS"
          and d.get("hardwareProperties", {}).get("reality") == "physical"]
if want:
    phones = [d for d in phones if want in (d["identifier"], d["deviceProperties"].get("name"),
                                            d["hardwareProperties"].get("udid"))]
connected = [d for d in phones if d["connectionProperties"].get("pairingState") == "paired"
             and d["connectionProperties"].get("transportType")]
if not connected:
    sys.exit(1)
d = connected[0]
print(d["identifier"])
print(f'{d["deviceProperties"].get("name", "?")} ({d["hardwareProperties"].get("marketingName", "?")}, iOS {d["deviceProperties"].get("osVersionNumber", "?")})')
PY
) || fail "연결된 iPhone이 없습니다. USB로 연결하고 잠금을 푼 뒤 다시 실행하세요${WANT_DEVICE:+ (찾는 기기: $WANT_DEVICE)}"
DEVICE_ID=$(sed -n 1p <<<"$DEVICE_INFO")
echo "  $(sed -n 2p <<<"$DEVICE_INFO")"

# 2. 서명 팀
if [[ -z "${TEAM:-}" ]]; then
    IDENTITY=$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Apple Development: .*\)"/\1/p' | head -1)
    [[ -n "$IDENTITY" ]] || fail "Apple Development 인증서가 없습니다. Xcode › Settings › Accounts에 Apple ID를 추가하세요"
    TEAM=$(security find-certificate -c "$IDENTITY" -p | openssl x509 -noout -subject | sed -n 's/.*OU *= *\([A-Z0-9]\{10\}\).*/\1/p')
    [[ -n "$TEAM" ]] || fail "인증서에서 팀 ID를 읽지 못했습니다. TEAM=<팀 ID> Tools/install-iphone.sh 로 직접 주세요"
fi
echo "  서명 팀 $TEAM"

# 3. 프로젝트 파일: 없거나, project.yml이 바뀌었거나, 프로젝트에 없는 Swift 파일이 생겼으면 다시 만든다
needs_generate=false
if [[ ! -f "$PBX" || project.yml -nt "$PBX" ]]; then
    needs_generate=true
else
    while IFS= read -r file; do
        if ! grep -qF "/* $(basename "$file") */" "$PBX"; then needs_generate=true; break; fi
    done < <(find App -name '*.swift')
fi
if $needs_generate; then
    step "Xcode 프로젝트 다시 만드는 중 (xcodegen)"
    command -v xcodegen >/dev/null || fail "xcodegen이 없습니다: brew install xcodegen"
    xcodegen generate --quiet
    touch "$PBX"
    echo "  Xcode에서 ▶︎로 설치하려면 Signing의 Team을 다시 골라야 합니다 (이 스크립트는 상관없음)"
fi

# 4. 빌드 (7일 지난 프로필은 -allowProvisioningUpdates가 새로 받아 온다)
step "$CONFIG 빌드 중 (처음이나 정리 후엔 몇 분 걸림)"
if ! xcodebuild -project Flashcards.xcodeproj -scheme Flashcards -configuration "$CONFIG" \
    -destination 'generic/platform=iOS' -derivedDataPath "$DERIVED" \
    -allowProvisioningUpdates DEVELOPMENT_TEAM="$TEAM" CODE_SIGN_STYLE=Automatic \
    build >"$LOG" 2>&1; then
    grep -E 'error:' "$LOG" | sort -u | head -20 >&2 || true
    fail "빌드 실패. 전체 로그: $LOG"
fi
echo "  완료"

# 5. 설치하고 실행
step "iPhone에 설치 중"
xcrun devicectl device install app --device "$DEVICE_ID" "$APP" >>"$LOG" 2>&1 \
    || { tail -15 "$LOG" >&2; fail "설치 실패. iPhone 잠금을 풀고 다시 실행하세요. 전체 로그: $LOG"; }
echo "  완료"

step "앱 실행"
if LAUNCH_OUTPUT=$(xcrun devicectl device process launch --device "$DEVICE_ID" "$BUNDLE_ID" 2>&1); then
    echo "  iPhone에서 앱이 열렸습니다"
elif grep -q "unlocked" <<<"$LAUNCH_OUTPUT"; then
    echo "  iPhone이 잠겨 있어서 열지 못했습니다. 잠금을 풀고 직접 여세요 (설치는 됐습니다)"
else
    echo "  자동으로 열지 못했습니다. iPhone에서 직접 여세요 (설치는 됐습니다)"
    echo "  '신뢰하지 않는 개발자'가 뜨면: 설정 › 일반 › VPN 및 기기 관리 › 내 Apple ID › 신뢰"
fi
printf '%s\n' "$LAUNCH_OUTPUT" >>"$LOG"

# 6. 언제까지 열리는지
EXPIRES=$(security cms -D -i "$APP/embedded.mobileprovision" 2>/dev/null | plutil -extract ExpirationDate raw -o - - 2>/dev/null || true)
if [[ -n "$EXPIRES" ]]; then
    EPOCH=$(date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$EXPIRES" +%s)
    printf '\n✓ %s 빌드 설치 완료. %s까지 열립니다. 그 뒤엔 이 스크립트를 다시 실행하세요.\n' \
        "$CONFIG" "$(date -r "$EPOCH" '+%-m월 %-d일 %H:%M')"
else
    printf '\n✓ %s 빌드 설치 완료.\n' "$CONFIG"
fi
