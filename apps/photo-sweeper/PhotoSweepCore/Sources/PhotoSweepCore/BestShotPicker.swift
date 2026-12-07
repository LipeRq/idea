import Foundation

/// グループの中で残す1枚の提案
public struct BestShotPick: Equatable, Sendable {
    /// 残す写真
    public let best: PhotoItem
    /// 削除リストに入れる候補(グループの残り)
    public let others: [PhotoItem]
    /// 選んだ理由(画面に出す)
    public let reason: String
}

/// ピント・顔の写り・明るさで採点し、残す1枚を選ぶ
public struct BestShotPicker: Sendable {
    public var sharpnessWeight: Double
    public var faceWeight: Double
    public var exposureWeight: Double

    public init(sharpnessWeight: Double = 0.5, faceWeight: Double = 0.3, exposureWeight: Double = 0.2) {
        self.sharpnessWeight = sharpnessWeight
        self.faceWeight = faceWeight
        self.exposureWeight = exposureWeight
    }

    /// 明るさがちょうどよいほど 1(真っ暗・真っ白は 0)
    public static func exposureScore(brightness: Double) -> Double {
        max(0, 1 - abs(brightness - 0.5) * 2)
    }

    /// 0〜1 の点数。顔が写っていない写真は、顔の分の重みをピントと明るさに振り分ける
    public func score(_ m: QualityMetrics) -> Double {
        let exposure = Self.exposureScore(brightness: m.brightness)
        if let face = m.faceQuality {
            return sharpnessWeight * m.sharpness + faceWeight * face + exposureWeight * exposure
        }
        let total = sharpnessWeight + exposureWeight
        return (sharpnessWeight * m.sharpness + exposureWeight * exposure) / total
    }

    /// - Parameter metrics: 写真の id ごとの指標。無い写真は点数 0 として扱う
    public func pick(_ group: SimilarGroup, metrics: [String: QualityMetrics]) -> BestShotPick? {
        guard !group.items.isEmpty else { return nil }

        // お気に入りが付いた写真は、本人が選んだものなので最優先
        if let favorite = group.items.first(where: \.isFavorite) {
            return BestShotPick(
                best: favorite,
                others: group.items.filter { $0.id != favorite.id && !$0.isFavorite },
                reason: "お気に入りに入っている写真です"
            )
        }

        let ranked = group.items.map { item in (item, metrics[item.id].map(score) ?? 0) }
            .sorted { a, b in
                if a.1 != b.1 { return a.1 > b.1 }
                if a.0.pixelCount != b.0.pixelCount { return a.0.pixelCount > b.0.pixelCount }
                return a.0.id < b.0.id
            }
        let best = ranked[0].0
        return BestShotPick(
            best: best,
            others: group.items.filter { $0.id != best.id },
            reason: Self.reason(for: metrics[best.id], among: group.items.compactMap { metrics[$0.id] })
        )
    }

    /// いちばん効いた指標を、分かりやすい言葉で返す
    static func reason(for m: QualityMetrics?, among all: [QualityMetrics]) -> String {
        guard let m else { return "解析できた写真がないため、画質が最も高いものを選びました" }
        if let face = m.faceQuality, face >= (all.compactMap(\.faceQuality).max() ?? 0) {
            return "顔がいちばんきれいに写っています(目つぶり・ブレが少ない)"
        }
        if m.sharpness >= (all.map(\.sharpness).max() ?? 0) {
            return "いちばんピントが合っています"
        }
        return "ピントと明るさのバランスがいちばん良い写真です"
    }
}
