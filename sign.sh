#!/bin/zsh
# 배포용 인증서로 앱에 서명한다. 임시 키체인을 만들었다가 지우므로 로그인 키체인은 건드리지 않는다.
# 같은 인증서를 계속 써야 업데이트 뒤에도 카카오톡 권한이 남고, 설치된 앱이 업데이트를 받아들인다.
set -e
APP="$1"; KEYS="${KPK_KEYS:-$HOME/KakaoPhotoKeeper-서명키}"
T=$(mktemp -d); K="$T/s.keychain-db"; P=$(uuidgen)
trap 'security delete-keychain "$K" 2>/dev/null; rm -rf "$T"' EXIT
/usr/bin/openssl pkcs12 -export -inkey "$KEYS/key.pem" -in "$KEYS/cert.pem" -out "$T/k.p12" -passout "pass:$P" -name KakaoPhotoKeeper
security create-keychain -p "$P" "$K"; security unlock-keychain -p "$P" "$K"
security import "$T/k.p12" -k "$K" -P "$P" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$P" "$K" >/dev/null
H=$(/usr/bin/openssl x509 -in "$KEYS/cert.pem" -noout -fingerprint -sha1 | sed 's/.*=//;s/://g')
# runtime: 다른 프로그램이 이 앱에 코드를 끼워 넣어 카카오톡 권한을 빌려 쓰지 못하게 한다.
codesign --force --sign "$H" --keychain "$K" --options runtime --timestamp=none "$APP"
