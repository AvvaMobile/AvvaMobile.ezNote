import XCTest
@testable import NotepadCore

/// Açık dosya başka bir uygulamada değişince: otomatik yenileme, şerit için işaret, Reload ve Keep Mine.
final class DiskChangeTests: WorkspaceTestCase {
    private func makeFile(_ text: String) throws -> URL {
        let url = root.appending(path: "Notlar.txt")
        try TextFile.write(text, to: url)
        return url
    }

    /// Başka bir uygulamanın yazması; tarih ileri alınır ki aynı ana denk gelmesin.
    private func writeOutside(_ text: String, to url: URL, after seconds: TimeInterval = 5) throws {
        try TextFile.write(text, to: url)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(seconds)], ofItemAtPath: url.path)
    }

    func testAutoReloadOffFlagsCleanFileInsteadOfReloading() throws {
        let ws = try restored()
        ws.autoReload = false
        let url = try makeFile("eski")
        let doc = try ws.open(url)
        try writeOutside("dışarıdan", to: url)
        ws.reloadChangedFiles()
        XCTAssertEqual(doc.text, "eski")
        XCTAssertTrue(doc.diskChanged)
    }

    func testDirtyFileIsFlaggedEvenWithAutoReload() throws {
        let ws = try restored()
        let url = try makeFile("eski")
        let doc = try ws.open(url)
        ws.updateText(doc.id, "benim")
        try writeOutside("dışarıdan", to: url)
        ws.reloadChangedFiles()
        XCTAssertEqual(doc.text, "benim")
        XCTAssertTrue(doc.diskChanged)
    }

    func testFlagIsReportedOnce() throws {
        let ws = try restored()
        let url = try makeFile("eski")
        let doc = try ws.open(url)
        ws.updateText(doc.id, "benim")
        try writeOutside("dışarıdan", to: url)
        var changes = 0
        ws.onChange = { changes += 1 }
        ws.reloadChangedFiles()
        ws.reloadChangedFiles()
        XCTAssertEqual(changes, 1)
    }

    func testReloadFromDiskDropsLocalChanges() throws {
        let ws = try restored()
        let url = try makeFile("eski")
        let doc = try ws.open(url)
        ws.updateText(doc.id, "benim")
        try ws.flush(doc.id)
        try writeOutside("dışarıdan", to: url)
        ws.reloadChangedFiles()
        try ws.reloadFromDisk(doc.id)
        XCTAssertEqual(doc.text, "dışarıdan")
        XCTAssertFalse(doc.isDirty)
        XCTAssertFalse(doc.diskChanged)
        XCTAssertNil(PendingStore(dir: paths.pendingDir).load(doc.id))
    }

    func testKeepMineMakesTabUnsavedAndAsksAgainOnlyOnNextChange() throws {
        let ws = try restored()
        ws.autoReload = false
        let url = try makeFile("eski")
        let doc = try ws.open(url)
        try writeOutside("dışarıdan", to: url)
        ws.reloadChangedFiles()
        ws.keepMine(doc.id)
        XCTAssertEqual(doc.text, "eski")
        XCTAssertTrue(doc.isDirty)
        XCTAssertFalse(doc.diskChanged)
        ws.reloadChangedFiles()
        XCTAssertFalse(doc.diskChanged)
        try writeOutside("yine", to: url, after: 10)
        ws.reloadChangedFiles()
        XCTAssertTrue(doc.diskChanged)
    }

    func testSaveClearsFlagAndWritesOurText() throws {
        let ws = try restored()
        let url = try makeFile("eski")
        let doc = try ws.open(url)
        ws.updateText(doc.id, "benim")
        try writeOutside("dışarıdan", to: url)
        ws.reloadChangedFiles()
        try ws.save(doc.id)
        XCTAssertFalse(doc.diskChanged)
        XCTAssertEqual(try TextFile.read(url), "benim")
    }

    func testTurningAutoReloadOnReloadsFlaggedCleanTab() throws {
        let ws = try restored()
        ws.autoReload = false
        let url = try makeFile("eski")
        let doc = try ws.open(url)
        try writeOutside("dışarıdan", to: url)
        ws.reloadChangedFiles()
        ws.autoReload = true
        ws.reloadChangedFiles()
        XCTAssertEqual(doc.text, "dışarıdan")
        XCTAssertFalse(doc.diskChanged)
    }

    func testFlaggedTempIsNotOverwrittenUntilQuit() throws {
        let ws = try restored()
        let doc = ws.tabs[0]
        ws.updateText(doc.id, "yazıyorum")
        try writeOutside("dışarıdan", to: doc.kind.url)
        ws.reloadChangedFiles()
        XCTAssertTrue(doc.diskChanged)
        try ws.flush(doc.id)
        XCTAssertEqual(try TextFile.read(doc.kind.url), "dışarıdan")
        try ws.flushAll()
        XCTAssertEqual(try TextFile.read(doc.kind.url), "yazıyorum")
        XCTAssertFalse(doc.diskChanged)
    }

    func testKeepMineOnTempWritesOurTextOnFlush() throws {
        let ws = try restored()
        let doc = ws.tabs[0]
        ws.updateText(doc.id, "yazıyorum")
        try writeOutside("dışarıdan", to: doc.kind.url)
        ws.reloadChangedFiles()
        ws.keepMine(doc.id)
        try ws.flush(doc.id)
        XCTAssertEqual(try TextFile.read(doc.kind.url), "yazıyorum")
    }

    func testAutoReloadSettingDefaultsOn() {
        let suite = "DiskChangeTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AutoReloadStore(defaults: defaults)
        XCTAssertTrue(store.load())
        store.save(false)
        XCTAssertFalse(store.load())
    }
}

/// İzleyici hem yerinde yazmayı hem de üstüne taşınan (atomik kaydedilen) dosyayı yakalamalı.
final class FileWatcherTests: TempDirTestCase {
    private var changed: XCTestExpectation?
    private var watcher: FileWatcher!

    override func setUpWithError() throws {
        try super.setUpWithError()
        watcher = FileWatcher(delay: 0.05) { [weak self] in self?.changed?.fulfill() }
    }

    private func expectChange(_ work: () throws -> Void) rethrows {
        let expectation = expectation(description: "change")
        expectation.assertForOverFulfill = false
        changed = expectation
        try work()
        wait(for: [expectation], timeout: 3)
    }

    func testInPlaceWriteIsReported() throws {
        let url = root.appending(path: "a.txt")
        try TextFile.write("1", to: url)
        watcher.watch([url])
        try expectChange {
            let handle = try FileHandle(forWritingTo: url)
            try handle.seekToEnd()
            try handle.write(contentsOf: Data("2".utf8))
            try handle.close()
        }
    }

    func testAtomicReplaceIsReportedEveryTime() throws {
        let url = root.appending(path: "a.txt")
        try TextFile.write("1", to: url)
        watcher.watch([url])
        try expectChange { try TextFile.write("2", to: url) }
        try expectChange { try TextFile.write("3", to: url) }
    }

    func testUnwatchedFileIsNotReported() throws {
        let url = root.appending(path: "a.txt")
        try TextFile.write("1", to: url)
        watcher.watch([url])
        watcher.watch([])
        let expectation = expectation(description: "no change")
        expectation.isInverted = true
        changed = expectation
        try TextFile.write("2", to: url)
        wait(for: [expectation], timeout: 0.5)
    }
}
