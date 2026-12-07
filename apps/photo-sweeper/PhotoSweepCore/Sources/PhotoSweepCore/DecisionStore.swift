import Foundation

/// 仕分けの結果。端末の中だけに保存する(写真そのものは保存しない。写真の id だけ)
public struct DecisionStore: Codable, Equatable, Sendable {
    /// 残すと決めた写真(スワイプ整理で二度と出さない)
    public private(set) var kept: Set<String> = []
    /// 削除リスト(入れた順)
    public private(set) var deleteList: [Entry] = []
    private var undoStack: [Action] = []
    /// 削除リストの id(数万件でもすぐ引けるように。保存はしない)
    private var deleteIDs: Set<String> = []

    private enum CodingKeys: String, CodingKey {
        case kept, deleteList, undoStack
    }

    public struct Entry: Codable, Equatable, Sendable, Identifiable {
        public let id: String
        public let reason: CandidateReason
        public let fileSize: Int64?
    }

    private enum Action: Codable, Equatable, Sendable {
        case kept(String)
        case added([String])
    }

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kept = try c.decodeIfPresent(Set<String>.self, forKey: .kept) ?? []
        deleteList = try c.decodeIfPresent([Entry].self, forKey: .deleteList) ?? []
        undoStack = try c.decodeIfPresent([Action].self, forKey: .undoStack) ?? []
        deleteIDs = Set(deleteList.map(\.id))
    }

    public func isDecided(_ id: String) -> Bool {
        kept.contains(id) || deleteIDs.contains(id)
    }

    public func isInDeleteList(_ id: String) -> Bool {
        deleteIDs.contains(id)
    }

    /// 削除リストの合計の大きさ(取れたものだけ)
    public var deleteListBytes: Int64 {
        deleteList.compactMap(\.fileSize).reduce(0, +)
    }

    public mutating func keep(_ item: PhotoItem) {
        removeFromDeleteList([item.id])
        guard kept.insert(item.id).inserted else { return }
        undoStack.append(.kept(item.id))
    }

    /// 削除リストに入れる。お気に入りは入れない(誤って消さないように)
    public mutating func addToDeleteList(_ items: [PhotoItem], reason: CandidateReason) {
        let added = items.filter { !$0.isFavorite && !isInDeleteList($0.id) }
        guard !added.isEmpty else { return }
        for item in added {
            kept.remove(item.id)
            deleteList.append(Entry(id: item.id, reason: reason, fileSize: item.fileSize))
            deleteIDs.insert(item.id)
        }
        undoStack.append(.added(added.map(\.id)))
    }

    public mutating func removeFromDeleteList(_ ids: [String]) {
        let set = Set(ids)
        deleteList.removeAll { set.contains($0.id) }
        deleteIDs.subtract(set)
    }

    /// 直前の操作を取り消す。取り消せたら true
    @discardableResult
    public mutating func undo() -> Bool {
        guard let last = undoStack.popLast() else { return false }
        switch last {
        case .kept(let id): kept.remove(id)
        case .added(let ids): removeFromDeleteList(ids)
        }
        return true
    }

    public var canUndo: Bool { !undoStack.isEmpty }

    /// 実際に削除できた写真をリストから外す
    public mutating func markDeleted(_ ids: [String]) {
        removeFromDeleteList(ids)
        undoStack.removeAll()
    }

    // MARK: - 保存と読み込み

    public static func load(from url: URL) -> DecisionStore {
        guard let data = try? Data(contentsOf: url),
              let store = try? JSONDecoder().decode(DecisionStore.self, from: data) else { return DecisionStore() }
        return store
    }

    public func save(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(self)
        try data.write(to: url, options: .atomic)
    }
}
