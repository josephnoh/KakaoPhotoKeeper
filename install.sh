#!/bin/zsh
# 톡사진보관함을 내려받아 응용 프로그램 폴더에 설치한다. 관리자 권한은 쓰지 않는다.
# KPK_DEST=폴더 로 설치 위치를 바꾸고, KPK_NO_OPEN=1 로 설치 뒤 열지 않게 할 수 있다.
main() {
  set -e
  local name="톡사진보관함.app" id="local.kakaophotokeeper"
  local url="https://github.com/josephnoh/KakaoPhotoKeeper/releases/latest/download/KakaoPhotoKeeper.dmg"
  fail() { echo "설치하지 못했습니다: $1" >&2; exit 1; }

  [[ $(uname -s) == Darwin ]] || fail "Mac에서만 쓸 수 있습니다."
  [[ $(sysctl -n hw.optional.arm64 2>/dev/null) == 1 ]] || fail "Apple Silicon(M1 이후) Mac이 필요합니다."
  local os=$(sw_vers -productVersion)
  (( ${os%%.*} >= 15 )) || fail "macOS 15 이상이 필요합니다. 지금은 $os 입니다."

  local dest="${KPK_DEST:-/Applications}"
  [[ -n $KPK_DEST || -w $dest ]] || dest="$HOME/Applications"
  mkdir -p "$dest"

  local tmp=$(mktemp -d); trap "hdiutil detach -quiet '$tmp/mnt' 2>/dev/null; rm -rf '$tmp'" EXIT
  echo "내려받는 중…"
  curl -fL --progress-bar "$url" -o "$tmp/app.dmg" || fail "내려받지 못했습니다. 인터넷 연결을 확인해 주세요."
  hdiutil attach -quiet -readonly -nobrowse -mountpoint "$tmp/mnt" "$tmp/app.dmg" || fail "내려받은 파일을 열지 못했습니다. 다시 시도해 주세요."
  local app="$tmp/mnt/$name"
  codesign --verify --strict "$app" 2>/dev/null || fail "내려받은 파일이 손상됐습니다. 다시 시도해 주세요."
  [[ $(defaults read "$app/Contents/Info" CFBundleIdentifier) == $id ]] || fail "내려받은 파일이 톡사진보관함이 아닙니다."

  if pgrep -qf "$dest/.*/MacOS/KakaoPhotoKeeper"; then fail "톡사진보관함이 켜져 있습니다. 메뉴 막대에서 종료한 뒤 다시 실행해 주세요."; fi
  # 새 앱을 제자리에 다 옮긴 다음에야 옛 앱을 지운다.
  local new="$dest/.$name.new"
  rm -rf "$new"; ditto "$app" "$new"
  rm -rf "$dest/$name"; mv "$new" "$dest/$name"
  echo "설치했습니다: $dest/$name"
  [[ -n $KPK_NO_OPEN ]] || open "$dest/$name"
}
main   # 끝까지 내려받은 뒤에만 실행되도록 함수로 감쌌다
