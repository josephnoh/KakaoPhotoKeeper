import SwiftUI

/// 개인정보 안내. 이 앱에는 네트워크를 쓰는 코드가 없다. 그런 코드를 넣게 되면 이 문구부터 고쳐야 한다.
struct PrivacyNote: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("안심하고 쓰세요", systemImage: "lock.shield.fill").font(.headline).foregroundStyle(.green)
            Text("이 앱은 사진이나 개인정보를 외부로 보내거나 다른 사람에게 공유하지 않습니다. 인터넷에 연결하는 기능도 없습니다.")
            Text("사진과 채팅방 이름은 고르신 보관 위치와 이 Mac의 앱 설정에만 저장됩니다. 사진이 밖으로 나가는 때는 직접 “전달”이나 “복사”로 보내실 때뿐입니다.")
                .foregroundStyle(.secondary)
            Text("보관 위치를 iCloud Drive 같은 동기화 폴더로 고르면 그 서비스가 사진을 올릴 수 있습니다.").font(.caption).foregroundStyle(.secondary)
        }.font(.callout).fixedSize(horizontal: false, vertical: true)
    }
}

/// 왼쪽 목록 맨 아래에 늘 보이는 한 줄. 누르면 자세한 안내가 뜬다.
struct PrivacyLink: View {
    @State private var open = false
    var body: some View {
        Button { open = true } label: {
            Label("외부로 보내지 않습니다", systemImage: "lock.fill").font(.caption).foregroundStyle(.secondary).contentShape(Rectangle())
        }.buttonStyle(.plain).help("개인정보 안내 보기")
            .popover(isPresented: $open, arrowEdge: .trailing) { PrivacyNote().padding(16).frame(width: 330) }
    }
}
