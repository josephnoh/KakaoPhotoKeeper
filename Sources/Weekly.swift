import SwiftUI
import ServiceManagement

/// 어떤 방을 저장할지, 어디까지 저장했는지에 대한 기록
enum Plan {
    private static let store = UserDefaults.standard
    static var choices: [String: Bool] {
        get { store.dictionary(forKey: "choices") as? [String: Bool] ?? [:] }
        set { store.set(newValue, forKey: "choices") }
    }
    static var finished: [String: Date] {
        get { store.dictionary(forKey: "finished") as? [String: Date] ?? [:] }
        set { store.set(newValue, forKey: "finished") }
    }
    /// 빠짐없이 훑은 때(받지 못한 사진이 있어도 기록). 다음에 새로 나온 사진의 날짜를 좁히는 데 쓴다.
    static var scanned: [String: Date] {
        get { store.dictionary(forKey: "scanned") as? [String: Date] ?? [:] }
        set { store.set(newValue, forKey: "scanned") }
    }
    /// 직접 고른 적이 있으면 그 선택을, 아니면 단체방과 친구와의 방만 고른다.
    static func wanted(_ r: Room) -> Bool { choices[r.id] ?? r.isPersonal }
    /// 마지막으로 끝까지 저장한 날보다 뒤에 대화가 없으면 새로 저장할 것이 없다.
    static func upToDate(_ r: Room) -> Bool {
        guard let d = finished[r.id] else { return false }
        return r.lastChat < Calendar.current.startOfDay(for: d)
    }
}

/// 일주일에 한 번, 자리를 비운 사이에 새 사진을 저장한다.
final class Weekly: ObservableObject {
    static let period: TimeInterval = 7 * 86400
    static let idleNeeded: TimeInterval = 180
    let library: Library
    let saver: AutoSaver
    @Published private(set) var on: Bool
    @Published private(set) var last: Date?
    @Published private(set) var note = ""
    private var retryAfter = Date.distantPast
    private var timer: Timer?
    private let store = UserDefaults.standard

    init(library: Library, saver: AutoSaver) {
        self.library = library; self.saver = saver
        on = store.bool(forKey: "weekly")
        last = store.object(forKey: "lastRun") as? Date
        let t = Timer(timeInterval: 300, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 60
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    var next: Date { last.map { $0.addingTimeInterval(Self.period) } ?? Date() }

    /// 켜면 로그인할 때 메뉴 막대에 자동으로 뜨도록 등록하고, 끄면 등록을 지운다.
    func set(_ value: Bool) {
        note = ""
        do { if value { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
        catch { if value { note = tr("로그인할 때 자동 실행을 등록하지 못했습니다. 재시동하면 앱을 직접 열어 주세요.", "Couldn't set the app to open at login. After a restart, open it yourself.") } }
        on = value; store.set(value, forKey: "weekly")
    }

    static func shouldRun(on: Bool, now: Date, next: Date, retryAfter: Date, busy: Bool, idle: TimeInterval) -> Bool {
        on && !busy && now >= next && now >= retryAfter && idle >= idleNeeded
    }

    private func tick() {
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        guard Self.shouldRun(on: on, now: Date(), next: next, retryAfter: retryAfter, busy: saver.running, idle: idle) else { return }
        runNow()
    }

    /// 방 목록을 새로 읽고, 고른 방 가운데 새 대화가 있는 방을 저장한다.
    func runNow() {
        guard !saver.running else { return }
        guard library.active else { return failed(tr("보관함을 열어 저장 위치를 먼저 골라 주세요.", "Open the library and choose a location first.")) }
        guard Permission.state == .ready else { return failed(tr("카카오톡 권한이 필요합니다. 보관함을 열어 카카오톡을 “항상”으로 허용해 주세요.", "KakaoTalk access is needed. Open the library and set KakaoTalk to “Always”.")) }
        note = ""
        saver.loadRooms { ok in
            guard ok else { return self.failed(self.saver.status) }
            self.save(self.saver.rooms.filter { Plan.wanted($0) && !Plan.upToDate($0) })
        }
    }

    /// restore: 지운 사진도 다시 받는다. 이미 끝까지 저장한 방도 처음부터 다시 훑어야 찾을 수 있다.
    func save(_ rooms: [Room], restore: Bool = false) {
        note = ""
        let since = Plan.finished.merging(Plan.scanned) { max($0, $1) }
        var met: [String: Bool] = [:]
        saver.save(rooms, maxPages: Paths.maxPages, finished: restore ? [] : Set(Plan.finished.keys),
                   ingest: { files, r, month in
                       self.library.ingest(files, room: r.name, month: month, since: since[r.id], until: min(r.lastChat, Date()), restore: restore,
                                           metKnown: &met[r.id, default: false])
                   },
                   done: { r, complete in
                       guard Paths.maxPages >= 200 else { return }   // 시험 실행은 끝까지 저장한 것이 아니다
                       Plan.scanned[r.id] = Date()
                       if complete { Plan.finished[r.id] = Date() }
                   },
                   ended: { ok in
                       guard ok else { return self.failed(self.saver.status) }
                       self.last = Date()
                       if Paths.maxPages >= 200 { self.store.set(self.last, forKey: "lastRun") }
                   })
    }

    private func failed(_ m: String) {
        note = m; retryAfter = Date().addingTimeInterval(3600)
    }
}

struct MenuContent: View {
    @ObservedObject var weekly: Weekly
    @ObservedObject var saver: AutoSaver
    @ObservedObject var library: Library
    @Environment(\.openWindow) private var openWindow

    private func text(_ d: Date) -> String { d.formatted(.dateTime.locale(Lang.locale).month().day().weekday().hour().minute()) }

    var body: some View {
        if saver.running { Text(saver.status) }
        else if !weekly.note.isEmpty { Text("⚠️ \(weekly.note)") }
        Text(tr("보관 \(library.items.count)개", "\(pl(library.items.count, "saved item"))"))
        Text(tr("마지막 저장: ", "Last save: ") + (weekly.last.map(text) ?? tr("없음", "Never")))
        if weekly.on {
            Text(weekly.next > Date() ? tr("다음 예정: \(text(weekly.next))", "Next: \(text(weekly.next))") : tr("다음 예정: 3분 이상 자리를 비우면 시작", "Next: starts when you're away for 3 minutes"))
        }
        Divider()
        Toggle(tr("매주 자동 저장", "Save every week"), isOn: Binding(get: { weekly.on }, set: { weekly.set($0) }))
        if saver.running && !saver.loading { Button(tr("중지", "Stop")) { saver.cancel() } }
        else if !saver.running { Button(tr("지금 저장", "Save Now")) { weekly.runNow() } }
        Divider()
        Button(tr("보관함 열기", "Open Library")) { openWindow(id: "main"); NSApp.activate() }
        Button(tr("종료", "Quit")) { NSApp.terminate(nil) }
    }
}

/// 방 목록을 읽는 동안 창 전체를 덮어 다른 조작을 막는다.
struct LoadingCover: View {
    private let starting = NSRunningApplication.runningApplications(withBundleIdentifier: AutoSaver.kakaoID).isEmpty
    var body: some View {
        ZStack {
            Rectangle().fill(.regularMaterial)
            VStack(spacing: 18) {
                Image(systemName: "photo.stack").font(.system(size: 64)).foregroundStyle(.tint).symbolEffect(.pulse)
                Text(tr("채팅방 목록을 불러오는 중", "Loading your chats")).font(.title2.bold())
                Text((starting ? tr("카카오톡이 꺼져 있어 먼저 실행합니다. 1분쯤 걸릴 수 있습니다.", "KakaoTalk is closed, so it opens first. This can take about a minute.") : tr("10~20초쯤 걸립니다.", "This takes about 10–20 seconds.")) + tr(" 끝날 때까지 카카오톡과 이 창을 만지지 마세요.", " Don't use KakaoTalk or this window until it finishes.")).foregroundStyle(.secondary)
                ProgressView().progressViewStyle(.linear).frame(width: 260)
            }.padding(24)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        // 로그인할 때 자동으로 켜진 경우에는 창 없이 메뉴 막대에만 둔다.
        let e = NSAppleEventManager.shared().currentAppleEvent
        let login = e?.eventID == AEEventID(kAEOpenApplication)
            && e?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
        if login || CommandLine.arguments.contains("--background") {
            NSApp.setActivationPolicy(.accessory)
            DispatchQueue.main.async { NSApp.windows.filter { $0.identifier?.rawValue.contains("main") == true }.forEach { $0.close() } }
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { false }
}
