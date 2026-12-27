#!/bin/zsh
# 톡사진보관함.app 을 build/ (또는 첫 번째 인자로 준 폴더)에 만든다.
set -e
cd "$(dirname "$0")"
OUT="${1:-build}"; mkdir -p "$OUT"
TMP=$(mktemp -d "$OUT/.new.XXXX"); trap 'rm -rf "$TMP"' EXIT
A="$TMP/톡사진보관함.app"; mkdir -p "$A/Contents/MacOS" "$A/Contents/Resources"
cp icon/AppIcon.icns "$A/Contents/Resources/"; mkdir "$A/Contents/Resources/"{ko,en}.lproj
echo '"NSDownloadsFolderUsageDescription" = "Finds the photos saved by KakaoTalk and adds them to your library.";' > "$A/Contents/Resources/en.lproj/InfoPlist.strings"
echo '"NSDownloadsFolderUsageDescription" = "카카오톡에서 저장한 사진을 찾아 보관함에 넣습니다.";' > "$A/Contents/Resources/ko.lproj/InfoPlist.strings"
# 원본 그림은 icon/icon.swift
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
<key>CFBundleShortVersionString</key><string>1.2.1</string>
<key>CFBundleVersion</key><string>4</string>
<key>CFBundleDevelopmentRegion</key><string>ko</string>
<key>CFBundleLocalizations</key><array><string>ko</string><string>en</string></array>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>NSDownloadsFolderUsageDescription</key><string>카카오톡에서 저장한 사진을 찾아 보관함에 넣습니다.</string>
</dict></plist>
P
# 배포용 열쇠가 있으면 그것으로 서명한다. 없으면 임시 서명을 쓰며, 이때는 다시 빌드할 때마다 권한을 새로 켜야 한다.
if [[ -f "${KPK_KEYS:-$HOME/KakaoPhotoKeeper-서명키}/key.pem" && "$SIGN" != - ]]; then ./sign.sh "$A"
else codesign --force --sign - --options runtime --timestamp=none "$A"; fi
# 다 만든 뒤에 바꿔치기해 실패해도 기존 앱이 남는다.
rm -rf "$OUT/톡사진보관함.app"; mv "$A" "$OUT/"
echo "완료: $OUT/톡사진보관함.app"
