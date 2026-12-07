import AVFoundation
import Photos
import PhotoSweepCore
import UIKit

/// 写真ライブラリの読み込み・サムネイル・削除(PhotoKit)。写真は端末の外に送らない
final class PhotoLibrary {
    /// 読み込んだ PHAsset(id から引く)。読み込み後は読むだけ
    private(set) var assets: [String: PHAsset] = [:]
    let imageManager = PHCachingImageManager()

    static func authorizationStatus() -> PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    static func requestAuthorization() async -> PHAuthorizationStatus {
        await PHPhotoLibrary.requestAuthorization(for: .readWrite)
    }

    /// ライブラリの全件を読み込む(大きさはまだ取らない。sizes で別に取る)
    func loadItems() -> [PhotoItem] {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        let result = PHAsset.fetchAssets(with: options)
        var items: [PhotoItem] = []
        var assets: [String: PHAsset] = [:]
        items.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in
            let kind: MediaKind
            switch asset.mediaType {
            case .video: kind = .video
            case .image: kind = asset.mediaSubtypes.contains(.photoScreenshot) ? .screenshot : .photo
            default: return
            }
            assets[asset.localIdentifier] = asset
            items.append(PhotoItem(
                id: asset.localIdentifier,
                creationDate: asset.creationDate,
                kind: kind,
                duration: asset.duration,
                pixelWidth: asset.pixelWidth,
                pixelHeight: asset.pixelHeight,
                isFavorite: asset.isFavorite,
                fileSize: nil
            ))
        }
        self.assets = assets
        return items
    }

    /// ファイルの大きさ(バイト)。Live Photos は写真と動画の合計
    /// 注:PHAssetResource の "fileSize" は公開 API ではないが、個人用アプリでは広く使われている値。取れなければ nil
    func fileSize(of id: String) -> Int64? {
        guard let asset = assets[id] else { return nil }
        let sizes = PHAssetResource.assetResources(for: asset).compactMap { resource -> Int64? in
            (resource.value(forKey: "fileSize") as? NSNumber)?.int64Value
        }
        return sizes.isEmpty ? nil : sizes.reduce(0, +)
    }

    /// 画面用のサムネイル。最初に粗い画像、続いて高画質の画像が届く
    func thumbnails(for id: String, size: CGSize) -> AsyncStream<UIImage> {
        AsyncStream { continuation in
            guard let asset = assets[id] else {
                continuation.finish()
                return
            }
            let options = PHImageRequestOptions()
            options.deliveryMode = .opportunistic
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = true
            let requestID = imageManager.requestImage(for: asset, targetSize: size, contentMode: .aspectFill, options: options) { image, info in
                if let image { continuation.yield(image) }
                let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                if !degraded { continuation.finish() }
            }
            continuation.onTermination = { [imageManager] _ in
                imageManager.cancelImageRequest(requestID)
            }
        }
    }

    /// 解析用の小さな画像(1回だけ返す)
    func analysisImage(for id: String, side: CGFloat = 320) async -> UIImage? {
        guard let asset = assets[id] else { return nil }
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        return await withCheckedContinuation { continuation in
            var resumed = false
            imageManager.requestImage(for: asset, targetSize: CGSize(width: side, height: side), contentMode: .aspectFit, options: options) { image, info in
                let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                guard !degraded, !resumed else { return }
                resumed = true
                continuation.resume(returning: image)
            }
        }
    }

    /// 動画の再生用
    func playerItem(for id: String) async -> AVPlayerItem? {
        guard let asset = assets[id] else { return nil }
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        return await withCheckedContinuation { continuation in
            PHImageManager.default().requestPlayerItem(forVideo: asset, options: options) { item, _ in
                continuation.resume(returning: item)
            }
        }
    }

    /// まとめて削除する。iOS が確認の画面を出し、削除した写真は「最近削除した項目」に30日間残る
    /// - Returns: 実際に削除した id(利用者が iOS の確認でキャンセルしたら例外)
    func delete(ids: [String]) async throws -> [String] {
        let result = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        var found: [String] = []
        result.enumerateObjects { asset, _, _ in found.append(asset.localIdentifier) }
        guard !found.isEmpty else { return [] }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(result)
        }
        for id in found { assets[id] = nil }
        return found
    }
}
