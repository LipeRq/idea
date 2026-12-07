import Foundation

/// スワイプ整理で出す写真の範囲。量が多いと続かないので、小分けにする
public enum SwipeFilter: Hashable, Sendable {
    /// 過去の同じ月日(「1年前の今日」など)
    case onThisDay
    /// ある年月
    case month(year: Int, month: Int)
    /// 動画だけ(大きい順)
    case videosLargestFirst
    /// スクリーンショットだけ
    case screenshots
    /// まだ仕分けていないもの全部(古い順)
    case all

    public var title: String {
        switch self {
        case .onThisDay: return "過去の今日"
        case .month(let y, let m): return "\(y)年\(m)月"
        case .videosLargestFirst: return "動画(大きい順)"
        case .screenshots: return "スクリーンショット"
        case .all: return "未仕分けをすべて(古い順)"
        }
    }
}

public enum SwipeQueue {
    /// 1回の仕分けで出す枚数の上限。終わったら「おつかれさま」を出して区切る
    public static let defaultBatchSize = 30

    /// - Parameters:
    ///   - items: ライブラリの全件
    ///   - store: 仕分けの結果(仕分け済みは出さない)
    ///   - now: 「今日」の基準
    public static func build(
        items: [PhotoItem],
        filter: SwipeFilter,
        store: DecisionStore,
        now: Date,
        calendar: Calendar = .current,
        batchSize: Int = defaultBatchSize
    ) -> [PhotoItem] {
        let undecided = items.filter { !store.isDecided($0.id) }
        let selected: [PhotoItem]
        switch filter {
        case .onThisDay:
            let today = calendar.dateComponents([.month, .day, .year], from: now)
            selected = undecided.filter { item in
                guard let date = item.creationDate else { return false }
                let c = calendar.dateComponents([.month, .day, .year], from: date)
                return c.month == today.month && c.day == today.day && c.year != today.year
            }.sorted(by: newestFirst)
        case .month(let year, let month):
            selected = undecided.filter { item in
                guard let date = item.creationDate else { return false }
                let c = calendar.dateComponents([.year, .month], from: date)
                return c.year == year && c.month == month
            }.sorted(by: oldestFirst)
        case .videosLargestFirst:
            selected = undecided.filter { $0.kind == .video }
                .sorted { ($0.fileSize ?? 0, $0.duration) > ($1.fileSize ?? 0, $1.duration) }
        case .screenshots:
            selected = undecided.filter { $0.kind == .screenshot }.sorted(by: oldestFirst)
        case .all:
            selected = undecided.sorted(by: oldestFirst)
        }
        return Array(selected.prefix(batchSize))
    }

    /// 写真のある年月の一覧(新しい順)。月ごとの仕分けの選択肢に使う
    public static func months(in items: [PhotoItem], calendar: Calendar = .current) -> [(year: Int, month: Int, count: Int)] {
        var counts: [Int: Int] = [:]
        for item in items {
            guard let date = item.creationDate else { continue }
            let c = calendar.dateComponents([.year, .month], from: date)
            counts[c.year! * 100 + c.month!, default: 0] += 1
        }
        return counts.keys.sorted(by: >).map { (year: $0 / 100, month: $0 % 100, count: counts[$0]!) }
    }

    private static func oldestFirst(_ a: PhotoItem, _ b: PhotoItem) -> Bool {
        (a.creationDate ?? .distantPast, a.id) < (b.creationDate ?? .distantPast, b.id)
    }

    private static func newestFirst(_ a: PhotoItem, _ b: PhotoItem) -> Bool {
        (a.creationDate ?? .distantPast, a.id) > (b.creationDate ?? .distantPast, b.id)
    }
}

public enum ByteText {
    /// 「1.2 GB」のような分かりやすい表記
    public static func format(_ bytes: Int64) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var value = Double(max(bytes, 0))
        var index = 0
        while value >= 1000, index < units.count - 1 {
            value /= 1000
            index += 1
        }
        if index == 0 { return "\(Int(value)) B" }
        return value < 10 ? String(format: "%.1f %@", value, units[index]) : String(format: "%.0f %@", value, units[index])
    }
}
