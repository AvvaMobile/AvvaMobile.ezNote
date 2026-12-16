import XCTest
@testable import NotepadCore

final class MarkdownTests: XCTestCase {
    private func kinds(_ text: String) -> [MarkdownBlock.Kind] { Markdown.parse(text as NSString).map(\.kind) }

    func testOnlyMarkdownExtensionsAreFormatted() {
        for name in ["a.md", "B.MD", "c.markdown"] { XCTAssertTrue(Markdown.isMarkdown(URL(fileURLWithPath: "/" + name)), name) }
        for name in ["a.txt", "b.json", "c", "d.mdx"] { XCTAssertFalse(Markdown.isMarkdown(URL(fileURLWithPath: "/" + name)), name) }
    }

    func testLineKinds() {
        XCTAssertEqual(kinds("## Başlık\n\nmetin\n> alıntı\n---\n![x](a.png)"),
                       [.heading(2), .blank, .text, .quote, .rule, .image(path: "a.png")])
        XCTAssertEqual(kinds("#etiket\n**kalın**"), [.text, .text])
    }

    func testLists() {
        XCTAssertEqual(kinds("- a\n  * b\n3. c\n- [ ] d\n- [x] e"), [
            .list(indent: 0, marker: 2, ordered: false, task: false, done: false),
            .list(indent: 2, marker: 4, ordered: false, task: false, done: false),
            .list(indent: 0, marker: 3, ordered: true, task: false, done: false),
            .list(indent: 0, marker: 6, ordered: false, task: true, done: false),
            .list(indent: 0, marker: 6, ordered: false, task: true, done: true),
        ])
    }

    func testCodeFences() {
        XCTAssertEqual(kinds("```swift\n# başlık değil\n```\nson"), [.code(language: "swift"), .text])
        XCTAssertEqual(kinds("````\n```\n````"), [.code(language: "")])
        XCTAssertEqual(kinds("```\nkapanmadı"), [.text, .text])
    }

    func testFrontMatterOnlyAtTheTop() {
        XCTAssertEqual(kinds("---\nname: x\n---\nmetin"), [.code(language: "yaml"), .text])
        XCTAssertEqual(kinds("metin\n---\nx\n---"), [.text, .rule, .text, .rule])
    }

    func testTableNeedsDelimiterRow() {
        XCTAssertEqual(kinds("| a | b |\n|---|---|\n| 1 | 2 |\nson"), [.table, .text])
        XCTAssertEqual(kinds("| a | b |\n| 1 | 2 |"), [.text, .text])
    }

    func testBlocksCoverWholeTextWithWindowsLineEndings() {
        let text = "# a\r\n\r\n- b ğ 🎉\r\n```\r\nx\r\n```\r\n" as NSString
        let blocks = Markdown.parse(text)
        XCTAssertEqual(blocks.count, 4)
        XCTAssertEqual(blocks.reduce(0) { $0 + $1.range.length }, text.length)
        XCTAssertEqual(text.substring(with: blocks[2].firstLine), "- b ğ 🎉")
    }

    func testCells() {
        let text = "| a | b\\|c |  |" as NSString
        let cells = Markdown.cells(in: text, line: NSRange(location: 0, length: text.length)).cells
        XCTAssertEqual(cells.map(text.substring), ["a", "b\\|c", ""])
    }

    func testNextMarker() {
        XCTAssertEqual(Markdown.nextMarker(after: "  - "), "  - ")
        XCTAssertEqual(Markdown.nextMarker(after: "9. "), "10. ")
        XCTAssertEqual(Markdown.nextMarker(after: "* [x] "), "* [ ] ")
    }
}
