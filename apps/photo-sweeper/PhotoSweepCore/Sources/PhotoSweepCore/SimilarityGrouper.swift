import Foundation

/// 似た写真のグループ(連写や同じ構図の撮り直し)
public struct SimilarGroup: Hashable, Sendable, Identifiable {
    public var id: String { items.first?.id ?? "" }
    /// 撮影日時の順
    public let items: [PhotoItem]
}

/// 撮影時刻が近く、見た目も近い写真をまとめる
public struct SimilarityGrouper: Sendable {
    /// 直前の写真との撮影間隔がこれより長ければ、別のグループにする(秒)
    public var maxTimeGap: TimeInterval
    /// 見た目の距離がこれ以下なら「似ている」とみなす(Vision の特徴量の距離)
    public var maxDistance: Float
    /// グループ内のいくつ前の写真まで比べるか(連写で少しずつ構図が変わっても、つなげられるように)
    public var lookBack: Int

    public init(maxTimeGap: TimeInterval = 90, maxDistance: Float = 0.45, lookBack: Int = 3) {
        self.maxTimeGap = maxTimeGap
        self.maxDistance = maxDistance
        self.lookBack = lookBack
    }

    /// - Parameters:
    ///   - items: 写真(動画・スクリーンショットは呼び出し側で除いておく)
    ///   - distance: 2枚の見た目の距離。計算できないときは nil(その組は似ていないとみなす)
    /// - Returns: 2枚以上のグループだけ。撮影日時の新しい順
    public func group(_ items: [PhotoItem], distance: (PhotoItem, PhotoItem) -> Float?) -> [SimilarGroup] {
        let sorted = items
            .filter { $0.creationDate != nil }
            .sorted { ($0.creationDate!, $0.id) < ($1.creationDate!, $1.id) }

        var groups: [[PhotoItem]] = []
        var current: [PhotoItem] = []

        for item in sorted {
            guard let last = current.last else {
                current = [item]
                continue
            }
            let gap = item.creationDate!.timeIntervalSince(last.creationDate!)
            let similar = gap <= maxTimeGap && current.suffix(lookBack).contains { prev in
                guard let d = distance(prev, item) else { return false }
                return d <= maxDistance
            }
            if similar {
                current.append(item)
            } else {
                groups.append(current)
                current = [item]
            }
        }
        if !current.isEmpty { groups.append(current) }

        return groups
            .filter { $0.count >= 2 }
            .map { SimilarGroup(items: $0) }
            .sorted { ($0.items.first!.creationDate!) > ($1.items.first!.creationDate!) }
    }
}
