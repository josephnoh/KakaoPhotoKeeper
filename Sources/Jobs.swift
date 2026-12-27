import SwiftUI

/// 저장하는 동안 확인하는 방만 보여준다.
struct JobsView: View {
    @ObservedObject var saver: AutoSaver
    @Environment(\.dismiss) private var dismiss

    private var finished: Int { saver.jobs.filter { $0.state == .done || $0.state == .error }.count }
    private var total: AutoSaver.Progress {
        saver.jobs.reduce(into: AutoSaver.Progress()) { t, j in
            t.saved += j.progress.saved; t.new += j.progress.new; t.erased += j.progress.erased; t.expired += j.progress.expired
            t.failed += j.progress.failed; t.missed += j.progress.missed
        }
    }
    private var current: String? { saver.jobs.first { $0.state == .running }?.id }

    private var now: AutoSaver.Job? { saver.jobs.first { $0.state == .running } }
    private var troubled: Bool { saver.jobs.contains { $0.state == .error || $0.state == .skipped } || total.failed + total.missed > 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            hero
            HStack(spacing: 10) {
                count(tr("새 저장", "New"), total.new, .blue)
                count(tr("보관함에 있음", "Already saved"), total.kept, .primary)
                if total.erased > 0 { count(tr("지운 사진", "Deleted Photos"), total.erased, .primary).help(tr("전에 보관함에서 지워서 받지 않은 사진", "Skipped because you deleted them from the library before")) }
                count(tr("만료", "Expired"), total.expired, .primary)
                if total.failed + total.missed > 0 { count(tr("받지 못함", "Not received"), total.failed + total.missed, .orange) }
            }
            ScrollViewReader { proxy in
                List(saver.jobs) { j in row(j).id(j.id) }
                    .scrollContentBackground(.hidden)
                    .onChange(of: current) { _, id in if let id { withAnimation(motion) { proxy.scrollTo(id, anchor: .center) } } }
                    .onAppear { if let id = current { proxy.scrollTo(id, anchor: .center) } }
            }
            HStack {
                Text(saver.running ? tr("끝날 때까지 카카오톡을 만지지 마세요.", "Don't use KakaoTalk until this finishes.") : saver.status)
                    .font(.callout).foregroundStyle(.secondary).lineLimit(2)
                Spacer()
                if saver.running {
                    Button(tr("숨기기", "Hide")) { dismiss() }.help(tr("창을 숨겨도 저장은 계속됩니다", "Saving continues while this is hidden"))
                    Button(tr("중지", "Stop")) { saver.cancel() }
                } else {
                    Button(tr("채팅방 목록으로", "Back to Chats")) { saver.jobs = [] }
                    Button(tr("닫기", "Close")) { saver.jobs = []; dismiss() }.keyboardShortcut(.defaultAction)
                }
            }
        }
        .animation(motion, value: current)
        .animation(motion, value: finished)
        .animation(motion, value: total.saved + total.expired)
        .task(id: library.lastBatch) { await deal(library.lastBatch) }
    }

    // MARK: 위쪽 큰 화면

    @ObservedObject var library: Library
    @State private var deck: [Item] = []
    @Environment(\.accessibilityReduceMotion) private var still
    private var motion: Animation? { still ? nil : .spring(duration: 0.45, bounce: 0.25) }

    /// 방금 확인한 사진을 한 장씩 얹는다. 화면에는 다섯 장만 두어 메모리를 아낀다.
    private func deal(_ items: [Item]) async {
        guard saver.running else { return }
        for i in items {
            withAnimation(motion) { deck = Array((deck.filter { $0.id != i.id } + [i]).suffix(5)) }
            try? await Task.sleep(for: .milliseconds(280))
            if Task.isCancelled { return }
        }
    }

    private var hero: some View {
        HStack(spacing: 20) {
            ZStack {
                if !saver.running {
                    Image(systemName: troubled ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                        .font(.system(size: 92)).foregroundStyle(troubled ? .orange : .green)
                        .transition(.scale.combined(with: .opacity))
                } else if deck.isEmpty {
                    Image(systemName: "photo.stack").font(.system(size: 72)).foregroundStyle(.white.opacity(0.75))
                        .symbolEffect(.pulse, isActive: !still)
                } else {
                    ForEach(Array(deck.enumerated()), id: \.element.id) { n, i in
                        let back = Double(deck.count - 1 - n)
                        Thumb(url: library.url(i), size: 300).frame(width: 150, height: 150).background(Color(white: 0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(0.7), lineWidth: 2))
                            .overlay(alignment: .bottom) {   // 다음 방으로 넘어간 뒤에도 어느 방 사진인지 알 수 있게 한다
                                if back == 0, !i.name.isEmpty {
                                    Text(i.name).font(.caption.bold()).lineLimit(1).padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(.black.opacity(0.65), in: Capsule()).padding(8)
                                }
                            }
                            .shadow(radius: 6, y: 3)
                            .rotationEffect(.degrees(back == 0 ? 0 : (n % 2 == 0 ? -1 : 1) * (4 + back * 3)))
                            .offset(x: -back * 13).scaleEffect(1 - back * 0.05)
                            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
                    }
                }
            }.frame(width: 240, height: 190)
            VStack(alignment: .leading, spacing: 8) {
                Text(saver.running ? tr("지금 확인 중", "Checking now") : tr("확인 끝", "Finished")).font(.callout.bold()).foregroundStyle(.white.opacity(0.7))
                Text(now?.room.name ?? (saver.running ? tr("준비 중", "Preparing") : troubled ? tr("일부 채팅방을 확인해 주세요", "Some chats need attention") : tr("확인을 마쳤습니다", "All chats checked")))
                    .font(.system(size: 26, weight: .bold)).lineLimit(2).minimumScaleFactor(0.7)
                    .id(current ?? "none").transition(.push(from: .bottom))
                if let j = now { Text(detail(j)).font(.callout).foregroundStyle(.white.opacity(0.8)).lineLimit(2).contentTransition(.numericText()) }
                Spacer(minLength: 0)
                HStack(spacing: 10) {
                    ZStack {
                        Circle().stroke(.white.opacity(0.2), lineWidth: 6)
                        Circle().trim(from: 0, to: Double(finished) / Double(max(1, saver.jobs.count)))
                            .stroke(.white, style: StrokeStyle(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(-90))
                    }.frame(width: 40, height: 40)
                    Text(tr("채팅방 \(finished) / \(saver.jobs.count)", "Chats \(finished) / \(saver.jobs.count)")).font(.title3.bold()).monospacedDigit().contentTransition(.numericText())
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(.white).padding(18).frame(height: 230)
        .background(LinearGradient(colors: [Color(red: 0.13, green: 0.24, blue: 0.52), Color(red: 0.10, green: 0.42, blue: 0.50)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func count(_ name: String, _ n: Int, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(max(0, n))").font(.title2.bold()).monospacedDigit().foregroundStyle(color).contentTransition(.numericText())
            Text(name).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(10)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
    }

    private func row(_ j: AutoSaver.Job) -> some View {
        HStack(spacing: 10) {
            Group {
                switch j.state {
                case .waiting: Image(systemName: "circle").foregroundStyle(.tertiary)
                case .running: ProgressView().controlSize(.small)
                case .done: Image(systemName: j.progress.failed + j.progress.missed > 0 ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(j.progress.failed + j.progress.missed > 0 ? .orange : .green)
                case .error: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                case .skipped: Image(systemName: "minus.circle").foregroundStyle(.secondary)
                }
            }.frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(j.room.members.isEmpty ? j.room.name : "\(j.room.name) (\(j.room.members))").lineLimit(1)
                    .fontWeight(j.state == .running ? .bold : .regular)
                Text(detail(j)).font(.caption).foregroundStyle(j.state == .error ? .red : .secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 3).opacity(j.state == .waiting ? 0.55 : 1)
    }

    private func detail(_ j: AutoSaver.Job) -> String {
        let p = j.progress, seen = p.saved + p.expired + p.failed > 0
        switch j.state {
        case .waiting: return tr("대기 중", "Waiting")
        case .running: return seen ? p.text : tr("사진을 찾는 중…", "Looking for photos…")
        case .done: return seen || p.missed > 0 ? p.text : tr("최근 사진 없음", "No recent photos")
        case .error: return j.message
        case .skipped: return seen ? tr("중간에 멈춤 · \(p.text)", "Stopped partway · \(p.text)") : tr("확인하지 않음", "Not checked")
        }
    }
}
