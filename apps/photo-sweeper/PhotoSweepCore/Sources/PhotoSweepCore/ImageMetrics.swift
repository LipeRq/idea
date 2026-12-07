import Foundation

/// 縮小したグレースケール画像から、ピントの合い具合と明るさを計算する
public enum ImageMetrics {
    /// ラプラシアンの分散がこの値のとき、ピントの合い具合をちょうど 0.5 とする(縮小画像の標準的な値)
    public static let sharpnessMidpoint: Double = 150

    /// - Parameters:
    ///   - gray: 1画素1バイトの明るさ(0〜255)。行ごとに並ぶ
    ///   - width: 横の画素数
    ///   - height: 縦の画素数
    public static func compute(gray: [UInt8], width: Int, height: Int) -> (sharpness: Double, brightness: Double) {
        precondition(gray.count >= width * height, "画素の数が足りません")
        guard width > 0, height > 0 else { return (0, 0) }

        var sum = 0.0
        for v in gray.prefix(width * height) { sum += Double(v) }
        let brightness = sum / Double(width * height) / 255

        // 端の1画素を除いて、4近傍のラプラシアンの分散を取る(ぼけた写真ほど小さい)
        guard width >= 3, height >= 3 else { return (0, brightness) }
        var values: [Double] = []
        values.reserveCapacity((width - 2) * (height - 2))
        for y in 1..<(height - 1) {
            let row = y * width
            for x in 1..<(width - 1) {
                let c = Double(gray[row + x])
                let lap = Double(gray[row + x - 1]) + Double(gray[row + x + 1])
                    + Double(gray[row - width + x]) + Double(gray[row + width + x]) - 4 * c
                values.append(lap)
            }
        }
        let mean = values.reduce(0, +) / Double(values.count)
        let variance = values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count)
        // 0〜1 に収める(分散が大きいほど 1 に近づく)
        let sharpness = variance / (variance + sharpnessMidpoint)
        return (sharpness, brightness)
    }
}
