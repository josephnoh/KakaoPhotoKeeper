import Foundation
import ApplicationServices

struct Room: Identifiable, Equatable {
    var name: String
    var members: String      // "4" 처럼 인원수, 1:1 이면 빈 문자열
    var ordinal: Int         // 이름과 인원이 같은 방이 여럿일 때 목록에서 몇 번째인지
    var lastChat: Date
    var isAd: Bool           // 마지막 메시지가 "(광고)"로 시작
    var isChannel: Bool      // 카카오톡 채널 목록에 있는 이름
    var isFriend: Bool       // 친구 목록에 있는 이름이거나 나와의 채팅
    /// 기본으로 저장할 방: 단체방과 친구와의 대화. 알림톡·기업 방은 친구 목록에 없다.
    var isPersonal: Bool { !isAd && !isChannel && (!members.isEmpty || isFriend) }
    var id: String { "\(name)|\(members)|\(ordinal)" }
}

enum ChatRow {
    /// 채팅 목록의 시각 표기를 날짜로 바꾼다. "22:36", "어제", "12월 3일", "2025. 11. 3."
    static func date(_ s: String, now: Date = Date()) -> Date? {
        let cal = Calendar.current, today = cal.startOfDay(for: now)
        if s.range(of: #"^(오전|오후)?\s*\d{1,2}:\d{2}$"#, options: .regularExpression) != nil { return today }
        if s == "어제" { return cal.date(byAdding: .day, value: -1, to: today) }
        let n = s.split { !$0.isNumber }.compactMap { Int($0) }
        if s.range(of: #"^\d{1,2}월\s*\d{1,2}일$"#, options: .regularExpression) != nil, n.count == 2 {
            let y = cal.component(.year, from: now)
            guard let d = cal.date(from: DateComponents(year: y, month: n[0], day: n[1])) else { return nil }
            return d > today ? cal.date(from: DateComponents(year: y - 1, month: n[0], day: n[1])) : d
        }
        if s.range(of: #"^\d{4}\s*[.\-/년]\s*\d{1,2}\s*[.\-/월]\s*\d{1,2}\s*[.일]?$"#, options: .regularExpression) != nil, n.count == 3 {
            return cal.date(from: DateComponents(year: n[0], month: n[1], day: n[2]))
        }
        return nil
    }

    /// 목록 한 줄의 글자들에서 이름, 인원, 시각을 꺼낸다.
    static func parse(_ texts: [String], now: Date = Date()) -> (name: String, members: String, date: Date, me: Bool)? {
        guard var name = texts.first, !name.isEmpty,
              let d = texts.dropFirst().lazy.compactMap({ date($0, now: now) }).first else { return nil }
        let me = name.hasPrefix("나와의 채팅, ")
        for p in ["오픈채팅, ", "나와의 채팅, "] where name.hasPrefix(p) { name.removeFirst(p.count) }
        let m = texts.dropFirst().first { $0.range(of: #"^[\d,]+명$"#, options: .regularExpression) != nil } ?? ""
        return (name, m.filter(\.isNumber), d, me)
    }
}
