import CoreGraphics
import PhotoSweepCore
import UIKit
import Vision

/// 1枚の解析結果
struct AnalysisResult {
    let metrics: QualityMetrics
    /// 見た目の特徴(似た写真の判定に使う)
    let featurePrint: VNFeaturePrintObservation?
}

/// 端末の中だけで画像を解析する(Vision と画素の計算)。外部には送らない
final class ImageAnalyzer {
    private let library: PhotoLibrary

    init(library: PhotoLibrary) {
        self.library = library
    }

    func analyze(id: String, withFeaturePrint: Bool) async -> AnalysisResult? {
        guard let image = await library.analysisImage(for: id), let cgImage = image.cgImage else { return nil }

        let (sharpness, brightness) = Self.grayMetrics(cgImage)

        let faceRequest = VNDetectFaceCaptureQualityRequest()
        let printRequest = VNGenerateImageFeaturePrintRequest()
        let requests: [VNRequest] = withFeaturePrint ? [faceRequest, printRequest] : [faceRequest]
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: CGImagePropertyOrientation(image.imageOrientation), options: [:])
        do {
            try handler.perform(requests)
        } catch {
            // 解析に失敗しても、ピントと明るさだけは使う
            return AnalysisResult(metrics: QualityMetrics(sharpness: sharpness, brightness: brightness), featurePrint: nil)
        }

        let faceQuality = faceRequest.results?.compactMap { $0.faceCaptureQuality }.max().map(Double.init)
        let featurePrint = withFeaturePrint ? printRequest.results?.first : nil
        return AnalysisResult(
            metrics: QualityMetrics(sharpness: sharpness, brightness: brightness, faceQuality: faceQuality),
            featurePrint: featurePrint
        )
    }

    /// 2枚の見た目の距離(小さいほど似ている)
    static func distance(_ a: VNFeaturePrintObservation?, _ b: VNFeaturePrintObservation?) -> Float? {
        guard let a, let b else { return nil }
        var distance: Float = 0
        do {
            try a.computeDistance(&distance, to: b)
            return distance
        } catch {
            return nil
        }
    }

    /// 縮小してグレースケールにし、ピントの合い具合と明るさを計算する
    static func grayMetrics(_ cgImage: CGImage, maxSide: Int = 160) -> (Double, Double) {
        let scale = min(1, Double(maxSide) / Double(max(cgImage.width, cgImage.height)))
        let width = max(3, Int(Double(cgImage.width) * scale))
        let height = max(3, Int(Double(cgImage.height) * scale))
        var pixels = [UInt8](repeating: 0, count: width * height)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return (0, 0) }
        let result = ImageMetrics.compute(gray: pixels, width: width, height: height)
        return (result.sharpness, result.brightness)
    }
}

extension CGImagePropertyOrientation {
    init(_ orientation: UIImage.Orientation) {
        switch orientation {
        case .up: self = .up
        case .upMirrored: self = .upMirrored
        case .down: self = .down
        case .downMirrored: self = .downMirrored
        case .left: self = .left
        case .leftMirrored: self = .leftMirrored
        case .right: self = .right
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
