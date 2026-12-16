import AppKit
import NotepadCore

extension NSAttributedString.Key {
    /// `MarkdownRole`: karakterin glyph'i gizli mi, yoksa boşluk olarak mı çizilecek.
    static let markdownRole = NSAttributedString.Key("ezNote.markdownRole")
    /// `.advance` karakterinin satır başından itibaren uzanacağı x.
    static let markdownTarget = NSAttributedString.Key("ezNote.markdownTarget")
    static let markdownCode = NSAttributedString.Key("ezNote.markdownCode")
    static let markdownTable = NSAttributedString.Key("ezNote.markdownTable")
    static let markdownLink = NSAttributedString.Key("ezNote.markdownLink")
}

enum MarkdownRole: Int {
    case hide, advance
}

/// Metin sütunu dar, tablolar gerektiği kadar geniş.
final class MarkdownTextContainer: NSTextContainer {
    var columnWidth: CGFloat = 600

    override var isSimpleRectangularTextContainer: Bool { false }

    override func lineFragmentRect(forProposedRect proposed: NSRect, at index: Int, writingDirection: NSWritingDirection, remaining: UnsafeMutablePointer<NSRect>?) -> NSRect {
        var rect = super.lineFragmentRect(forProposedRect: proposed, at: index, writingDirection: writingDirection, remaining: remaining)
        let storage = layoutManager?.textStorage
        let isTable = storage.map { index < $0.length && $0.attribute(.markdownTable, at: index, effectiveRange: nil) != nil } ?? false
        if !isTable { rect.size.width = min(rect.width, columnWidth - rect.minX) }
        return rect
    }
}

/// Kod zemini, alıntı çizgisi, madde işareti, görev kutusu, tablo çizgileri ve görselleri metnin arkasına çizer.
final class MarkdownLayoutManager: NSLayoutManager {
    weak var editor: MarkdownTextView?

    private static func dynamic(_ light: CGFloat, _ dark: CGFloat) -> NSColor {
        NSColor(name: nil) { NSColor(white: $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light, alpha: 1) }
    }
    private let codeColor = dynamic(0.957, 0.175)
    private let lineColor = dynamic(0.85, 0.32)
    private let headerColor = dynamic(0.965, 0.17)

    /// Satır başındaki gizli glyph'ler önceki satıra yazılır; konum ilk görünen karakterden alınır.
    private func firstVisible(_ character: Int) -> Int {
        guard let storage = textStorage, storage.length > 0 else { return 0 }
        var i = character, run = NSRange()
        while i < storage.length, storage.attribute(.markdownRole, at: i, effectiveRange: &run) as? Int == MarkdownRole.hide.rawValue {
            i = NSMaxRange(run)
        }
        return min(i, storage.length - 1)
    }

    func lineRect(at character: Int) -> NSRect {
        guard numberOfGlyphs > 0 else { return .zero }
        return lineFragmentRect(forGlyphAt: min(glyphIndexForCharacter(at: firstVisible(character)), numberOfGlyphs - 1), effectiveRange: nil)
    }

    override func drawBackground(forGlyphRange glyphs: NSRange, at origin: NSPoint) {
        if let editor, !editor.showsSource {
            let characters = characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
            for block in editor.blocks where NSIntersectionRange(block.range, characters).length > 0 {
                draw(block, editor, origin)
            }
            drawInlineCode(characters, editor.bodySize, origin)
        }
        super.drawBackground(forGlyphRange: glyphs, at: origin)
    }

    /// Satıra bölünen kodda her parçanın zemini yalnız kendi harfleri kadar.
    private func drawInlineCode(_ characters: NSRange, _ size: CGFloat, _ origin: NSPoint) {
        textStorage?.enumerateAttribute(.markdownCode, in: characters) { value, range, _ in
            guard value != nil else { return }
            let glyphs = glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            enumerateLineFragments(forGlyphRange: glyphs) { rect, used, _, line, _ in
                let part = NSIntersectionRange(glyphs, line)
                guard part.length > 0 else { return }
                let start = rect.minX + self.location(forGlyphAt: part.location).x
                let end = NSMaxRange(part) < NSMaxRange(line) ? rect.minX + self.location(forGlyphAt: NSMaxRange(part)).x : used.maxX
                guard end > start else { return }
                let height = size * 1.4
                self.codeColor.setFill()
                NSBezierPath(roundedRect: NSRect(x: start + origin.x - 3, y: rect.midY - height / 2 + origin.y + 1.5, width: end - start + 6, height: height), xRadius: 4, yRadius: 4).fill()
            }
        }
    }

    private func draw(_ block: MarkdownBlock, _ editor: MarkdownTextView, _ origin: NSPoint) {
        let first = lineRect(at: block.range.location).offsetBy(dx: origin.x, dy: origin.y)
        switch block.kind {
        case .code(let language):
            let bottom = lineRect(at: block.lastLine.location).maxY + origin.y
            let rect = NSRect(x: origin.x, y: first.minY, width: editor.columnWidth, height: bottom - first.minY)
            codeColor.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8).fill()
            if !language.isEmpty, !editor.isActive(block) { drawLanguage(language, in: rect) }
        case .quote:
            let start = firstVisible(block.range.location)
            let glyphs = glyphRange(forCharacterRange: NSRange(location: start, length: max(1, NSMaxRange(block.firstLine) - start)), actualCharacterRange: nil)
            let height = boundingRect(forGlyphRange: glyphs, in: textContainers[0]).height
            NSColor.controlAccentColor.withAlphaComponent(0.55).setFill()
            NSRect(x: origin.x, y: first.minY, width: 3, height: max(height, first.height)).fill()
        case .rule where !editor.isActive(block):
            lineColor.setFill()
            NSRect(x: origin.x, y: first.midY.rounded(), width: editor.columnWidth, height: 1).fill()
        case .list(let indent, _, let ordered, let task, let done):
            let box = NSRect(x: origin.x + editor.listOffset(indent), y: first.minY + editor.bodySize * 0.12, width: 22, height: editor.bodySize * 1.5)
            if task {
                drawCheckbox(in: box, size: editor.bodySize, done: done)
            } else if !ordered {
                let dot = NSRect(x: box.minX + 6, y: box.midY - 2.75, width: 5.5, height: 5.5)
                NSColor.secondaryLabelColor.set()
                if (indent / 2).isMultiple(of: 2) { NSBezierPath(ovalIn: dot).fill() } else { NSBezierPath(ovalIn: dot.insetBy(dx: 0.5, dy: 0.5)).stroke() }
            }
        case .table:
            if let columns = editor.tableColumns[block.range.location] { drawTable(block, columns, origin) }
        case .image(let path):
            guard !editor.isActive(block), let image = editor.image(path) else { return }
            let size = editor.fittedSize(image)
            image.draw(in: NSRect(x: origin.x, y: first.minY + 6, width: size.width, height: size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        default:
            break
        }
    }

    private func drawLanguage(_ language: String, in rect: NSRect) {
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor.tertiaryLabelColor]
        let width = (language as NSString).size(withAttributes: attributes).width
        (language as NSString).draw(at: NSPoint(x: rect.maxX - width - 12, y: rect.minY + 6), withAttributes: attributes)
    }

    private func drawCheckbox(in box: NSRect, size: CGFloat, done: Bool) {
        let rect = NSRect(x: box.minX + 1, y: box.midY - size / 2, width: size, height: size)
        let path = NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4)
        guard done else {
            NSColor.tertiaryLabelColor.setStroke()
            path.lineWidth = 1.3
            path.stroke()
            return
        }
        NSColor.controlAccentColor.setFill()
        path.fill()
        let check = NSBezierPath()
        check.lineWidth = 1.8
        check.lineCapStyle = .round
        check.lineJoinStyle = .round
        check.move(to: NSPoint(x: rect.minX + size * 0.25, y: rect.minY + size * 0.52))
        check.line(to: NSPoint(x: rect.minX + size * 0.43, y: rect.minY + size * 0.70))
        check.line(to: NSPoint(x: rect.minX + size * 0.76, y: rect.minY + size * 0.31))
        NSColor.white.setStroke()
        check.stroke()
    }

    private func drawTable(_ block: MarkdownBlock, _ columns: [CGFloat], _ origin: NSPoint) {
        let rows = block.lines.enumerated().filter { $0.offset != 1 }.map { lineRect(at: $0.element.location).offsetBy(dx: origin.x, dy: origin.y) }
        let rect = NSRect(x: origin.x + 0.5, y: rows[0].minY + 0.5, width: columns.last!, height: rows.last!.maxY - rows[0].minY - 1)
        let outline = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
        NSGraphicsContext.saveGraphicsState()
        outline.addClip()
        headerColor.setFill()
        NSRect(x: rect.minX, y: rect.minY, width: rect.width, height: rows[0].height).fill()
        lineColor.setFill()
        for row in rows.dropFirst() { NSRect(x: rect.minX, y: row.minY.rounded(), width: rect.width, height: 1).fill() }
        for x in columns.dropFirst().dropLast() { NSRect(x: (origin.x + x).rounded(), y: rect.minY, width: 1, height: rect.height).fill() }
        NSGraphicsContext.restoreGraphicsState()
        lineColor.setStroke()
        outline.stroke()
    }
}
