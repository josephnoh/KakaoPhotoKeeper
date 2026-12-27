import SwiftUI
import QuickLookThumbnailing

@main
struct Main {
    static func main() {
        // 검증용: --scan-once 는 창 없이 한 번 가져오고 결과만 출력한다.
        if CommandLine.arguments.contains("--scan-once") {
            let l = Library(source: Paths.source, root: Paths.root)
            let n = l.scan(settle: 0)
            print("added=\(n) total=\(l.items.count) error=\(l.error ?? "-")")
            exit(l.error == nil ? 0 : 1)
        }
        KeeperApp.main()
    }
}

enum Paths {
    static func arg(_ name: String) -> URL? {
        let a = CommandLine.arguments
        guard let i = a.firstIndex(of: name), i + 1 < a.count else { return nil }
        return URL(fileURLWithPath: a[i + 1], isDirectory: true)
    }
    /// 시험용: 방마다 내려갈 화면 수를 줄인다.
    static let maxPages: Int = {
        let a = CommandLine.arguments
        guard let i = a.firstIndex(of: "--max-pages"), i + 1 < a.count, let n = Int(a[i + 1]) else { return 200 }
        return n
    }()
    static let home = FileManager.default.homeDirectoryForCurrentUser
    /// 카카오톡이 파일을 저장하는 폴더
    static var source = arg("--source") ?? UserDefaults.standard.string(forKey: "source").map { URL(fileURLWithPath: $0, isDirectory: true) }
        ?? downloads
    static let downloads = arg("--downloads") ?? home.appendingPathComponent("Downloads", isDirectory: true)
    /// 받은 파일을 찾아볼 폴더: 지정한 폴더, 그다음 기본 다운로드 폴더
    static var sources: [URL] { source.standardizedFileURL.path == downloads.standardizedFileURL.path ? [source] : [source, downloads] }
    static func use(_ dir: URL) {
        source = dir
        if arg("--source") == nil { UserDefaults.standard.set(dir.path, forKey: "source") }
    }
    static let root = arg("--library") ?? UserDefaults.standard.string(forKey: "library").map { URL(fileURLWithPath: $0, isDirectory: true) }
        ?? home.appendingPathComponent("Pictures/\(Library.folderName)", isDirectory: true)
    /// 저장 위치를 고른 적이 있는지. --first-run 은 시험용.
    static let chosen = !CommandLine.arguments.contains("--first-run") && (arg("--library") != nil || UserDefaults.standard.string(forKey: "library") != nil)
    static func remember(_ root: URL) {
        if arg("--library") == nil { UserDefaults.standard.set(root.path, forKey: "library") }
    }
    static func short(_ u: URL) -> String { u.path.replacingOccurrences(of: home.path, with: "~") }
}

struct KeeperApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var library: Library
    @StateObject private var saver: AutoSaver
    @StateObject private var weekly: Weekly
    @AppStorage(Lang.key) private var language = ""   // 바뀌면 화면을 새 언어로 다시 그린다

    init() {
        let l = Library.watching(source: Paths.source, root: Paths.root,
                                 active: Paths.chosen || FileManager.default.fileExists(atPath: Paths.root.appendingPathComponent("index.json").path)), s = AutoSaver()
        Updater.shared.busy = { s.running }
        Updater.shared.start()
        _library = StateObject(wrappedValue: l)
        _saver = StateObject(wrappedValue: s)
        _weekly = StateObject(wrappedValue: Weekly(library: l, saver: s))
    }

    var body: some Scene {
        Window(tr("톡사진보관함", "KakaoPhotoKeeper"), id: "main") {
            ContentView(library: library, saver: saver, weekly: weekly).id(language)
                .navigationTitle(tr("톡사진보관함", "KakaoPhotoKeeper"))   // Window 의 제목은 언어를 바꿔도 그대로여서
                .frame(minWidth: 860, minHeight: 600)
                // 창이 있을 때만 Dock 에 보이고, 닫으면 메뉴 막대에만 남는다.
                .onAppear { NSApp.setActivationPolicy(.regular); NSApp.activate() }
                .onDisappear { NSApp.setActivationPolicy(.accessory) }
        }
        .defaultLaunchBehavior(.presented)
        .restorationBehavior(.disabled)
        MenuBarExtra {
            MenuPanel(weekly: weekly, saver: saver, library: library).id(language)
        } label: {
            if saver.running { Image(systemName: "arrow.down.circle.fill") }
            else if !weekly.note.isEmpty { Image(systemName: "exclamationmark.triangle") }
            else { Image(nsImage: MenuIcon.image).accessibilityLabel(tr("톡사진보관함", "KakaoPhotoKeeper")) }
        }
        .menuBarExtraStyle(.window)
    }
}

/// 메뉴 막대용 단색 아이콘: 사진이 꽂힌 서랍
enum MenuIcon {
    static let image: NSImage = {
        let i = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.set()
            let photo = NSBezierPath(roundedRect: NSRect(x: 4.75, y: 6.75, width: 8.5, height: 9.5), xRadius: 1.8, yRadius: 1.8)
            photo.lineWidth = 1.5; photo.stroke()
            NSBezierPath(ovalIn: NSRect(x: 9.2, y: 12, width: 2.2, height: 2.2)).fill()
            let box = NSBezierPath(roundedRect: NSRect(x: 1.5, y: 1.5, width: 15, height: 8), xRadius: 2.2, yRadius: 2.2)
            box.append(NSBezierPath(roundedRect: NSRect(x: 6.5, y: 4.8, width: 5, height: 1.5), xRadius: 0.75, yRadius: 0.75))
            box.windingRule = .evenOdd; box.fill()
            return true
        }
        i.isTemplate = true
        return i
    }()
}

struct AutoView: View {
    @ObservedObject var library: Library
    @ObservedObject var saver: AutoSaver
    @ObservedObject var weekly: Weekly
    @State private var picked: Set<String> = []
    @State private var filter = ""
    @State private var moveError = ""
    @State private var restore = false   // 지운 사진도 다시 받기. 이번 한 번만 적용한다
    @Environment(\.dismiss) private var dismiss
    private var fresh: Set<String> { Set(saver.rooms.filter { Plan.wanted($0) && !Plan.upToDate($0) }.map(\.id)) }

    private func tag(_ r: Room) -> String {
        if let x = saver.results[r.id] { return x }
        return [r.isAd ? tr("광고", "Ad") : nil, r.isChannel ? tr("채널", "Channel") : nil, !r.isPersonal && !r.isAd && !r.isChannel ? tr("친구 아님", "Not a friend") : nil, Plan.upToDate(r) ? tr("저장 완료", "Saved") : nil].compactMap { $0 }.joined(separator: " · ")
    }
    private var shown: [Room] { filter.isEmpty ? saver.rooms : saver.rooms.filter { $0.name.localizedCaseInsensitiveContains(filter) } }

    var body: some View {
        Group { if saver.jobs.isEmpty { chooser } else { JobsView(saver: saver, library: library) } }
            .padding(16).frame(width: 640, height: 640).tint(Look.accent)
            .disabled(saver.loading)
            .overlay { if saver.loading { LoadingCover() } }
            .interactiveDismissDisabled(saver.loading)
            .onChange(of: saver.rooms) { pick() }
            .onChange(of: restore) { if saver.jobs.isEmpty { pick() } }
            .onChange(of: saver.jobs.isEmpty) { _, empty in if empty { restore = false; pick() } }
            .onAppear { if picked.isEmpty { pick() } }
    }

    private var chooser: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Image(systemName: "photo.stack.fill").font(.system(size: 30))
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("최근 30일 사진 저장", "Save photos from the last 30 days")).font(.title3.bold())
                    Text(tr("저장할 채팅방을 고르세요. 고른 채팅방은 매주 자동 저장에도 그대로 쓰입니다.", "Choose the chats to save. The weekly auto save uses the same choices.")).font(.callout).foregroundStyle(.white.opacity(0.85))
                }
                Spacer(minLength: 0)
            }.foregroundStyle(.white).padding(16).background(Look.brand, in: RoundedRectangle(cornerRadius: 14))
            HStack {
                Button(tr("채팅방 다시 찾기", "Find Chats Again")) { saver.loadRooms() }.disabled(saver.running)
                TextField(tr("채팅방 이름 찾기", "Search chats"), text: $filter).frame(width: 160)
                Spacer()
                Button(tr("모두 끄기", "Turn All Off")) { for r in shown { set(r, false) } }.disabled(saver.running || saver.rooms.isEmpty)
            }
            List(shown) { r in
                HStack(spacing: 10) {
                    Toggle(isOn: Binding(get: { picked.contains(r.id) }, set: { set(r, $0) })) {
                        Text(r.members.isEmpty ? r.name : "\(r.name) (\(r.members))").lineLimit(1).padding(.leading, 4)
                    }
                    Spacer()
                    if !tag(r).isEmpty {
                        Text(tag(r)).help(tag(r)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            .padding(.horizontal, 8).padding(.vertical, 2).background(.primary.opacity(0.07), in: Capsule())
                    }
                    Text(r.lastChat.formatted(.dateTime.locale(Lang.locale).month().day())).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }.padding(.vertical, 3)
            }.scrollContentBackground(.hidden).background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
            .overlay { if saver.rooms.isEmpty { Text(tr("채팅방 다시 찾기를 누르면 최근 대화한 채팅방이 나옵니다.", "Click Find Chats Again to list your recent chats.")).foregroundStyle(.secondary) } }
            .disabled(saver.running)
            Toggle(isOn: $restore) {
                Text(tr("지운 사진도 다시 받기", "Download deleted photos again"))
                Text(tr("이번 저장에만 적용됩니다. 카카오톡에서 만료된 사진은 받을 수 없습니다.", "Applies to this save only. Photos that expired in KakaoTalk can't be downloaded.")).font(.caption).foregroundStyle(.secondary)
            }.disabled(saver.running)
            Toggle(tr("매주 자동 저장 (로그인할 때 메뉴 막대에 자동으로 켜집니다)", "Save automatically every week (opens in the menu bar at login)"), isOn: Binding(get: { weekly.on }, set: { weekly.set($0) }))
            Grid(alignment: .leading, verticalSpacing: 4) {
                GridRow {
                    Text(tr("보관 위치: \(Paths.short(library.root))", "Library location: \(Paths.short(library.root))")).lineLimit(1).truncationMode(.middle)
                    Button(tr("변경…", "Change…")) { chooseRoot() }
                }
            }.controlSize(.small).font(.caption).foregroundStyle(.secondary).disabled(saver.running)
            DisclosureGroup(tr("고급 설정", "Advanced")) {
                HStack {
                    Text(tr("카카오톡의 다운로드 폴더: \(Paths.short(library.source))", "KakaoTalk's download folder: \(Paths.short(library.source))")).lineLimit(1).truncationMode(.middle)
                    Button(tr("지정…", "Set…")) { chooseSource() }.controlSize(.small)
                    Text(tr("보통은 자동으로 찾습니다. 보관 위치가 아닙니다.", "Usually found automatically. This is not the library location.")).foregroundStyle(.tertiary)
                }
            }.font(.caption).foregroundStyle(.secondary).disabled(saver.running)
            if !moveError.isEmpty { Text(moveError).font(.caption).foregroundStyle(.red) }
            HStack {
                Text(saver.status).font(.callout).lineLimit(2)
                Spacer()
                if saver.running { Button(tr("중지", "Stop")) { saver.cancel() }.disabled(saver.loading) }
                else {
                    Button(tr("닫기", "Close")) { dismiss() }
                    Button(tr("채팅방 \(picked.count)개 저장", "Save \(pl(picked.count, "Chat"))")) { start() }.keyboardShortcut(.defaultAction).disabled(picked.isEmpty)
                }
            }
        }
    }

    private func set(_ r: Room, _ on: Bool) {
        if on { picked.insert(r.id) } else { picked.remove(r.id) }
        Plan.choices[r.id] = on
    }

    /// 지운 사진을 다시 받을 때는 이미 저장을 마친 방도 고른다.
    private func pick() { picked = restore ? Set(saver.rooms.filter(Plan.wanted).map(\.id)) : fresh }

    private func start() { weekly.save(saver.rooms.filter { picked.contains($0.id) }, restore: restore) }

    private func chooseRoot() {
        guard let u = Folder.pick(start: library.root.deletingLastPathComponent(), message: tr("보관함을 둘 위치를 고르세요. 보관한 사진도 함께 옮깁니다.", "Choose where to keep the library. Your saved photos move with it.")) else { return }
        do { try library.settle(at: Library.place(in: u)); Paths.remember(library.root); moveError = "" }
        catch { moveError = error.localizedDescription }
    }

    private func chooseSource() {
        guard let u = Folder.pick(start: library.source, message: tr("카카오톡 환경설정의 다운로드 폴더와 같은 폴더를 고르세요.", "Choose the same folder as the download folder in KakaoTalk's settings.")) else { return }
        UserDefaults.standard.set(u.path, forKey: "source")
        library.watch(u)
    }
}

struct Thumb: View {
    let url: URL
    let size: CGFloat
    var fill = false
    @State private var image: NSImage?
    /// 격자 크기를 바꿀 때 썸네일을 다시 만들지 않도록 작은 것만 잠시 갖고 있는다.
    private static let cache: NSCache<NSString, NSImage> = { let c = NSCache<NSString, NSImage>(); c.totalCostLimit = 64 << 20; return c }()
    private var key: String { "\(Int(size)) \(url.path)" }
    var body: some View {
        Group {
            if let image = image ?? Self.cache.object(forKey: key as NSString) { Image(nsImage: image).resizable().aspectRatio(contentMode: fill ? .fill : .fit) }
            else { Image(systemName: "photo").font(.largeTitle).foregroundStyle(.secondary) }
        }
        .task(id: key) {
            if let c = Self.cache.object(forKey: key as NSString) { image = c; return }
            let r = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: size, height: size), scale: 1, representationTypes: .thumbnail)
            guard let made = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: r).nsImage, !Task.isCancelled else { return }
            image = made
            if size <= 400 { Self.cache.setObject(made, forKey: key as NSString, cost: Int(made.size.width * made.size.height) * 4) }
        }
    }
}
