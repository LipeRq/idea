import PhotoSweepCore
import SwiftUI

/// 似た写真をまとめて、残す1枚を提案する
struct SimilarView: View {
    @Environment(AppModel.self) private var model
    @State private var scanner = SimilarScanner()
    @State private var scope: ScanScope = .recentMonths(3)
    @State private var confirmAll = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ScopePicker(scope: $scope)
                    DisclosureGroup("判定の細かさ") {
                        VStack(alignment: .leading) {
                            Slider(value: $scanner.maxDistance, in: 0.2...0.9, step: 0.05)
                            Text("左ほど「ほぼ同じ写真」だけ、右ほど「なんとなく似た写真」もまとめます(\(scanner.maxDistance, specifier: "%.2f"))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    scanButton
                } footer: {
                    Text("撮影時刻が近い写真どうしを、この iPhone の中で比べます。写真を外部に送ることはありません。")
                }

                if case .finished = scanner.phase {
                    if scanner.results.isEmpty {
                        Text("似た写真は見つかりませんでした")
                            .foregroundStyle(.secondary)
                    } else {
                        Section {
                            Button("すべてのグループで、おすすめ以外を削除リストへ") { confirmAll = true }
                        } footer: {
                            Text("\(scanner.results.count)グループ・\(removableCount)枚。おすすめの写真が違うときは、写真をタップして選び直せます。")
                        }
                        ForEach(scanner.results) { result in
                            GroupRow(result: result, scanner: scanner)
                        }
                    }
                }
            }
            .navigationTitle("似た写真")
            .confirmationDialog("おすすめ以外の\(removableCount)枚を削除リストに入れます", isPresented: $confirmAll, titleVisibility: .visible) {
                Button("削除リストに入れる") {
                    for result in scanner.results { scanner.accept(result, model: model) }
                }
            } message: {
                Text("まだ削除はされません。削除リストのタブで確認してから削除できます。")
            }
        }
    }

    private var removableCount: Int {
        scanner.results.reduce(0) { $0 + $1.group.items.count - 1 }
    }

    @ViewBuilder
    private var scanButton: some View {
        switch scanner.phase {
        case .scanning(let done, let total):
            VStack(alignment: .leading) {
                ProgressView(value: Double(done), total: Double(max(total, 1)))
                HStack {
                    Text("解析中 \(done)/\(total)枚")
                        .font(.footnote.monospacedDigit())
                    Spacer()
                    Button("中止", role: .cancel) { scanner.cancel() }
                }
            }
        default:
            Button {
                scanner.scan(model: model, scope: scope)
            } label: {
                Label("似た写真を探す", systemImage: "magnifyingglass")
            }
        }
    }
}

private struct GroupRow: View {
    @Environment(AppModel.self) private var model
    let result: SimilarResult
    let scanner: SimilarScanner

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(Format.date(result.group.items.first?.creationDate))・\(result.group.items.count)枚")
                .font(.subheadline.bold())
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(result.group.items) { item in
                        let isBest = item.id == result.best.id
                        ThumbnailView(item: item)
                            .frame(width: 96, height: 96)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(isBest ? Color.accentColor : .clear, lineWidth: 4))
                            .overlay(alignment: .topLeading) {
                                if isBest {
                                    Text("おすすめ")
                                        .font(.caption2.bold())
                                        .padding(4)
                                        .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 4))
                                        .foregroundStyle(.white)
                                        .padding(4)
                                }
                            }
                            .onTapGesture { scanner.choose(item, in: result) }
                            .accessibilityAddTraits(isBest ? .isSelected : [])
                    }
                }
            }
            Text(result.best.id == result.suggestedID ? result.reason : "選び直した写真を残します")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Button("おすすめ以外を削除リストへ") { scanner.accept(result, model: model) }
                    .buttonStyle(.borderedProminent)
                Button("全部残す") { scanner.keepAll(result, model: model) }
                    .buttonStyle(.bordered)
            }
            .font(.footnote)
        }
        .padding(.vertical, 4)
    }
}

/// 調べる範囲の選択
struct ScopePicker: View {
    @Environment(AppModel.self) private var model
    @Binding var scope: ScanScope

    var body: some View {
        Picker("調べる範囲", selection: $scope) {
            Text("直近1か月").tag(ScanScope.recentMonths(1))
            Text("直近3か月").tag(ScanScope.recentMonths(3))
            Text("直近1年").tag(ScanScope.recentMonths(12))
            Text("すべて(時間がかかります)").tag(ScanScope.all)
            ForEach(SwipeQueue.months(in: model.items).map { ScanScope.month(year: $0.year, month: $0.month) }, id: \.self) { s in
                Text(s.title).tag(s)
            }
        }
    }
}
