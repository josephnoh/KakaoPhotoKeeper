import SwiftUI

/// 친구에게 이 앱의 주소를 보낸다. 받는 사람을 고르고 보내는 일은 각 앱의 창에서 사용자가 직접 한다.
enum Invite {
    static let url = URL(string: "https://github.com/josephnoh/KakaoPhotoKeeper")!
    static let guide = URL(string: "https://josephnoh.github.io/KakaoPhotoKeeper/")!
    static var guidePage: URL { Lang.english ? guide.appendingPathComponent("en.html") : guide }
    static var text: String {
        tr("카카오톡 사진이 만료되기 전에 Mac에 모아 두는 무료 앱이에요. 톡사진보관함", "KakaoPhotoKeeper: a free Mac app that saves your KakaoTalk photos before they expire.")
    }
    /// 메시지와 메일은 소개 글과 주소를 함께 받고, 나머지는 주소만 받는다.
    static func items(_ t: Sharer.Target) -> [Any] { t == .message || t == .mail ? [text, url] : [url] }

    static func send(_ t: Sharer.Target) { Sharer.shared.send(items(t), to: t, from: nil, subject: tr("톡사진보관함", "KakaoPhotoKeeper")) }
    static func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("\(text)\n\(url.absoluteString)", forType: .string)
        Sharer.shared.note = tr("앱 주소를 복사했습니다. 보낼 곳에서 ⌘V로 붙여넣으세요.", "Copied the app's link. Paste with ⌘V where you want to send it.")
    }
}

struct InviteTiles: View {
    let done: (@escaping () -> Void) -> Void   // 창을 닫은 뒤에 실행한다
    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 2) {
                ForEach(Sharer.Target.allCases) { t in
                    Button { done { Invite.send(t) } } label: {
                        VStack(spacing: 4) { TargetIcon(target: t).frame(width: 34, height: 34); Text(t.title).font(.caption).lineLimit(1) }
                            .frame(maxWidth: .infinity).padding(.vertical, 7).contentShape(Rectangle())
                    }.buttonStyle(HoverTile())
                }
            }
            Button { done { Invite.copy() } } label: { Label(tr("주소 복사", "Copy Link"), systemImage: "link").frame(maxWidth: .infinity) }.controlSize(.large)
        }
    }
}

/// 창 위쪽의 "친구에게 공유하기" 버튼
struct InviteButton: View {
    @State private var open = false
    var body: some View {
        Button { open = true } label: { Label(tr("친구에게 공유하기", "Share with Friends"), systemImage: "gift") }
            .help(tr("친구에게 이 앱 알려주기", "Tell a friend about this app"))
            .popover(isPresented: $open, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(tr("친구에게 이 앱 공유하기", "Share this app with a friend")).font(.headline)
                    Text(tr("앱을 내려받는 주소만 보냅니다. 내 사진은 보내지 않습니다.", "Sends only the download page. Your photos aren't included.")).font(.caption).foregroundStyle(.secondary)
                    InviteTiles { act in open = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: act) }
                }.padding(16).frame(width: 330).solidSurface()
            }
    }
}
