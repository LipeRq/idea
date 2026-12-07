import Observation
import Photos
import PhotoSweepCore
import SwiftUI

/// アプリ全体の状態:写真の一覧・仕分けの記録・削除
@MainActor
@Observable
final class AppModel {
    enum AccessState {
        case notDetermined
        case denied
        case loading
        /// limited は「選んだ写真だけ」を許可された状態
        case ready(limited: Bool)
    }

    var access: AccessState = .notDetermined
    private(set) var items: [PhotoItem] = []
    private(set) var store: DecisionStore
    /// 解析結果のキャッシュ(アプリを閉じるまで)
    var metrics: [String: QualityMetrics] = [:]
    var lastError: String?

    let library = PhotoLibrary()
    @ObservationIgnored lazy var analyzer = ImageAnalyzer(library: library)
    private let storeURL: URL

    init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        storeURL = dir.appendingPathComponent("PhotoSweeper", isDirectory: true).appendingPathComponent("decisions.json")
        store = DecisionStore.load(from: storeURL)
    }

    var itemsByID: [String: PhotoItem] {
        Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
    }

    // MARK: - 読み込み

    func start() async {
        switch PhotoLibrary.authorizationStatus() {
        case .notDetermined: access = .notDetermined
        case .authorized, .limited: await reload()
        default: access = .denied
        }
    }

    func requestAccess() async {
        let status = await PhotoLibrary.requestAuthorization()
        if status == .authorized || status == .limited {
            await reload()
        } else {
            access = .denied
        }
    }

    func reload() async {
        access = .loading
        let library = library
        let loaded = await Task.detached(priority: .userInitiated) { library.loadItems() }.value
        items = loaded
        access = .ready(limited: PhotoLibrary.authorizationStatus() == .limited)
        await loadSizes()
    }

    /// 大きさは後から取る(件数が多いと時間がかかるため、画面は先に出す)
    private func loadSizes() async {
        let library = library
        let ids = items.map(\.id)
        let sizes = await Task.detached(priority: .utility) { () -> [String: Int64] in
            var result: [String: Int64] = [:]
            for id in ids {
                if let size = library.fileSize(of: id) { result[id] = size }
            }
            return result
        }.value
        items = items.map { item in
            PhotoItem(id: item.id, creationDate: item.creationDate, kind: item.kind, duration: item.duration,
                      pixelWidth: item.pixelWidth, pixelHeight: item.pixelHeight, isFavorite: item.isFavorite,
                      fileSize: sizes[item.id])
        }
    }

    var totalBytes: Int64 { items.compactMap(\.fileSize).reduce(0, +) }

    // MARK: - 仕分け

    func keep(_ item: PhotoItem) {
        store.keep(item)
        persist()
    }

    func addToDeleteList(_ items: [PhotoItem], reason: CandidateReason) {
        store.addToDeleteList(items, reason: reason)
        persist()
    }

    func removeFromDeleteList(_ ids: [String]) {
        store.removeFromDeleteList(ids)
        persist()
    }

    @discardableResult
    func undo() -> Bool {
        let undone = store.undo()
        persist()
        return undone
    }

    /// 削除リストをまとめて削除する。iOS の確認画面でキャンセルされたら何もしない
    /// - Returns: 削除した件数
    func deleteAll() async -> Int {
        let ids = store.deleteList.map(\.id)
        guard !ids.isEmpty else { return 0 }
        do {
            let deleted = try await library.delete(ids: ids)
            store.markDeleted(deleted)
            // ライブラリから消えていた写真もリストから外す
            let missing = ids.filter { library.assets[$0] == nil }
            store.removeFromDeleteList(missing)
            let removed = Set(deleted + missing)
            items.removeAll { removed.contains($0.id) }
            persist()
            return deleted.count
        } catch {
            lastError = "削除しませんでした(iOS の確認でキャンセルされたか、削除できない写真がありました)"
            return 0
        }
    }

    private func persist() {
        do {
            try store.save(to: storeURL)
        } catch {
            lastError = "仕分けの記録を保存できませんでした"
        }
    }
}
