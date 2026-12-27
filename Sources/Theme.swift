import SwiftUI

/// 화면 밝기. 고르지 않으면 Mac 설정을 따른다.
enum Theme: String, CaseIterable, Identifiable {
    case system = "", light, dark
    static let key = "theme"
    var id: String { rawValue }
    var icon: String {
        switch self { case .system: "circle.lefthalf.filled"; case .light: "sun.max.fill"; case .dark: "moon.fill" }
    }
    var title: String {
        switch self { case .system: tr("Mac에 맞추기", "Same as Mac"); case .light: tr("밝게", "Light"); case .dark: tr("어둡게", "Dark") }
    }
    @MainActor static func apply() { ThemeStore.shared.apply() }
}

/// 고른 테마를 한곳에서 들고 있어, 어느 창에서 바꿔도 모든 창의 표시가 함께 바뀐다.
@MainActor final class ThemeStore: ObservableObject {
    static let shared = ThemeStore()
    @Published private(set) var theme = Theme(rawValue: UserDefaults.standard.string(forKey: Theme.key) ?? "") ?? .system

    func choose(_ t: Theme) {
        guard t != theme else { return }
        theme = t
        UserDefaults.standard.set(t.rawValue, forKey: Theme.key)
        // 화면을 그리는 도중에 밝기를 바꾸면 아이콘 표시가 갱신되지 않을 수 있어 다음 차례로 미룬다.
        DispatchQueue.main.async { self.apply() }
    }
    /// 여러 번 이어 눌러도 언제나 마지막에 고른 값으로 맞춘다.
    func apply() {
        let look = theme == .system ? nil : NSAppearance(named: theme == .light ? .aqua : .darkAqua)
        NSApp.appearance = look
        // 이미 떠 있는 팝오버는 열릴 때의 밝기를 붙들고 있어 직접 바꿔 준다. 메뉴 막대 아이콘은 배경화면을 따르므로 건드리지 않는다.
        for w in NSApp.windows where w.className.contains("Popover") { w.appearance = look ?? NSApp.effectiveAppearance }
    }
}

extension View {
    /// 팝오버 바탕은 뒤 화면을 비춰서 Mac과 다른 테마를 고르면 회색으로 보인다. 테마 색을 화살표까지 직접 깐다.
    func solidSurface() -> some View { background(Color(nsColor: .windowBackgroundColor).padding(-60)) }
}

/// 아이콘 세 개로 테마를 고른다.
struct ThemePicker: View {
    @ObservedObject private var store = ThemeStore.shared
    var body: some View {
        HStack(spacing: 2) {
            ForEach(Theme.allCases) { t in
                let on = store.theme == t
                Button { store.choose(t) } label: {
                    Image(systemName: t.icon).font(.system(size: 13, weight: .medium)).frame(width: 34, height: 24).contentShape(Rectangle())
                        .foregroundStyle(on ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                        .background { if on { Capsule().fill(Look.accent) } }
                }.buttonStyle(.plain).help(t.title).accessibilityLabel(t.title).accessibilityAddTraits(on ? .isSelected : [])
            }
        }.padding(2).background(.primary.opacity(0.08), in: Capsule())
    }
}
