import Foundation

/// 写真・動画の種類(判定に使う分だけ)
public enum MediaKind: String, Codable, Sendable, CaseIterable {
    case photo
    case screenshot
    case video
}

/// 写真ライブラリの1件。iPhone の PHAsset から作る
public struct PhotoItem: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let creationDate: Date?
    public let kind: MediaKind
    /// 動画の長さ(秒)。写真は 0
    public let duration: TimeInterval
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let isFavorite: Bool
    /// ファイルの大きさ(バイト)。取れないときは nil
    public let fileSize: Int64?

    public init(
        id: String,
        creationDate: Date?,
        kind: MediaKind,
        duration: TimeInterval = 0,
        pixelWidth: Int = 0,
        pixelHeight: Int = 0,
        isFavorite: Bool = false,
        fileSize: Int64? = nil
    ) {
        self.id = id
        self.creationDate = creationDate
        self.kind = kind
        self.duration = duration
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.isFavorite = isFavorite
        self.fileSize = fileSize
    }

    public var pixelCount: Int { pixelWidth * pixelHeight }
}

/// 画像の見た目の指標(端末内で計算する)
public struct QualityMetrics: Equatable, Codable, Sendable {
    /// ピントの合い具合 0〜1(大きいほどくっきり)
    public var sharpness: Double
    /// 明るさの平均 0〜1
    public var brightness: Double
    /// 顔の写り(目つぶり・ブレ・向きなど)0〜1。顔が無ければ nil
    public var faceQuality: Double?

    public init(sharpness: Double, brightness: Double, faceQuality: Double? = nil) {
        self.sharpness = sharpness
        self.brightness = brightness
        self.faceQuality = faceQuality
    }
}
