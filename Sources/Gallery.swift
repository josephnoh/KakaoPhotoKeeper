import SwiftUI

enum Look {
    static let brand = LinearGradient(colors: [Color(red: 0.16, green: 0.29, blue: 0.61), Color(red: 0.11, green: 0.54, blue: 0.59)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing)
    static let accent = Color(red: 0.16, green: 0.50, blue: 0.68)
    static let side = Color(nsColor: .controlBackgroundColor)
}

extension Item {
    var isVideo: Bool { ["mp4", "mov"].contains((file as NSString).pathExtension.lowercased()) }
    var roomText: String { name.isEmpty ? tr("채팅방 모름", "Unknown chat") : name }
    var monthKey: String { month ?? String(Library.day(date).prefix(7)) }
}

/// 격자 확대 단계. 칸의 최소 너비로 정하므로 창이 넓으면 한 줄에 더 많이 보인다.
enum Zoom {
    static let sizes: [CGFloat] = [48, 80, 120, 175, 270, 400]
    static let normal = 2
    static func clamp(_ n: Int) -> Int { min(max(n, 0), sizes.count - 1) }
}

/// 지금 화면에 보이는 사진과 확대·축소의 기준 사진. 바뀔 때마다 화면을 다시 그리지 않도록 상태로 두지 않는다.
final class Seen {
    var ids: Set<String> = []
    var zoom: Int?
    private var anchor: String?
    /// 크기를 거듭 바꿔도 밀리지 않도록, 기준 사진이 화면에 있는 동안은 바꾸지 않는다. 맨 위를 보고 있으면 nil.
    func hold(_ items: [Item]) -> String? {
        if let a = anchor, ids.contains(a) { return a }
        let n = items.firstIndex { ids.contains($0.id) } ?? 0
        anchor = n > 0 ? items[n].id : nil
        return anchor
    }
}

struct ContentView: View {
    @ObservedObject var library: Library
    @ObservedObject var saver: AutoSaver
    @ObservedObject var weekly: Weekly
    @ObservedObject private var sharer = Sharer.shared
    @State private var query = ""
    @State private var viewing: String?          // 크게 보는 사진
    @State private var picked: Set<String> = []  // 골라 둔 사진
    @State private var doomed: [Item] = []       // 지울지 묻는 사진
    @State private var showAuto = false
    @State private var showSetup = false
    @State private var granted = false
    @State private var needsPlace = !Paths.chosen
    @AppStorage("byRoom") private var byRoom = true
    @AppStorage("zoom") private var zoomStored = Zoom.normal
    private var zoom: Int { Zoom.clamp(zoomStored) }
    @State private var pinchFrom: CGFloat = 1    // 두 손가락 확대에서 마지막으로 단계를 바꾼 배율
    @State private var seen = Seen()
    @State private var room: String?
    @State private var month: String?
    @State private var showGone = false          // 지운 사진 칸을 보고 있는지

    struct Group: Identifiable { var id: String; var title: String; var items: [Item] }

    private var hits: [Item] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? library.items : library.items.filter {
            "\($0.name) \($0.memo) \($0.originalName) \($0.when) \($0.whenText)".localizedCaseInsensitiveContains(q)
        }
    }
    /// 사진이 많은 방부터. 방을 모르는 사진은 맨 아래.
    private func rooms(_ items: [Item]) -> [Group] {
        Dictionary(grouping: items, by: \.name).map { Group(id: $0.key, title: $0.value[0].roomText, items: $0.value) }.sorted { a, b in
            if a.id.isEmpty != b.id.isEmpty { return b.id.isEmpty }
            return a.items.count != b.items.count ? a.items.count > b.items.count : a.id < b.id
        }
    }
    private func months(_ items: [Item]) -> [Group] {
        [Group(id: "", title: tr("전체 날짜", "All dates"), items: items)]
            + Dictionary(grouping: items, by: \.monthKey).sorted { $0.key > $1.key }.map { Group(id: $0.key, title: Span.text($0.key), items: $0.value) }
    }
    private func days(_ items: [Item]) -> [(String, [Item])] {
        // 저장한 날만 아는 사진은 대화 날짜 묶음과 섞지 않는다.
        Dictionary(grouping: items) { $0.when + ($0.month == nil ? "!" : "") }.sorted { $0.key > $1.key }
    }

    var body: some View {
        let items = hits
        let groups = items.isEmpty ? [] : byRoom ? rooms(items) : months(items)
        let now = groups.first { $0.id == (byRoom ? room : month) } ?? groups.first
        ZStack {
            VStack(spacing: 0) {
                if let e = library.error {
                    HStack {
                        Label(e, systemImage: "exclamationmark.triangle"); Spacer()
                        Button(tr("닫기", "Close")) { library.error = nil }
                    }.padding(10).background(.orange.opacity(0.2))
                }
                HStack(spacing: 0) {
                    sidebar(groups, now)
                    Divider()
                    if showGone { GoneView(library: library, query: query, openAuto: openAuto) } else if let now { page(now) } else { empty }
                }
            }
            if let id = viewing, let now, now.items.contains(where: { $0.id == id }) {
                Viewer(library: library, items: now.items, current: $viewing) { doomed = [$0] }.transition(.opacity)
            }
        }
        .overlay(alignment: .bottom) { toast }
        .disabled(saver.loading)
        .overlay { if saver.loading && !showAuto { LoadingCover() } }
        .tint(Look.accent)
        .searchable(text: $query, prompt: tr("채팅방, 메모, 날짜 검색", "Search chats, notes, dates"))
        .toolbar {
            InviteButton()
            Button { NSWorkspace.shared.open(library.root) } label: { Label(tr("폴더 열기", "Open Folder"), systemImage: "folder") }.help(tr("보관 폴더 열기", "Open the library folder"))
        }
        .sheet(isPresented: $showAuto) { AutoView(library: library, saver: saver, weekly: weekly) }
        .sheet(isPresented: $showSetup, onDismiss: { if granted { granted = false; findRooms() } }) {
            SetupView(library: library, step: needsPlace ? .place : .permission, onPlaced: { needsPlace = false }) { granted = true; showSetup = false }
        }
        .sheet(item: Binding(get: { doomed.isEmpty ? nil : Doomed(items: doomed) }, set: { if $0 == nil { doomed = [] } })) { d in
            EraseView(urls: d.items.map(library.url), title: d.items.count == 1 ? tr("이 사진을 보관함에서 지울까요?", "Delete this photo from the library?") : tr("\(d.items.count)개를 보관함에서 지울까요?", "Delete \(pl(d.items.count, "item")) from the library?"),
                      message: tr("다시 필요하면 왼쪽 아래 “지운 사진”에서 되살릴 수 있습니다.\nMac 휴지통을 비우면 되살릴 수 없습니다.", "You can restore from “Deleted Photos” at the bottom left.\nAfter you empty the Mac's Trash, you can't."),
                      action: tr("휴지통으로 옮기기", "Move to Trash"), cancel: { doomed = [] }) { erase(d.items, in: now?.items ?? []) }
        }
        .onAppear { if needsPlace || Permission.state != .ready { showSetup = true } }
        .onChange(of: byRoom) { picked = []; showGone = false }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in library.checkGone() }
        .onChange(of: query) { picked = []; viewing = nil }
    }

    private func erase(_ list: [Item], in shown: [Item]) {
        // 크게 보던 사진을 지우면 옆 사진으로 넘어간다.
        if let v = viewing, list.contains(where: { $0.id == v }), let i = shown.firstIndex(where: { $0.id == v }) {
            viewing = shown.count > 1 ? shown[i + 1 < shown.count ? i + 1 : i - 1].id : nil
        }
        library.remove(list); picked.subtract(list.map(\.id)); doomed = []
    }

    // MARK: 왼쪽 목록

    private func sidebar(_ groups: [Group], _ now: Group?) -> some View {
        VStack(spacing: 0) {
            Picker(tr("보기", "View"), selection: $byRoom) {
                Text(tr("채팅방별", "By Chat")).tag(true)
                Text(tr("날짜별", "By Date")).tag(false)
            }.pickerStyle(.segmented).labelsHidden().padding(12)
            ScrollView {
                LazyVStack(spacing: 2) { ForEach(groups) { g in row(g, !showGone && g.id == now?.id) } }.padding(.horizontal, 8)
            }
            Divider()
            goneRow
            Divider()
            footer
        }.frame(width: 260).background(Look.side)
    }

    private func row(_ g: Group, _ on: Bool) -> some View {
        Button {
            if byRoom { room = g.id } else { month = g.id }
            picked = []; showGone = false
        } label: {
            HStack(spacing: 10) {
                Tile(url: library.url(g.items[0]), size: 120).frame(width: 42, height: 42).clipShape(RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 2) {
                    Text(g.title).font(.body.weight(on ? .semibold : .regular)).lineLimit(1)
                    Text(byRoom ? g.items[0].whenText : tr("채팅방 \(Set(g.items.map(\.name)).count)곳", "\(pl(Set(g.items.map(\.name)).count, "chat"))")).font(.caption).foregroundStyle(on ? .white.opacity(0.8) : .secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                Text("\(g.items.count)").font(.caption.bold()).monospacedDigit().foregroundStyle(on ? .white : .secondary)
            }
            .padding(7).contentShape(Rectangle())
            .foregroundStyle(on ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .background { if on { RoundedRectangle(cornerRadius: 11).fill(Look.brand) } }
        }.buttonStyle(.plain).help(g.title).accessibilityAddTraits(on ? .isSelected : [])
    }

    private var goneRow: some View {
        Button { showGone = true; picked = []; library.checkGone() } label: {
            HStack(spacing: 10) {
                Image(systemName: "trash").frame(width: 42)
                Text(tr("지운 사진", "Deleted Photos")).fontWeight(showGone ? .semibold : .regular)
                Spacer(minLength: 4)
                Text("\(library.gone.count)").font(.caption.bold()).monospacedDigit().foregroundStyle(showGone ? .white : .secondary)
            }
            .padding(.horizontal, 7).padding(.vertical, 9).contentShape(Rectangle())
            .foregroundStyle(showGone ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .background { if showGone { RoundedRectangle(cornerRadius: 11).fill(Look.brand) } }
        }.buttonStyle(.plain).padding(8).help(tr("지운 사진 보기와 되살리기", "See and restore deleted photos")).accessibilityAddTraits(showGone ? .isSelected : [])
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: openAuto) {
                HStack {
                    if saver.running { ProgressView().controlSize(.small) } else { Image(systemName: "square.and.arrow.down.on.square.fill") }
                    Text(saver.running ? tr("저장하는 중", "Saving") : tr("최근 사진 저장", "Save Recent Photos")).fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 9).foregroundStyle(.white)
                .background(Look.brand, in: RoundedRectangle(cornerRadius: 10)).contentShape(Rectangle())
            }.buttonStyle(.plain).help(tr("최근 30일 채팅방의 사진을 한 번에 저장", "Save photos from chats active in the last 30 days"))
            Text(saver.running ? saver.status : status).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            PrivacyLink()
            AboutRow(busy: saver.running)
        }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
    }
    private var status: String {
        let f = Date.FormatStyle.dateTime.locale(Lang.locale).month().day()
        let day = weekly.last.map { $0.formatted(f) } ?? tr("없음", "Never"), last = tr("마지막 저장 \(day)", "Last save: \(day)")
        return weekly.on && weekly.next > Date() ? tr("\(last) · 다음 \(weekly.next.formatted(f))", "\(last) · Next: \(weekly.next.formatted(f))") : last
    }
    private func openAuto() { if !needsPlace && Permission.state == .ready { findRooms() } else { showSetup = true } }
    /// 채팅방을 먼저 찾고, 끝나면 방 고르는 창을 띄운다. 찾지 못했을 때도 창을 띄워 까닭을 보여준다.
    private func findRooms() {
        if saver.running || !saver.jobs.isEmpty || saver.roomsFresh { showAuto = true } else { saver.loadRooms { _ in showAuto = true } }
    }

    // MARK: 오른쪽 사진

    private func page(_ g: Group) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(g.title).font(.title2.bold()).lineLimit(1).help(g.title)
                Text(summary(g.items)).foregroundStyle(.secondary).lineLimit(1).layoutPriority(-1)
                Spacer()
                zoomer
                Button(picked.isEmpty ? tr("모두 선택", "Select All") : tr("선택 해제", "Deselect")) { picked = picked.isEmpty ? Set(g.items.map(\.id)) : [] }
            }.padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 10)
            ScrollViewReader { p in
                ScrollView {
                    grid(sections(g.items)).padding(.horizontal, 20).padding(.top, 4).padding(.bottom, picked.isEmpty ? 20 : 80)
                }
                .onScrollTargetVisibilityChange(idType: String.self, threshold: 0.5) { seen.ids = Set($0) }
                .onAppear {
                    // 크기가 바뀌어도 보던 사진이 화면에 남게 한다. 맨 위를 보고 있었으면 그대로 둔다.
                    defer { seen.zoom = zoom }
                    guard let z = seen.zoom, z != zoom, let id = seen.hold(sections(g.items).flatMap(\.items)) else { return }
                    p.scrollTo(id, anchor: .top)
                }
                .id(zoom) // 격자를 새로 만든다. 그대로 두고 칸 크기만 바꾸면 긴 목록에서 위치를 잃는다.
            }.id("\(byRoom)\(g.id)").simultaneousGesture(pinch)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .bottom) { if !picked.isEmpty { bar(g.items.filter { picked.contains($0.id) }) } }
        .animation(.spring(duration: 0.3), value: picked.isEmpty)
    }
    private func summary(_ items: [Item]) -> String {
        let v = items.filter(\.isVideo).count
        return tr("사진 \(items.count - v)장", "\(pl(items.count - v, "photo"))") + (v > 0 ? tr(" · 동영상 \(v)개", " · \(pl(v, "video"))") : "")
    }

    // MARK: 확대와 축소

    private var zoomer: some View {
        HStack(spacing: 6) {
            zoomButton("minus", -1, "-", tr("축소: 한 번에 더 많이 보기 (⌘−)", "Zoom out: see more at once (⌘−)"))
            Slider(value: Binding(get: { Double(zoom) }, set: { zoomStored = Zoom.clamp(Int($0.rounded())) }), in: 0...Double(Zoom.sizes.count - 1))
                .controlSize(.small).frame(width: 90).accessibilityLabel(tr("사진 크기", "Photo size"))
            zoomButton("plus", 1, "=", tr("확대: 더 크게 보기 (⌘+)", "Zoom in: see larger (⌘+)"))
        }
        .background { Button("") { step(1) }.keyboardShortcut("+", modifiers: .command).opacity(0).accessibilityHidden(true) }
        .disabled(viewing != nil).fixedSize()
    }
    private func zoomButton(_ s: String, _ by: Int, _ key: KeyEquivalent, _ help: String) -> some View {
        Button { step(by) } label: { Image(systemName: s).frame(width: 20, height: 20).contentShape(Rectangle()) }
            .buttonStyle(.plain).keyboardShortcut(key, modifiers: .command)
            .disabled(Zoom.clamp(zoom + by) == zoom).help(help).accessibilityLabel(by > 0 ? tr("확대", "Zoom in") : tr("축소", "Zoom out"))
    }
    private func step(_ by: Int) { zoomStored = Zoom.clamp(zoom + by) }
    /// 트랙패드에서 두 손가락을 벌리면 크게, 오므리면 작게. 한 번에 여러 단계도 넘어간다.
    private var pinch: some Gesture {
        MagnifyGesture()
            .onChanged { v in
                let r = v.magnification / pinchFrom
                if r > 1.3 { step(1); pinchFrom = v.magnification } else if r < 0.77 { step(-1); pinchFrom = v.magnification }
            }
            .onEnded { _ in pinchFrom = 1 }
    }

    /// 이보다 작으면 사진 아래 글씨를 뺀다. 날짜는 묶음 제목과 도움말로 알 수 있다.
    private var small: Bool { Zoom.sizes[zoom] < 100 }
    private func sections(_ items: [Item]) -> [Group] {
        byRoom ? Array(months(items).dropFirst()) : days(items).map { Group(id: $0.0, title: $0.1[0].whenText, items: $0.1) }
    }

    private func grid(_ groups: [Group]) -> some View {
        let gap: CGFloat = small ? 3 : 14
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: Zoom.sizes[zoom]), spacing: gap)], spacing: small ? 3 : 16) {
            ForEach(groups) { g in
                Section {
                    ForEach(g.items) { i in
                        Cell(library: library, item: i, caption: caption(i), width: Zoom.sizes[zoom], on: picked.contains(i.id), choosing: !picked.isEmpty,
                             open: { withAnimation(.easeOut(duration: 0.18)) { viewing = i.id } },
                             toggle: { if picked.remove(i.id) == nil { picked.insert(i.id) } },
                             remove: { doomed = [i] })
                    }
                } header: {
                    HStack(spacing: 8) { Text(g.title).font(.headline); Text(tr("\(g.items.count)개", "\(pl(g.items.count, "item"))")).foregroundStyle(.secondary); Spacer() }
                        .padding(.top, g.id == groups[0].id ? 0 : 12).padding(.bottom, small ? 5 : 0)
                }
            }
        }.scrollTargetLayout()
    }
    /// 날짜별로 볼 때는 채팅방을, 채팅방별로 볼 때는 날짜를 사진 아래에 적는다.
    private func caption(_ i: Item) -> String {
        let main = byRoom ? i.whenText : i.roomText
        return i.memo.isEmpty ? main : "\(main) · \(i.memo)"
    }

    private func bar(_ list: [Item]) -> some View {
        HStack(spacing: 12) {
            Text(tr("\(list.count)개 선택", "\(list.count) selected")).font(.headline).monospacedDigit()
            Divider().frame(height: 20)
            Button { doomed = list } label: { Image(systemName: "trash") }.help(tr("보관함에서 지우기", "Delete from library"))
            ShareButton(urls: list.map(library.url))
        }
        .controlSize(.large).padding(.horizontal, 18).padding(.vertical, 10)
        .background(Color(nsColor: .controlBackgroundColor), in: Capsule())
        .overlay(Capsule().stroke(.primary.opacity(0.12))).shadow(color: .black.opacity(0.3), radius: 14, y: 5)
        .padding(.bottom, 18).transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private var empty: some View {
        ContentUnavailableView(query.isEmpty ? tr("아직 보관한 사진이 없습니다", "No saved photos yet") : tr("검색 결과가 없습니다", "No results"), systemImage: "photo.on.rectangle",
                               description: Text(query.isEmpty ? tr("왼쪽 아래 최근 사진 저장을 누르면 카카오톡 사진을 모아 옵니다.", "Click Save Recent Photos at the bottom left to collect your KakaoTalk photos.") : tr("채팅방, 메모, 날짜(예: 2026-12)로 찾을 수 있습니다.", "Search by chat, note or date (for example, 2026-12).")))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var toast: some View {
        if let n = sharer.note {
            Text(n).font(.callout).multilineTextAlignment(.center).foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 10)
                .background(.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 12)).frame(maxWidth: 460).padding(.bottom, 84)
                .task(id: n) { try? await Task.sleep(for: .seconds(5)); if !Task.isCancelled { sharer.note = nil } }
        }
    }
}

struct Doomed: Identifiable { let items: [Item]; var id: String { "\(items.count) \(items[0].id)" } }

/// 지우기 전에 묻는 창. 시스템 확인 창은 반투명한 빨간 버튼에 빨간 글씨라 읽기 어려워 직접 그린다.
struct EraseView: View {
    let urls: [URL]
    let title: String
    let message: String
    let action: String
    let cancel: () -> Void
    let erase: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 8) {
                ForEach(urls.prefix(4), id: \.self) { u in
                    Tile(url: u, size: 200).frame(width: 66, height: 66).clipShape(RoundedRectangle(cornerRadius: 9))
                }
                if urls.count > 4 { Text("+\(urls.count - 4)").font(.headline).foregroundStyle(.secondary) }
            }
            VStack(spacing: 6) {
                Text(title).font(.title3.bold())
                Text(message).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                Button(action: cancel) { label(tr("취소", "Cancel"), Color.primary.opacity(0.1)) }.keyboardShortcut(.cancelAction)
                Button(action: erase) { label(action, Color(red: 0.78, green: 0.13, blue: 0.13)).foregroundStyle(.white) }
            }.buttonStyle(.plain)
        }
        .padding(22).frame(width: 400).background(Color(nsColor: .windowBackgroundColor))
    }
    private func label(_ t: String, _ fill: Color) -> some View {
        Text(t).font(.body.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 10)
            .background(fill, in: RoundedRectangle(cornerRadius: 10)).contentShape(Rectangle())
    }
}

/// 격자 한 칸. 누르면 크게 보고, 왼쪽 위 동그라미로 여러 장을 고른다.
struct Cell: View {
    let library: Library
    let item: Item
    let caption: String
    let width: CGFloat   // 칸의 최소 너비
    let on: Bool
    let choosing: Bool
    let open: () -> Void
    let toggle: () -> Void
    let remove: () -> Void
    @State private var over = false
    private var small: Bool { width < 100 }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: small ? 4 : 12) }

    var body: some View {
        Button(action: choosing ? toggle : open) {
            VStack(alignment: .leading, spacing: 6) {
                Tile(url: library.url(item), size: small ? 200 : width < 250 ? 400 : 900).aspectRatio(1, contentMode: .fit)
                    .overlay(alignment: .bottomTrailing) { if item.isVideo { VideoMark().scaleEffect(small ? 0.6 : 1, anchor: .bottomTrailing).padding(small ? 3 : 8) } }
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(on ? Look.accent : .primary.opacity(0.08), lineWidth: on ? (small ? 3 : 4) : 1))
                    .shadow(color: .black.opacity(over ? 0.28 : 0), radius: 8, y: 3)
                if !small { Text(caption).font(.caption).foregroundStyle(.secondary).lineLimit(1).padding(.leading, 2) }
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain).help("\(caption)\n\(item.addedText)").accessibilityLabel("\(item.roomText), \(item.whenText), " + (item.isVideo ? tr("동영상", "Video") : tr("사진", "Photo")))
        .overlay(alignment: .topLeading) {
            if over || choosing {
                Button(action: toggle) {
                    Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: small ? 15 : 22, weight: .medium))
                        .foregroundStyle(.white, on ? Look.accent : .black.opacity(0.35)).shadow(radius: 2).padding(small ? 3 : 8).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(on ? tr("선택 해제", "Deselect") : tr("선택", "Select"))
            }
        }
        .onHover { over = $0 }.animation(.easeOut(duration: 0.12), value: over)
        .contextMenu {
            Button(tr("전달할 사진으로 선택", "Select to share"), action: toggle)
            Button(tr("복사", "Copy")) { Sharer.shared.copy([library.url(item)]) }
            Button(tr("Finder에서 보기", "Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([library.url(item)]) }
            Divider()
            Button(tr("보관함에서 지우기…", "Delete from Library…"), role: .destructive, action: remove)
        }
    }
}

struct VideoMark: View {
    var body: some View { Image(systemName: "play.fill").font(.caption).foregroundStyle(.white).padding(7).background(.black.opacity(0.6), in: Circle()) }
}

/// 칸을 꽉 채우는 썸네일
struct Tile: View {
    let url: URL
    let size: CGFloat
    var body: some View { Color.gray.opacity(0.18).overlay { Thumb(url: url, size: size, fill: true) }.clipped() }
}

/// 사진 한 장을 창 가득 보여준다. 화살표 키로 넘기고 Esc 로 닫는다.
struct Viewer: View {
    let library: Library
    let items: [Item]
    @Binding var current: String?
    let remove: (Item) -> Void
    @State private var info = false
    @State private var name = ""
    @State private var memo = ""

    private var at: Int { items.firstIndex { $0.id == current } ?? 0 }
    private var item: Item { items[at] }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Button(action: close) { Image(systemName: "chevron.left").font(.title3.bold()).frame(width: 30, height: 30).contentShape(Rectangle()) }
                    .keyboardShortcut(.cancelAction).help(tr("닫기 (Esc)", "Close (Esc)")).accessibilityLabel(tr("닫기", "Close"))
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.roomText).font(.headline).lineLimit(1)
                    Text("\(item.whenText) · \(at + 1) / \(items.count) · \(item.addedText)" + (item.memo.isEmpty ? "" : " · \(item.memo)")).font(.caption).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                }
                Spacer()
                icon("info.circle", tr("이름과 메모", "Name and note")) { if info { keep() } else { fillIn() }; info.toggle() }
                icon("doc.on.doc", tr("복사", "Copy")) { Sharer.shared.copy([library.url(item)]) }
                icon("folder", tr("Finder에서 보기", "Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([library.url(item)]) }
                icon("trash", tr("보관함에서 지우기", "Delete from library")) { remove(item) }
                ShareButton(urls: [library.url(item)]).controlSize(.large)
            }.padding(.horizontal, 16).padding(.vertical, 10)
            if info {
                HStack {
                    TextField(tr("채팅방 이름", "Chat name"), text: $name).frame(width: 220)
                    TextField(tr("메모", "Note"), text: $memo)
                    Button(tr("저장", "Save")) { keep(); info = false }.keyboardShortcut(.defaultAction)
                }.textFieldStyle(.roundedBorder).padding(.horizontal, 16).padding(.bottom, 10)
            }
            ZStack {
                Thumb(url: library.url(item), size: 1800).id(item.id).padding(.horizontal, 64).padding(.vertical, 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .onTapGesture(count: 2) { NSWorkspace.shared.open(library.url(item)) }
                if item.isVideo {
                    Button { NSWorkspace.shared.open(library.url(item)) } label: {
                        Image(systemName: "play.fill").font(.system(size: 34)).padding(24).background(.black.opacity(0.6), in: Circle())
                    }.buttonStyle(.plain).help(tr("동영상 재생", "Play video")).accessibilityLabel(tr("동영상 재생", "Play video"))
                }
                HStack { arrow("chevron.left", -1, .leftArrow, tr("이전 사진", "Previous photo")); Spacer(); arrow("chevron.right", 1, .rightArrow, tr("다음 사진", "Next photo")) }.padding(.horizontal, 12)
            }
            strip
        }
        .buttonStyle(.plain).foregroundStyle(.white)
        .background(Color(white: 0.07)).environment(\.colorScheme, .dark)
        .onChange(of: current) { fillIn() }
    }

    private var strip: some View {
        ScrollViewReader { p in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 6) {
                    ForEach(items) { i in
                        Button { move(to: i.id) } label: {
                            Tile(url: library.url(i), size: 120).frame(width: 54, height: 54).clipShape(RoundedRectangle(cornerRadius: 7))
                                .overlay(RoundedRectangle(cornerRadius: 7).stroke(.white, lineWidth: i.id == item.id ? 3 : 0)).opacity(i.id == item.id ? 1 : 0.55)
                        }.id(i.id).accessibilityLabel(i.whenText)
                    }
                }.padding(.horizontal, 16).padding(.vertical, 4)
            }
            .frame(height: 70)
            .onAppear { p.scrollTo(item.id, anchor: .center) }
            .onChange(of: current) { withAnimation { p.scrollTo(item.id, anchor: .center) } }
        }
    }

    private func icon(_ s: String, _ help: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: s).font(.title3).frame(width: 30, height: 30).contentShape(Rectangle()) }.help(help).accessibilityLabel(help)
    }
    private func arrow(_ s: String, _ by: Int, _ key: KeyEquivalent, _ label: String) -> some View {
        let ok = items.indices.contains(at + by)
        // 메모를 적는 동안에는 화살표 키를 글자 이동에 쓴다.
        return Button { if ok { move(to: items[at + by].id) } } label: {
            Image(systemName: s).font(.title2.bold()).frame(width: 44, height: 44).background(.white.opacity(0.12), in: Circle()).contentShape(Circle())
        }.keyboardShortcut(info ? nil : KeyboardShortcut(key, modifiers: [])).disabled(!ok).opacity(ok ? 1 : 0.2).accessibilityLabel(label)
    }
    private func move(to id: String) { if info { keep() }; current = id }
    private func close() { if info { keep() }; withAnimation(.easeOut(duration: 0.18)) { current = nil } }
    private func fillIn() { name = item.name; memo = item.memo }
    private func keep() { if name != item.name || memo != item.memo { library.update(item, name: name, memo: memo) } }
}
