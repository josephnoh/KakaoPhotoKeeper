import SwiftUI
import Security

/// GitHub에 올라온 새 버전을 찾아 설치한다. 이 앱에서 인터넷에 연결하는 코드는 이 파일뿐이고,
/// 새 버전 번호를 묻고 앱 파일을 받는 것 말고는 아무것도 보내지 않는다.
final class Updater: ObservableObject {
    static let shared = Updater()
    static let page = "https://github.com/josephnoh/KakaoPhotoKeeper/releases"
    private static let api = "https://api.github.com/repos/josephnoh/KakaoPhotoKeeper/releases/latest"
    private static let files = page + "/download"
    /// 배포용 인증서의 지문. 이 인증서로 서명한 앱만 설치한다.
    private static let signer = "1F1478F61D87BD0DE23AA3C2695077A2DBDE653A"
    private static let sizeLimit: Int64 = 200_000_000

    enum State: Equatable { case idle, checking, latest, found(String), installing, failed(String) }
    @Published private(set) var state = State.idle
    @Published var auto: Bool { didSet { store.set(auto, forKey: "autoUpdate"); if auto { tick() } } }
    /// 지금 앱을 껐다 켜도 되는지. 사진을 저장하는 중이면 안 된다.
    var busy: () -> Bool = { false }
    private let store = UserDefaults.standard
    private var timer: Timer?
    private var tried: String?   // 저절로 설치하려다 실패한 버전은 되풀이하지 않는다

    static func info(_ k: String) -> String { Bundle.main.object(forInfoDictionaryKey: k) as? String ?? "?" }
    static let version = info("CFBundleShortVersionString"), build = info("CFBundleVersion")

    private init() {
        auto = UserDefaults.standard.object(forKey: "autoUpdate") as? Bool ?? true
    }

    /// 켜고 10초 뒤, 그 뒤로는 하루에 한 번 확인한다.
    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 600, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 60
        RunLoop.main.add(t, forMode: .common); timer = t
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { self.tick(launch: true) }
    }

    private func tick(launch: Bool = false) {
        guard auto else { return }
        if case .found(let v) = state { return installQuietly(v) }
        guard state != .checking, state != .installing else { return }
        let last = store.object(forKey: "updateChecked") as? Date ?? .distantPast
        if launch || Date().timeIntervalSince(last) > 86400 { check(quiet: true) }
    }

    /// 창을 닫아 두고 자리를 비운 때에만 저절로 설치한다. 창이 열려 있으면 버튼으로 알리기만 한다.
    private func installQuietly(_ v: String) {
        let open = NSApp.windows.contains { $0.isVisible && $0.canBecomeMain }
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        guard !open, !busy(), idle >= Weekly.idleNeeded, tried != v else { return }
        tried = v; install(v, quiet: true)
    }

    func check(quiet: Bool = false) {
        guard state != .checking, state != .installing else { return }
        state = .checking
        Task { @MainActor in
            do {
                let v = try await Self.latest()
                store.set(Date(), forKey: "updateChecked")
                state = Self.newer(v, than: Self.version) ? .found(v) : .latest
                if quiet, state == .found(v) { installQuietly(v) }
            } catch { state = quiet ? .idle : .failed(tr("새 버전을 확인하지 못했습니다. 인터넷 연결을 확인해 주세요.", "Couldn't check for updates. Check your internet connection.")) }
        }
    }

    func install(_ v: String, quiet: Bool = false) {
        guard state != .installing, !busy() else { return }
        state = .installing
        Task { @MainActor in
            do {
                let old = Bundle.main.bundleURL
                let new = try await Self.fetch(v, beside: old)
                defer { try? FileManager.default.removeItem(at: new.deletingLastPathComponent()) }
                // 받는 동안 저장을 시작했으면 끝난 뒤로 미룬다.
                guard !busy() else { tried = nil; state = .found(v); return }
                try Self.swap(old, new)
                Self.relaunch(old, background: quiet)
            } catch {
                state = .failed((error as? Problem)?.text ?? (error is URLError ? tr("새 버전을 받지 못했습니다. 잠시 뒤 다시 시도해 주세요.", "Couldn't download the new version. Try again later.") : nil) ?? tr("업데이트하지 못했습니다: \(error.localizedDescription)", "Couldn't update: \(error.localizedDescription)"))
            }
        }
    }

    // MARK: 확인하고 받기

    struct Problem: Error { var text: String }

    static func parts(_ v: String) -> [Int]? {
        guard v.range(of: #"^\d{1,4}(\.\d{1,4}){1,2}$"#, options: .regularExpression) != nil else { return nil }
        return v.split(separator: ".").compactMap { Int($0) }
    }
    static func newer(_ a: String, than b: String) -> Bool {
        guard let x = parts(a), let y = parts(b) else { return false }
        for i in 0..<3 {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    private static func session() -> URLSession {
        let c = URLSessionConfiguration.ephemeral   // 쿠키와 기록을 남기지 않는다
        c.httpAdditionalHeaders = ["User-Agent": "KakaoPhotoKeeper"]
        c.timeoutIntervalForRequest = 30
        return URLSession(configuration: c)
    }
    private static func latest() async throws -> String {
        struct Release: Decodable { var tag_name: String }
        let s = session(); defer { s.finishTasksAndInvalidate() }
        let (d, r) = try await s.data(from: URL(string: api)!)
        if let h = r as? HTTPURLResponse, h.statusCode != 200 { throw URLError(.badServerResponse) }
        let tag = try JSONDecoder().decode(Release.self, from: d).tag_name, v = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard parts(v) != nil else { throw URLError(.cannotParseResponse) }
        return v
    }

    /// 새 앱을 받아 검사한 뒤, 지금 앱 옆의 임시 폴더에 둔다.
    private static func fetch(_ v: String, beside old: URL) async throws -> URL {
        let fm = FileManager.default, parent = old.deletingLastPathComponent()
        guard !old.path.contains("/AppTranslocation/"), !old.path.hasPrefix("/Volumes/"), fm.isWritableFile(atPath: parent.path) else {
            throw Problem(text: tr("앱을 응용 프로그램 폴더로 옮긴 뒤 다시 업데이트해 주세요.", "Move the app to the Applications folder, then update again."))
        }
        let s = session(); defer { s.finishTasksAndInvalidate() }
        let (file, r) = try await s.download(from: URL(string: "\(files)/v\(v)/KakaoPhotoKeeper.dmg")!)
        defer { try? fm.removeItem(at: file) }
        if let h = r as? HTTPURLResponse, h.statusCode != 200 { throw URLError(.badServerResponse) }
        guard let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < sizeLimit else { throw URLError(.dataLengthExceedsMaximum) }
        let mount = fm.temporaryDirectory.appendingPathComponent("kpk-\(UUID().uuidString)", isDirectory: true)
        let stage = parent.appendingPathComponent(".kpk-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            try await run("/usr/bin/hdiutil", ["attach", "-quiet", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", mount.path, file.path])
            let new = stage.appendingPathComponent(old.lastPathComponent, isDirectory: true)
            var copied: Error?
            do {
                let apps = try fm.contentsOfDirectory(at: mount, includingPropertiesForKeys: nil).filter { $0.pathExtension == "app" }
                guard apps.count == 1 else { throw URLError(.cannotParseResponse) }
                try await run("/usr/bin/ditto", ["--norsrc", "--noextattr", apps[0].path, new.path])
            } catch { copied = error }
            try? await run("/usr/bin/hdiutil", ["detach", "-quiet", "-force", mount.path])
            try? fm.removeItem(at: mount)
            if let copied { throw copied }
            try verify(new, version: v)   // 복사를 마친 파일을 검사해야 그 뒤에 바뀔 틈이 없다
            return new
        } catch { try? fm.removeItem(at: stage); throw error }
    }

    /// 배포용 인증서의 서명이 온전하고, 이 앱의 더 새로운 버전일 때만 통과한다.
    static func verify(_ app: URL, version v: String) throws {
        let bad = Problem(text: tr("받은 파일이 이 앱의 정식 업데이트가 아니어서 설치하지 않았습니다.", "The downloaded file isn't a genuine update for this app, so it wasn't installed."))
        guard let id = Bundle.main.bundleIdentifier else { throw bad }
        var code: SecStaticCode?, need: SecRequirement?
        let flags = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode)
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString("identifier \"\(id)\" and certificate leaf = H\"\(signer)\"" as CFString, [], &need) == errSecSuccess, let need,
              SecStaticCodeCheckValidity(code, flags, need) == errSecSuccess,
              let i = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              i["CFBundleShortVersionString"] as? String == v, newer(v, than: version) else { throw bad }
        let min = (i["LSMinimumSystemVersion"] as? String ?? "0").split(separator: ".").compactMap { Int($0) }
        guard ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: min.first ?? 0, minorVersion: min.count > 1 ? min[1] : 0, patchVersion: 0)) else {
            throw Problem(text: tr("새 버전을 쓰려면 macOS를 먼저 업데이트해야 합니다.", "Update macOS first to use the new version."))
        }
    }

    /// 새 앱을 제자리에 넣는다. 넣지 못하면 옛 앱을 되돌린다.
    private static func swap(_ old: URL, _ new: URL) throws {
        let fm = FileManager.default, aside = new.deletingLastPathComponent().appendingPathComponent("old.app", isDirectory: true)
        try fm.moveItem(at: old, to: aside)
        do { try fm.moveItem(at: new, to: old) } catch { try? fm.moveItem(at: aside, to: old); throw error }
    }

    /// 이 앱이 완전히 꺼진 뒤 새 앱을 연다.
    private static func relaunch(_ app: URL, background: Bool) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; if [ \"$3\" = 1 ]; then open -g \"$2\" --args --background; else open \"$2\"; fi",
                       "sh", "\(ProcessInfo.processInfo.processIdentifier)", app.path, background ? "1" : "0"]
        try? p.run()
        // 임시 폴더를 지우는 defer 가 먼저 끝나도록 한 박자 늦게 끈다.
        DispatchQueue.main.async { NSApp.terminate(nil) }
    }

    private static func run(_ tool: String, _ args: [String]) async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: tool); p.arguments = args
            p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
            p.terminationHandler = { $0.terminationStatus == 0 ? c.resume() : c.resume(throwing: URLError(.cannotOpenFile)) }
            do { try p.run() } catch { p.terminationHandler = nil; c.resume(throwing: error) }
        }
    }
}

/// 왼쪽 맨 아래: 설정(테마, 업데이트)과 언어
struct AboutRow: View {
    @ObservedObject private var updater = Updater.shared
    let busy: Bool
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if case .found(let v) = updater.state {
                Button { updater.install(v) } label: {
                    Label(tr("새 버전 \(v) 설치", "Install version \(v)"), systemImage: "arrow.down.circle.fill").font(.callout.weight(.semibold)).frame(maxWidth: .infinity)
                }.controlSize(.large).disabled(busy)
                    .help(busy ? tr("사진 저장이 끝나면 설치할 수 있습니다", "You can install after saving finishes") : tr("설치하고 앱을 다시 엽니다", "Installs and reopens the app"))
            } else if updater.state == .installing {
                HStack { ProgressView().controlSize(.small); Text(tr("새 버전을 설치하는 중…", "Installing the new version…")).font(.caption) }
            }
            HStack {
                Button { open = true } label: {
                    Label(tr("설정 · 버전 \(Updater.version)", "Settings · \(Updater.version)"), systemImage: "gearshape").font(.caption).foregroundStyle(.secondary).contentShape(Rectangle())
                }.buttonStyle(.plain).help(tr("테마와 업데이트 설정", "Theme and updates"))
                    .popover(isPresented: $open, arrowEdge: .trailing) { UpdatePanel(busy: busy).padding(16).frame(width: 320).solidSurface() }
                Spacer()
                LanguageMenu()
            }
        }
    }
}

struct UpdatePanel: View {
    @ObservedObject private var updater = Updater.shared
    let busy: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(tr("화면 테마", "Theme")).font(.headline)
                Spacer()
                ThemePicker()
            }
            Divider()
            Text(tr("업데이트", "Updates")).font(.headline)
            Text(tr("버전 \(Updater.version) (빌드 \(Updater.build))", "Version \(Updater.version) (build \(Updater.build))")).foregroundStyle(.secondary)
            HStack {
                switch updater.state {
                case .idle: EmptyView()
                case .checking: ProgressView().controlSize(.small); Text(tr("확인하는 중…", "Checking…"))
                case .latest: Label(tr("최신 버전입니다", "You're up to date"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                case .found(let v): Text(tr("새 버전 \(v)이 있습니다", "Version \(v) is available")); Button(tr("설치", "Install")) { updater.install(v) }.disabled(busy)
                case .installing: ProgressView().controlSize(.small); Text(tr("설치하는 중…", "Installing…"))
                case .failed(let m): Text(m).foregroundStyle(.red)
                }
            }.frame(minHeight: 22) // 결과가 나타날 때 위의 테마 버튼이 밀리지 않게 자리를 잡아 둔다
            HStack {
                Button(tr("업데이트 확인", "Check for Updates")) { updater.check() }.disabled(updater.state == .checking || updater.state == .installing)
                Link(tr("바뀐 점 보기", "Release Notes"), destination: URL(string: "https://github.com/josephnoh/KakaoPhotoKeeper/blob/main/CHANGELOG.md")!)
            }
            Toggle(tr("자동으로 업데이트", "Update automatically"), isOn: $updater.auto)
            Text(tr("하루에 한 번 GitHub에서 새 버전을 확인합니다. 창을 닫아 두고 자리를 비우면 저절로 설치하고, 창이 열려 있으면 설치 버튼을 보여줍니다.", "Checks GitHub once a day. Installs by itself when the window is closed and you're away; otherwise shows an install button."))
                .font(.caption).foregroundStyle(.secondary)
            Divider()
            Link(destination: Invite.guidePage) { Label(tr("처음 쓰는 방법 보기", "How to use this app"), systemImage: "questionmark.circle") }
        }.font(.callout).fixedSize(horizontal: false, vertical: true)
    }
}

struct LanguageMenu: View {
    @AppStorage(Lang.key) private var language = ""
    var body: some View {
        Menu {
            Picker(tr("언어", "Language"), selection: Binding(get: { language }, set: { Lang.set($0) })) {
                Text(tr("Mac 언어에 맞추기", "Same as Mac")).tag("")
                Text(verbatim: "한국어").tag("ko")
                Text(verbatim: "English").tag("en")
            }.pickerStyle(.inline).labelsHidden()
        } label: { Label(Lang.english ? "English" : "한국어", systemImage: "globe").font(.caption) }
            .menuStyle(.borderlessButton).fixedSize().help(tr("언어 바꾸기", "Change language"))
    }
}
