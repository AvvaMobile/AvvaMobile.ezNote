import AppKit
import XCTest
@testable import Notepad
@testable import NotepadCore

/// Dosya dışarıdan değişince şerit seçili sekmede görünmeli; düğmeleri doğru işi yapmalı.
final class DiskChangeBarTests: XCTestCase {
    private var root: URL!
    private var controller: MainWindowController!
    private var workspace: Workspace!
    private var url: URL!
    private var doc: TabDocument!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appending(path: "NotepadAppTests-\(UUID().uuidString)")
        workspace = Workspace(
            paths: Paths(appName: "Test", documents: root.appending(path: "Docs"), appSupport: root.appending(path: "Sup")),
            trash: { try FileManager.default.removeItem(at: $0) }
        )
        try workspace.restore()
        workspace.autoReload = false
        controller = MainWindowController(workspace: workspace, font: FontSettings(family: nil, size: 14))
        url = root.appending(path: "notes.md")
        try TextFile.write("eski", to: url)
        doc = try workspace.open(url)
        try TextFile.write("dışarıdan", to: url)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(5)], ofItemAtPath: url.path)
        workspace.reloadChangedFiles()
    }

    override func tearDownWithError() throws {
        controller.window?.delegate = nil
        controller.close()
        try? FileManager.default.removeItem(at: root)
    }

    func testBarShowsOnlyOnChangedTab() throws {
        XCTAssertFalse(controller.diskBar.isHidden)
        XCTAssertEqual(controller.diskBar.message, "“notes.md” was changed by another app.")
        workspace.select(workspace.tabs[0].id)
        XCTAssertTrue(controller.diskBar.isHidden)
    }

    func testBarMentionsUnsavedChanges() {
        workspace.updateText(doc.id, "benim")
        XCTAssertEqual(controller.diskBar.message, "“notes.md” was changed by another app. You have unsaved changes.")
    }

    func testReloadButtonShowsDiskText() {
        controller.diskBar.reloadButton.performClick(nil)
        XCTAssertTrue(controller.diskBar.isHidden)
        XCTAssertEqual(controller.editor.textView(for: doc.id)?.string, "dışarıdan")
    }

    func testKeepMineButtonKeepsOurText() {
        controller.diskBar.keepButton.performClick(nil)
        XCTAssertTrue(controller.diskBar.isHidden)
        XCTAssertEqual(controller.editor.textView(for: doc.id)?.string, "eski")
        XCTAssertTrue(doc.isDirty)
    }
}
