#!/bin/zsh
# 배포용 KakaoPhotoKeeper.dmg 를 dist/ (또는 첫 번째 인자로 준 폴더)에 만든다. 이름이 들어 있지 않은 배포용 인증서로 서명한다.
set -e
cd "$(dirname "$0")"
OUT="${1:-dist}"; mkdir -p "$OUT"
TMP=$(mktemp -d "$OUT/.dmg.XXXX"); trap 'rm -rf "$TMP"' EXIT
[[ -f "${KPK_KEYS:-$HOME/KakaoPhotoKeeper-서명키}/key.pem" ]] || { echo "배포용 열쇠가 없습니다. 임시 서명으로 만들면 이미 설치된 앱이 업데이트를 받지 못합니다." >&2; exit 1; }
./build.sh "$TMP/app"
D="$TMP/dmg"; mkdir "$D"
ditto --norsrc --noextattr "$TMP/app/톡사진보관함.app" "$D/톡사진보관함.app"
ln -s /Applications "$D/Applications"
cat > "$D/처음 여는 방법.txt" <<'T'
1. 톡사진보관함을 옆의 Applications(응용 프로그램) 폴더로 끌어다 놓습니다.
2. 응용 프로그램 폴더에서 톡사진보관함을 엽니다.
   Apple의 확인(공증)을 받지 않은 앱이라 처음 한 번은 macOS가 막습니다. "완료"를 누릅니다.
3. 시스템 설정 → 개인정보 보호 및 보안을 열고, 맨 아래에서 "그래도 열기"를 누릅니다.
4. 앱의 안내에 따라 사진을 보관할 위치를 고르고, 카카오톡 권한을 "항상"으로 켭니다.
T
cat > "$D/How to Open.txt" <<'T'
1. Drag the app (톡사진보관함) onto the Applications folder.
2. Open it from Applications. macOS blocks it the first time because the app isn't notarized by Apple. Click "Done".
3. Open System Settings > Privacy & Security, scroll to the bottom and click "Open Anyway".
4. Choose where to keep your photos, then set KakaoTalk access to "Always".
KakaoTalk itself must be shown in Korean.
T
rm -f "$OUT/KakaoPhotoKeeper.dmg"
hdiutil create -quiet -volname "톡사진보관함" -srcfolder "$D" -fs HFS+ -format UDZO "$OUT/KakaoPhotoKeeper.dmg"
echo "완료: $OUT/KakaoPhotoKeeper.dmg"
