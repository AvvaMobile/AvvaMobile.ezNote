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

    func testEnterAfterHeaderBuildsTheTable() throws {
        let view = try open("^")
        type("| Ad | Fiyat |\nElma\n5", in: view)
        XCTAssertEqual(view.string, "| Ad | Fiyat |\n|---|---|\n| Elma |  |\n| 5 |  |")
    }

    func testEnterAfterHandWrittenDelimiterAddsRow() throws {
        let view = try open("| a | b |\n|---|---|^")
        type("\nc", in: view)
        XCTAssertEqual(view.string, "| a | b |\n|---|---|\n| c |  |")
    }

    func testColumnCommands() throws {
        let view = try open("| a | b |\r\n|:--|--:|\r\n| c^ | d |\r\n| e |\r\nson")
        view.addColumnRightAction(nil)
        type("X", in: view)
        XCTAssertEqual(view.string, "| a |  | b |\r\n|:--|---|--:|\r\n| c | X | d |\r\n| e |  |\r\nson")
        view.deleteColumnAction(nil)
        XCTAssertEqual(view.string, "| a | b |\r\n|:--|--:|\r\n| c | d |\r\n| e |\r\nson")
        view.undoManager!.undo()
        XCTAssertEqual(view.string, "| a | b |\r\n|:--|--:|\r\n| c | d |\r\n| e |\r\nson")
        view.setSelectedRange(NSRange(location: 2, length: 0))
        view.addColumnLeftAction(nil)
        type("Y", in: view)
        XCTAssertTrue(view.string.hasPrefix("| Y | a | b |"), view.string)
    }

    func testRowCommands() throws {
        let view = try open("| a^ | b |\n|---|---|\n| c | d |\nson")
        view.addRowAction(nil)
        type("n", in: view)
        XCTAssertEqual(view.string, "| a | b |\n|---|---|\n| n |  |\n| c | d |\nson")
        view.deleteRowAction(nil)
        XCTAssertEqual(view.string, "| a | b |\n|---|---|\n| c | d |\nson")
        XCTAssertEqual(view.selectedRange().location, 2)
    }

    func testInsertTable() throws {
        let table = "|  |  |  |\n|---|---|---|\n|  |  |  |"
        var view = try open("^")
        view.insertTableAction(nil)
        type("Ad", in: view)
        XCTAssertEqual(view.string, "| Ad |  |  |\n|---|---|---|\n|  |  |  |\n")
        view = try open("me^tin\nson", name: "b.md")
        view.insertTableAction(nil)
        XCTAssertEqual(view.string, "metin\n\n" + table + "\n\nson")
        view = try open("a\n^\n\nson", name: "c.md")
        view.insertTableAction(nil)
        XCTAssertEqual(view.string, "a\n" + table + "\n\nson")
    }

    func testTableMenuFollowsTheCaret() throws {
        let view = try open("x^\n\n| a | b |\n|---|---|\n| c | d |")
        func enabled() -> [String] { MainMenu.tableItems().filter { !$0.isSeparatorItem && view.validateMenuItem($0) }.map(\.title) }
        XCTAssertEqual(enabled(), [])
        controller.window!.layoutIfNeeded()
        let manager = view.layoutManager as! MarkdownLayoutManager
        let row = manager.lineRect(at: view.blocks[2].lastLine.location), columns = view.tableColumns.values.first!
        XCTAssertFalse(view.selectCell(at: NSPoint(x: 5, y: 2)))
        XCTAssertTrue(view.selectCell(at: NSPoint(x: columns[1] + 16, y: row.midY)))
        XCTAssertEqual(enabled(), ["Add Column Left", "Add Column Right", "Add Row Below", "Delete Column", "Delete Row"])
        view.deleteColumnAction(nil)
        XCTAssertEqual(view.string, "x\n\n| a |\n|---|\n| c |")
        XCTAssertFalse(enabled().contains("Delete Column"))
        view.setSelectedRange(NSRange(location: 5, length: 0))
        XCTAssertFalse(enabled().contains("Delete Row"))
    }

    func testHiddenHeadingMarksKeepSpaceAbove() throws {
        let view = try open("^x\n## B\n")
        let layout = try XCTUnwrap(view.layoutManager)
        layout.ensureLayout(for: try XCTUnwrap(view.textContainer))
        let b = (view.string as NSString).range(of: "B").location
        XCTAssertTrue(isHidden(view, b - 1))
        let style = try XCTUnwrap(view.textStorage!.attribute(.paragraphStyle, at: b, effectiveRange: nil) as? NSParagraphStyle)
        let line = layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: b), effectiveRange: nil)
        XCTAssertGreaterThanOrEqual(line.height, style.minimumLineHeight + style.paragraphSpacingBefore)
    }

    func testHeadingConversion() throws {
        let view = try open("met^in\n- [ ] iş\n\n```\nkod\n```")
        view.setHeading(2)
        XCTAssertEqual(view.string, "## metin\n- [ ] iş\n\n```\nkod\n```")
        XCTAssertEqual(view.selectedRange().location, 6)
        view.setHeading(1)
        XCTAssertTrue(view.string.hasPrefix("# metin\n"))
        view.setHeading(0)
        XCTAssertTrue(view.string.hasPrefix("metin\n"))
        XCTAssertEqual(view.selectedRange().location, 3)
        view.selectAll(nil)
        view.setHeading(3)
        XCTAssertEqual(view.string, "### metin\n### iş\n\n```\nkod\n```")
    }

    func testHeadingInEmptyDocument() throws {
        let view = try open("^")
        view.setHeading(1)
        type("Baş", in: view)
        XCTAssertEqual(view.string, "# Baş")
    }

    func testContextMenuMatchesTheClickedBlock() throws {
        let view = try open("# a\n\n| a |\n|---|\n| c |\n\n```\nkod\n```\nson^")
        controller.window!.layoutIfNeeded()
        let manager = view.layoutManager as! MarkdownLayoutManager
        func titles(_ block: Int) -> [String] {
            view.contextItems(at: NSPoint(x: 16, y: manager.lineRect(at: view.blocks[block].range.location).midY)).map(\.title)
        }
        XCTAssertEqual(titles(0), ["Heading", "Insert Table"])
        let checked = MainMenu.headingMenu().submenu!.items.filter { view.validateMenuItem($0) && $0.state == .on }
        XCTAssertEqual(checked.map(\.title), ["Heading 1"])
        XCTAssertEqual(titles(2).first, "Add Column Left")
        XCTAssertEqual(titles(4), ["Insert Table"])
    }

    func testRightClickMenuStartsWithOurCommands() throws {
        let view = try open("metin\n\n| a |\n|---|\n| c |\n\nson^")
        controller.window!.layoutIfNeeded()
        let manager = view.layoutManager as! MarkdownLayoutManager
        func firstTitle(_ block: Int) throws -> String? {
            let y = manager.lineRect(at: view.blocks[block].range.location).midY
            let point = view.convert(NSPoint(x: view.textContainerOrigin.x + 16, y: view.textContainerOrigin.y + y), to: nil)
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [], timestamp: 0,
                                                         windowNumber: controller.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            return view.menu(for: event)?.items.first?.title
        }
        XCTAssertEqual(try firstTitle(0), "Heading")
        XCTAssertEqual(try firstTitle(2), "Add Column Left")
    }
}
