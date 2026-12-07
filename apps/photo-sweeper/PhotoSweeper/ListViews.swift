import PhotoSweepCore
import SwiftUI

/// 削除候補を自動で探す(古いスクショ・数秒の動画・真っ暗・ピンぼけ)
struct AutoCandidatesView: View {
    @Environment(AppModel.self) private var model
    @State private var scanner = CandidateScanner()
    @State private var scope: ScanScope = .all
    @State private var checkImageQuality = false
    @State private var addedMessage: String?

    private let columns = [GridItem(.adaptive(minimum: 88), spacing: 4)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    GroupBox {
                        VStack(alignment: .leading, spacing: 12) {
                            ScopePicker(scope: $scope)
                            Toggle("真っ暗・ピンぼけの写真も探す(時間がかかります)", isOn: $checkImageQuality)
                            Text("お気に入りの写真は候補にしません。顔がきれいに写っている写真は、背景がぼけていても候補にしません。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            scanControl
                        }
                    }

                    if let addedMessage {
                        Label(addedMessage, systemImage: "checkmark.circle")
                            .foregroundStyle(.green)
                    }

                    ForEach(CandidateReason.allCases.filter { $0 != .similar && $0 != .swiped }, id: \.self) { reason in
                        let items = scanner.candidates.filter { $0.reason == reason }
                        if !items.isEmpty {
                            section(reason, items)
                        }
                    }

                    if !scanner.candidates.isEmpty {
                        Button {
                            let count = scanner.addSelected(to: model)
                            addedMessage = "\(count)件を削除リストに入れました"
                        } label: {
                            Text("選んだ\(scanner.selected.count)件を削除リストへ")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(scanner.selected.isEmpty)
                    } else if case .finished = scanner.phase {
                        Text("候補は見つかりませんでした")
                            .foregroundStyle(.secondary)
                    }
                }
                .padding()
            }
            .navigationTitle("自動で探す")
        }
    }

    @ViewBuilder
    private var scanControl: some View {
        switch scanner.phase {
        case .scanning(let done, let total):
            VStack(alignment: .leading) {
                ProgressView(value: Double(done), total: Double(max(total, 1)))
                HStack {
                    Text("画質を調べています \(done)/\(total)枚")
                        .font(.footnote.monospacedDigit())
                    Spacer()
                    Button("中止", role: .cancel) { scanner.cancel() }
                }
            }
        default:
            Button {
                addedMessage = nil
                scanner.scan(model: model, scope: scope, checkImageQuality: checkImageQuality)
            } label: {
                Label("候補を探す", systemImage: "magnifyingglass")
            }
            .buttonStyle(.bordered)
        }
    }

    private func section(_ reason: CandidateReason, _ items: [CandidateScanner.Candidate]) -> some View {
        let bytes = items.compactMap(\.item.fileSize).reduce(0, +)
        let selectedCount = items.filter { scanner.selected.contains($0.id) }.count
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(reason.rawValue).font(.headline)
                Spacer()
                Text("\(selectedCount)/\(items.count)件・\(ByteText.format(bytes))")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(items) { candidate in
                    let isSelected = scanner.selected.contains(candidate.id)
                    ThumbnailView(item: candidate.item)
                        .aspectRatio(1, contentMode: .fit)
                        .opacity(isSelected ? 1 : 0.4)
                        .overlay(alignment: .topTrailing) {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(.white, isSelected ? Color.accentColor : .gray)
                                .padding(4)
                        }
                        .onTapGesture {
                            if isSelected { scanner.selected.remove(candidate.id) } else { scanner.selected.insert(candidate.id) }
                        }
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            Text("タップで選択を外せます")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// 削除リスト:確認してから、まとめて削除する
struct DeleteListView: View {
    @Environment(AppModel.self) private var model
    @State private var confirm = false
    @State private var deleting = false
    @State private var resultMessage: String?

    private let columns = [GridItem(.adaptive(minimum: 100), spacing: 4)]

    var body: some View {
        let itemsByID = model.itemsByID
        NavigationStack {
            Group {
                if model.store.deleteList.isEmpty {
                    ContentUnavailableView(
                        "削除リストは空です",
                        systemImage: "trash",
                        description: Text(resultMessage ?? "スワイプ・似た写真・自動で探す、で入れた写真がここに並びます。")
                    )
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("\(model.store.deleteList.count)件・約\(ByteText.format(model.store.deleteListBytes))")
                                .font(.title3.bold())
                            Text("写真を長押しすると、リストから外せます。削除した写真は「最近削除した項目」に30日間残ります。")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            LazyVGrid(columns: columns, spacing: 4) {
                                ForEach(model.store.deleteList) { entry in
                                    if let item = itemsByID[entry.id] {
                                        ThumbnailView(item: item)
                                            .aspectRatio(1, contentMode: .fit)
                                            .overlay(alignment: .bottomLeading) {
                                                Text(entry.reason.rawValue)
                                                    .font(.system(size: 9, weight: .bold))
                                                    .padding(3)
                                                    .background(.black.opacity(0.6))
                                                    .foregroundStyle(.white)
                                            }
                                            .contextMenu {
                                                Button("リストから外す(残す)", systemImage: "arrow.uturn.backward") {
                                                    model.keep(item)
                                                }
                                            }
                                    }
                                }
                            }
                        }
                        .padding()
                    }
                    .safeAreaInset(edge: .bottom) {
                        Button(role: .destructive) {
                            confirm = true
                        } label: {
                            Text(deleting ? "削除しています…" : "まとめて削除する")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(deleting)
                        .padding()
                        .background(.bar)
                    }
                }
            }
            .navigationTitle("削除リスト")
            .confirmationDialog("\(model.store.deleteList.count)件を削除しますか?", isPresented: $confirm, titleVisibility: .visible) {
                Button("削除する", role: .destructive) {
                    Task {
                        deleting = true
                        let count = await model.deleteAll()
                        deleting = false
                        resultMessage = count > 0 ? "\(count)件を削除しました。「最近削除した項目」から30日以内なら戻せます。" : model.lastError
                    }
                }
            } message: {
                Text("このあと iOS からも確認が出ます。削除した写真は「最近削除した項目」に30日間残ります。")
            }
        }
    }
}
