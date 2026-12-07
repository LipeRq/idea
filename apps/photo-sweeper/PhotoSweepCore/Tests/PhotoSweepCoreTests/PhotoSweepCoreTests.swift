import Foundation
import XCTest
@testable import PhotoSweepCore

private let base = Date(timeIntervalSince1970: 1_750_000_000)

private func photo(_ id: String, _ seconds: TimeInterval, favorite: Bool = false, size: Int64? = nil, w: Int = 4000, h: Int = 3000) -> PhotoItem {
    PhotoItem(id: id, creationDate: base.addingTimeInterval(seconds), kind: .photo, pixelWidth: w, pixelHeight: h, isFavorite: favorite, fileSize: size)
}

final class ImageMetricsTests: XCTestCase {
    func testFlatImageHasNoSharpness() {
        let r = ImageMetrics.compute(gray: Array(repeating: 128, count: 100), width: 10, height: 10)
        XCTAssertEqual(r.sharpness, 0, accuracy: 1e-9)
        XCTAssertEqual(r.brightness, 128.0 / 255, accuracy: 1e-9)
    }

    func testCheckerboardIsSharperThanSmoothGradient() {
        let w = 32, h = 32
        let checker = (0..<(w * h)).map { i -> UInt8 in ((i % w) + (i / w)) % 2 == 0 ? 0 : 255 }
        let gradient = (0..<(w * h)).map { i -> UInt8 in UInt8((i % w) * 8) }
        let sharp = ImageMetrics.compute(gray: checker, width: w, height: h).sharpness
        let smooth = ImageMetrics.compute(gray: gradient, width: w, height: h).sharpness
        XCTAssertGreaterThan(sharp, 0.9)
        XCTAssertLessThan(smooth, 0.05)
    }

    func testBlackImageIsDark() {
        let r = ImageMetrics.compute(gray: Array(repeating: 0, count: 16), width: 4, height: 4)
        XCTAssertEqual(r.brightness, 0)
    }
}

final class SimilarityGrouperTests: XCTestCase {
    /// id の先頭文字が同じなら似ている、とする距離
    private func distance(_ a: PhotoItem, _ b: PhotoItem) -> Float? {
        a.id.first == b.id.first ? 0.1 : 1.0
    }

    func testGroupsBurstsAndSplitsOnTimeGapOrLook() {
        let items = [
            photo("a1", 0), photo("a2", 2), photo("a3", 5),   // 連写
            photo("b1", 10),                                    // 時刻は近いが見た目が違う
            photo("a4", 1000),                                  // 見た目は似ているが時間が離れている
            photo("c1", 2000), photo("c2", 2030),
        ]
        let groups = SimilarityGrouper().group(items.shuffled(), distance: distance)
        XCTAssertEqual(groups.map { $0.items.map(\.id) }, [["c1", "c2"], ["a1", "a2", "a3"]])
    }

    func testUnknownDistanceIsNotSimilar() {
        let groups = SimilarityGrouper().group([photo("a1", 0), photo("a2", 1)]) { _, _ in nil }
        XCTAssertTrue(groups.isEmpty)
    }

    func testChainsWithinLookBack() {
        // a→b は似ていないが、どちらも直前の x と似ている
        let items = [photo("x", 0), photo("a", 1), photo("b", 2)]
        let groups = SimilarityGrouper().group(items) { p, q in
            (p.id == "x" || q.id == "x") ? 0.1 : 1.0
        }
        XCTAssertEqual(groups.first?.items.map(\.id), ["x", "a", "b"])
    }
}

final class BestShotPickerTests: XCTestCase {
    func testPicksSharpestWhenNoFaces() {
        let g = SimilarGroup(items: [photo("blur", 0), photo("sharp", 1), photo("dark", 2)])
        let metrics: [String: QualityMetrics] = [
            "blur": .init(sharpness: 0.1, brightness: 0.5),
            "sharp": .init(sharpness: 0.9, brightness: 0.5),
            "dark": .init(sharpness: 0.95, brightness: 0.02),
        ]
        let pick = BestShotPicker().pick(g, metrics: metrics)!
        XCTAssertEqual(pick.best.id, "sharp")
        XCTAssertEqual(Set(pick.others.map(\.id)), ["blur", "dark"])
    }

    func testFaceQualityBeatsSlightlySharperPhoto() {
        let g = SimilarGroup(items: [photo("eyesClosed", 0), photo("smile", 1)])
        let metrics: [String: QualityMetrics] = [
            "eyesClosed": .init(sharpness: 0.8, brightness: 0.5, faceQuality: 0.2),
            "smile": .init(sharpness: 0.75, brightness: 0.5, faceQuality: 0.9),
        ]
        let pick = BestShotPicker().pick(g, metrics: metrics)!
        XCTAssertEqual(pick.best.id, "smile")
        XCTAssertTrue(pick.reason.contains("顔"))
    }

    func testFavoriteWinsAndOtherFavoritesAreNeverOffered() {
        let g = SimilarGroup(items: [photo("a", 0), photo("fav1", 1, favorite: true), photo("fav2", 2, favorite: true)])
        let pick = BestShotPicker().pick(g, metrics: ["a": .init(sharpness: 1, brightness: 0.5)])!
        XCTAssertEqual(pick.best.id, "fav1")
        XCTAssertEqual(pick.others.map(\.id), ["a"])
    }

    func testTieBreaksOnResolution() {
        let g = SimilarGroup(items: [photo("small", 0, w: 100, h: 100), photo("large", 1)])
        let pick = BestShotPicker().pick(g, metrics: [:])!
        XCTAssertEqual(pick.best.id, "large")
    }

    func testExposureScore() {
        XCTAssertEqual(BestShotPicker.exposureScore(brightness: 0.5), 1)
        XCTAssertEqual(BestShotPicker.exposureScore(brightness: 0), 0)
        XCTAssertEqual(BestShotPicker.exposureScore(brightness: 1), 0)
    }
}

final class CandidateRulesTests: XCTestCase {
    let rules = CandidateRules()
    let now = base.addingTimeInterval(86_400 * 100)

    func testOldScreenshotOnly() {
        let old = PhotoItem(id: "s1", creationDate: base, kind: .screenshot)
        let recent = PhotoItem(id: "s2", creationDate: now.addingTimeInterval(-86_400), kind: .screenshot)
        XCTAssertEqual(rules.reasonWithoutImage(for: old, now: now), .oldScreenshot)
        XCTAssertNil(rules.reasonWithoutImage(for: recent, now: now))
    }

    func testShortVideo() {
        XCTAssertEqual(rules.reasonWithoutImage(for: PhotoItem(id: "v", creationDate: base, kind: .video, duration: 1.2), now: now), .shortVideo)
        XCTAssertNil(rules.reasonWithoutImage(for: PhotoItem(id: "v2", creationDate: base, kind: .video, duration: 30), now: now))
    }

    func testFavoritesAreNeverCandidates() {
        let fav = PhotoItem(id: "s", creationDate: base, kind: .screenshot, isFavorite: true)
        XCTAssertNil(rules.reasonWithoutImage(for: fav, now: now))
        XCTAssertNil(rules.reason(for: photo("f", 0, favorite: true), metrics: .init(sharpness: 0, brightness: 0)))
    }

    func testDarkAndBlurry() {
        XCTAssertEqual(rules.reason(for: photo("d", 0), metrics: .init(sharpness: 0.5, brightness: 0.01)), .dark)
        XCTAssertEqual(rules.reason(for: photo("b", 0), metrics: .init(sharpness: 0.05, brightness: 0.5)), .blurry)
        // 顔がきれいに写っていれば、背景ぼけは候補にしない
        XCTAssertNil(rules.reason(for: photo("p", 0), metrics: .init(sharpness: 0.05, brightness: 0.5, faceQuality: 0.8)))
        XCTAssertNil(rules.reason(for: photo("ok", 0), metrics: .init(sharpness: 0.6, brightness: 0.5)))
    }
}

final class DecisionStoreTests: XCTestCase {
    func testKeepAddUndoAndBytes() {
        var store = DecisionStore()
        store.addToDeleteList([photo("a", 0, size: 1_000), photo("b", 1, size: 2_000)], reason: .similar)
        store.keep(photo("c", 2))
        XCTAssertEqual(store.deleteListBytes, 3_000)
        XCTAssertTrue(store.isDecided("c"))

        XCTAssertTrue(store.undo())   // c を残す、を取り消す
        XCTAssertFalse(store.isDecided("c"))
        XCTAssertTrue(store.undo())   // a, b の追加を取り消す
        XCTAssertTrue(store.deleteList.isEmpty)
        XCTAssertFalse(store.undo())
    }

    func testFavoritesAreNotAdded() {
        var store = DecisionStore()
        store.addToDeleteList([photo("fav", 0, favorite: true)], reason: .swiped)
        XCTAssertTrue(store.deleteList.isEmpty)
        XCTAssertFalse(store.canUndo)
    }

    func testKeepingRemovesFromDeleteList() {
        var store = DecisionStore()
        store.addToDeleteList([photo("a", 0)], reason: .swiped)
        store.keep(photo("a", 0))
        XCTAssertFalse(store.isInDeleteList("a"))
        XCTAssertTrue(store.kept.contains("a"))
    }

    func testSaveAndLoad() throws {
        var store = DecisionStore()
        store.addToDeleteList([photo("a", 0, size: 5)], reason: .blurry)
        store.keep(photo("b", 1))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("d.json")
        try store.save(to: url)
        XCTAssertEqual(DecisionStore.load(from: url), store)
        XCTAssertEqual(DecisionStore.load(from: url.appendingPathExtension("missing")), DecisionStore())
    }

    func testMarkDeleted() {
        var store = DecisionStore()
        store.addToDeleteList([photo("a", 0), photo("b", 1)], reason: .swiped)
        store.markDeleted(["a"])
        XCTAssertEqual(store.deleteList.map(\.id), ["b"])
        XCTAssertFalse(store.canUndo)
    }
}

final class SwipeQueueTests: XCTestCase {
    var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return c
    }()

    func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }

    func testOnThisDayExcludesThisYearAndDecided() {
        let items = [
            PhotoItem(id: "2024", creationDate: date(2024, 12, 7), kind: .photo),
            PhotoItem(id: "2025", creationDate: date(2025, 12, 7), kind: .photo),
            PhotoItem(id: "today", creationDate: date(2026, 12, 7), kind: .photo),
            PhotoItem(id: "other", creationDate: date(2025, 12, 8), kind: .photo),
            PhotoItem(id: "kept", creationDate: date(2023, 12, 7), kind: .photo),
        ]
        var store = DecisionStore()
        store.keep(items[4])
        let q = SwipeQueue.build(items: items, filter: .onThisDay, store: store, now: date(2026, 12, 7), calendar: calendar)
        XCTAssertEqual(q.map(\.id), ["2025", "2024"])
    }

    func testMonthAndBatchSize() {
        let items = (1...40).map { PhotoItem(id: String(format: "%02d", $0), creationDate: date(2025, 3, 1).addingTimeInterval(Double($0) * 60), kind: .photo) }
            + [PhotoItem(id: "april", creationDate: date(2025, 4, 1), kind: .photo)]
        let q = SwipeQueue.build(items: items, filter: .month(year: 2025, month: 3), store: DecisionStore(), now: date(2026, 1, 1), calendar: calendar)
        XCTAssertEqual(q.count, SwipeQueue.defaultBatchSize)
        XCTAssertEqual(q.first?.id, "01")
    }

    func testVideosLargestFirst() {
        let items = [
            PhotoItem(id: "small", creationDate: date(2025, 1, 1), kind: .video, duration: 10, fileSize: 10),
            PhotoItem(id: "big", creationDate: date(2025, 1, 2), kind: .video, duration: 10, fileSize: 999),
            PhotoItem(id: "photo", creationDate: date(2025, 1, 3), kind: .photo, fileSize: 5_000),
        ]
        let q = SwipeQueue.build(items: items, filter: .videosLargestFirst, store: DecisionStore(), now: date(2026, 1, 1), calendar: calendar)
        XCTAssertEqual(q.map(\.id), ["big", "small"])
    }

    func testMonths() {
        let items = [
            PhotoItem(id: "a", creationDate: date(2025, 3, 1), kind: .photo),
            PhotoItem(id: "b", creationDate: date(2025, 3, 2), kind: .photo),
            PhotoItem(id: "c", creationDate: date(2026, 1, 1), kind: .photo),
        ]
        let m = SwipeQueue.months(in: items, calendar: calendar)
        XCTAssertEqual(m.map { "\($0.year)-\($0.month):\($0.count)" }, ["2026-1:1", "2025-3:2"])
    }

    func testByteText() {
        XCTAssertEqual(ByteText.format(512), "512 B")
        XCTAssertEqual(ByteText.format(1_500_000), "1.5 MB")
        XCTAssertEqual(ByteText.format(23_000_000_000), "23 GB")
    }
}
