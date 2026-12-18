import AppKit
import NotepadCore

/// Blokları biçimler: yalnız metin özniteliklerini değiştirir, metne dokunmaz.
extension MarkdownTextView {
    private static func regex(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern)
    }
    private static let codeSpan = regex("(`+)(.+?)\\1")
    private static let link = regex("!?\\[([^\\]]+)\\]\\(([^)\\s]+)[^)]*\\)")
    private static let bareURL = regex("https?://[^\\s<>()\\]|`\"']+")
    private static let bold = regex("(?<!\\\\)(\\*\\*|__)(?=\\S)(.+?)(?<=\\S)\\1")
    private static let italicStar = regex("(?<![*\\w\\\\])(\\*)(?![*\\s])(.+?)(?<![*\\s])\\1(?!\\*)")
    private static let italicUnderscore = regex("(?<![_\\w\\\\])(_)(?![_\\s])(.+?)(?<![_\\s])\\1(?![_\\w])")
    private static let strike = regex("(~~)(?=\\S)(.+?)(?<=\\S)\\1")
    private static let codeColors: [(NSRegularExpression, NSColor)] = [
        (regex("\\b\\d+(\\.\\d+)?\\b"), .systemOrange),
        (regex("\\b(func|let|var|return|if|else|for|in|while|guard|import|class|struct|enum|public|private|static|const|function|async|await|new|using|namespace|void|string|int|bool|true|false|nil|null|def|from|select|where|switch|case)\\b"), .systemPink),
        (regex("\"[^\"\\n]*\"|'[^'\\n]*'"), .systemGreen),
        (regex("(?<![:\"])//[^\\n]*|(?m)^\\s*#[^\\n]*"), .secondaryLabelColor),
    ]

    /// Gövde metni başlıklardan bir ton açık; başlıklar tam renkte öne çıkar.
    static let bodyColor = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(white: 0.80, alpha: 1) : NSColor(white: 0.25, alpha: 1)
    }

    private var storage: NSTextStorage { textStorage! }

    func bodyFont(_ size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        let traits: NSFontTraitMask = weight > .medium ? .boldFontMask : []
        if let family = settings.family,
           let font = NSFontManager.shared.font(withFamily: family, traits: traits, weight: traits.isEmpty ? 5 : 9, size: size) {
            return font
        }
        return .systemFont(ofSize: size, weight: weight)
    }

    func listOffset(_ indent: Int) -> CGFloat { CGFloat(indent / 2) * 24 }

    private func paragraph(before: CGFloat = 0, after: CGFloat = 0, first: CGFloat = 0, head: CGFloat = 0, tail: CGFloat = 0, lineHeight: CGFloat) -> NSMutableParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.paragraphSpacingBefore = before
        style.paragraphSpacing = after
        style.firstLineHeadIndent = first
        style.headIndent = head
        style.tailIndent = tail
        style.minimumLineHeight = lineHeight
        style.maximumLineHeight = lineHeight
        return style
    }

    private func attributes(_ font: NSFont, _ paragraph: NSParagraphStyle, color: NSColor = bodyColor) -> [NSAttributedString.Key: Any] {
        let offset = max(0, (paragraph.minimumLineHeight - (font.ascender - font.descender + font.leading)) / 2)
        return [.font: font, .foregroundColor: color, .paragraphStyle: paragraph, .baselineOffset: offset]
    }

    var bodyAttributes: [NSAttributedString.Key: Any] {
        attributes(bodyFont(bodySize), paragraph(lineHeight: bodySize * 1.5))
    }

    var sourceAttributes: [NSAttributedString.Key: Any] {
        [.font: EditorView.nsFont(settings), .foregroundColor: NSColor.textColor, .paragraphStyle: NSParagraphStyle.default]
    }

    // MARK: İşaretler

    private func hide(_ range: NSRange) {
        if range.length > 0 { storage.addAttribute(.markdownRole, value: MarkdownRole.hide.rawValue, range: range) }
    }

    private func advance(_ index: Int, to x: CGFloat) {
        storage.addAttributes([.markdownRole: MarkdownRole.advance.rawValue, .markdownTarget: x], range: NSRange(location: index, length: 1))
    }

    /// İmlecin satırında işaret soluk görünür, diğerlerinde gizlenir.
    private func mark(_ range: NSRange, visible: Bool) {
        if visible { storage.addAttribute(.foregroundColor, value: NSColor.tertiaryLabelColor, range: range) } else { hide(range) }
    }

    /// Bütünü gizli satır; ilk karakter satırı ayakta tutar.
    private func hideWholeLine(_ line: NSRange) {
        advance(line.location, to: 0)
        hide(NSRange(location: line.location + 1, length: line.length - 1))
    }

    // MARK: Bloklar

    func style(_ block: MarkdownBlock) {
        let active = isActive(block), line = block.firstLine, size = bodySize
        func set(_ font: NSFont, _ paragraph: NSParagraphStyle, color: NSColor = Self.bodyColor) {
            storage.setAttributes(attributes(font, paragraph, color: color), range: block.range)
        }
        func styleAfterMarker() {
            let length = Markdown.markerLength(of: text.substring(with: line))
            mark(NSRange(location: line.location, length: length), visible: active)
            inline(NSRange(location: line.location + length, length: line.length - length), marksVisible: active)
        }

        switch block.kind {
        case .blank:
            set(bodyFont(size), paragraph(lineHeight: size))
        case .text:
            set(bodyFont(size), paragraph(lineHeight: size * 1.5))
            inline(line, marksVisible: active)
        case .heading(let level):
            let headingSize = size * [2.0, 1.55, 1.28, 1.12, 1.0, 0.92][level - 1]
            let (before, after): (CGFloat, CGFloat) = level == 1 ? (28, 10) : level == 2 ? (22, 8) : (16, 6)
            set(bodyFont(headingSize, weight: level < 3 ? .bold : .semibold), paragraph(before: before, after: after, lineHeight: headingSize * 1.3), color: .textColor)
            styleAfterMarker()
        case .quote:
            set(bodyFont(size), paragraph(first: 18, head: 18, lineHeight: size * 1.5))
            storage.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: block.range)
            styleAfterMarker()
        case .rule:
            set(bodyFont(size), paragraph(before: 6, after: 6, lineHeight: size * 1.5))
            if active { mark(line, visible: true) } else { hideWholeLine(line) }
        case .list(let indent, let marker, let ordered, _, let done):
            styleList(block, indent: indent, marker: marker, ordered: ordered, done: done)
        case .code:
            set(.monospacedSystemFont(ofSize: size - 2, weight: .regular), paragraph(first: 14, head: 14, tail: -14, lineHeight: size * 1.4))
            let body = NSRange(location: NSMaxRange(line), length: max(0, block.lastLine.location - NSMaxRange(line)))
            let code = text.substring(with: body)
            for (regex, color) in Self.codeColors {
                for match in regex.matches(in: code, range: NSRange(location: 0, length: body.length)) {
                    storage.addAttribute(.foregroundColor, value: color, range: match.range.shifted(body.location))
                }
            }
            // Çitler yer kaplamaya devam eder; imleç girince metin kaymasın.
            for fence in [line, block.lastLine] {
                storage.addAttribute(.foregroundColor, value: active ? NSColor.tertiaryLabelColor : NSColor.clear, range: fence)
            }
        case .image(let path):
            if !active, let image = image(path) {
                storage.setAttributes([.font: bodyFont(size), .paragraphStyle: paragraph(lineHeight: fittedSize(image).height + 12)], range: block.range)
                hideWholeLine(line)
            } else {
                set(bodyFont(size), paragraph(lineHeight: size * 1.5))
                inline(line, marksVisible: true)
            }
        case .table:
            styleTable(block, active: active)
        }
    }

    private func styleList(_ block: MarkdownBlock, indent: Int, marker: Int, ordered: Bool, done: Bool) {
        let line = block.firstLine, x = listOffset(indent), start = line.location + indent
        storage.setAttributes(attributes(bodyFont(bodySize), paragraph(before: 1, after: 1, first: x, head: x + 24, lineHeight: bodySize * 1.5)), range: block.range)
        hide(NSRange(location: line.location, length: indent))
        if ordered {
            storage.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: NSRange(location: start, length: marker - indent))
            advance(line.location + marker - 1, to: x + 24)
        } else {
            advance(start, to: x + 24)
            hide(NSRange(location: start + 1, length: marker - indent - 1))
        }
        let rest = NSRange(location: line.location + marker, length: line.length - marker)
        if done { storage.addAttributes([.foregroundColor: NSColor.tertiaryLabelColor, .strikethroughStyle: 1], range: rest) }
        inline(rest, marksVisible: isActive(block))
    }

    // MARK: Satır içi

    private func inline(_ range: NSRange, marksVisible: Bool) {
        guard range.length > 0 else { return }
        let string = text.substring(with: range)
        var taken: [NSRange] = []
        func isFree(_ r: NSRange) -> Bool { !taken.contains { NSIntersectionRange($0, r).length > 0 } }
        func matches(_ regex: NSRegularExpression) -> [(whole: NSRange, groups: [NSRange])] {
            regex.matches(in: string, range: NSRange(location: 0, length: range.length)).map { m in
                (m.range.shifted(range.location), (1..<m.numberOfRanges).map { m.range(at: $0).shifted(range.location) })
            }
        }
        func add(_ trait: NSFontDescriptor.SymbolicTraits, _ r: NSRange) {
            storage.enumerateAttribute(.font, in: r) { value, run, _ in
                guard let font = value as? NSFont else { return }
                let descriptor = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(trait))
                storage.addAttribute(.font, value: NSFont(descriptor: descriptor, size: font.pointSize) ?? font, range: run)
            }
        }

        for (whole, groups) in matches(Self.codeSpan) {
            let size = (storage.attribute(.font, at: groups[1].location, effectiveRange: nil) as? NSFont)?.pointSize ?? bodySize
            storage.addAttributes([.font: NSFont.monospacedSystemFont(ofSize: size * 0.9, weight: .regular), .markdownCode: true], range: groups[1])
            mark(groups[0], visible: marksVisible)
            mark(NSRange(location: NSMaxRange(groups[1]), length: groups[0].length), visible: marksVisible)
            taken.append(whole)
        }
        for (whole, groups) in matches(Self.link) where isFree(whole) {
            let label = groups[0], tail = NSRange(location: NSMaxRange(label), length: NSMaxRange(whole) - NSMaxRange(label))
            storage.addAttributes([.foregroundColor: NSColor.linkColor, .markdownLink: text.substring(with: groups[1])], range: label)
            mark(NSRange(location: whole.location, length: label.location - whole.location), visible: marksVisible)
            mark(tail, visible: marksVisible)
            taken.append(tail)
        }
        for (whole, _) in matches(Self.bareURL) where isFree(whole) {
            storage.addAttributes([.foregroundColor: NSColor.linkColor, .markdownLink: text.substring(with: whole)], range: whole)
            taken.append(whole)
        }
        let emphasis: [(NSRegularExpression, (NSRange) -> Void)] = [
            (Self.bold, { add(.bold, $0) }),
            (Self.italicStar, { add(.italic, $0) }),
            (Self.italicUnderscore, { add(.italic, $0) }),
            (Self.strike, { self.storage.addAttributes([.strikethroughStyle: 1, .foregroundColor: NSColor.secondaryLabelColor], range: $0) }),
        ]
        for (regex, apply) in emphasis {
            for (_, groups) in matches(regex) {
                let open = groups[0], close = NSRange(location: NSMaxRange(groups[1]), length: open.length)
                guard isFree(open), isFree(close) else { continue }
                apply(groups[1])
                mark(open, visible: marksVisible)
                mark(close, visible: marksVisible)
            }
        }
    }

    // MARK: Tablo

    /// Borular sütun başına uzanan boşluğa döner; metin yerinde düzenlenebilir kalır.
    private func styleTable(_ block: MarkdownBlock, active: Bool) {
        let delimiter = block.lines[1]
        if active, activeLine == delimiter.location {
            // Ayraç satırı yazılırken tablo ham görünür.
            tableColumns[block.range.location] = nil
            storage.setAttributes(attributes(.monospacedSystemFont(ofSize: bodySize - 2, weight: .regular), paragraph(lineHeight: bodySize * 1.5)), range: block.range)
            return
        }
        let style = paragraph(lineHeight: bodySize * 2.2)
        style.lineBreakMode = .byClipping
        storage.setAttributes(attributes(bodyFont(bodySize - 1), style), range: block.range)
        storage.addAttribute(.markdownTable, value: true, range: block.range)
        storage.addAttribute(.font, value: bodyFont(bodySize - 1, weight: .semibold), range: block.firstLine)

        let rows = block.lines.enumerated().filter { $0.offset != 1 }.map { (line: $0.element, parts: Markdown.cells(in: text, line: $0.element)) }
        let count = max(rows[0].parts.cells.count, 1)
        let alignment = Markdown.cells(in: text, line: delimiter).cells.map { cell -> CGFloat in
            let mark = text.substring(with: cell).trimmingCharacters(in: .whitespaces)
            return mark.hasSuffix(":") ? (mark.hasPrefix(":") ? 0.5 : 1) : 0
        }
        var widths = [CGFloat](repeating: 36, count: count)
        let measured = rows.map { row in
            row.parts.cells.enumerated().map { k, cell -> CGFloat in
                inline(cell, marksVisible: active && activeLine == row.line.location)
                let width = visibleWidth(cell)
                if k < count { widths[k] = max(widths[k], width) }
                return width
            }
        }
        var columns: [CGFloat] = [0]
        for width in widths { columns.append(columns.last! + width + 24) }
        tableColumns[block.range.location] = columns

        for (r, row) in rows.enumerated() {
            let (pipes, cells) = row.parts
            for (k, pipe) in pipes.enumerated() {
                guard k < cells.count else {
                    advance(pipe, to: columns.last!)
                    continue
                }
                let cell = cells[k], end = k + 1 < pipes.count ? pipes[k + 1] : NSMaxRange(row.line)
                // Başlıkta karşılığı olmayan fazla hücreler gösterilmez (metinde durur).
                guard k < count else {
                    hide(NSRange(location: pipe, length: end - pipe))
                    continue
                }
                let slack = widths[k] - measured[r][k]
                advance(pipe, to: columns[k] + 12 + slack * (k < alignment.count ? alignment[k] : 0))
                hide(NSRange(location: pipe + 1, length: cell.location - pipe - 1))
                hide(NSRange(location: NSMaxRange(cell), length: end - NSMaxRange(cell)))
            }
        }

        let next = block.lines.count > 2 ? block.lines[2].location : NSMaxRange(block.range)
        let whole = NSRange(location: delimiter.location, length: next - delimiter.location)
        storage.setAttributes([.font: NSFont.systemFont(ofSize: 0.5), .paragraphStyle: paragraph(lineHeight: 0.5), .markdownTable: true], range: whole)
        hide(delimiter)
    }

    private func visibleWidth(_ range: NSRange) -> CGFloat {
        guard range.length > 0 else { return 0 }
        let visible = NSMutableAttributedString()
        storage.enumerateAttribute(.markdownRole, in: range) { value, run, _ in
            if value == nil { visible.append(storage.attributedSubstring(from: run)) }
        }
        return ceil(visible.size().width)
    }
}

private extension NSRange {
    func shifted(_ offset: Int) -> NSRange { NSRange(location: location + offset, length: length) }
}
