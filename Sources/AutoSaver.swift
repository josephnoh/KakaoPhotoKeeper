import AppKit
import ApplicationServices

/// 카카오톡 "채팅방 서랍"에서 사진을 골라 내려받는다.
/// 카카오톡만 허용한 손쉬운 사용 권한으로 동작한다. 이 권한으로는 키 입력, 마우스 이동,
/// 저장 창 조작이 막히므로 버튼 누르기와 목록 선택만 쓴다. 메시지를 보내거나 채팅방을 새로 열지 않는다.
final class AutoSaver: ObservableObject {
    @Published var running = false
    @Published var loading = false   // 방 목록을 읽는 중
    @Published var status = ""
    @Published var rooms: [Room] = []
    private var roomsAt = Date.distantPast
    /// 방금 읽은 목록이면 다시 읽지 않는다.
    var roomsFresh: Bool { !rooms.isEmpty && Date().timeIntervalSince(roomsAt) < 300 }
    @Published var results: [String: String] = [:]   // 방 id → 결과
    @Published var jobs: [Job] = []                  // 이번에 확인하는 방들. 비어 있으면 방 고르기 화면

    static let days = 30
    static let batchTimeout: TimeInterval = 300
    private let lock = NSLock()
    private var stopFlag = false
    private var cancelled: Bool { lock.withLock { stopFlag } }

    enum Stop: Error { case message(String), fatal(String) }   // fatal: 다른 방도 똑같이 실패할 문제
    struct Progress { var saved = 0, new = 0, erased = 0, expired = 0, failed = 0, missed = 0
        /// saved 는 카카오톡에서 받은 수, new 는 그중 새로 보관한 수, erased 는 전에 지워서 건너뛴 수. 나머지는 보관함에 있는 것이다.
        var kept: Int { max(0, saved - new - erased) }
        var text: String {
            tr("새 저장 \(new) · 보관함에 있음 \(kept)", "New \(new) · Already saved \(kept)") + (erased > 0 ? tr(" · 지운 사진 \(erased)", " · Deleted \(erased)") : "") + tr(" · 만료 \(expired)", " · Expired \(expired)")
                + (failed > 0 ? tr(" · 실패 \(failed)", " · Failed \(failed)") : "") + (missed > 0 ? tr(" · 놓침 \(missed)", " · Missed \(missed)") : "")
        }
    }

    struct Job: Identifiable {
        enum State { case waiting, running, done, error, skipped }
        var room: Room
        var state = State.waiting
        var progress = Progress()
        var message = ""
        var id: String { room.id }
    }
    private func job(_ i: Int, _ change: @escaping (inout Job) -> Void) {
        DispatchQueue.main.async { if self.jobs.indices.contains(i) { change(&self.jobs[i]) } }
    }
    /// 멈췄거나 오류로 끝나 확인하지 못한 방을 표시한다.
    private func closeJobs() {
        for i in jobs.indices where jobs[i].state == .waiting || jobs[i].state == .running { jobs[i].state = .skipped }
    }

    func cancel() { lock.withLock { stopFlag = true }; status = tr("이번 묶음까지 저장하고 멈춥니다…", "Stopping after this batch…") }

    static func requestPermission() -> Bool {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }

    private func begin(_ text: String) -> Bool {
        guard !running else { return false }
        guard Self.requestPermission() else {
            status = tr("시스템 설정 → 개인정보 보호 및 보안 → 시스템 및 앱 보호 기능 오버라이드에서 톡사진보관함의 카카오톡을 “항상”으로 바꾼 뒤 다시 눌러 주세요.", "In System Settings → Privacy & Security → System & App Protection Override, set KakaoTalk to “Always” for 톡사진보관함 (this app), then try again.")
            return false
        }
        lock.withLock { stopFlag = false }
        running = true; status = text
        return true
    }

    // MARK: 방 목록

    func loadRooms(then: @escaping (Bool) -> Void = { _ in }) {
        guard begin(tr("채팅방 목록을 읽는 중…", "Reading the chat list…")) else { return then(false) }
        jobs = []
        loading = true
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let r = try Self.readRooms()
                DispatchQueue.main.async {
                    self.rooms = r; self.roomsAt = Date(); self.results = [:]
                    self.status = tr("최근 \(Self.days)일 안에 대화한 채팅방 \(r.count)개", "\(pl(r.count, "chat")) active in the last \(Self.days) days"); self.running = false; self.loading = false
                    then(true)
                }
            } catch { self.finish(error) { then(false) } }
        }
    }

    static func readRooms(now: Date = Date()) throws -> [Room] {
        let ax = try kakao()
        let friends = friendNames(ax)
        // 메뉴의 "채팅"으로 목록 탭을 띄운다. 채팅방을 여는 것은 아니다.
        guard let table = tab(ax, "채팅", kAXTableRole) else {
            throw Stop.message(tr("카카오톡 채팅 목록을 찾지 못했습니다. 카카오톡이 로그아웃됐거나 잠겨 있으면 직접 풀고 다시 시작해 주세요.", "Couldn't find KakaoTalk's chat list. If KakaoTalk is logged out or locked, unlock it and try again."))
        }
        let channels = channelNames(ax)
        let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: Calendar.current.startOfDay(for: now))!
        var out: [Room] = [], seen: [String: Int] = [:], old = 0
        for row in table.list(kAXRowsAttribute) {
            let d = row.texts()
            let texts = d.filter { $0.role == kAXStaticTextRole }.map(\.value)
            guard let p = ChatRow.parse(texts, now: now) else { continue }
            // 위에 고정한 방은 순서가 다르므로 오래된 방이 이어질 때만 끝낸다.
            if p.date < cutoff { old += 1; if old >= 15 { break }; continue }
            old = 0
            let key = "\(p.name)|\(p.members)"
            let n = seen[key, default: 0]; seen[key] = n + 1
            let ad = d.contains { $0.role == kAXTextAreaRole && $0.value.hasPrefix("(광고)") }
            out.append(Room(name: p.name, members: p.members, ordinal: n, lastChat: p.date, isAd: ad,
                            isChannel: p.members.isEmpty && channels.contains(p.name),
                            isFriend: p.me || friends.contains(p.name)))
        }
        guard !out.isEmpty else { throw Stop.message(tr("최근 대화한 채팅방을 찾지 못했습니다. 채팅 목록이 \"전체\"로 되어 있는지 확인해 주세요.", "No recent chats found. Make sure the chat list in KakaoTalk is set to “전체” (All).")) }
        return out
    }

    /// 창 메뉴로 기본 창의 탭을 바꾸고 그 안의 목록을 돌려준다.
    static func tab(_ ax: AXUIElement, _ name: String, _ role: String) -> AXUIElement? {
        if let bar = ax.value(kAXMenuBarAttribute) {
            let win = (bar as! AXUIElement).list(kAXChildrenAttribute).first { $0.label == "창" }
            if let i = win?.descendants(depth: 1).first(where: { $0.role == kAXMenuItemRole && $0.label == name }) {
                AXUIElementPerformAction(i, kAXPressAction as CFString)
            }
        }
        return wait(3) {
            ax.list(kAXWindowsAttribute).first { w in
                w.string(kAXTitleAttribute) == "카카오톡" && w.descendants(depth: 2).contains { $0.role == kAXStaticTextRole && $0.string(kAXValueAttribute) == name }
            }?.descendants(depth: 3).first { $0.role == role }
        }
    }

    static func friendNames(_ ax: AXUIElement) -> Set<String> {
        guard let t = tab(ax, "친구", kAXOutlineRole) else { return [] }
        return Set(t.list(kAXRowsAttribute).compactMap { $0.texts().first { $0.role == kAXStaticTextRole }?.value })
    }

    /// 채널 창이 열려 있으면 이름을 읽어 기억해 두고, 없으면 기억한 이름을 쓴다.
    static func channelNames(_ ax: AXUIElement) -> Set<String> {
        let key = "channels"
        if let w = ax.list(kAXWindowsAttribute).first(where: { w in
            w.list(kAXChildrenAttribute).contains { $0.role == kAXStaticTextRole && $0.string(kAXValueAttribute) == "채널" }
        }), let t = w.descendants(depth: 3).first(where: { [kAXTableRole, kAXOutlineRole].contains($0.role) }) {
            let names = t.list(kAXRowsAttribute).compactMap {
                $0.texts().first { $0.role == kAXStaticTextRole }?.value
            }.filter { !$0.isEmpty }
            if !names.isEmpty { UserDefaults.standard.set(names, forKey: key) }
        }
        return Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
    }

    // MARK: 저장

    /// done: 빠짐없이 훑은 방. 두 번째 값은 실패한 사진도 없는지.
    /// ingest: 새 파일을 보관함에 넣고, 그중 처음 보관한 개수를 돌려준다(메인 스레드에서 불린다).
    func save(_ targets: [Room], maxPages: Int = 200, finished: Set<String>,
              ingest: @escaping ([String], Room, String) -> (new: Int, erased: Int), done: @escaping (Room, Bool) -> Void, ended: @escaping (Bool) -> Void) {
        guard begin(tr("준비 중…", "Preparing…")) else { return ended(false) }
        results = [:]
        jobs = targets.map { Job(room: $0) }
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let ax = try Self.kakao()
                guard !targets.isEmpty else {
                    DispatchQueue.main.async { self.status = tr("새로 저장할 채팅방이 없습니다", "No chats have anything new to save"); self.running = false; ended(true) }
                    return
                }
                let had = Self.findDrawer(ax) != nil
                let drawer = try Self.openDrawer(ax)
                defer { if !had { Self.close(drawer) } }   // 앱이 연 서랍은 앱이 닫는다
                var total = Progress(), errors = 0, row = 0
                for (i, room) in targets.enumerated() {
                    if self.cancelled { break }
                    let head = "\(i + 1)/\(targets.count) \(room.name)"
                    DispatchQueue.main.async { self.status = head }
                    self.job(i) { $0.state = .running }
                    do {
                        let p = try self.saveRoom(ax, drawer, room, maxPages: maxPages, quick: finished.contains(room.id), ingest: ingest) { p in
                            DispatchQueue.main.async { self.status = "\(head) · \(p.text)" }
                            self.job(i) { $0.progress = p }
                        }
                        total.saved += p.saved; total.new += p.new; total.erased += p.erased; total.expired += p.expired; total.failed += p.failed; total.missed += p.missed
                        row = 0
                        let text = p.text, stopped = self.cancelled
                        self.job(i) { $0.progress = p; $0.state = stopped ? .skipped : .done }
                        let whole = !self.cancelled && p.missed == 0, complete = p.failed == 0
                        DispatchQueue.main.async { self.results[room.id] = text; if whole { done(room, complete) } }
                    } catch {
                        errors += 1; row += 1
                        let m = Self.text(error)
                        DispatchQueue.main.async { self.results[room.id] = m }
                        self.job(i) { $0.state = .error; $0.message = m }
                        if case Stop.fatal = error { throw error }
                        if row >= 3 { throw Stop.message(tr("채팅방 세 곳에서 연달아 실패해 멈췄습니다. \(m)", "Stopped after three chats failed in a row. \(m)")) }
                    }
                }
                let s = (self.cancelled ? tr("중지함", "Stopped") : tr("완료", "Done")) + " · \(total.text)" + (errors > 0 ? tr(" · 오류 난 채팅방 \(errors)", " · Chats with errors \(errors)") : "")
                let ok = !self.cancelled && errors < targets.count
                DispatchQueue.main.async { self.status = s; self.running = false; self.closeJobs(); ended(ok) }
            } catch { self.finish(error) { ended(false) } }
        }
    }

    private func finish(_ e: Error, _ then: @escaping () -> Void) {
        let m = Self.text(e)
        DispatchQueue.main.async { self.status = m; self.running = false; self.loading = false; self.closeJobs(); then() }
    }
    static func text(_ e: Error) -> String { switch e { case Stop.message(let m), Stop.fatal(let m): return m; default: return e.localizedDescription } }

    private func saveRoom(_ ax: AXUIElement, _ w: AXUIElement, _ room: Room, maxPages: Int, quick: Bool,
                          ingest: @escaping ([String], Room, String) -> (new: Int, erased: Int), report: (Progress) -> Void) throws -> Progress {
        guard try Self.select(room, in: w) else { return Progress() }
        let cal = Calendar.current
        let c = cal.dateComponents([.year, .month], from: cal.date(byAdding: .day, value: -Self.days, to: Date())!)
        let oldest = String(format: "%04d-%02d", c.year!, c.month!)
        var p = Progress(), month = "", handled = Set<String>(), idle = 0

        for _ in 0..<maxPages {
            if cancelled { break }
            guard let v = Self.wait(2, { Self.view(w) }) else { break }   // 사진이 없는 방
            var batch: [(AXUIElement, String)] = [], reachedOld = false, bottom = v.frame.minY, fresh = false, waiting = false
            pageScan: for (n, section) in v.list.list(kAXChildrenAttribute).enumerated() {
                let kids = section.list(kAXChildrenAttribute)
                // 맨 위가 아닌 달의 표시를 못 읽으면 다른 달로 잘못 기록되므로 다음 화면에서 다시 읽는다.
                if n > 0, !kids.contains(where: { $0.role == kAXStaticTextRole && !$0.label.isEmpty }) { break pageScan }
                if let h = kids.first(where: { $0.role == kAXStaticTextRole })?.label, !h.isEmpty { month = h }
                guard !month.isEmpty else { continue }
                if month < oldest { reachedOld = true; break }
                for cell in kids where cell.role == kAXGroupRole && (cell.value("AXIndex") as? Int ?? 0) > 0 {
                    guard let f = cell.frame, f.maxY > v.frame.minY + 10, f.minY < v.frame.maxY - 70 else { continue }
                    let key = "\(month)#\((cell.value("AXIndex") as? Int) ?? -1)"
                    guard !handled.contains(key) else { bottom = max(bottom, f.maxY); continue }
                    let parts = Self.wait(1, { () -> [AXUIElement]? in
                        let k = cell.list(kAXChildrenAttribute); return k.contains { $0.role == kAXImageRole } ? k : nil
                    }) ?? []
                    // 아직 안 뜬 칸이 있으면 그 줄이 맨 위에 오도록만 넘겨 다시 본다. 계속 안 뜨면 놓침으로 남긴다.
                    if parts.isEmpty, idle < 2 { bottom = min(bottom, f.minY); waiting = true; break pageScan }
                    bottom = max(bottom, f.maxY)
                    guard !parts.isEmpty else { continue }
                    handled.insert(key); fresh = true
                    if parts.contains(where: { $0.label.contains("expired") }) { p.expired += 1 } else { batch.append((cell, month)) }
                }
            }
            // 달이 바뀌는 화면에서는 달별로 나눠 저장해 날짜 정보를 정확히 남긴다.
            var newInPage = 0
            for m in Set(batch.map(\.1)).sorted(by: >) {
                let cells = batch.filter { $0.1 == m }.map(\.0)
                let r = try Self.download(ax, w, v.list, cells)
                let n = DispatchQueue.main.sync { ingest(r.files, room, m) }
                p.saved += r.files.count; p.new += n.new; p.erased += n.erased; p.expired += r.expired; p.failed += r.failed; newInPage += n.new
            }
            // 달마다 1번부터 이어져야 한다. 빈 번호는 화면을 넘기다 놓친 사진이다.
            var top: [String: Int] = [:], count: [String: Int] = [:]
            for k in handled { let a = k.split(separator: "#"); top[String(a[0])] = max(top[String(a[0])] ?? 0, Int(a[1]) ?? 0); count[String(a[0]), default: 0] += 1 }
            p.missed = top.reduce(0) { $0 + max(0, $1.value - (count[$1.key] ?? 0)) }
            report(p)
            if reachedOld { break }
            // 전에 끝까지 저장한 방은 이미 보관한 사진만 나오면 더 내려가지 않는다.
            if quick, !batch.isEmpty, newInPage == 0 { break }
            idle = fresh ? 0 : idle + 1
            if idle >= 4 { break }
            Self.scroll(v, by: waiting ? max(0, bottom - v.frame.minY) : max(60, bottom - v.frame.minY))
            Thread.sleep(forTimeInterval: 0.7)
        }
        return p
    }

    // MARK: 카카오톡 화면 요소

    static let kakaoID = "com.kakao.KakaoTalkMac"
    static let readyTimeout: TimeInterval = 45
    private static func running() -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: kakaoID).first { !$0.isTerminated }
    }

    /// 꺼져 있는 카카오톡을 켜고 목록이 뜰 때까지 기다린다. 로그인이나 잠금 해제는 사용자가 직접 해야 한다.
    /// 준비되지 않으면 여기서는 그대로 돌려주고, 목록을 읽는 단계에서 안내한다.
    private static func launch() -> NSRunningApplication? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: kakaoID) else { return nil }
        let c = NSWorkspace.OpenConfiguration()
        c.activates = false
        NSWorkspace.shared.openApplication(at: url, configuration: c)
        guard let app = wait(20, { running().flatMap { $0.isFinishedLaunching ? $0 : nil } }) else { return nil }
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(ax, 3)
        let end = Date().addingTimeInterval(readyTimeout)
        while Date() < end, korean(ax) != false {   // 목록이 뜨고 방이 채워지면 준비된 것이다
            if let t = tab(ax, "채팅", kAXTableRole), !t.list(kAXRowsAttribute).isEmpty { Thread.sleep(forTimeInterval: 2); break }
            Thread.sleep(forTimeInterval: 1)
        }
        return app
    }

    static func kakao() throws -> AXUIElement {
        guard let app = running() ?? launch() else {
            throw Stop.fatal(tr("카카오톡을 실행하지 못했습니다. 카카오톡이 설치돼 있는지 확인해 주세요.", "Couldn't open KakaoTalk. Make sure it's installed."))
        }
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(ax, 3)
        if korean(ax) == false {
            throw Stop.fatal(tr("카카오톡이 한국어로 표시될 때만 저장할 수 있습니다. 시스템 설정 → 일반 → 언어 및 지역의 응용 프로그램에서 카카오톡을 한국어로 바꾸고 카카오톡을 다시 열어 주세요.", "Saving works only when KakaoTalk is shown in Korean. In System Settings → General → Language & Region → Applications, set KakaoTalk to Korean, then reopen KakaoTalk."))
        }
        return ax
    }

    /// 이 앱은 카카오톡 화면의 한국어 글자를 보고 누른다. 다른 언어에서는 인원수와 안 읽은 수를 구분할 수 없어 멈춘다.
    /// 메뉴 막대를 아직 읽지 못하면 nil.
    private static func korean(_ ax: AXUIElement) -> Bool? {
        guard let bar = ax.value(kAXMenuBarAttribute) else { return nil }
        let names = (bar as! AXUIElement).list(kAXChildrenAttribute).map(\.label)
        return koreanMenu(names)
    }
    static func koreanMenu(_ names: [String]) -> Bool? {
        if names.contains("창") { return true }
        return names.contains("Window") || names.contains("ウインドウ") || names.contains("ウィンドウ") ? false : nil
    }

    static func findDrawer(_ ax: AXUIElement) -> AXUIElement? {
        ax.list(kAXWindowsAttribute).first { w in
            w.list(kAXChildrenAttribute).contains { $0.string(kAXValueAttribute) == "채팅방 서랍" }
        }
    }

    /// 서랍이 없으면 열려 있는 채팅창의 서랍 버튼으로 연다. 채팅창도 없으면 나와의 채팅만 잠깐 연다.
    /// 안 읽은 메시지가 읽음 처리되므로 다른 채팅방은 열지 않는다.
    static func openDrawer(_ ax: AXUIElement) throws -> AXUIElement {
        if let d = findDrawer(ax) ?? drawerFromChats(ax) { return d }
        let before = ax.list(kAXWindowsAttribute)
        if openSelfChat(ax) {
            let mine = wait(5) { ax.list(kAXWindowsAttribute).first { w in !before.contains { CFEqual($0, w) } && drawerButton(w) != nil } }
            // 막 열린 창은 메뉴를 눌러도 반응하지 않을 때가 있어 몇 번 다시 누른다.
            var d: AXUIElement?
            for _ in 0..<3 where d == nil { Thread.sleep(forTimeInterval: 0.5); d = drawerFromChats(ax) }
            if let mine { close(mine) }
            if let d { return d }
        }
        throw Stop.message(tr("채팅방 서랍을 열지 못했습니다. 카카오톡에서 나와의 채팅을 열어 둔 뒤 다시 시작해 주세요.", "Couldn't open the chat archive. Open your chat with yourself (나와의 채팅) in KakaoTalk, then try again."))
    }

    private static func drawerButton(_ w: AXUIElement) -> AXUIElement? {
        w.descendants(depth: 2).first { $0.role == kAXButtonRole && $0.label == "채팅방 서랍" }
    }

    private static func drawerFromChats(_ ax: AXUIElement) -> AXUIElement? {
        for w in ax.list(kAXWindowsAttribute) {
            guard let b = drawerButton(w) else { continue }
            AXUIElementPerformAction(b, kAXPressAction as CFString)   // 메뉴가 떠 있는 동안 응답이 늦어 오류를 돌려줄 수 있다
            if let i = wait(3, { b.descendants(depth: 3).first { $0.role == kAXMenuItemRole && $0.label == "사진/동영상" }
                                 ?? w.descendants(depth: 3).first { $0.role == kAXMenuItemRole && $0.label == "사진/동영상" } }) {
                AXUIElementPerformAction(i, kAXPressAction as CFString)
                if let d = wait(4, { findDrawer(ax) }) { return d }
            }
        }
        return nil
    }

    /// 친구 목록 맨 위 내 프로필의 메뉴에서 "나와의 채팅"만 누른다.
    private static func openSelfChat(_ ax: AXUIElement) -> Bool {
        guard let t = tab(ax, "친구", kAXOutlineRole) else { return false }
        for row in t.list(kAXRowsAttribute).prefix(3) {
            guard let c = row.descendants(depth: 1).first(where: { $0.role == kAXCellRole }) else { continue }
            if AXUIElementPerformAction(c, "AXShowMenu" as CFString) == .actionUnsupported { continue }   // 제목 줄
            guard let m = wait(2, { () -> AXUIElement? in
                for r in [c, row, t] { if let m = r.list(kAXChildrenAttribute).first(where: { $0.role == kAXMenuRole }) { return m } }
                return nil
            }) else { continue }
            if let i = m.list(kAXChildrenAttribute).first(where: { $0.label == "나와의 채팅" }) {
                AXUIElementPerformAction(i, kAXPressAction as CFString)
                return true
            }
            AXUIElementPerformAction(m, kAXCancelAction as CFString)
        }
        return false
    }

    /// 방을 고른다. 사진이 하나도 없는 방이면 false.
    static func select(_ room: Room, in w: AXUIElement) throws -> Bool {
        guard let t = w.descendants(depth: 3).first(where: { $0.role == kAXTableRole }) else {
            throw Stop.message(tr("서랍에서 채팅방 목록을 찾지 못했습니다.", "Couldn't find the chat list in the archive."))
        }
        if let b = bar(w)?.clear { AXUIElementPerformAction(b, kAXPressAction as CFString) }
        var n = 0
        for r in t.list(kAXRowsAttribute) {
            let x = r.texts().filter { $0.role == kAXStaticTextRole }.map(\.value)
            guard x.first == room.name, (x.count > 1 ? x[1].filter(\.isNumber) : "") == room.members else { continue }
            if n < room.ordinal { n += 1; continue }
            // 이미 고른 방이면 내용이 다시 불리지 않으므로 "전체"를 거쳐 온다.
            if let all = t.list(kAXRowsAttribute).first {
                AXUIElementSetAttributeValue(t, kAXSelectedRowsAttribute as CFString, [all] as CFArray)
                Thread.sleep(forTimeInterval: 0.5)
            }
            AXUIElementSetAttributeValue(t, kAXSelectedRowsAttribute as CFString, [r] as CFArray)
            // 제목이 바뀌고 전체 개수("3,725개")까지 떠야 이 방의 내용이다.
            let ok = wait(8) { () -> Bool? in
                let v = w.list(kAXChildrenAttribute).filter { $0.role == kAXStaticTextRole }.map { $0.string(kAXValueAttribute) }
                return v.contains(room.name) && v.contains { $0.range(of: #"^[\d,]+개$"#, options: .regularExpression) != nil } ? true : nil
            }
            guard ok == true else {
                // 사진이 하나도 없으면 개수가 뜨지 않을 수 있다.
                if view(w) == nil { return false }
                throw Stop.message(tr("서랍에서 이 채팅방의 사진을 불러오지 못했습니다.", "Couldn't load this chat's photos in the archive."))
            }
            Thread.sleep(forTimeInterval: 0.8)
            // 사진이 없는 방은 "0개"와 안내문만 나온다. 불러오는 중에 잠깐 0개일 수 있어 한 번 더 본다.
            if isEmpty(w) { Thread.sleep(forTimeInterval: 0.7); if isEmpty(w) { return false } }
            // 서랍은 앞 방의 스크롤 위치를 유지한다. 맨 위로 올려 첫 달의 1번 사진부터 시작하는지 확인한다.
            let top = wait(6) { () -> Bool? in
                guard let v = view(w) else { return nil }
                if let b = v.bar, let n = b.value(kAXValueAttribute) as? Double, n > 0 {
                    AXUIElementSetAttributeValue(b, kAXValueAttribute as CFString, 0 as CFNumber)
                    return nil
                }
                let k = v.list.list(kAXChildrenAttribute).first?.list(kAXChildrenAttribute) ?? []
                return k.contains { $0.role == kAXStaticTextRole && !$0.label.isEmpty } && k.contains { $0.role == kAXGroupRole && ($0.value("AXIndex") as? Int) == 1 } ? true : nil
            }
            guard top == true else { throw Stop.message(tr("이 채팅방의 사진을 맨 위부터 읽지 못해 건너뛰었습니다.", "Skipped: couldn't read this chat's photos from the top.")) }
            return true
        }
        throw Stop.message(tr("서랍에서 이 채팅방을 찾지 못했습니다.", "Couldn't find this chat in the archive."))
    }

    private static func isEmpty(_ w: AXUIElement) -> Bool {
        let v = w.list(kAXChildrenAttribute).filter { $0.role == kAXStaticTextRole }.map { $0.string(kAXValueAttribute) }
        return v.contains("0개") && v.contains { $0.contains("사진이 없습니다") } && view(w) == nil
    }

    struct Pane { var list: AXUIElement; var bar: AXUIElement?; var frame: CGRect }

    static func view(_ w: AXUIElement) -> Pane? {
        for s in w.descendants(depth: 2) where s.role == kAXScrollAreaRole {
            guard let l = s.list(kAXChildrenAttribute).first(where: { $0.role == kAXListRole }), let f = s.frame,
                  !l.list(kAXChildrenAttribute).isEmpty else { continue }
            return Pane(list: l, bar: s.value(kAXVerticalScrollBarAttribute).map { $0 as! AXUIElement }, frame: f)
        }
        return nil
    }

    static func scroll(_ v: Pane, by dy: CGFloat) {
        guard let b = v.bar, let h = v.list.frame?.height, h > v.frame.height, let now = b.value(kAXValueAttribute) as? Double else { return }
        AXUIElementSetAttributeValue(b, kAXValueAttribute as CFString, min(1, now + Double(dy / (h - v.frame.height))) as CFNumber)
    }

    static func close(_ w: AXUIElement) {
        if let c = w.value(kAXCloseButtonAttribute) { AXUIElementPerformAction(c as! AXUIElement, kAXPressAction as CFString) }
    }

    static func saveWindows(_ ax: AXUIElement) -> [(AXUIElement, (ok: Int, failed: Int, expired: Bool, ended: Bool))] {
        ax.list(kAXWindowsAttribute).filter { $0.string(kAXTitleAttribute) == "저장" }.compactMap { w in
            let t = w.descendants(depth: 2).map { $0.string(kAXValueAttribute) }
            guard let line = t.first(where: { $0.contains("저장 완료:") && $0.contains("실패:") }) else { return nil }
            let n = line.split { !$0.isNumber }.compactMap { Int($0) }
            return n.count == 2 ? (w, (n[0], n[1], t.contains { $0.contains("만료") },
                                          t.contains { $0.contains("완료했습니다") || $0.contains("없습니다") || $0.contains("실패했습니다") })) : nil
        }
    }

    /// 보이는 사진들을 골라 한 번에 내려받는다.
    static func download(_ ax: AXUIElement, _ w: AXUIElement, _ outer: AXUIElement, _ cells: [AXUIElement]) throws -> (files: [String], expired: Int, failed: Int) {
        func clear() { if let x = bar(w)?.clear { AXUIElementPerformAction(x, kAXPressAction as CFString) } }
        if bar(w) != nil { clear(); _ = wait(2) { bar(w) == nil ? true : nil } }
        // 목록 선택을 바꾸면 각 사진에 체크 버튼이 생긴다. 실제 선택은 그 버튼으로 한다.
        AXUIElementSetAttributeValue(outer, kAXSelectedChildrenAttribute as CFString, cells as CFArray)
        for c in cells {
            guard let b = wait(1.5, { c.list(kAXChildrenAttribute).first { $0.role == kAXButtonRole } }) else { continue }
            AXUIElementPerformAction(b, kAXPressAction as CFString)
        }
        // 화면에 표시된 개수가 고른 개수와 다르면 엉뚱한 사진을 받지 않도록 멈춘다.
        guard wait(2, { bar(w)?.count == cells.count ? true : nil }) == true, let b = bar(w) else {
            let n = bar(w)?.count ?? 0; clear()
            throw Stop.message(tr("사진 \(cells.count)장을 고르려 했지만 \(n)장만 선택돼 건너뛰었습니다.", "Skipped: tried to select \(pl(cells.count, "photo")) but only \(n) got selected."))
        }
        for x in saveWindows(ax) { close(x.0) }   // 앞서 끝난 저장 창이 남아 있으면 결과를 헷갈린다
        let before = Paths.sources.map { ($0, Set(kakaoFiles($0))) }
        AXUIElementPerformAction(b.download, kAXPressAction as CFString)
        // "저장 완료: 3개 / 실패: 0개" 창을 기다렸다가 닫는다. 만료된 사진이 섞이면 제목이 바뀌고,
        // 묶음 사진은 한 칸이 여러 장이라 개수가 고른 칸보다 많을 수 있다.
        var last = -1, since = Date()
        guard let done = wait(batchTimeout, { () -> (AXUIElement, (ok: Int, failed: Int, expired: Bool, ended: Bool))? in
            if let x = saveWindows(ax).first, x.1.ok + x.1.failed >= cells.count {
                if x.1.ended { return x }
                // 처음 보는 제목이면 개수가 한동안 그대로일 때 끝난 것으로 본다.
                let n = x.1.ok + x.1.failed
                if n != last { last = n; since = Date() } else if Date().timeIntervalSince(since) > 8 { return x }
            }
            return w.list(kAXChildrenAttribute).contains { $0.role == kAXSheetRole } ? (w, (0, 0, false, false)) : nil
        }) else { clear(); throw Stop.message(tr("저장이 끝나지 않아 멈췄습니다.", "Stopped because the save didn't finish.")) }
        guard !CFEqual(done.0, w) else { throw Stop.message(tr("카카오톡이 저장 위치를 묻고 있습니다. 직접 저장하거나 취소해 주세요.", "KakaoTalk is asking where to save. Save or cancel it yourself.")) }
        close(done.0)
        _ = wait(2) { ax.list(kAXWindowsAttribute).contains { CFEqual($0, done.0) } ? nil : true }
        clear()
        _ = wait(2) { bar(w) == nil ? true : nil }
        // 카카오톡이 실제로 저장한 폴더를 찾는다. 앱에 적힌 폴더와 다르면 그쪽으로 바로잡는다.
        var files: [String] = []
        for (dir, old) in before {
            files = kakaoFiles(dir).filter { !old.contains($0) }
            if !files.isEmpty { if dir != Paths.source { Paths.use(dir) }; break }
        }
        if files.isEmpty, done.1.ok > 0 {
            throw Stop.fatal(tr("카카오톡이 사진을 저장한 폴더를 찾지 못해 멈췄습니다. 아래 고급 설정에서 카카오톡의 다운로드 폴더를 지정해 주세요.", "Stopped: couldn't find the folder where KakaoTalk saved the photos. Set KakaoTalk's download folder under Advanced."))
        }
        let lost = max(0, done.1.ok - files.count)   // 저장했다는데 다운로드 폴더에 없는 것
        return (files, done.1.expired ? done.1.failed : 0, lost + (done.1.expired ? 0 : done.1.failed))
    }

    /// 아래쪽 "N개 선택" 줄. 버튼에 이름이 없어 위치로 찾는다: 맨 오른쪽이 다운로드, 그 왼쪽이 공유.
    static func bar(_ w: AXUIElement) -> (count: Int, download: AXUIElement, clear: AXUIElement?)? {
        let kids = w.descendants(depth: 2)
        guard let t = kids.first(where: { $0.string(kAXValueAttribute).hasSuffix("개 선택") }), let tf = t.frame,
              let n = Int(t.string(kAXValueAttribute).filter(\.isNumber)) else { return nil }
        let row = kids.compactMap { e -> (AXUIElement, CGRect)? in
            guard e.role == kAXButtonRole, let f = e.frame, abs(f.midY - tf.midY) < 12 else { return nil }
            return (e, f)
        }.sorted { $0.1.minX < $1.1.minX }
        let right = row.filter { $0.1.minX > tf.maxX }
        guard right.count == 2 else { return nil }
        return (n, right[1].0, row.last { $0.1.maxX <= tf.minX + 2 }?.0)
    }

    static func kakaoFiles(_ dir: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .filter(Library.isKakaoFile).map(\.lastPathComponent)
    }

    static func wait<T>(_ seconds: TimeInterval, _ f: () -> T?) -> T? {
        let end = Date().addingTimeInterval(seconds)
        repeat {
            if let r = f() { return r }
            Thread.sleep(forTimeInterval: 0.1)
        } while Date() < end
        return nil
    }
}

extension AXUIElement {
    func value(_ a: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(self, a as CFString, &v) == .success ? v : nil
    }
    func list(_ a: String) -> [AXUIElement] { value(a) as? [AXUIElement] ?? [] }
    func string(_ a: String) -> String { value(a) as? String ?? "" }
    /// 한 줄 안의 글자를 순서대로 모은다. 요소마다 한 번만 물어봐서 긴 목록도 빠르다.
    func texts(depth: Int = 3) -> [(role: String, value: String)] {
        var v: CFArray?
        let names = [kAXRoleAttribute, kAXValueAttribute, kAXChildrenAttribute] as CFArray
        guard AXUIElementCopyMultipleAttributeValues(self, names, [], &v) == .success, let a = v as? [AnyObject], a.count == 3 else { return [] }
        let role = a[0] as? String ?? "", value = a[1] as? String ?? ""
        let own = [kAXStaticTextRole, kAXTextAreaRole].contains(role) ? [(role: role, value: value)] : []
        guard depth > 0, let kids = a[2] as? [AXUIElement] else { return own }
        return own + kids.flatMap { $0.texts(depth: depth - 1) }
    }
    var role: String { string(kAXRoleAttribute) }
    var enabled: Bool { value(kAXEnabledAttribute) as? Bool ?? false }
    var label: String {
        for a in [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute] {
            let s = string(a); if !s.isEmpty { return s }
        }
        return ""
    }
    var frame: CGRect? {
        guard let p = value(kAXPositionAttribute), let s = value(kAXSizeAttribute) else { return nil }
        var o = CGPoint.zero, z = CGSize.zero
        AXValueGetValue(p as! AXValue, .cgPoint, &o); AXValueGetValue(s as! AXValue, .cgSize, &z)
        return CGRect(origin: o, size: z)
    }
    /// 긴 목록(대화, 파일)에는 들어가지 않고 하위 요소를 모은다.
    func descendants(depth: Int = 6) -> [AXUIElement] {
        list(kAXChildrenAttribute).flatMap { c -> [AXUIElement] in
            let skip = depth == 0 || [kAXOutlineRole, kAXTableRole, kAXBrowserRole].contains(c.role)
            return [c] + (skip ? [] : c.descendants(depth: depth - 1))
        }
    }
}
