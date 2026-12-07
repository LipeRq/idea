import PhotoSweepCore
import SwiftUI

/// スワイプ整理の入口:範囲を小分けにして選ぶ
struct SwipeHomeView: View {
    @Environment(AppModel.self) private var model
    let limited: Bool

    var body: some View {
        NavigationStack {
            List {
                if limited {
                    Section {
                        Text("「選択した写真」だけが許可されています。すべての写真を整理するには、設定アプリで「すべての写真」へのアクセスを許可してください。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Section {
                    LabeledContent("写真・動画", value: "\(model.items.count)件")
                    LabeledContent("合計の大きさ", value: ByteText.format(model.totalBytes))
                    LabeledContent("削除リスト", value: "\(model.store.deleteList.count)件・\(ByteText.format(model.store.deleteListBytes))")
                } footer: {
                    Text("右にスワイプで残す、左にスワイプで削除リストへ。1回\(SwipeQueue.defaultBatchSize)枚ずつ出します。削除リストに入れても、まだ削除はされません。")
                }
                Section("今日の分") {
                    filterLink(.onThisDay, icon: "calendar")
                    filterLink(.videosLargestFirst, icon: "video")
                    filterLink(.screenshots, icon: "iphone")
                    filterLink(.all, icon: "photo.stack")
                }
                Section("月ごと") {
                    ForEach(SwipeQueue.months(in: model.items).map { MonthKey(year: $0.year, month: $0.month, count: $0.count) }) { m in
                        filterLink(.month(year: m.year, month: m.month), icon: "calendar.badge.clock", total: m.count)
                    }
                }
            }
            .navigationTitle("スワイプで整理")
            .refreshable { await model.reload() }
        }
    }

    private func remaining(_ filter: SwipeFilter) -> Int {
        SwipeQueue.build(items: model.items, filter: filter, store: model.store, now: Date(), batchSize: .max).count
    }

    private func filterLink(_ filter: SwipeFilter, icon: String, total: Int? = nil) -> some View {
        NavigationLink {
            SwipeSessionView(filter: filter)
        } label: {
            HStack {
                Label(filter.title, systemImage: icon)
                Spacer()
                Text(total.map { "残り\(remaining(filter))/\($0)" } ?? "残り\(remaining(filter))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
    }
}

private struct MonthKey: Identifiable {
    var id: Int { year * 100 + month }
    let year: Int
    let month: Int
    let count: Int
}

/// 1回分のスワイプ整理
struct SwipeSessionView: View {
    @Environment(AppModel.self) private var model
    let filter: SwipeFilter

    @State private var queue: [PhotoItem] = []
    @State private var index = 0
    /// この回の操作(取り消し用)。true は「残す」
    @State private var history: [(item: PhotoItem, kept: Bool)] = []
    @State private var keptCount = 0
    @State private var deletedCount = 0
    @State private var offset: CGSize = .zero
    @State private var playing: PhotoItem?
    @State private var loaded = false

    private let threshold: CGFloat = 110

    var body: some View {
        VStack(spacing: 16) {
            if !loaded {
                ProgressView()
            } else if let item = current {
                Text("\(index + 1) / \(queue.count)")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
                card(item)
                    .id(item.id)
                buttons(item)
            } else {
                finished
            }
        }
        .padding()
        .navigationTitle(filter.title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: buildQueueIfNeeded)
        .sheet(item: $playing) { item in VideoPlayerSheet(item: item) }
    }

    private var current: PhotoItem? {
        index < queue.count ? queue[index] : nil
    }

    private func card(_ item: PhotoItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ThumbnailView(item: item, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(alignment: .topLeading) { stamp("残す", color: .green).opacity(Double(max(0, offset.width) / threshold)) }
                .overlay(alignment: .topTrailing) { stamp("削除へ", color: .red).opacity(Double(max(0, -offset.width) / threshold)) }
                .onTapGesture { if item.kind == .video { playing = item } }
            HStack {
                Text(Format.date(item.creationDate))
                Spacer()
                if let size = item.fileSize { Text(ByteText.format(size)) }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            if item.kind == .video {
                Text("タップで再生")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .offset(x: offset.width, y: offset.height * 0.2)
        .rotationEffect(.degrees(Double(offset.width / 25)))
        .gesture(
            DragGesture()
                .onChanged { offset = $0.translation }
                .onEnded { value in
                    if value.translation.width > threshold {
                        decide(item, keep: true)
                    } else if value.translation.width < -threshold {
                        decide(item, keep: false)
                    } else {
                        withAnimation(.spring) { offset = .zero }
                    }
                }
        )
    }

    private func stamp(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.title2.bold())
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .foregroundStyle(color)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(color, lineWidth: 3))
            .padding(16)
    }

    /// スワイプが苦手なとき・読み上げを使うときのためのボタン
    private func buttons(_ item: PhotoItem) -> some View {
        HStack(spacing: 24) {
            Button {
                decide(item, keep: false)
            } label: {
                Label("削除リストへ", systemImage: "xmark")
            }
            .tint(.red)
            .disabled(item.isFavorite)

            Button {
                undo()
            } label: {
                Label("戻す", systemImage: "arrow.uturn.backward")
            }
            .disabled(history.isEmpty)

            Button {
                decide(item, keep: true)
            } label: {
                Label("残す", systemImage: "heart")
            }
            .tint(.green)
        }
        .buttonStyle(.bordered)
        .labelStyle(.titleAndIcon)
    }

    private var finished: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 48))
                .foregroundStyle(.green)
            Text(queue.isEmpty ? "この範囲は仕分け済みです" : "おつかれさまでした")
                .font(.title2.bold())
            if !queue.isEmpty {
                Text("\(keptCount)枚を残し、\(deletedCount)枚を削除リストに入れました。")
                    .foregroundStyle(.secondary)
            }
            Button("続けて次の\(SwipeQueue.defaultBatchSize)枚") { rebuild() }
                .buttonStyle(.borderedProminent)
        }
    }

    private func decide(_ item: PhotoItem, keep: Bool) {
        // お気に入りは削除リストに入れない(誤って消さないように)
        let keepIt = keep || item.isFavorite
        withAnimation(.easeOut(duration: 0.2)) {
            offset = CGSize(width: keepIt ? 600 : -600, height: 0)
        }
        if keepIt {
            model.keep(item)
            keptCount += 1
        } else {
            model.addToDeleteList([item], reason: .swiped)
            deletedCount += 1
        }
        history.append((item, keepIt))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            index += 1
            offset = .zero
        }
    }

    private func undo() {
        guard let last = history.popLast(), model.undo() else { return }
        if last.kept { keptCount -= 1 } else { deletedCount -= 1 }
        index = max(0, index - 1)
        offset = .zero
    }

    private func buildQueueIfNeeded() {
        guard !loaded else { return }
        rebuild()
    }

    private func rebuild() {
        queue = SwipeQueue.build(items: model.items, filter: filter, store: model.store, now: Date())
        index = 0
        history = []
        keptCount = 0
        deletedCount = 0
        loaded = true
    }
}
