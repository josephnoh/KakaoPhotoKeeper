#!/bin/zsh
# 톡사진보관함.app 을 build/ (또는 첫 번째 인자로 준 폴더)에 만든다.
set -e
cd "$(dirname "$0")"
OUT="${1:-build}"; mkdir -p "$OUT"
TMP=$(mktemp -d "$OUT/.new.XXXX"); trap 'rm -rf "$TMP"' EXIT
A="$TMP/톡사진보관함.app"; mkdir -p "$A/Contents/MacOS" "$A/Contents/Resources"
cp icon/AppIcon.icns "$A/Contents/Resources/"   # 원본 그림은 icon/icon.swift
xcrun swiftc -swift-version 5 -O -parse-as-library -target arm64-apple-macosx15.0 Sources/*.swift -o "$A/Contents/MacOS/KakaoPhotoKeeper"
cat > "$A/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>KakaoPhotoKeeper</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleIdentifier</key><string>local.kakaophotokeeper</string>
<key>CFBundleName</key><string>톡사진보관함</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleDevelopmentRegion</key><string>ko</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>NSDownloadsFolderUsageDescription</key><string>카카오톡에서 저장한 사진을 찾아 보관함에 넣습니다.</string>
</dict></plist>
P
# 개발자 인증서로 서명하면 다시 빌드해도 손쉬운 사용 권한이 유지된다. 없으면 임시 서명을 쓴다.
# 배포용은 SIGN=- 로 만든다. 개발자 인증서에는 실명이 들어 있다.
ID="${SIGN:-$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')}"
# runtime: 다른 프로그램이 이 앱에 코드를 끼워 넣어 카카오톡 권한을 빌려 쓰지 못하게 한다.
codesign --force --sign "${ID:--}" --options runtime --timestamp=none "$A"
# 다 만든 뒤에 바꿔치기해 실패해도 기존 앱이 남는다.
rm -rf "$OUT/톡사진보관함.app"; mv "$A" "$OUT/"
echo "완료: $OUT/톡사진보관함.app"
