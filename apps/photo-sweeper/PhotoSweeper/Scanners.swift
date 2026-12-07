import Observation
import PhotoSweepCore
import SwiftUI
import Vision

/// 調べる範囲。全件は時間がかかるので、月ごとにも選べるようにする
enum ScanScope: Hashable {
    case month(year: Int, month: Int)
    case recentMonths(Int)
    case all

    var title: String {
        switch self {
        case .month(let y, let m): return "\(y)年\(m)月"
        case .recentMonths(let n): return "直近\(n)か月"
        case .all: return "すべて"
        }
    }

    func contains(_ item: PhotoItem, now: Date, calendar: Calendar = .current) -> Bool {
        guard let date = item.creationDate else { return false }
        switch self {
        case .month(let y, let m):
            let c = calendar.dateComponents([.year, .month], from: date)
            return c.year == y && c.month == m
        case .recentMonths(let n):
            guard let from = calendar.date(byAdding: .month, value: -n, to: now) else { return true }
            return date >= from
        case .all:
            return true
        }
    }
}

/// 似た写真のグループと、残す1枚の提案
struct SimilarResult: Identifiable {
    var id: String { group.id }
    let group: SimilarGroup
    var best: PhotoItem
    /// 最初に提案した1枚(選び直したかどうかの判定に使う)
    let suggestedID: String
    let reason: String
}

@MainActor
@Observable
final class SimilarScanner {
    enum Phase: Equatable {
        case idle
        case scanning(done: Int, total: Int)
        case finished
    }

    var phase: Phase = .idle
    var results: [SimilarResult] = []
    /// 似ている判定のしきい値(小さいほど厳しい)
    var maxDistance: Float = 0.45
    private var task: Task<Void, Never>?

    func scan(model: AppModel, scope: ScanScope) {
        task?.cancel()
        let now = Date()
        let grouper = SimilarityGrouper(maxDistance: maxDistance)
        let photos = model.items.filter { $0.kind == .photo && scope.contains($0, now: now) && !model.store.isInDeleteList($0.id) }
        // 前後の写真と撮影時刻が近いものだけ解析する(1枚だけの写真は似た写真になりえない)
        let targets = Self.photosWithNeighbors(photos, maxGap: grouper.maxTimeGap)
        results = []
        phase = .scanning(done: 0, total: targets.count)

        task = Task {
            var prints: [String: VNFeaturePrintObservation] = [:]
            for (index, item) in targets.enumerated() {
                if Task.isCancelled { phase = .idle; return }
                if let result = await model.analyzer.analyze(id: item.id, withFeaturePrint: true) {
                    prints[item.id] = result.featurePrint
                    model.metrics[item.id] = result.metrics
                }
                phase = .scanning(done: index + 1, total: targets.count)
            }
            let groups = grouper.group(targets) { a, b in ImageAnalyzer.distance(prints[a.id], prints[b.id]) }
            let picker = BestShotPicker()
            results = groups.compactMap { group in
                picker.pick(group, metrics: model.metrics).map { SimilarResult(group: group, best: $0.best, suggestedID: $0.best.id, reason: $0.reason) }
            }
            phase = .finished
        }
    }

    func cancel() {
        task?.cancel()
        phase = .idle
    }

    /// おすすめ以外を削除リストに入れて、そのグループを一覧から外す
    func accept(_ result: SimilarResult, model: AppModel) {
        let others = result.group.items.filter { $0.id != result.best.id }
        model.keep(result.best)
        model.addToDeleteList(others, reason: .similar)
        results.removeAll { $0.id == result.id }
    }

    /// 全部残す(一覧から外すだけ)
    func keepAll(_ result: SimilarResult, model: AppModel) {
        for item in result.group.items { model.keep(item) }
        results.removeAll { $0.id == result.id }
    }

    func choose(_ item: PhotoItem, in result: SimilarResult) {
        guard let index = results.firstIndex(where: { $0.id == result.id }) else { return }
        results[index].best = item
    }

    static func photosWithNeighbors(_ photos: [PhotoItem], maxGap: TimeInterval) -> [PhotoItem] {
        let sorted = photos.filter { $0.creationDate != nil }.sorted { $0.creationDate! < $1.creationDate! }
        return sorted.enumerated().compactMap { index, item in
            let date = item.creationDate!
            let prevClose = index > 0 && date.timeIntervalSince(sorted[index - 1].creationDate!) <= maxGap
            let nextClose = index + 1 < sorted.count && sorted[index + 1].creationDate!.timeIntervalSince(date) <= maxGap
            return prevClose || nextClose ? item : nil
        }
    }
}

/// 削除候補を自動で探す(古いスクショ・数秒の動画・真っ暗・ピンぼけ)
@MainActor
@Observable
final class CandidateScanner {
    enum Phase: Equatable {
        case idle
        case scanning(done: Int, total: Int)
        case finished
    }

    struct Candidate: Identifiable, Hashable {
        var id: String { item.id }
        let item: PhotoItem
        let reason: CandidateReason
    }

    var phase: Phase = .idle
    var candidates: [Candidate] = []
    /// 画面で選ばれている候補(初期値は全部)
    var selected: Set<String> = []
    var rules = CandidateRules()
    private var task: Task<Void, Never>?

    func scan(model: AppModel, scope: ScanScope, checkImageQuality: Bool) {
        task?.cancel()
        let now = Date()
        let rules = rules
        let items = model.items.filter { scope.contains($0, now: now) && !model.store.isDecided($0.id) }

        // 画像の解析が要らない候補は、すぐに出す
        var found = items.compactMap { item in rules.reasonWithoutImage(for: item, now: now).map { Candidate(item: item, reason: $0) } }
        candidates = found
        selected = Set(found.map(\.id))

        guard checkImageQuality else { phase = .finished; return }
        let photos = items.filter { $0.kind == .photo && !$0.isFavorite }
        phase = .scanning(done: 0, total: photos.count)
        task = Task {
            for (index, item) in photos.enumerated() {
                if Task.isCancelled { phase = .finished; return }
                var metrics = model.metrics[item.id]
                if metrics == nil {
                    metrics = await model.analyzer.analyze(id: item.id, withFeaturePrint: false)?.metrics
                    model.metrics[item.id] = metrics
                }
                if let metrics, let reason = rules.reason(for: item, metrics: metrics) {
                    let candidate = Candidate(item: item, reason: reason)
                    found.append(candidate)
                    candidates = found
                    selected.insert(candidate.id)
                }
                phase = .scanning(done: index + 1, total: photos.count)
            }
            phase = .finished
        }
    }

    func cancel() {
        task?.cancel()
        phase = .finished
    }

    /// 選んだ候補を削除リストに入れる
    func addSelected(to model: AppModel) -> Int {
        let chosen = candidates.filter { selected.contains($0.id) }
        for reason in CandidateReason.allCases {
            let items = chosen.filter { $0.reason == reason }.map(\.item)
            if !items.isEmpty { model.addToDeleteList(items, reason: reason) }
        }
        candidates.removeAll { selected.contains($0.id) }
        selected = []
        return chosen.count
    }
}
