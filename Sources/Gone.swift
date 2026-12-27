import SwiftUI

/// 지운 사진을 모아 보고 되살리는 화면. 누르면 골라지고, 아래 막대에서 되살린다.
struct GoneView: View {
    @ObservedObject var library: Library
    let query: String
    let openAuto: () -> Void
    @State private var picked: Set<String> = []
    @State private var asking = false

    private var shown: [Gone] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? library.gone : library.gone.filter {
            "\($0.item.name) \($0.item.memo) \($0.item.originalName) \($0.item.when) \($0.item.whenText)".localizedCaseInsensitiveContains(q)
        }
    }
    private func days(_ list: [Gone]) -> [(day: String, list: [Gone])] {
        Dictionary(grouping: list) { Library.day($0.at) }.sorted { $0.key > $1.key }.map { ($0.key, $0.value) }
    }

    var body: some View {
        let list = shown, chosen = list.filter { picked.contains($0.id) }
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("지운 사진").font(.title2.bold())
                Text("\(list.count)개").foregroundStyle(.secondary)
                Spacer()
                if !library.gone.isEmpty, query.isEmpty { Button("비우기…") { library.checkGone(); asking = true }.help("이 앱에서 지운 사진만 완전히 삭제") }
                if !list.isEmpty { Button(chosen.isEmpty ? "모두 선택" : "선택 해제") { picked = chosen.isEmpty ? Set(list.map(\.id)) : [] } }
            }.padding(.horizontal, 20).padding(.top, 16)
            Text(library.gone.isEmpty ? "보관함에서 지운 사진이 여기에 모이고, 골라서 되살릴 수 있습니다." : "되살릴 사진을 누르세요. Mac 휴지통을 비우면 여기에서도 사라집니다.").font(.callout).foregroundStyle(.secondary)
                .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 10)
            if library.lost > 0 { lostNote }
            if list.isEmpty {
                ContentUnavailableView(!query.isEmpty && !library.gone.isEmpty ? "검색 결과가 없습니다" : library.lost > 0 ? "되살릴 수 있는 사진이 없습니다" : "지운 사진이 없습니다", systemImage: "trash")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView { grid(list).padding(.horizontal, 20).padding(.top, 4).padding(.bottom, chosen.isEmpty ? 20 : 80) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .bottom) { if !chosen.isEmpty { bar(chosen) } }
        .animation(.spring(duration: 0.3), value: chosen.isEmpty)
        .sheet(isPresented: $asking) {
            let all = library.gone
            EraseView(urls: all.map(library.url), title: "지운 사진 \(all.count)개를 완전히 삭제할까요?",
                      message: "삭제하면 되살릴 수 없습니다. 이 앱에서 지운 사진만 삭제하고,\nMac 휴지통의 다른 파일은 그대로 둡니다.",
                      action: "완전히 삭제", cancel: { asking = false }) {
                asking = false
                let n = library.empty(all)
                picked = []
                if n > 0 { Sharer.shared.note = "\(n)개를 완전히 삭제했습니다." }
            }
        }
    }

    /// 휴지통에 없는 사진은 카카오톡에서 다시 받는 길만 남는다.
    private var lostNote: some View {
        HStack(spacing: 10) {
            Image(systemName: "info.circle")
            Text("휴지통에 없어 되살릴 수 없는 사진이 \(library.lost)개 있습니다. 최근 사진 저장에서 “지운 사진도 다시 받기”를 켜면 만료되지 않은 사진은 다시 받습니다.")
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("최근 사진 저장", action: openAuto)
        }.font(.callout).padding(10).background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
            .padding(.horizontal, 20).padding(.bottom, 10)
    }

    private func grid(_ list: [Gone]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 14)], spacing: 16) {
            ForEach(days(list), id: \.day) { d in
                Section { ForEach(d.list) { cell($0) } } header: {
                    HStack(spacing: 8) { Text("\(Span.text(d.day))에 지움").font(.headline); Text("\(d.list.count)개").foregroundStyle(.secondary); Spacer() }
                }
            }
        }
    }

    private func cell(_ g: Gone) -> some View {
        let on = picked.contains(g.id), shape = RoundedRectangle(cornerRadius: 12), i = g.item
        return Button { if picked.remove(g.id) == nil { picked.insert(g.id) } } label: {
            VStack(alignment: .leading, spacing: 6) {
                Tile(url: library.url(g), size: 400).aspectRatio(1, contentMode: .fit)
                    .overlay(alignment: .bottomTrailing) { if i.isVideo { VideoMark().padding(8) } }
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(on ? Look.accent : .primary.opacity(0.08), lineWidth: on ? 4 : 1))
                    .overlay(alignment: .topLeading) {
                        Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 22, weight: .medium))
                            .foregroundStyle(.white, on ? Look.accent : .black.opacity(0.35)).shadow(radius: 2).padding(8)
                    }
                Text(i.roomText).font(.caption).foregroundStyle(.secondary).lineLimit(1).padding(.leading, 2)
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain).help("\(i.roomText)\n\(i.whenText)\n\(i.addedText)")
        .accessibilityLabel("\(i.roomText), \(i.whenText), \(i.isVideo ? "동영상" : "사진")").accessibilityAddTraits(on ? .isSelected : [])
        .contextMenu { Button("되살리기") { bringBack([g]) } }
    }

    private func bar(_ list: [Gone]) -> some View {
        HStack(spacing: 12) {
            Text("\(list.count)개 선택").font(.headline).monospacedDigit()
            Divider().frame(height: 20)
            Button { bringBack(list) } label: { Label("되살리기", systemImage: "arrow.uturn.backward") }.buttonStyle(.borderedProminent)
        }
        .controlSize(.large).padding(.horizontal, 18).padding(.vertical, 10)
        .background(Color(nsColor: .controlBackgroundColor), in: Capsule())
        .overlay(Capsule().stroke(.primary.opacity(0.12))).shadow(color: .black.opacity(0.3), radius: 14, y: 5)
        .padding(.bottom, 18).transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private func bringBack(_ list: [Gone]) {
        let n = library.bringBack(list)
        picked.subtract(list.map(\.id))
        if n > 0 { Sharer.shared.note = "\(n)개를 되살렸습니다. 원래 있던 채팅방에서 볼 수 있습니다." }
    }
}
