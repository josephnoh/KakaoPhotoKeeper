import SwiftUI

/// 개인정보 안내. 인터넷에는 Update.swift 가 새 버전을 찾을 때만 연결한다. 다른 연결을 넣게 되면 이 문구부터 고쳐야 한다.
struct PrivacyNote: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(tr("안심하고 쓰세요", "Your photos stay private"), systemImage: "lock.shield.fill").font(.headline).foregroundStyle(.green)
            Text(tr("이 앱은 사진이나 개인정보를 외부로 보내거나 다른 사람에게 공유하지 않습니다.", "This app never sends your photos or personal information anywhere or shares them with anyone."))
            Text(tr("사진과 채팅방 이름은 고르신 보관 위치와 이 Mac의 앱 설정에만 저장됩니다. 사진이 밖으로 나가는 때는 직접 “전달”이나 “복사”로 보내실 때뿐입니다.", "Photos and chat names are kept only in the library location you chose and in this Mac's app settings. Photos leave only when you send them yourself with “Share” or “Copy”."))
                .foregroundStyle(.secondary)
            Text(tr("인터넷에는 GitHub에서 새 버전을 확인하고 받을 때만 연결합니다. 이때도 사진이나 채팅방 정보는 보내지 않으며, 자동 확인은 왼쪽 아래 설정에서 끌 수 있습니다.", "The app goes online only to check for and download new versions from GitHub. It never sends photos or chat details, and you can turn this off in Settings at the bottom left."))
                .foregroundStyle(.secondary)
            Text(tr("보관 위치를 iCloud Drive 같은 동기화 폴더로 고르면 그 서비스가 사진을 올릴 수 있습니다.", "If you choose a synced folder such as iCloud Drive as the location, that service may upload the photos.")).font(.caption).foregroundStyle(.secondary)
        }.font(.callout).fixedSize(horizontal: false, vertical: true)
    }
}

/// 왼쪽 목록 맨 아래에 늘 보이는 한 줄. 누르면 자세한 안내가 뜬다.
struct PrivacyLink: View {
    @State private var open = false
    var body: some View {
        Button { open = true } label: {
            Label(tr("사진을 외부로 보내지 않습니다", "Photos are never sent anywhere"), systemImage: "lock.fill").font(.caption).foregroundStyle(.secondary).contentShape(Rectangle())
        }.buttonStyle(.plain).help(tr("개인정보 안내 보기", "About your privacy"))
            .popover(isPresented: $open, arrowEdge: .trailing) { PrivacyNote().padding(16).frame(width: 330).solidSurface() }
    }
}
