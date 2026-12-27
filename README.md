# 톡사진보관함: 맥용 카카오톡 사진 자동 저장·백업 앱 (KakaoPhotoKeeper)

맥(Mac)용 카카오톡 채팅방의 사진과 동영상이 **기간 만료로 사라지기 전에** 한 번에 내려받아 내 Mac에 보관하는 무료 앱입니다. 단체 채팅방과 1:1 채팅방을 모두 지원하고, 일주일에 한 번 자동으로 백업합니다.

> **English:** KakaoPhotoKeeper is a free macOS app that bulk-downloads and backs up photos and videos from KakaoTalk chat rooms before they expire. It backs up automatically once a week and never uploads your photos. The app is available in Korean and English and updates itself. KakaoTalk itself must be displayed in Korean. [Getting started](https://josephnoh.github.io/KakaoPhotoKeeper/en.html) · [Version history](CHANGELOG.md). Built with Swift and SwiftUI.

**[내려받기 (DMG)](https://github.com/josephnoh/KakaoPhotoKeeper/releases/latest/download/KakaoPhotoKeeper.dmg)** · **[처음 쓰는 방법 (그림 설명)](https://josephnoh.github.io/KakaoPhotoKeeper/)** · [업데이트 기록](CHANGELOG.md) · [설치 방법](#설치) · [자주 묻는 질문](#자주-묻는-질문) · [만든 사람 홈페이지](https://josephnoh.github.io)

## 기능

- 최근 30일 안에 대화한 채팅방의 사진을 한 번에 저장 (광고·채널은 기본으로 제외)
- 채팅방별·날짜별 보기, 확대·축소, 검색, 메모
- 같은 사진은 한 번만 보관, 지운 사진 되살리기와 완전히 삭제하기 (Mac 휴지통의 다른 파일은 건드리지 않음)
- 일주일에 한 번 자동 저장 (메뉴 막대)
- 메뉴 막대 전용 창, 밝은·어두운 테마, 친구에게 앱 공유하기
- 한국어와 영어 화면 (왼쪽 아래 지구본 메뉴에서 바꿈)
- 새 버전이 올라오면 자동으로 업데이트

## 개인정보

- 이 앱은 사진이나 개인정보를 외부로 보내지 않습니다.
- 인터넷에는 GitHub에서 새 버전을 확인하고 받을 때만 연결합니다. 관련 코드는 [Update.swift](Sources/Update.swift) 하나뿐이고, 자동 확인은 앱에서 끌 수 있습니다.
- 사진과 목록은 고른 보관 위치에, 채팅방 이름과 저장 기록은 이 Mac의 앱 설정에만 암호화 없이 저장됩니다.
- 사진이 밖으로 나가는 때는 사용자가 직접 "전달"이나 "복사"로 보낼 때뿐입니다.
- 보관 위치를 iCloud Drive 같은 동기화 폴더로 고르면 그 서비스가 사진을 올릴 수 있습니다.

## 설치

macOS 15 이상, Apple Silicon(M1 이후) Mac이 필요합니다. 카카오톡은 한국어로 표시되어 있어야 합니다.

**[KakaoPhotoKeeper.dmg 내려받기](https://github.com/josephnoh/KakaoPhotoKeeper/releases/latest/download/KakaoPhotoKeeper.dmg)**

1. 받은 파일을 열고, 톡사진보관함을 옆의 Applications(응용 프로그램) 폴더로 끌어다 놓습니다.
2. 응용 프로그램 폴더에서 앱을 엽니다. Apple의 확인(공증)을 받지 않은 앱이라 처음 한 번은 macOS가 막습니다. **완료**를 누릅니다.
3. 시스템 설정 → 개인정보 보호 및 보안을 열고, 맨 아래에서 **그래도 열기**를 누릅니다.

### 업데이트

1.1부터는 하루에 한 번 새 버전을 확인합니다. 창을 닫아 두고 자리를 비우면 저절로 설치하고, 창이 열려 있으면 왼쪽 아래에 설치 버튼을 보여줍니다. 왼쪽 아래의 설정을 누르면 직접 확인하거나 자동 업데이트를 끌 수 있습니다. 받은 파일은 이 앱의 배포용 인증서로 서명된 것인지 확인한 뒤에만 설치합니다.

**1.0을 쓰고 있다면** 업데이트 기능이 없으므로, 앱을 종료하고 위의 파일로 한 번 바꿔 넣어 주세요. 이때 카카오톡 권한을 한 번 더 켜야 합니다. 모아 둔 사진은 그대로 남습니다.

<details>
<summary>터미널 한 줄로 설치하기</summary>

```bash
curl -fsSL https://raw.githubusercontent.com/josephnoh/KakaoPhotoKeeper/main/install.sh | zsh
```

[설치 스크립트](install.sh)가 같은 파일을 내려받아 응용 프로그램 폴더에 넣고 엽니다. 관리자 암호는 묻지 않습니다. 이 방법은 위 2~3번의 macOS 확인을 거치지 않으므로, 소스를 믿을 수 있을 때만 쓰세요.

</details>

### 처음 실행하면

1. 사진을 보관할 위치를 고릅니다.
2. **설정 열기**를 눌러 목록에서 톡사진보관함을 고르고, 제어할 앱으로 **카카오톡만** 추가합니다.
3. 카카오톡 옆의 메뉴를 **항상**으로 바꿉니다. "Mac 전체 및 모든 앱 제어"는 필요 없습니다.

<details>
<summary>소스에서 직접 만들기</summary>

Xcode 명령줄 도구가 필요합니다. `./build.sh`를 실행하면 `build/톡사진보관함.app`이 만들어집니다. 직접 만든 앱에 자동 업데이트를 켜 두면 배포판으로 바뀝니다.

</details>

### 지우기

메뉴 막대에서 매주 자동 저장을 끄고 앱을 종료한 뒤, 응용 프로그램 폴더의 톡사진보관함을 휴지통에 버립니다. 모아 둔 사진은 보관 위치에 그대로 남습니다.

## 자주 묻는 질문

**카카오톡 사진이 만료되어 안 열려요. 되살릴 수 있나요?**
이미 만료된 사진은 이 앱으로도 받을 수 없습니다. 만료되기 전에 저장해 두는 앱입니다.

**채팅방 사진을 한꺼번에 저장할 수 있나요?**
네. 최근 30일 안에 대화한 채팅방을 찾아 보여주고, 고른 채팅방의 사진을 한 번에 저장합니다.

**대화 내용도 저장하나요?**
아니요. 사진과 동영상, 채팅방 이름만 저장합니다.

**윈도우나 아이폰, 안드로이드에서도 되나요?**
아니요. Mac 전용입니다.

## 권리와 라이선스

- **앱:** 누구나 제한 없이 쓰고, 고치고, 나누고, 팔 수 있습니다. 출처를 적지 않아도 됩니다. [0BSD 라이선스](LICENSE)를 따르며, 보증은 없습니다.
- **저장한 사진:** 이 앱과 만든 사람은 저장한 사진에 대해 어떤 권리도 갖지 않습니다. 보관하고 쓰고 지우는 일은 모두 사용자가 정합니다.

## 알아둘 점

- Apple의 공증을 받지 않은 앱입니다. 소스를 믿을 수 있을 때만 설치하세요.
- 카카오와 관계없는 개인 프로젝트입니다. 카카오톡 화면을 대신 눌러 저장하므로 카카오톡이 바뀌면 동작하지 않을 수 있습니다.
- macOS 27, 맥용 카카오톡 26.10에서 확인했습니다.
- 다른 사람이 보낸 사진에는 그 사람의 권리가 있습니다. 개인 보관용으로만 쓰세요.

---

만든 사람: [josephnoh.github.io](https://josephnoh.github.io)
