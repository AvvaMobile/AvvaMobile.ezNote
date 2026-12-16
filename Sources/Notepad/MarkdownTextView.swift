import AppKit
import NotepadCore

/// Biçim menüsünün aksiyonları; yalnız Markdown sekmesi karşılar, diğer sekmelerde menü pasif kalır.
@objc protocol MarkdownActions {
    func boldAction(_ sender: Any?)
    func italicAction(_ sender: Any?)
    func codeAction(_ sender: Any?)
    func toggleSourceAction(_ sender: Any?)
}

/// Markdown'ı yerinde biçimli gösterir. Metin hep ham Markdown'dır; işaretler yalnız imlecin satırında görünür.
final class MarkdownTextView: FileDropTextView, NSLayoutManagerDelegate, NSTextStorageDelegate {
    private(set) var settings: FontSettings
    private(set) var blocks: [MarkdownBlock] = []
    private(set) var showsSource = false
    /// Görsel ve göreli bağlantıların arandığı klasör.
    private var baseURL: URL?
    /// Tablo başlangıcı → sütun sınırları.
    var tableColumns: [Int: [CGFloat]] = [:]
    /// İmlecin bloğu ve satırı (başlangıç konumlarıyla).
    private var activeBlock: Int?
    private(set) var activeLine: Int?
    private var edited: NSRange?
    private var parsedLength = 0
    private var images: [String: NSImage] = [:]

    private static let maxColumnWidth: CGFloat = 740
    private static let margin = NSSize(width: 36, height: 34)

    var text: NSString { textStorage!.mutableString }
    /// Orantılı font, aynı puntoda eş aralıklıdan küçük görünür.
    var bodySize: CGFloat { CGFloat(settings.size) + 1 }
    private var markdownContainer: MarkdownTextContainer { textContainer as! MarkdownTextContainer }
    var columnWidth: CGFloat { markdownContainer.columnWidth }
    /// Metin değişti ama bloklar henüz yeniden çıkarılmadı.
    private var isStale: Bool { edited != nil || parsedLength != text.length }

    init(settings: FontSettings) {
        self.settings = settings
        let storage = NSTextStorage(), manager = MarkdownLayoutManager()
        let container = MarkdownTextContainer(size: NSSize(width: 600, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        storage.addLayoutManager(manager)
        manager.addTextContainer(container)
        super.init(frame: NSRect(x: 0, y: 0, width: 672, height: 400), textContainer: container)
        manager.editor = self
        manager.delegate = self
        storage.delegate = self
        isVerticallyResizable = true
        isHorizontallyResizable = false
        autoresizingMask = []
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(textChanged), name: NSText.didChangeNotification, object: self)
        center.addObserver(self, selector: #selector(selectionChanged), name: NSTextView.didChangeSelectionNotification, object: self)
    }

    required init?(coder: NSCoder) { fatalError() }

    func makeScrollView() -> NSScrollView {
        let scroll = NSScrollView()
        scroll.documentView = self
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.backgroundColor = .textBackgroundColor
        scroll.contentView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(updateGeometry), name: NSView.frameDidChangeNotification, object: scroll.contentView)
        return scroll
    }

    func load(_ newText: String, baseURL: URL) {
        self.baseURL = baseURL
        images = [:]
        string = newText
        restyleAll()
    }

    func setBaseURL(_ url: URL) {
        guard url != baseURL else { return }
        baseURL = url
        images = [:]
        restyleAll()
    }

    func apply(_ newSettings: FontSettings) {
        settings = newSettings
        restyleAll()
    }

    // MARK: Ölçüler

    /// Metin ve tablolar birlikte ortalanır; geniş tablo önce kenar boşluğunu kullanır, yine sığmazsa yatay kaydırılır.
    @objc func updateGeometry() {
        guard let clip = enclosingScrollView?.contentView else { return }
        let available = clip.bounds.width
        let column = max(200, min(Self.maxColumnWidth, available - 2 * Self.margin.width))
        let content = max(column, (tableColumns.values.compactMap(\.last).max() ?? 0) + 2)
        let inset = max(Self.margin.width, ((available - content) / 2).rounded(.down))
        let container = markdownContainer
        let columnChanged = container.columnWidth != column
        container.columnWidth = column
        if container.size.width != content {
            container.size = NSSize(width: content, height: CGFloat.greatestFiniteMagnitude)
        } else if columnChanged {
            layoutManager?.textContainerChangedGeometry(container)
        }
        if columnChanged, !showsSource, !isStale {
            restyle { if case .image = $0.kind { true } else { false } }
        }
        textContainerInset = NSSize(width: inset, height: Self.margin.height)
        minSize = NSSize(width: 0, height: clip.bounds.height)
        setFrameSize(NSSize(width: max(available, inset + content + Self.margin.width), height: max(frame.height, clip.bounds.height)))
    }

    override var textContainerOrigin: NSPoint {
        NSPoint(x: textContainerInset.width, y: textContainerInset.height)
    }

    /// Yalnız diskteki görseller; uygulama ağa çıkmaz.
    func image(_ path: String) -> NSImage? {
        if let image = images[path] { return image }
        guard let url = localURL(path), let image = NSImage(contentsOf: url), image.size.width > 0, image.size.height > 0 else { return nil }
        images[path] = image
        return image
    }

    func fittedSize(_ image: NSImage) -> NSSize {
        let scale = min(1, columnWidth / image.size.width, 320 / image.size.height)
        return NSSize(width: image.size.width * scale, height: image.size.height * scale)
    }

    private func localURL(_ path: String) -> URL? {
        guard !path.contains("://"), !path.hasPrefix("#") else { return nil }
        let name = path.removingPercentEncoding ?? path
        return name.hasPrefix("/") ? URL(fileURLWithPath: name) : baseURL?.appending(path: name)
    }

    // MARK: Biçimleme akışı

    func isActive(_ block: MarkdownBlock) -> Bool { activeBlock == block.range.location }

    private var endsWithNewline: Bool { text.length > 0 && text.character(at: text.length - 1) == 10 }

    /// İmlecin içinde olduğu blok. Seçim birden çok bloğa yayılıyorsa hiçbiri açılmaz; metin kaymasın.
    private func updateActive() {
        let selection = selectedRange()
        let block = block(at: selection.location)
        guard !showsSource, let block, NSMaxRange(selection) <= NSMaxRange(block.range) else {
            activeBlock = nil
            activeLine = nil
            return
        }
        activeBlock = block.range.location
        activeLine = block.lines.last { $0.location <= selection.location }?.location
    }

    private func block(at index: Int) -> MarkdownBlock? {
        if index == text.length { return endsWithNewline ? nil : blocks.last }
        var low = 0, high = blocks.count
        while low < high {
            let middle = (low + high) / 2
            if NSMaxRange(blocks[middle].range) <= index { low = middle + 1 } else { high = middle }
        }
        return low < blocks.count ? blocks[low] : nil
    }

    private func restyle(where condition: (MarkdownBlock) -> Bool) {
        textStorage!.beginEditing()
        for block in blocks where condition(block) { style(block) }
        textStorage!.endEditing()
        needsDisplay = true
    }

    private func reparse() {
        blocks = showsSource ? [] : Markdown.parse(text)
        parsedLength = text.length
        edited = nil
        updateActive()
    }

    private func restyleAll() {
        tableColumns = [:]
        reparse()
        if showsSource {
            textStorage!.setAttributes(sourceAttributes, range: NSRange(location: 0, length: text.length))
        } else {
            restyle { _ in true }
        }
        typingAttributes = showsSource ? sourceAttributes : bodyAttributes
        updateGeometry()
    }

    func textStorage(_ storage: NSTextStorage, didProcessEditing mask: NSTextStorageEditActions, range: NSRange, changeInLength delta: Int) {
        guard mask.contains(.editedCharacters) else { return }
        edited = edited.map { NSUnionRange($0, range) } ?? range
    }

    /// Yalnız değişen blokları yeniden biçimler.
    @objc private func textChanged() {
        // Ölü tuş ya da giriş yöntemi sürerken biçimlemek yazılanı bozar.
        guard !hasMarkedText() else { return }
        guard !showsSource else {
            reparse()
            return
        }
        let old = blocks, change = edited ?? NSRange(location: 0, length: text.length), previous = activeBlock
        reparse()
        func same(_ a: MarkdownBlock, _ b: MarkdownBlock) -> Bool { a.kind == b.kind && a.range.length == b.range.length }
        let shared = min(old.count, blocks.count)
        var head = 0, tail = 0
        while head < shared, same(old[head], blocks[head]) { head += 1 }
        while tail < shared - head, same(old[old.count - 1 - tail], blocks[blocks.count - 1 - tail]) { tail += 1 }

        // Sütunlar blok başlangıcıyla tutulur; kayan tabloların anahtarını güncelle.
        var columns: [Int: [CGFloat]] = [:]
        for i in 0..<head { columns[blocks[i].range.location] = tableColumns[old[i].range.location] }
        for i in 1..<(tail + 1) { columns[blocks[blocks.count - i].range.location] = tableColumns[old[old.count - i].range.location] }
        tableColumns = columns

        let start = head < blocks.count ? blocks[head].range.location : text.length
        let end = tail > 0 ? blocks[blocks.count - tail].range.location : text.length
        restyle { block in
            let isNew = block.range.location >= start && block.range.location < end
            let isTouched = block.range.location <= NSMaxRange(change) && NSMaxRange(block.range) >= change.location
            return isNew || isTouched || isActive(block) || block.range.location == previous
        }
        if text.length == 0 { typingAttributes = bodyAttributes }
        updateGeometry()
    }

    @objc private func selectionChanged() {
        guard !showsSource, !hasMarkedText(), !isStale else { return }
        let previous = (activeBlock, activeLine)
        updateActive()
        guard previous != (activeBlock, activeLine) else { return }
        restyle { $0.range.location == activeBlock || $0.range.location == previous.0 }
        updateGeometry()
    }

    // MARK: Glyph'ler

    private func role(at index: Int) -> MarkdownRole? {
        (textStorage?.attribute(.markdownRole, at: index, effectiveRange: nil) as? Int).flatMap(MarkdownRole.init)
    }

    func layoutManager(_ manager: NSLayoutManager, shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>, properties: UnsafePointer<NSLayoutManager.GlyphProperty>,
                       characterIndexes: UnsafePointer<Int>, font: NSFont, forGlyphRange range: NSRange) -> Int {
        var changed = Array(UnsafeBufferPointer(start: properties, count: range.length)), hasRole = false
        for i in 0..<range.length {
            guard let role = role(at: characterIndexes[i]) else { continue }
            changed[i] = role == .hide ? .null : .controlCharacter
            hasRole = true
        }
        guard hasRole else { return 0 }
        manager.setGlyphs(glyphs, properties: changed, characterIndexes: characterIndexes, font: font, forGlyphRange: range)
        return range.length
    }

    func layoutManager(_ manager: NSLayoutManager, shouldUse action: NSLayoutManager.ControlCharacterAction, forControlCharacterAt index: Int) -> NSLayoutManager.ControlCharacterAction {
        role(at: index) == .advance ? .whitespace : action
    }

    func layoutManager(_ manager: NSLayoutManager, boundingBoxForControlGlyphAt glyph: Int, for container: NSTextContainer, proposedLineFragment rect: NSRect,
                       glyphPosition position: NSPoint, characterIndex index: Int) -> NSRect {
        let target = textStorage?.attribute(.markdownTarget, at: index, effectiveRange: nil) as? CGFloat ?? 0
        return NSRect(x: position.x, y: position.y, width: max(target - position.x, 2), height: rect.height)
    }

    // MARK: İmleç

    private struct TableRow {
        let block: MarkdownBlock
        let index: Int
        let cells: [NSRange]
    }

    /// Çizili (ham görünmeyen) tablonun satırı.
    private func tableRow(at index: Int) -> TableRow? {
        guard !showsSource, !isStale, let block = blockEnding(at: index), block.kind == .table, tableColumns[block.range.location] != nil,
              let row = block.lines.lastIndex(where: { $0.location <= index }) else { return nil }
        return TableRow(block: block, index: row, cells: cells(block, row))
    }

    private func cells(_ block: MarkdownBlock, _ row: Int) -> [NSRange] {
        Markdown.cells(in: text, line: block.lines[row]).cells
    }

    /// Satır sonunda duran imleci de bloğa sayar.
    private func blockEnding(at index: Int) -> MarkdownBlock? {
        guard let block = block(at: index), index <= NSMaxRange(block.lastLine) else { return nil }
        return block
    }

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        guard ranges.count == 1, !stillSelecting, ranges[0].rangeValue.length == 0 else {
            super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
            return
        }
        let location = visibleCaret(ranges[0].rangeValue.location)
        super.setSelectedRanges([NSValue(range: NSRange(location: location, length: 0))], affinity: affinity, stillSelecting: false)
    }

    /// İmleç madde işaretinin, tablo borularının ve ayraç satırının içine düşmesin.
    private func visibleCaret(_ index: Int) -> Int {
        guard !showsSource, !isStale, let block = blockEnding(at: index) else { return index }
        if case .list(_, let marker, _, _, _) = block.kind { return max(index, block.range.location + marker) }
        guard let row = tableRow(at: index), !row.cells.isEmpty else { return index }
        if row.index == 1 {
            let old = selectedRange().location
            if old < block.lines[1].location, block.lines.count > 2, let cell = cells(block, 2).first { return cell.location }
            if let cell = cells(block, 0).last, old != index { return NSMaxRange(cell) }
            return index
        }
        if row.cells.contains(where: { index >= $0.location && index <= NSMaxRange($0) }) { return index }
        return row.cells.flatMap { [$0.location, NSMaxRange($0)] }.min { abs($0 - index) < abs($1 - index) }!
    }

    private func moveCaret(to index: Int) {
        setSelectedRange(NSRange(location: index, length: 0))
        scrollRangeToVisible(selectedRange())
    }

    override func moveRight(_ sender: Any?) {
        let index = selectedRange().location
        guard selectedRange().length == 0, let row = tableRow(at: index) else { return super.moveRight(sender) }
        guard let cell = row.cells.firstIndex(where: { NSMaxRange($0) == index }) else {
            return moveCaret(to: NSMaxRange(text.rangeOfComposedCharacterSequence(at: index)))
        }
        let next = row.index == 0 ? 2 : row.index + 1
        if cell + 1 < row.cells.count {
            moveCaret(to: row.cells[cell + 1].location)
        } else if next < row.block.lines.count, let first = cells(row.block, next).first {
            moveCaret(to: first.location)
        } else {
            moveCaret(to: NSMaxRange(row.block.range))
        }
    }

    override func moveLeft(_ sender: Any?) {
        let index = selectedRange().location
        guard selectedRange().length == 0, !showsSource, let block = blockEnding(at: index) else { return super.moveLeft(sender) }
        if case .list(_, let marker, _, _, _) = block.kind, index == block.range.location + marker {
            if block.range.location > 0 { moveCaret(to: block.range.location - 1) }
            return
        }
        guard let row = tableRow(at: index) else { return super.moveLeft(sender) }
        guard let cell = row.cells.firstIndex(where: { $0.location == index }) else {
            return moveCaret(to: index > 0 ? text.rangeOfComposedCharacterSequence(at: index - 1).location : 0)
        }
        let previous = row.index == 2 ? 0 : row.index - 1
        if cell > 0 {
            moveCaret(to: NSMaxRange(row.cells[cell - 1]))
        } else if previous >= 0, let last = cells(block, previous).last {
            moveCaret(to: NSMaxRange(last))
        } else if block.range.location > 0 {
            moveCaret(to: block.range.location - 1)
        }
    }

    /// Belge tabloyla bitiyorsa aşağı ok altına boş satır açar; yoksa tablodan çıkılamaz.
    override func moveDown(_ sender: Any?) {
        guard let row = tableRow(at: selectedRange().location), row.index == row.block.lines.count - 1, NSMaxRange(row.block.range) == text.length else {
            return super.moveDown(sender)
        }
        if !endsWithNewline { replace(NSRange(location: text.length, length: 0), "\n") }
        moveCaret(to: text.length)
    }

    // MARK: Yazma

    /// Geri alınabilir değişiklik.
    private func replace(_ range: NSRange, _ string: String, caret: Int? = nil) {
        guard shouldChangeText(in: range, replacementString: string) else { return }
        textStorage!.replaceCharacters(in: range, with: string)
        didChangeText()
        if let caret { moveCaret(to: caret) }
    }

    override func insertNewline(_ sender: Any?) {
        let selection = selectedRange(), index = selection.location
        guard selection.length == 0, !showsSource, let block = blockEnding(at: index) else { return super.insertNewline(sender) }
        let line = block.firstLine
        switch block.kind {
        case .list(_, let length, _, _, _) where index >= line.location + length:
            // Boş maddede Enter listeyi bitirir.
            if line.length == length { return replace(line, "", caret: line.location) }
            let marker = text.substring(with: NSRange(location: line.location, length: length))
            insertText("\n" + Markdown.nextMarker(after: marker), replacementRange: selection)
        case .quote where index > line.location:
            if line.length <= 2 { return replace(line, "", caret: line.location) }
            insertText("\n> ", replacementRange: selection)
        case .table where tableRow(at: index) != nil:
            addTableRow(block, after: index)
        default:
            super.insertNewline(sender)
        }
    }

    /// İmlecin satırının altına satır ekler; boş satırda Enter o satırı silip tablodan çıkar.
    private func addTableRow(_ block: MarkdownBlock, after index: Int) {
        let row = max(1, block.lines.lastIndex { $0.location <= index } ?? 1), line = block.lines[row]
        if row > 1, row == block.lines.count - 1, cells(block, row).allSatisfy({ text.substring(with: $0).allSatisfy(\.isWhitespace) }) {
            return replace(line, "", caret: line.location)
        }
        let end = NSMaxRange(line)
        replace(NSRange(location: end, length: 0), "\n|" + String(repeating: "  |", count: cells(block, 0).count), caret: end + 3)
    }

    override func deleteBackward(_ sender: Any?) {
        let index = selectedRange().location
        if selectedRange().length == 0, !showsSource, let block = blockEnding(at: index) {
            if case .list(_, let marker, _, _, _) = block.kind, index == block.range.location + marker {
                return replace(NSRange(location: block.range.location, length: marker), "", caret: block.range.location)
            }
            // Hücre başında silmek boruyu yok edip tabloyu bozardı.
            if let row = tableRow(at: index), row.cells.contains(where: { $0.location == index }) { return }
        }
        super.deleteBackward(sender)
    }

    override func deleteForward(_ sender: Any?) {
        let index = selectedRange().location
        if selectedRange().length == 0, let row = tableRow(at: index), row.cells.contains(where: { NSMaxRange($0) == index }) { return }
        super.deleteForward(sender)
    }

    override func insertTab(_ sender: Any?) {
        if !handleTab(forward: true) { super.insertTab(sender) }
    }

    override func insertBacktab(_ sender: Any?) {
        if !handleTab(forward: false) { super.insertBacktab(sender) }
    }

    /// Listede girintiyi değiştirir, tabloda hücreler arasında gezer (son hücreden sonra satır ekler).
    private func handleTab(forward: Bool) -> Bool {
        let index = selectedRange().location
        guard !showsSource, let block = blockEnding(at: index) else { return false }
        let start = block.range.location
        if case .list(let indent, _, _, _, _) = block.kind {
            if forward {
                replace(NSRange(location: start, length: 0), "  ", caret: index + 2)
            } else if indent > 0 {
                let count = text.character(at: start) == 9 ? 1 : min(indent, 2)
                replace(NSRange(location: start, length: count), "", caret: max(start, index - count))
            }
            return true
        }
        guard tableRow(at: index) != nil else { return false }
        let all = block.lines.indices.filter { $0 != 1 }.flatMap { cells(block, $0) }
        guard let current = all.lastIndex(where: { $0.location <= index }) else { return true }
        let target = current + (forward ? 1 : -1)
        if target >= all.count {
            addTableRow(block, after: index)
        } else if target >= 0 {
            setSelectedRange(all[target])
            scrollRangeToVisible(all[target])
        }
        return true
    }

    // MARK: Menü

    /// Seçimi işaretle sarar; zaten sarılıysa işareti kaldırır.
    private func wrap(_ mark: String) {
        let selection = selectedRange(), length = (mark as NSString).length, inner = text.substring(with: selection)
        let outer = NSRange(location: selection.location - length, length: selection.length + 2 * length)
        if outer.location >= 0, NSMaxRange(outer) <= text.length, text.substring(with: outer) == mark + inner + mark {
            replace(outer, inner)
            setSelectedRange(NSRange(location: outer.location, length: selection.length))
        } else {
            replace(selection, mark + inner + mark)
            setSelectedRange(NSRange(location: selection.location + length, length: selection.length))
        }
    }

    @objc func boldAction(_ sender: Any?) { wrap("**") }
    @objc func italicAction(_ sender: Any?) { wrap("*") }
    @objc func codeAction(_ sender: Any?) { wrap("`") }

    @objc func toggleSourceAction(_ sender: Any?) {
        showsSource.toggle()
        restyleAll()
        scrollRangeToVisible(selectedRange())
    }

    override func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(toggleSourceAction) {
            item.state = showsSource ? .on : .off
            return true
        }
        return super.validateMenuItem(item)
    }

    // MARK: Fare

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let inContainer = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        if let task = task(at: inContainer) { return toggle(task) }
        if event.modifierFlags.contains(.command), let link = link(at: inContainer) { return open(link) }
        super.mouseDown(with: event)
    }

    private func character(at point: NSPoint) -> Int? {
        guard text.length > 0, let layoutManager, let textContainer else { return nil }
        let index = layoutManager.characterIndex(for: point, in: textContainer, fractionOfDistanceBetweenInsertionPoints: nil)
        return index < text.length ? index : nil
    }

    private func task(at point: NSPoint) -> MarkdownBlock? {
        guard !showsSource, let index = character(at: point), let block = block(at: index),
              case .list(let indent, _, _, true, _) = block.kind, let manager = layoutManager as? MarkdownLayoutManager else { return nil }
        let line = manager.lineRect(at: block.range.location), x = listOffset(indent)
        return point.y >= line.minY && point.y <= line.maxY && point.x >= x - 2 && point.x <= x + 20 ? block : nil
    }

    /// Görev kutusunu işaretler ya da işaretini kaldırır.
    func toggle(_ task: MarkdownBlock) {
        guard case .list(_, let marker, _, true, let done) = task.kind else { return }
        let selection = selectedRange()
        let bracket = text.range(of: "[", range: NSRange(location: task.range.location, length: marker)).location
        replace(NSRange(location: bracket + 1, length: 1), done ? " " : "x")
        setSelectedRange(selection)
    }

    private func link(at point: NSPoint) -> String? {
        character(at: point).flatMap { textStorage?.attribute(.markdownLink, at: $0, effectiveRange: nil) as? String }
    }

    /// Web bağlantısı tarayıcıda, diskteki metin dosyası yeni sekmede açılır.
    private func open(_ link: String) {
        if let url = URL(string: link), let scheme = url.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme) {
            NSWorkspace.shared.open(url)
        } else if let url = localURL(String(link.prefix { $0 != "#" })), FileDrop.isText(url) {
            onOpenFiles?([url])
        }
    }
}
