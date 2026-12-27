import SwiftUI
import ApplicationServices
import Combine

/// 손쉬운 사용 권한이 실제로 카카오톡에 통하는지 확인한다. 권한은 macOS 규칙상 사용자가 직접 켜야 한다.
enum Permission {
    enum State { case missing, kakaoNotAllowed, ready }
    /// 시험용: --no-permission-for 초 동안 권한이 없는 것처럼 보인다.
    private static let pretendUntil: Date = {
        let a = CommandLine.arguments
        guard let i = a.firstIndex(of: "--no-permission-for"), i + 1 < a.count, let s = Double(a[i + 1]) else { return .distantPast }
        return Date().addingTimeInterval(s)
    }()

    static var state: State {
        guard Date() >= pretendUntil, AXIsProcessTrusted() else { return .missing }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.kakao.KakaoTalkMac").first else { return .ready }
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(ax, 1)
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(ax, kAXRoleAttribute as CFString, &v) == .apiDisabled ? .kakaoNotAllowed : .ready
    }

    static func openSettings() {
        _ = AutoSaver.requestPermission()   // 목록에 이 앱을 올린다
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") { NSWorkspace.shared.open(u) }
    }
}

enum Folder {
    static func pick(start: URL, message: String) -> URL? {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
        p.directoryURL = start; p.message = message; p.prompt = tr("선택", "Select")
        return p.runModal() == .OK ? p.url : nil
    }
}

/// 처음 시작할 때: 저장 위치 → 카카오톡 권한(필요할 때만) → 방 불러오기
struct SetupView: View {
    enum Step: Int { case place, permission }
    @ObservedObject var library: Library
    @State var step: Step
    var onPlaced: () -> Void = {}
    var onReady: () -> Void
    @State private var target: URL?
    @State private var problem = ""
    @State private var state = Permission.State.missing
    @Environment(\.dismiss) private var dismiss
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var place: URL { target ?? library.root }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 6) {
                ForEach(Array([tr("저장 위치", "Location"), tr("카카오톡 권한", "KakaoTalk access"), tr("채팅방 불러오기", "Load chats")].enumerated()), id: \.offset) { n, t in
                    if n > 0 { Image(systemName: "chevron.right").foregroundStyle(.tertiary) }
                    Text("\(n + 1). \(t)").fontWeight(n == step.rawValue ? .bold : .regular)
                        .foregroundStyle(n == step.rawValue ? Color.accentColor : .secondary)
                }
                Spacer()
                LanguageMenu()
            }.font(.caption)
            if step == .place { placeStep } else { permissionStep }
        }
        .padding(20).frame(width: 480)
        .interactiveDismissDisabled(step == .place)
        .onReceive(tick) { _ in
            guard step == .permission else { return }
            state = Permission.state
            if state == .ready { onReady() }
        }
    }

    @ViewBuilder private var placeStep: some View {
        Text(tr("사진을 어디에 보관할까요?", "Where should photos be kept?")).font(.title3.bold())
        HStack {
            Image(systemName: "folder.fill").font(.title2).foregroundStyle(.tint)
            Text(Paths.short(place)).lineLimit(2).truncationMode(.middle).textSelection(.enabled)
            Spacer()
            Button(tr("다른 위치…", "Other…")) {
                if let u = Folder.pick(start: place.deletingLastPathComponent(), message: tr("보관함을 둘 위치를 고르세요.", "Choose where to keep the library.")) { target = Library.place(in: u); problem = "" }
            }
        }.padding(12).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        Text(library.items.isEmpty ? tr("나중에 자동 저장 화면에서 바꿀 수 있습니다.", "You can change this later in Save Recent Photos.")
             : place == library.root ? tr("이미 보관한 사진 \(library.items.count)개가 여기에 있습니다.", "\(pl(library.items.count, "saved item")) already here.")
             : tr("이미 보관한 사진 \(library.items.count)개도 새 위치로 옮깁니다.", "\(pl(library.items.count, "saved item")) will move to the new location."))
            .font(.callout).foregroundStyle(.secondary)
        PrivacyNote().padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(.green.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
        if !problem.isEmpty { Text(problem).font(.callout).foregroundStyle(.red) }
        HStack {
            Spacer()
            Button(tr("다음", "Next")) { confirm() }.keyboardShortcut(.defaultAction)
        }
    }

    @ViewBuilder private var permissionStep: some View {
        Text(tr("카카오톡 권한이 필요합니다", "KakaoTalk access is needed")).font(.title3.bold())
        Text(tr("서랍의 사진을 대신 골라 저장하려면 이 앱이 카카오톡을 조작할 수 있어야 합니다. 카카오톡을 “항상”으로 허용해 두면 다시 묻지 않습니다.", "To pick and save photos for you, this app needs to control KakaoTalk. Set KakaoTalk to “Always” and macOS won't ask again."))
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("1. 아래 버튼으로 권한 설정을 엽니다.", "1. Open the settings with the button below."))
            Text(tr("2. 목록에서 톡사진보관함을 고르고, 제어할 앱으로 카카오톡만 추가합니다.", "2. Select 톡사진보관함 (this app) in the list and add only KakaoTalk as an app to control."))
            Text(tr("3. 카카오톡 옆의 메뉴를 “항상”으로 바꿉니다.", "3. Change the menu next to KakaoTalk to “Always”.")).bold()
        }.fixedSize(horizontal: false, vertical: true)
        Label(tr("“내일까지 허용”을 누르면 바로 쓸 수 있지만 기한이 지나면 다시 묻습니다. 매주 자동 저장하려면 “항상”으로 바꿔 주세요.", "“Allow Until Tomorrow” works right away but macOS asks again later. For the weekly auto save, choose “Always”."), systemImage: "clock.badge.exclamationmark")
            .font(.callout).fixedSize(horizontal: false, vertical: true)
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
        Text(tr("“Mac 전체 및 모든 앱 제어”는 켜지 않아도 됩니다.", "You don't need “Control Your Entire Mac and All Apps”.")).font(.callout).foregroundStyle(.secondary)
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(state == .kakaoNotAllowed ? tr("권한은 켜졌지만 카카오톡이 빠져 있습니다. 카카오톡을 추가해 주세요.", "Access is on, but KakaoTalk is missing. Please add KakaoTalk.")
                                           : tr("허용되면 자동으로 채팅방을 불러옵니다.", "Your chats load automatically once access is allowed.")).font(.callout)
        }
        HStack {
            Spacer()
            Button(tr("나중에", "Later")) { dismiss() }
            Button(tr("설정 열기", "Open Settings")) { Permission.openSettings() }.keyboardShortcut(.defaultAction)
        }
    }

    private func confirm() {
        do {
            try library.settle(at: place)
            Paths.remember(library.root)
            onPlaced()
            if Permission.state == .ready { onReady() } else { step = .permission }
        } catch { problem = error.localizedDescription }
    }
}
