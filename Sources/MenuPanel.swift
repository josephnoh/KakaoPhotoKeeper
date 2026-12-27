import SwiftUI

/// 메뉴 막대 아이콘을 누르면 뜨는 전용 창
struct MenuPanel: View {
    @ObservedObject var weekly: Weekly
    @ObservedObject var saver: AutoSaver
    @ObservedObject var library: Library
    @ObservedObject private var updater = Updater.shared
    @ObservedObject private var sharer = Sharer.shared
    @State private var inviting = false
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss

    private func text(_ d: Date) -> String { d.formatted(.dateTime.locale(Lang.locale).month().day().weekday().hour().minute()) }
    private func openLibrary() { dismiss(); openWindow(id: "main"); NSApp.activate() }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 38, height: 38)
                VStack(alignment: .leading, spacing: 1) {
                    Text(tr("톡사진보관함", "KakaoPhotoKeeper")).font(.headline).lineLimit(1).minimumScaleFactor(0.75)
                    Text(tr("보관 \(library.items.count)개", pl(library.items.count, "saved item"))).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                ThemePicker()
            }
            if !weekly.note.isEmpty && !saver.running {
                Label(weekly.note, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                big(tr("보관함 열기", "Open Library"), "photo.on.rectangle.angled", main: true, openLibrary)
                if saver.running {
                    big(tr("중지", "Stop"), "stop.fill") { saver.cancel() }.disabled(saver.loading)
                } else {
                    big(tr("지금 저장", "Save Now"), "square.and.arrow.down") { weekly.runNow() }
                }
            }
            if saver.running {
                HStack { ProgressView().controlSize(.small); Text(saver.status).font(.caption).lineLimit(2) }
            }
            VStack(alignment: .leading, spacing: 6) {
                Toggle(isOn: Binding(get: { weekly.on }, set: { weekly.set($0) })) { Text(tr("매주 자동 저장", "Save every week")).frame(maxWidth: .infinity, alignment: .leading) }
                    .toggleStyle(.switch).controlSize(.small)
                Text(tr("마지막 저장: ", "Last save: ") + (weekly.last.map(text) ?? tr("없음", "Never"))).font(.caption).foregroundStyle(.secondary)
                if weekly.on {
                    Text(weekly.next > Date() ? tr("다음 예정: \(text(weekly.next))", "Next: \(text(weekly.next))") : tr("다음 예정: 3분 이상 자리를 비우면 시작", "Next: starts when you're away for 3 minutes")).font(.caption).foregroundStyle(.secondary)
                }
            }.padding(10).background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 0) {
                if case .found(let v) = updater.state {
                    row(tr("새 버전 \(v) 설치", "Install version \(v)"), "arrow.down.circle.fill") { updater.install(v) }.disabled(saver.running)
                }
                row(tr("친구에게 공유하기", "Share with Friends"), "gift", trailing: inviting ? "chevron.up" : "chevron.down") { inviting.toggle() }
                if inviting {
                    InviteTiles { act in dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: act) }.padding(.vertical, 6)
                }
                row(tr("처음 쓰는 방법", "How to Use"), "questionmark.circle", trailing: "arrow.up.forward") { dismiss(); NSWorkspace.shared.open(Invite.guidePage) }
                row(tr("종료", "Quit"), "power") { NSApp.terminate(nil) }
            }
            if let n = sharer.note { Text(n).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }
        .padding(14).frame(width: 320).background(Color(nsColor: .windowBackgroundColor)).tint(Look.accent)
        .onDisappear { inviting = false }
    }

    private func big(_ t: String, _ icon: String, main: Bool = false, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            VStack(spacing: 5) { Image(systemName: icon).font(.title3); Text(t).font(.callout.weight(.medium)) }
                .frame(maxWidth: .infinity).frame(height: 58).contentShape(Rectangle())
                .foregroundStyle(main ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .background(main ? AnyShapeStyle(Look.brand) : AnyShapeStyle(.primary.opacity(0.09)), in: RoundedRectangle(cornerRadius: 11))
        }.buttonStyle(.plain)
    }
    private func row(_ t: String, _ icon: String, trailing: String? = nil, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: 9) {
                Image(systemName: icon).frame(width: 20).foregroundStyle(.secondary)
                Text(t); Spacer()
                if let trailing { Image(systemName: trailing).font(.caption).foregroundStyle(.tertiary) }
            }.padding(.horizontal, 6).padding(.vertical, 7).contentShape(Rectangle())
        }.buttonStyle(HoverTile())
    }
}
