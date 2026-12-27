import Foundation
import CryptoKit

struct Item: Codable, Identifiable, Hashable {
    var id: String            // 파일 내용의 SHA-256 (중복 판별 기준)
    var file: String          // 보관함 기준 상대 경로
    var originalName: String
    var date: Date            // 파일이 저장된 날짜
    var added: Date
    var name: String          // 방 이름 또는 사용자가 적은 이름
    var memo: String
    var month: String?       // 서랍에서 알아낸 대화 시기 "2026-11" (날짜까지는 알 수 없음)
    var from: String?        // 보낸 날의 범위 "2026-12-20" ~ to. 카카오톡이 날짜를 알려주지 않아 저장 간격으로 좁힌 값
    var to: String?
}

extension Item {
    /// 묶는 기준이자 정렬 값. 일주일 안으로 좁혀졌으면 그 범위, 아니면 달, 서랍에서 받은 것이 아니면 저장한 날.
    var when: String {
        guard let month else { return Library.day(date) }
        guard let from, let to, let a = Span.date(from), let b = Span.date(to),
              (Calendar.current.dateComponents([.day], from: a, to: b).day ?? 99) <= 7 else { return month }
        return from == to ? to : "\(to)~\(from)"
    }
    var whenText: String { month == nil ? tr("\(Span.text(when)) 저장", "Saved \(Span.text(when))") : Span.text(when) }
    /// 보관함에 저장한 날짜와 시각
    var addedText: String { tr("저장한 날짜 ", "Saved on ") + added.formatted(.dateTime.locale(Lang.locale).year().month().day().hour().minute()) }
    /// 파일 이름에서 종류(Photo/Video)를 뺀 "받은 시각-번호"
    var received: String { Self.received(originalName) }
    static func received(_ name: String) -> String {
        name.replacingOccurrences(of: "KakaoTalk_Photo_", with: "").replacingOccurrences(of: "KakaoTalk_Video_", with: "")
            .split(separator: ".").first.map(String.init) ?? name
    }
}

enum Span {
    static func date(_ s: String) -> Date? {
        let n = s.split(separator: "-").compactMap { Int($0) }
        return n.count == 3 ? Calendar.current.date(from: DateComponents(year: n[0], month: n[1], day: n[2])) : nil
    }
    /// 보낸 날의 범위. since 뒤부터 until 까지이면서 그 달 안.
    static func bounds(month: String, since: Date?, until: Date) -> (String, String)? {
        guard let first = date(month + "-01"), let next = Calendar.current.date(byAdding: .month, value: 1, to: first),
              let last = Calendar.current.date(byAdding: .day, value: -1, to: next) else { return nil }
        let a = Library.day(max(first, since ?? first)), b = Library.day(min(last, until))
        return a <= b ? (a, b) : nil
    }
    /// "2026-12" → 2026년 12월, "2026-12-22~2026-12-20" → 2026년 12월 20~22일
    static func text(_ key: String) -> String {
        let p = key.split(separator: "~").map { $0.split(separator: "-").compactMap { Int($0) } }
        guard let e = p.first, e.count >= 2 else { return key }
        if Lang.english {
            let m = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"], name = (1...12).contains(e[1]) ? m[e[1] - 1] : "\(e[1])"
            guard e.count == 3 else { return "\(name) \(e[0])" }
            return p.count == 2 && p[1].count == 3 ? "\(name) \(p[1][2])–\(e[2]), \(e[0])" : "\(name) \(e[2]), \(e[0])"
        }
        let head = "\(e[0])년 \(e[1])월"
        guard e.count == 3 else { return head }
        return p.count == 2 && p[1].count == 3 ? "\(head) \(p[1][2])~\(e[2])일" : "\(head) \(e[2])일"
    }
}

/// 보관함에서 지운 사진과 Mac 휴지통 안의 위치. 앱은 휴지통 목록은 못 보지만 스스로 버린 파일은 다시 꺼낼 수 있다.
struct Gone: Codable, Identifiable {
    var item: Item
    var path: String
    var at: Date
    var id: String { item.id }
    var url: URL { URL(fileURLWithPath: path) }
}

struct Index: Codable {
    var items: [Item] = []
    var removed: [String] = []   // 보관함에서 지운 사진. "지운 사진도 다시 받기"를 켤 때만 다시 가져온다
    var gone: [Gone]?            // removed 가운데 되살릴 수 있게 기록해 둔 것
}

/// 사진 보관소. 모든 접근은 메인 스레드에서 한다.
final class Library: ObservableObject {
    @Published private(set) var items: [Item] = []
    @Published var error: String?
    @Published private(set) var lastBatch: [Item] = []   // 방금 확인한 사진(이미 있던 것 포함). 진행 화면에 보여준다

    @Published private(set) var gone: [Gone] = []        // 되살릴 수 있는 사진. 최근에 지운 것부터
    @Published private(set) var lost = 0                 // 지웠고 휴지통에도 없어 되살릴 수 없는 사진 수

    @Published private(set) var source: URL
    @Published private(set) var root: URL
    /// 저장 위치를 고르기 전에는 폴더를 만들지도, 사진을 가져오지도 않는다.
    private(set) var active: Bool
    private var index = Index()
    private var seen: Set<String> = []
    private var loadFailed = false
    /// 자동 저장이 남긴 정보: 파일 이름 → 방 이름
    private var rooms: [String: (name: String, month: String)] = [:]

    private var indexURL: URL { root.appendingPathComponent("index.json") }
    static let extensions: Set<String> = ["jpg", "jpeg", "png", "gif", "webp", "heic", "bmp", "tiff", "mp4", "mov"]

    init(source: URL, root: URL, active: Bool = true) {
        self.source = source
        self.root = root
        self.active = active
        if active { load() }
    }

    private func load() {
        index = Index(); seen = []; loadFailed = false; error = nil
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            // 이미 있던 폴더도 이 Mac의 다른 사용자가 열지 못하게 한다. 권한을 못 바꾸는 외장 디스크는 그대로 쓴다.
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
            if FileManager.default.fileExists(atPath: indexURL.path) {
                let read = try JSONDecoder().decode(Index.self, from: Data(contentsOf: indexURL))
                // 목록이 보관함 밖의 파일을 가리키면 그 파일을 지우거나 전달할 수 있으므로 쓰지 않는다.
                guard (read.items + (read.gone ?? []).map(\.item)).allSatisfy({ Self.inside($0.file) }) else { throw CocoaError(.fileReadCorruptFile) }
                index = read
            }
        } catch {
            // 목록을 읽지 못한 상태에서 덮어쓰면 기록이 사라지므로 가져오기를 멈춘다.
            loadFailed = true
            self.error = tr("보관함 목록을 읽지 못해 가져오기를 멈췄습니다: \(error.localizedDescription)", "Stopped importing because the library list couldn't be read: \(error.localizedDescription)")
        }
        publish()
    }

    static func inside(_ file: String) -> Bool {
        !file.isEmpty && !file.hasPrefix("/") && !file.split(separator: "/").contains("..")
    }

    enum MoveError: LocalizedError {
        case occupied, inside, broken
        var errorDescription: String? {
            switch self {
            case .occupied: return tr("그 위치에 이미 내용이 있는 \(Library.folderName) 폴더가 있습니다. 다른 위치를 골라 주세요.", "That location already has a \(Library.folderName) folder with files in it. Choose another location.")
            case .inside: return tr("지금 보관함 안쪽은 고를 수 없습니다. 다른 위치를 골라 주세요.", "You can't choose a folder inside the current library. Choose another location.")
            case .broken: return tr("지금 보관함의 목록을 읽지 못해 옮길 수 없습니다.", "The library can't be moved because its list couldn't be read.")
            }
        }
    }
    static let folderName = "톡사진보관함"

    /// 고른 폴더 안에 만들어질 보관함 위치
    static func place(in folder: URL) -> URL {
        folder.lastPathComponent.precomposedStringWithCanonicalMapping == folderName ? folder : folder.appendingPathComponent(folderName, isDirectory: true)
    }

    /// 보관함을 dest 로 정한다. 이미 보관한 사진이 있으면 통째로 옮긴다.
    func settle(at dest: URL) throws {
        let fm = FileManager.default
        let from = root.standardizedFileURL.path, to = dest.standardizedFileURL.path
        if from != to {
            guard !to.hasPrefix(from + "/"), !dest.path.hasPrefix(root.path + "/") else { throw MoveError.inside }
            guard !loadFailed else { throw MoveError.broken }
            let there = (try? fm.contentsOfDirectory(atPath: dest.path))?.filter { $0 != ".DS_Store" } ?? []
            if index.items.isEmpty, index.removed.isEmpty {
                // 옮길 것이 없으면 전에 쓰던 보관함을 이어서 쓸 수 있다.
                guard there.isEmpty || there.contains("index.json") else { throw MoveError.occupied }
            } else {
                guard there.isEmpty else { throw MoveError.occupied }
                if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }   // 빈 폴더
                try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.moveItem(at: root, to: dest)
            }
            root = dest
        }
        if from != to || !active { active = true; load() }
        scan()
    }

    /// 창이나 메뉴를 닫아도 계속 3초마다 폴더를 확인한다.
    static func watching(source: URL, root: URL, active: Bool) -> Library {
        let l = Library(source: source, root: root, active: active)
        let t = Timer(timeInterval: 3, repeats: true) { [weak l] _ in l?.scan() }
        RunLoop.main.add(t, forMode: .common)
        DispatchQueue.main.async { l.scan() }
        return l
    }

    /// 카카오톡이 파일을 저장하는 폴더를 바꾼다.
    func watch(_ folder: URL) { source = folder; Paths.source = folder; seen = []; error = nil; scan() }

    func url(_ i: Item) -> URL { root.appendingPathComponent(i.file) }

    static func isKakaoFile(_ u: URL) -> Bool {
        u.lastPathComponent.hasPrefix("KakaoTalk_") && extensions.contains(u.pathExtension.lowercased())
    }

    @discardableResult
    func scan(settle: TimeInterval = 1.5) -> Int {
        guard active, !loadFailed else { return 0 }
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .creationDateKey, .isRegularFileKey]
        let files: [URL]
        do {
            files = try FileManager.default.contentsOfDirectory(at: source, includingPropertiesForKeys: keys)
        } catch {
            self.error = tr("\(source.lastPathComponent) 폴더를 읽을 수 없습니다. 폴더가 있는지, 시스템 설정에서 접근이 허용됐는지 확인해 주세요.", "Can't read the \(source.lastPathComponent) folder. Check that it exists and that access is allowed in System Settings.")
            return 0
        }
        var count = 0
        for f in files where Self.isKakaoFile(f) {
            guard let v = try? f.resourceValues(forKeys: Set(keys)), v.isRegularFile == true,
                  let size = v.fileSize, size > 0, let mod = v.contentModificationDate,
                  Date().timeIntervalSince(mod) >= settle else { continue }   // 아직 쓰는 중인 파일은 다음에
            let key = "\(f.lastPathComponent)|\(size)|\(mod.timeIntervalSince1970)"
            if seen.contains(key) { continue }
            do {
                if try add(f, created: v.creationDate ?? mod) { count += 1 }
                seen.insert(key)
            } catch {
                self.error = tr("\(f.lastPathComponent) 보관 실패: \(error.localizedDescription)", "Couldn't save \(f.lastPathComponent): \(error.localizedDescription)")
            }
        }
        if count > 0 { publish() }
        return count
    }

    private func add(_ f: URL, created: Date) throws -> Bool {
        let hash = try Self.sha256(f)
        let info = rooms[f.lastPathComponent], room = info?.name ?? ""
        if index.removed.contains(hash) { return false }
        if let i = index.items.firstIndex(where: { $0.id == hash }) {
            if fill(i, info) { try save(); publish() }
            return false
        }
        let date = created
        let c = Calendar.current.dateComponents([.year, .month], from: date)
        let folder = info?.month.replacingOccurrences(of: "-", with: "/") ?? String(format: "%04d/%02d", c.year!, c.month!)
        let rel = "\(folder)/\(hash.prefix(8))_\(f.lastPathComponent)"
        let dest = root.appendingPathComponent(rel)
        let fm = FileManager.default
        try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }  // 목록에 없는 중단된 복사본
        try fm.copyItem(at: f, to: dest)
        guard try Self.sha256(dest) == hash else {
            try? fm.removeItem(at: dest)
            throw CocoaError(.fileWriteUnknown)
        }
        index.items.append(Item(id: hash, file: rel, originalName: f.lastPathComponent, date: date,
                                added: Date(), name: room, memo: "", month: info?.month))
        try save()
        return true
    }

    /// 자동 저장한 파일을 보관함으로 옮기고, 그중 새로 보관한 개수와 전에 지워서 건너뛴 개수를 돌려준다.
    /// restore: 지운 사진도 다시 보관한다.
    /// since: 이 방을 지난번에 훑은 때. metKnown: 이미 보관한 사진을 만났는지. 서랍은 최신순이라 그 뒤에 나온
    /// 새 사진은 지난번에 못 받은 옛 사진일 수 있으므로 since 로 날짜를 좁히지 않는다.
    func ingest(_ files: [String], room: String, month: String, since: Date?, until: Date, restore: Bool = false, metKnown: inout Bool) -> (new: Int, erased: Int) {
        if source != Paths.source { source = Paths.source; seen = [] }
        let before = Set(index.items.map(\.id))
        for f in files { rooms[f] = (room, month) }
        let erasedBefore = Set(index.removed)
        if restore {
            let back = Set(files.compactMap { try? Self.sha256(source.appendingPathComponent($0)) })
            index.removed.removeAll { back.contains($0) }
            // 폴더 확인이 먼저 보고 "지운 사진"으로 넘긴 파일도 이번에는 다시 본다.
            seen = seen.filter { k in !files.contains { k.hasPrefix($0 + "|") } }
        }
        scan(settle: 0)
        for i in index.items.indices where files.contains(index.items[i].originalName) { _ = fill(i, (room, month)) }
        var count = 0, erased = 0, seen: [String] = []
        for f in files.sorted(by: { Item.received($0).compare(Item.received($1), options: .numeric) == .orderedAscending }) {
            guard let h = try? Self.sha256(source.appendingPathComponent(f)) else { continue }
            seen.append(h)
            if before.contains(h) { metKnown = true; continue }
            if erasedBefore.contains(h) { metKnown = true }   // 지웠던 사진도 전에 본 사진이다
            if index.removed.contains(h) { erased += 1; continue }
            guard let i = index.items.firstIndex(where: { $0.id == h }), index.items[i].to == nil else { continue }
            count += 1
            if let b = Span.bounds(month: month, since: metKnown ? nil : since, until: until) { index.items[i].from = b.0; index.items[i].to = b.1 }
        }
        persist()
        lastBatch = seen.compactMap { h in index.items.first { $0.id == h } }
        for f in files { discard(source.appendingPathComponent(f)); rooms[f] = nil }
        return (count, erased)
    }

    /// 자동 저장이 방금 받은 파일을 치운다. 보관본의 내용이 같음을 확인한 것만 지우고, 그 밖에는 그대로 둔다.
    private func discard(_ u: URL) {
        guard let h = try? Self.sha256(u) else { return }
        if let i = index.items.first(where: { $0.id == h }), (try? Self.sha256(url(i))) == h {
            try? FileManager.default.removeItem(at: u)
        } else if index.removed.contains(h) {   // 보관함에서 지웠던 사진을 다시 받은 것
            try? FileManager.default.trashItem(at: u, resultingItemURL: nil)
        }
    }

    /// 비어 있는 방 이름과 시기만 채운다.
    private func fill(_ i: Int, _ info: (name: String, month: String)?) -> Bool {
        guard let info else { return false }
        var changed = false
        if index.items[i].name.isEmpty { index.items[i].name = info.name; changed = true }
        if index.items[i].month == nil { index.items[i].month = info.month; changed = true }
        return changed
    }

    func update(_ item: Item, name: String, memo: String) {
        guard let i = index.items.firstIndex(where: { $0.id == item.id }) else { return }
        index.items[i].name = name
        index.items[i].memo = memo
        persist()
    }

    /// 보관본만 휴지통으로 보낸다. 다운로드 폴더의 파일은 건드리지 않는다.
    func remove(_ list: [Item]) {
        for item in list {
            do {
                if FileManager.default.fileExists(atPath: url(item).path) {
                    var to: NSURL?
                    try FileManager.default.trashItem(at: url(item), resultingItemURL: &to)
                    index.gone = (index.gone ?? []).filter { $0.id != item.id }
                    if let p = to?.path { index.gone?.append(Gone(item: item, path: p, at: Date())) }
                }
                index.items.removeAll { $0.id == item.id }
                index.removed.append(item.id)
            } catch { self.error = tr("휴지통으로 보내지 못했습니다: \(error.localizedDescription)", "Couldn't move to the Trash: \(error.localizedDescription)") }
        }
        persist()
    }

    /// 지운 사진을 휴지통에서 꺼내 이름과 메모까지 그대로 되돌린다. 되돌린 개수를 돌려준다.
    @discardableResult
    func bringBack(_ list: [Gone]) -> Int {
        let fm = FileManager.default
        var count = 0
        for g in list where index.removed.contains(g.id) {
            let dest = url(g.item)
            do {
                // Finder에서 "되돌려 놓기"를 했으면 파일은 이미 제자리에 있다.
                if (try? Self.sha256(dest)) != g.id {
                    guard try Self.sha256(g.url) == g.id else { throw CocoaError(.fileReadCorruptFile) }   // 같은 이름의 다른 파일
                    try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try fm.moveItem(at: g.url, to: dest)
                }
                if !index.items.contains(where: { $0.id == g.id }) { index.items.append(g.item) }
                index.removed.removeAll { $0 == g.id }
                count += 1
            } catch { self.error = tr("되살리지 못한 사진이 있습니다: \(error.localizedDescription)", "Some photos couldn't be restored: \(error.localizedDescription)") }
        }
        persist()
        return count
    }

    /// 이 앱이 휴지통으로 보낸 파일인지. 휴지통 안에 있고 내용까지 같아야 한다.
    private func ours(_ g: Gone) -> Bool {
        let p = g.url.standardizedFileURL.pathComponents
        return (p.contains(".Trash") || p.contains(".Trashes")) && (try? Self.sha256(g.url)) == g.id
    }
    /// 이 앱에서 지운 사진만 휴지통에서 완전히 지운다. 휴지통의 다른 파일은 건드리지 않는다.
    /// 지웠다는 기록은 남겨 자동 저장이 다시 받지 않게 한다.
    @discardableResult
    func empty(_ list: [Gone]) -> Int {
        var wiped: Set<String> = []
        for g in list where index.removed.contains(g.id) && ours(g) {
            do { try FileManager.default.removeItem(at: g.url); wiped.insert(g.id) }
            catch { self.error = tr("완전히 지우지 못한 사진이 있습니다: \(error.localizedDescription)", "Some photos couldn't be deleted: \(error.localizedDescription)") }
        }
        index.gone?.removeAll { wiped.contains($0.id) }
        persist()
        return wiped.count
    }

    /// 휴지통을 비웠는지 다시 확인한다.
    func checkGone() {
        let removed = Set(index.removed), fm = FileManager.default
        let now = (index.gone ?? []).filter { removed.contains($0.id) && (fm.fileExists(atPath: $0.path) || fm.fileExists(atPath: url($0.item).path)) }
            .sorted { $0.at > $1.at }
        if now.map(\.id) != gone.map(\.id) { gone = now }
        if lost != removed.count - now.count { lost = removed.count - now.count }
    }
    /// 되살릴 사진의 지금 위치
    func url(_ g: Gone) -> URL { FileManager.default.fileExists(atPath: g.path) ? g.url : url(g.item) }

    /// 최근 사진이 앞에 오는 순서. 서랍에서는 최근 것부터 받으므로 같은 날 받은 것끼리는 받은 순서가 곧 최신순이다.
    static func newer(_ a: Item, _ b: Item) -> Bool {
        if a.when != b.when { return a.when > b.when }
        guard a.month != nil, b.month != nil else { return a.date > b.date }
        let x = day(a.date), y = day(b.date)
        return x != y ? x > y : a.received.compare(b.received, options: .numeric) == .orderedAscending
    }
    static func day(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    private func persist() {
        if let g = index.gone { let r = Set(index.removed); index.gone = g.filter { r.contains($0.id) } }
        do { try save() } catch { self.error = tr("목록 저장 실패: \(error.localizedDescription)", "Couldn't save the library list: \(error.localizedDescription)") }
        publish()
    }
    private func save() throws { try JSONEncoder().encode(index).write(to: indexURL, options: .atomic) }
    private func publish() { items = index.items.sorted(by: Self.newer); checkGone() }

    static func sha256(_ u: URL) throws -> String {
        let h = try FileHandle(forReadingFrom: u)
        defer { try? h.close() }
        var s = SHA256()
        while let d = try h.read(upToCount: 1 << 20), !d.isEmpty { s.update(data: d) }
        return s.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
