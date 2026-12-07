import Foundation

/// 削除候補に入れた理由
public enum CandidateReason: String, Codable, Sendable, CaseIterable {
    case similar = "似た写真(ベスト以外)"
    case oldScreenshot = "古いスクリーンショット"
    case shortVideo = "数秒だけの動画"
    case dark = "真っ暗な写真"
    case blurry = "ピンぼけの写真"
    case swiped = "スワイプで削除にした"
}

/// 自動で削除候補を探す条件。迷う写真は候補に入れない(保守的に)
public struct CandidateRules: Sendable {
    /// これより古いスクリーンショットを候補にする(日)
    public var screenshotMaxAgeDays: Int
    /// これより短い動画を候補にする(秒)。ポケットの中での誤操作など
    public var shortVideoSeconds: TimeInterval
    /// 明るさがこれ未満なら真っ暗とみなす
    public var darkBrightness: Double
    /// ピントの合い具合がこれ未満ならピンぼけとみなす
    public var blurrySharpness: Double

    public init(
        screenshotMaxAgeDays: Int = 30,
        shortVideoSeconds: TimeInterval = 3,
        darkBrightness: Double = 0.06,
        blurrySharpness: Double = 0.12
    ) {
        self.screenshotMaxAgeDays = screenshotMaxAgeDays
        self.shortVideoSeconds = shortVideoSeconds
        self.darkBrightness = darkBrightness
        self.blurrySharpness = blurrySharpness
    }

    /// 写真・動画の種類と撮影日時だけで判断できる候補(画像の解析が要らない)
    public func reasonWithoutImage(for item: PhotoItem, now: Date) -> CandidateReason? {
        if item.isFavorite { return nil }
        switch item.kind {
        case .screenshot:
            guard let date = item.creationDate else { return nil }
            let days = now.timeIntervalSince(date) / 86_400
            return days >= Double(screenshotMaxAgeDays) ? .oldScreenshot : nil
        case .video:
            return item.duration > 0 && item.duration < shortVideoSeconds ? .shortVideo : nil
        case .photo:
            return nil
        }
    }

    /// 画像の解析結果で判断する候補(写真だけ)
    public func reason(for item: PhotoItem, metrics: QualityMetrics) -> CandidateReason? {
        guard !item.isFavorite, item.kind == .photo else { return nil }
        if metrics.brightness < darkBrightness { return .dark }
        // 顔がしっかり写っている写真は、背景がぼけていても候補にしない(ポートレートなど)
        if metrics.sharpness < blurrySharpness, (metrics.faceQuality ?? 0) < 0.5 { return .blurry }
        return nil
    }
}
