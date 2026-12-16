import Foundation

/// Markdown metnindeki bir blok. Aralıklar UTF-16'dır; metin değişmez, yalnız görünüm bunlara göre biçimlenir.
public struct MarkdownBlock: Equatable {
    public enum Kind: Equatable {
        case text, blank, quote, rule, table
        case heading(Int)
        /// `indent` baştaki boşluk, `marker` boşluk dahil bütün işaretin ("  - [ ] ") uzunluğu.
        case list(indent: Int, marker: Int, ordered: Bool, task: Bool, done: Bool)
        case code(language: String)
        case image(path: String)
    }

    public let kind: Kind
    /// Satır sonu dahil.
    public let range: NSRange
    /// Satır sonu hariç.
    public let lines: [NSRange]

    public var firstLine: NSRange { lines[0] }
    public var lastLine: NSRange { lines[lines.count - 1] }
}

public enum Markdown {
    static let extensions: Set<String> = ["md", "markdown", "mdown", "mkd"]

    public static func isMarkdown(_ url: URL) -> Bool {
        extensions.contains(url.pathExtension.lowercased())
    }

    private static func regex(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern)
    }

    private static let heading = regex("^(#{1,6})[ \\t]+")
    private static let quote = regex("^>[ ]?")
    private static let rule = regex("^ {0,3}([-*_])( *\\1){2,} *$")
    private static let list = regex("^([ \\t]*)([-*+]|\\d{1,9}[.)])[ ]+(\\[([ xX])\\][ ]+)?")
    private static let fence = regex("^\\s*(`{3,}|~{3,})([^`]*)$")
    private static let delimiter = regex("^\\|?[ ]*:?-+:?[ ]*(\\|[ ]*:?-+:?[ ]*)*\\|?[ ]*$")
    private static let image = regex("^!\\[[^\\]]*\\]\\(([^)\\s]+)[^)]*\\)\\s*$")

    private static func match(_ regex: NSRegularExpression, _ line: String) -> NSTextCheckingResult? {
        regex.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length))
    }

    /// Baştaki işaretin ("## ", "> ") uzunluğu.
    public static func markerLength(of line: String) -> Int {
        (match(heading, line) ?? match(quote, line))?.range.length ?? 0
    }

    public static func parse(_ text: NSString) -> [MarkdownBlock] {
        var full: [NSRange] = [], body: [NSRange] = []
        var position = 0
        while position < text.length {
            var start = 0, end = 0, contentsEnd = 0
            text.getLineStart(&start, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: position, length: 0))
            full.append(NSRange(location: start, length: end - start))
            body.append(NSRange(location: start, length: contentsEnd - start))
            position = end
        }

        var blocks: [MarkdownBlock] = []
        var n = 0
        func string(_ i: Int) -> String { text.substring(with: body[i]) }
        func add(_ kind: MarkdownBlock.Kind, through end: Int) {
            blocks.append(MarkdownBlock(kind: kind, range: NSUnionRange(full[n], full[end]), lines: Array(body[n...end])))
            n = end + 1
        }

        while n < body.count {
            guard mayStartBlock(text, body[n]) else {
                add(.text, through: n)
                continue
            }
            let line = string(n)
            if n == 0, line == "---", let end = body.indices.dropFirst().first(where: { string($0) == "---" }) {
                // Baştaki YAML bilgisi.
                add(.code(language: "yaml"), through: end)
            } else if let open = match(fence, line), let end = closingFence(after: n, open: open, line: line, count: body.count, string: string) {
                let language = (line as NSString).substring(with: open.range(at: 2)).trimmingCharacters(in: .whitespaces)
                add(.code(language: language), through: end)
            } else if line.hasPrefix("|"), n + 1 < body.count, isDelimiter(string(n + 1)) {
                var end = n + 1
                while end + 1 < body.count, string(end + 1).hasPrefix("|") { end += 1 }
                add(.table, through: end)
            } else {
                add(lineKind(line), through: n)
            }
        }
        return blocks
    }

    /// Düz metin satırlarını regex'e sokmadan eler; büyük dosyada her tuşta bütün satırlar taranır.
    private static func mayStartBlock(_ text: NSString, _ line: NSRange) -> Bool {
        for i in line.location..<NSMaxRange(line) {
            let c = text.character(at: i)
            if c == 32 || c == 9 { continue }
            return c > 127 ? CharacterSet.whitespaces.contains(UnicodeScalar(c) ?? "a") : !(65...90).contains(c) && !(97...122).contains(c)
        }
        return true
    }

    /// Kapanmamış kod bloğu blok sayılmaz; yazarken belgenin kalanı koda dönmesin.
    private static func closingFence(after start: Int, open: NSTextCheckingResult, line: String, count: Int, string: (Int) -> String) -> Int? {
        let mark = (line as NSString).substring(with: open.range(at: 1))
        return (start + 1..<count).first { i in
            let t = string(i).trimmingCharacters(in: .whitespaces)
            return t.hasPrefix(mark) && t.allSatisfy { $0 == mark.first }
        }
    }

    private static func isDelimiter(_ line: String) -> Bool {
        line.contains("-") && line.contains("|") && match(delimiter, line) != nil
    }

    private static func lineKind(_ line: String) -> MarkdownBlock.Kind {
        let ns = line as NSString
        if line.allSatisfy(\.isWhitespace) { return .blank }
        if let m = match(heading, line) { return .heading(m.range(at: 1).length) }
        if match(rule, line) != nil { return .rule }
        if match(quote, line) != nil { return .quote }
        if let m = match(image, line) { return .image(path: ns.substring(with: m.range(at: 1))) }
        if let m = match(list, line) {
            let task = m.range(at: 3).location != NSNotFound
            return .list(
                indent: m.range(at: 1).length, marker: m.range.length,
                ordered: ns.substring(with: m.range(at: 2)).first!.isNumber,
                task: task, done: task && ns.substring(with: m.range(at: 4)) != " "
            )
        }
        return .text
    }

    /// Tablo satırındaki boruların konumu ve hücre metinleri (kenarlardaki birer boşluk hariç).
    public static func cells(in text: NSString, line: NSRange) -> (pipes: [Int], cells: [NSRange]) {
        let pipes = (line.location..<NSMaxRange(line)).filter {
            text.character(at: $0) == 124 && ($0 == line.location || text.character(at: $0 - 1) != 92)
        }
        var cells: [NSRange] = []
        for (k, pipe) in pipes.enumerated() {
            let isLast = k + 1 == pipes.count
            var start = pipe + 1, end = isLast ? NSMaxRange(line) : pipes[k + 1]
            if isLast, text.substring(with: NSRange(location: start, length: end - start)).isBlank { break }
            if start < end, text.character(at: start) == 32 { start += 1 }
            if start < end, text.character(at: end - 1) == 32 { end -= 1 }
            cells.append(NSRange(location: start, length: end - start))
        }
        return (pipes, cells)
    }

    /// Satıra `column` sırasında boş hücre ekler; kısa satır önce tamamlanır. Diğer hücrelerin yazılışı değişmez.
    public static func addingColumn(to line: String, at column: Int, isDelimiter: Bool) -> String {
        let blank = isDelimiter ? "---" : "  "
        var parts = segments(line)
        while parts.count < column { parts.append(blank) }
        parts.insert(blank, at: column)
        return "|" + parts.joined(separator: "|") + "|"
    }

    public static func removingColumn(from line: String, at column: Int) -> String {
        var parts = segments(line)
        guard column < parts.count else { return line }
        parts.remove(at: column)
        return "|" + parts.joined(separator: "|") + "|"
    }

    /// Boruların arasındaki ham metin, boşluklarıyla.
    private static func segments(_ line: String) -> [String] {
        let text = line as NSString
        let (pipes, cells) = cells(in: text, line: NSRange(location: 0, length: text.length))
        return cells.indices.map { k in
            let end = k + 1 < pipes.count ? pipes[k + 1] : text.length
            return text.substring(with: NSRange(location: pipes[k] + 1, length: end - pipes[k] - 1))
        }
    }

    public static func emptyRow(columns: Int) -> String {
        "|" + String(repeating: "  |", count: columns)
    }

    public static func delimiterRow(columns: Int) -> String {
        "|" + String(repeating: "---|", count: columns)
    }

    /// "| Ad | Fiyat |" gibi bir başlık satırıysa sütun sayısı.
    public static func headerColumns(_ line: String) -> Int? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard line.hasPrefix("|"), trimmed.hasSuffix("|"), !trimmed.hasSuffix("\\|") else { return nil }
        let text = line as NSString
        let cells = cells(in: text, line: NSRange(location: 0, length: text.length)).cells
        return cells.contains { !text.substring(with: $0).isBlank } ? cells.count : nil
    }

    /// Enter'dan sonra yeni maddenin işareti: numara artar, görev kutusu boş gelir.
    public static func nextMarker(after marker: String) -> String {
        let indent = marker.prefix { $0 == " " || $0 == "\t" }
        var rest = marker.dropFirst(indent.count)
        let digits = rest.prefix { $0.isNumber }
        rest = rest.dropFirst(digits.count)
        let number = Int(digits).map { String($0 + 1) } ?? ""
        return indent + number + rest.prefix(1) + " " + (marker.contains("[") ? "[ ] " : "")
    }
}
