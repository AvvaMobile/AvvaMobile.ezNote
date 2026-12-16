import AppKit
import XCTest
@testable import Notepad
@testable import NotepadCore

final class MarkdownEditorTests: XCTestCase {
    private var root: URL!
    private var controller: MainWindowController!
    private var workspace: Workspace!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appending(path: "NotepadAppTests-\(UUID().uuidString)")
        workspace = Workspace(
            paths: Paths(appName: "Test", documents: root.appending(path: "Docs"), appSupport: root.appending(path: "Sup")),
            trash: { try FileManager.default.removeItem(at: $0) }
        )
        try workspace.restore()
        controller = MainWindowController(workspace: workspace, font: FontSettings(family: nil, size: 14))
    }

    override func tearDownWithError() throws {
        controller.window?.delegate = nil
        controller.close()
        try? FileManager.default.removeItem(at: root)
    }

    /// `^` imlecin yeri.
    private func open(_ marked: String, name: String = "a.md") throws -> MarkdownTextView {
        let url = root.appending(path: name)
        try TextFile.write(marked.replacingOccurrences(of: "^", with: ""), to: url)
        try workspace.open(url)
        let view = try XCTUnwrap(controller.editor.textView(for: workspace.activeID!) as? MarkdownTextView)
        let caret = (marked as NSString).range(of: "^").location
        if caret != NSNotFound { view.setSelectedRange(NSRange(location: caret, length: 0)) }
        return view
    }

    private func isHidden(_ view: NSTextView, _ index: Int) -> Bool {
        view.textStorage!.attribute(.markdownRole, at: index, effectiveRange: nil) as? Int == MarkdownRole.hide.rawValue
    }

    private func type(_ text: String, in view: NSTextView) {
        for character in text {
            if character == "\n" { view.insertNewline(nil) } else { view.insertText(String(character), replacementRange: view.selectedRange()) }
        }
    }

    func testOnlyMarkdownFilesUseTheFormattedEditor() throws {
        XCTAssertFalse(controller.editor.textView(for: workspace.activeID!) is MarkdownTextView)
        let url = root.appending(path: "a.txt")
        try TextFile.write("# a", to: url)
        try workspace.open(url)
        XCTAssertFalse(controller.editor.textView(for: workspace.activeID!) is MarkdownTextView)
        _ = try open("# a")
    }

    func testOpeningAndMovingDoesNotChangeTheFile() throws {
        let view = try open("# a\n\n**b** ^c\n\n| x |\n|---|\n| y |\n")
        view.setSelectedRange(NSRange(location: 0, length: 0))
        view.toggleSourceAction(nil)
        view.toggleSourceAction(nil)
        XCTAssertEqual(view.string, "# a\n\n**b** c\n\n| x |\n|---|\n| y |\n")
        XCTAssertFalse(workspace.active!.isDirty)
        XCTAssertFalse(view.undoManager!.canUndo)
    }

    func testMarksShowOnlyOnTheCaretLine() throws {
        let view = try open("a **b**\nson^")
        XCTAssertTrue(isHidden(view, 2))
        view.setSelectedRange(NSRange(location: 0, length: 0))
        XCTAssertFalse(isHidden(view, 2))
    }

    func testTypingUpdatesTheDocumentAndUndoRestoresIt() throws {
        let view = try open("^")
        type("# Baş\n- [ ] iş\nson\n\n**k**", in: view)
        XCTAssertEqual(view.string, "# Baş\n- [ ] iş\n- [ ] son\n**k**")
        XCTAssertEqual(workspace.active!.text, view.string)
        XCTAssertTrue(workspace.active!.isDirty)
        while view.undoManager!.canUndo { view.undoManager!.undo() }
        XCTAssertEqual(view.string, "")
    }

    func testListKeys() throws {
        let view = try open("- a^")
        view.insertTab(nil)
        XCTAssertEqual(view.string, "  - a")
        view.insertBacktab(nil)
        XCTAssertEqual(view.string, "- a")
        view.moveLeft(nil)
        view.deleteBackward(nil)
        XCTAssertEqual(view.string, "a")
    }

    func testCheckboxToggles() throws {
        let view = try open("x^\n- [ ] iş")
        view.toggle(view.blocks[1])
        XCTAssertEqual(view.string, "x\n- [x] iş")
        XCTAssertEqual(view.selectedRange().location, 1)
        view.undoManager!.undo()
        XCTAssertEqual(view.string, "x\n- [ ] iş")
    }

    func testTableEditing() throws {
        let view = try open("x\n| a | b |\n|---|---|\n| c^ | d |")
        view.insertTab(nil)
        type("ZZ\ne", in: view)
        XCTAssertEqual(view.string, "x\n| a | b |\n|---|---|\n| c | ZZ |\n| e |  |")
        for _ in 0..<4 { view.deleteBackward(nil) }
        XCTAssertEqual(view.string, "x\n| a | b |\n|---|---|\n| c | ZZ |\n|  |  |")
        view.insertNewline(nil)
        type("son", in: view)
        XCTAssertEqual(view.string, "x\n| a | b |\n|---|---|\n| c | ZZ |\nson")
    }

    func testArrowsWalkThroughTable() throws {
        let view = try open("x\n| ab | c |\n|---|---|\n| d | e^ |")
        var stops: [Int] = []
        while view.selectedRange().location > 1, stops.count < 20 { view.moveLeft(nil); stops.append(view.selectedRange().location) }
        XCTAssertEqual(stops, [29, 26, 25, 10, 9, 6, 5, 4, 1])
        view.setSelectedRange(NSRange(location: 30, length: 0))
        view.moveDown(nil)
        XCTAssertTrue(view.string.hasSuffix("| e |\n"))
        XCTAssertEqual(view.selectedRange().location, (view.string as NSString).length)
    }

    func testTableKeepsItsColumnsWhenTextAboveChanges() throws {
        let view = try open("x^\n\n| a | b |\n|---|---|\n| c | d |\n\nson")
        type("yz\n", in: view)
        let table = try XCTUnwrap(view.blocks.first { $0.kind == .table })
        XCTAssertEqual(Array(view.tableColumns.keys), [table.range.location])
    }

    func testSourceModeShowsRawText() throws {
        let view = try open("# a\n**b**\nson^")
        view.toggleSourceAction(nil)
        XCTAssertFalse(isHidden(view, 0))
        type("!", in: view)
        view.toggleSourceAction(nil)
        XCTAssertTrue(isHidden(view, 0))
        XCTAssertEqual(workspace.active!.text, "# a\n**b**\nson!")
    }

    func testBoldTogglesAroundSelection() throws {
        let view = try open("bir iki")
        view.setSelectedRange(NSRange(location: 4, length: 3))
        view.boldAction(nil)
        XCTAssertEqual(view.string, "bir **iki**")
        view.boldAction(nil)
        XCTAssertEqual(view.string, "bir iki")
    }

    func testSaveAsSwitchesTheEditor() throws {
        let id = workspace.activeID!
        controller.editor.textView(for: id)!.insertText("# not", replacementRange: NSRange(location: 0, length: 0))
        try workspace.saveAs(id, to: root.appending(path: "not.md"))
        let view = try XCTUnwrap(controller.editor.textView(for: id) as? MarkdownTextView)
        XCTAssertEqual(view.string, "# not")
        XCTAssertEqual(view.blocks.map(\.kind), [.heading(1)])
        XCTAssertFalse(view.undoManager!.canUndo)
        try workspace.saveAs(id, to: root.appending(path: "not.txt"))
        XCTAssertFalse(controller.editor.textView(for: id) is MarkdownTextView)
    }

    func testWideTableScrollsInsteadOfBeingCut() throws {
        let view = try open("x^\n\n| a | b |\n|---|---|\n| \(String(repeating: "uzun ", count: 60)) | d |")
        controller.window!.layoutIfNeeded()
        XCTAssertGreaterThan(view.frame.width, view.tableColumns.values.first!.last!)
        XCTAssertLessThanOrEqual(view.columnWidth, 740)
    }

    func testWideTableUsesTheMarginsBeforeScrolling() throws {
        let view = try open("x^\n\n| a | b |\n|---|---|\n| \(String(repeating: "uzun ", count: 24)) | d |")
        controller.window!.setContentSize(NSSize(width: 1200, height: 560))
        controller.window!.layoutIfNeeded()
        let table = view.tableColumns.values.first!.last!, available = view.enclosingScrollView!.contentView.bounds.width
        XCTAssertGreaterThan(table, 740)
        XCTAssertLessThan(table, available - 72)
        XCTAssertEqual(view.frame.width, available)
        XCTAssertEqual(view.textContainerOrigin.x, (available - table) / 2, accuracy: 2)
    }
}
