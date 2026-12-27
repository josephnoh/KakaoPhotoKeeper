import SwiftUI

/// 사진을 다른 앱으로 전달한다. 받는 사람을 고르고 보내는 일은 각 앱의 전달 창에서 사용자가 직접 한다.
final class Sharer: NSObject, ObservableObject, NSSharingServiceDelegate {
    static let shared = Sharer()
    @Published var note: String?
    private var active: NSSharingService?
    private weak var window: NSWindow?

    enum Target: String, CaseIterable, Identifiable {
        case kakao = "카카오톡", message = "메시지", mail = "메일", airdrop = "AirDrop"
        var id: String { rawValue }
        var title: String {
            switch self { case .kakao: tr("카카오톡", "KakaoTalk"); case .message: tr("메시지", "Messages"); case .mail: tr("메일", "Mail"); case .airdrop: rawValue }
        }
        var bundle: String? {
            switch self {
            case .kakao: return AutoSaver.kakaoID
            case .message: return "com.apple.MobileSMS"
            case .mail: return "com.apple.mail"
            case .airdrop: return nil
            }
        }
        func service(_ urls: [Any]) -> NSSharingService? {
            switch self {
            case .kakao: return Self.find(urls) { $0.contains("KakaoTalk") || $0.contains("카카오톡") }
            case .message: return NSSharingService(named: .composeMessage)
            case .mail: return NSSharingService(named: .composeEmail)
            case .airdrop: return NSSharingService(named: .sendViaAirDrop)
            }
        }
        /// 앱이 제공하는 공유 확장은 이름으로만 찾을 수 있다.
        private static func find(_ urls: [Any], _ match: (String) -> Bool) -> NSSharingService? {
            NSSharingService.sharingServices(forItems: urls).first { match($0.title) }
        }
        var icon: NSImage? {
            guard let bundle, let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return nil }
            return NSWorkspace.shared.icon(forFile: u.path)
        }
    }

    func send(_ urls: [Any], to t: Target, from w: NSWindow?, subject: String? = nil) {
        guard let s = t.service(urls), s.canPerform(withItems: urls) else {
            note = t == .kakao ? tr("카카오톡 공유를 찾지 못했습니다. 시스템 설정의 공유 확장에서 카카오톡을 켜거나, 복사한 뒤 채팅창에 붙여넣어 주세요.", "KakaoTalk sharing wasn't found. Turn on KakaoTalk under sharing extensions in System Settings, or copy and paste into the chat.")
                               : tr("\(t.title)로 보낼 수 없습니다.", "\(t.title) can't send this.")
            return
        }
        if let subject { s.subject = subject }
        window = w; active = s; s.delegate = self
        s.perform(withItems: urls)
    }

    func copy(_ urls: [URL]) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(urls as [NSURL])
        note = tr("\(urls.count)개를 복사했습니다. 보낼 곳에서 ⌘V로 붙여넣으세요.", "Copied \(pl(urls.count, "item")). Paste with ⌘V where you want to send it.")
    }

    func sharingService(_ s: NSSharingService, sourceWindowForShareItems items: [Any], sharingContentScope: UnsafeMutablePointer<NSSharingService.SharingContentScope>) -> NSWindow? { window }
    func sharingService(_ s: NSSharingService, didShareItems items: [Any]) { active = nil }
    func sharingService(_ s: NSSharingService, didFailToShareItems items: [Any], error: Error) {
        active = nil
        if (error as NSError).code != NSUserCancelledError { note = tr("전달하지 못했습니다: \(error.localizedDescription)", "Couldn't share: \(error.localizedDescription)") }
    }
}

/// 누르면 보낼 앱을 고르는 전달 버튼
struct ShareButton: View {
    let urls: [URL]
    @State private var open = false
    @State private var anchor = Anchor()
    final class Anchor { weak var view: NSView? }

    var body: some View {
        Button { open = true } label: { Label(tr("전달", "Share"), systemImage: "paperplane.fill") }
            .buttonStyle(.borderedProminent).disabled(urls.isEmpty)
            .help(tr("카카오톡, 메시지 등으로 전달", "Share with KakaoTalk, Messages and more"))
            .background(AnchorView(anchor: anchor))
            .popover(isPresented: $open, arrowEdge: .bottom) { ShareMenu(count: urls.count, pick: pick, copy: { close { Sharer.shared.copy(urls) } }, more: more).solidSurface() }
    }

    /// 팝오버가 닫힌 뒤에 열어야 전달 창이 가려지지 않는다.
    private func close(_ then: @escaping () -> Void) {
        open = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: then)
    }
    private func pick(_ t: Sharer.Target) { close { Sharer.shared.send(urls, to: t, from: anchor.view?.window) } }
    private func more() {
        close {
            guard let v = anchor.view else { return }
            NSSharingServicePicker(items: urls).show(relativeTo: v.bounds, of: v, preferredEdge: .minY)
        }
    }

    private struct AnchorView: NSViewRepresentable {
        let anchor: Anchor
        func makeNSView(context: Context) -> NSView { let v = NSView(); anchor.view = v; return v }
        func updateNSView(_ v: NSView, context: Context) { anchor.view = v }
    }
}

struct ShareMenu: View {
    let count: Int
    let pick: (Sharer.Target) -> Void
    let copy: () -> Void
    let more: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(count == 1 ? tr("이 사진을 어디로 보낼까요?", "Where do you want to send this photo?") : tr("\(count)개를 어디로 보낼까요?", "Where do you want to send \(pl(count, "item"))?")).font(.headline)
            HStack(spacing: 6) {
                ForEach(Sharer.Target.allCases) { t in
                    tile(t.title) { pick(t) } icon: {
                        TargetIcon(target: t)
                    }
                }
            }
            Divider()
            HStack {
                Button(action: copy) { Label(tr("복사", "Copy"), systemImage: "doc.on.doc") }.help(tr("복사해서 채팅창이나 다른 앱에 붙여넣기", "Copy to paste into a chat or another app"))
                Spacer()
                Button(action: more) { Label(tr("다른 앱…", "More Apps…"), systemImage: "ellipsis.circle") }
            }
        }.padding(16).frame(width: 340)
    }
    private func tile(_ name: String, _ act: @escaping () -> Void, @ViewBuilder icon: () -> some View) -> some View {
        Button(action: act) {
            VStack(spacing: 6) { icon().frame(width: 44, height: 44); Text(name).font(.caption) }
                .frame(width: 72, height: 78).contentShape(Rectangle())
        }.buttonStyle(HoverTile())
    }
}

struct TargetIcon: View {
    let target: Sharer.Target
    var body: some View {
        if let i = target.icon { Image(nsImage: i).resizable() }
        else { Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 26)).foregroundStyle(.blue) }
    }
}

struct HoverTile: ButtonStyle {
    @State private var over = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label.background(.primary.opacity(c.isPressed ? 0.16 : over ? 0.09 : 0), in: RoundedRectangle(cornerRadius: 10)).onHover { over = $0 }
    }
}
