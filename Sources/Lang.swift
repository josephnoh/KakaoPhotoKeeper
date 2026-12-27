import Foundation

/// 화면 언어. 고르지 않으면 Mac의 언어를 따르고, 한국어가 아니면 영어로 보여준다.
enum Lang {
    static let key = "language"   // "", "ko", "en"
    private static let system: Bool = {
        // 앱별 설정이 아니라 Mac 전체의 언어 순서를 본다.
        let l = CFPreferencesCopyValue("AppleLanguages" as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String]
        return !(l?.first ?? Locale.preferredLanguages.first ?? "ko").hasPrefix("ko")
    }()
    static var english: Bool {
        switch UserDefaults.standard.string(forKey: key) { case "en": return true; case "ko": return false; default: return system }
    }
    static var locale: Locale { Locale(identifier: english ? "en_US" : "ko_KR") }
    static func set(_ v: String) {
        UserDefaults.standard.set(v, forKey: key)
        // 메뉴 막대의 기본 메뉴처럼 macOS가 그리는 글자는 다음에 켤 때부터 바뀐다.
        if v.isEmpty { UserDefaults.standard.removeObject(forKey: "AppleLanguages") } else { UserDefaults.standard.set([v], forKey: "AppleLanguages") }
    }
}

/// 화면에 보이는 글은 모두 이 함수로 두 언어를 함께 적는다. 카카오톡 화면에서 찾는 글자는 번역하지 않는다.
func tr(_ ko: @autoclosure () -> String, _ en: @autoclosure () -> String) -> String { Lang.english ? en() : ko() }
/// 영어의 단수와 복수: 1 photo, 2 photos
func pl(_ n: Int, _ one: String, _ many: String? = nil) -> String { "\(n) \(n == 1 ? one : many ?? one + "s")" }
