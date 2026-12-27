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
    static func apply() {
        let t = Theme(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .system
        NSApp.appearance = t == .system ? nil : NSAppearance(named: t == .light ? .aqua : .darkAqua)
    }
}

/// 아이콘 세 개로 테마를 고른다.
struct ThemePicker: View {
    @AppStorage(Theme.key) private var theme = ""
    var body: some View {
        HStack(spacing: 2) {
            ForEach(Theme.allCases) { t in
                let on = theme == t.rawValue
                Button { theme = t.rawValue; Theme.apply() } label: {
                    Image(systemName: t.icon).font(.system(size: 13, weight: .medium)).frame(width: 34, height: 24).contentShape(Rectangle())
                        .foregroundStyle(on ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                        .background { if on { Capsule().fill(Look.accent) } }
                }.buttonStyle(.plain).help(t.title).accessibilityLabel(t.title).accessibilityAddTraits(on ? .isSelected : [])
            }
        }.padding(2).background(.primary.opacity(0.08), in: Capsule())
    }
}
