import AppKit

/// Başlık çubuğunun yerinde, pencere düğmelerinin sağında duran sekme çubuğu: her sekmede ad ve "x", en sonda "+".
/// Boş yerinden pencere sürüklenir, boş yere çift tıklayınca yeni sekme açılır.
/// Sekme sürüklenince diğerleri kayarak yer açar; bırakınca `onMove` yeni sırayı bildirir.
final class TabBarView: NSView {
    /// Ölçüler ve renkler MultiWA'nın sekme çubuğuyla aynı.
    static let height: CGFloat = 44
    static let tabWidth: CGFloat = 170
    static let tabHeight: CGFloat = 34
    static let spacing: CGFloat = 4
    static let leftInset: CGFloat = 2
    /// Kapat, küçült ve büyüt düğmeleri ile sekmelerden önceki boşluk.
    static let windowButtonsWidth: CGFloat = 84
    private static let fullScreenInset: CGFloat = 8

    static func slotOrigin(_ index: Int) -> CGFloat {
        leftInset + CGFloat(index) * (tabWidth + spacing)
    }

    /// Sürüklenen sekmenin ortası (çubuk içeriğine göre) hangi sıraya düşüyor.
    static func dropIndex(centerX: CGFloat, count: Int) -> Int {
        let slot = Int(((centerX - leftInset) / (tabWidth + spacing)).rounded(.down))
        return min(max(slot, 0), count - 1)
    }

    struct Item: Equatable {
        let id: UUID
        let title: String
        let isDirty: Bool
    }

    var onSelect: ((UUID) -> Void)?
    var onClose: ((UUID) -> Void)?
    var onNew: (() -> Void)?
    var onMove: ((UUID, Int) -> Void)?

    /// Tam ekranda düğmeler gizlenir, yerleri sekmelere kalır.
    var leavesRoomForWindowButtons = true {
        didSet { scrollLeading.constant = leavesRoomForWindowButtons ? Self.windowButtonsWidth : Self.fullScreenInset }
    }
    private lazy var scrollLeading = scroll.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.windowButtonsWidth)

    private let scroll = BarScrollView()
    private let content = BarContentView()
    private let stack = NSStackView()
    private let plus = NewTabButton()
    private var items: [Item] = []
    private var activeID: UUID?

    override init(frame: NSRect) {
        super.init(frame: frame)
        stack.orientation = .horizontal
        stack.spacing = Self.spacing
        stack.edgeInsets = NSEdgeInsets(top: 0, left: Self.leftInset, bottom: 0, right: 0)
        stack.alignment = .bottom
        plus.onClick = { [weak self] in self?.onNew?() }

        // "+" yığının dışında durur; sekme sürüklerken sıra hesabına karışmaz, yeniden çizimde hover'ı kaybolmaz.
        for view in [stack, plus] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        content.translatesAutoresizingMaskIntoConstraints = false

        scroll.drawsBackground = false
        // Başlık çubuğunun altında kaldığı için sistem içeriği aşağı itmesin.
        scroll.automaticallyAdjustsContentInsets = false
        scroll.hasHorizontalScroller = false
        scroll.hasVerticalScroller = false
        scroll.documentView = content
        scroll.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)

        NSLayoutConstraint.activate([
            scrollLeading,
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            content.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            content.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            content.heightAnchor.constraint(equalTo: scroll.contentView.heightAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            plus.leadingAnchor.constraint(equalTo: stack.trailingAnchor, constant: Self.spacing),
            plus.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -10),
            plus.centerYAnchor.constraint(equalTo: content.centerYAnchor, constant: 0.5),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    /// Zemin ve alttaki ince çizgi; aktif sekme çizginin üstüne biner.
    override func draw(_ dirtyRect: NSRect) {
        TabColors.bar.setFill()
        bounds.fill()
        TabColors.border.setFill()
        NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()
    }

    func update(items: [Item], activeID: UUID?) {
        guard items != self.items || activeID != self.activeID else { return }
        self.items = items
        self.activeID = activeID
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for item in items {
            let tab = TabItemView(item: item, isActive: item.id == activeID)
            tab.onMouseDown = { [weak self] event in self?.mouseDown(on: item.id, with: event) }
            tab.onClose = { [weak self] in self?.onClose?(item.id) }
            tab.onHover = { [weak self] in self?.content.needsDisplay = true }
            stack.addArrangedSubview(tab)
        }

        content.tabs = { [weak self] in self?.tabViews ?? [] }
        content.needsDisplay = true
        layoutSubtreeIfNeeded()
        if let active = stack.arrangedSubviews.first(where: { ($0 as? TabItemView)?.isActive == true }) {
            active.scrollToVisible(active.bounds)
        }
    }

    /// Boş yer tek görünüm gibi davransın: sekme ve "+" dışındaki her tıklama çubuğa gelir.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === scroll || hit === scroll.contentView || hit === content || hit === stack ? self : hit
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { onNew?() } else { window?.performDrag(with: event) }
    }

    fileprivate var tabViews: [TabItemView] {
        stack.arrangedSubviews.compactMap { $0 as? TabItemView }
    }

    /// Önce sekmeyi seçer (çubuk yeniden çizilir), fare birkaç nokta kayarsa sürüklemeye geçer.
    private func mouseDown(on id: UUID, with event: NSEvent) {
        onSelect?(id)
        guard let window, let tab = tabViews.first(where: { $0.id == id }) else { return }
        let start = event.locationInWindow
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if next.type == .leftMouseUp { return }
            if abs(next.locationInWindow.x - start.x) > 3 {
                drag(tab, from: start)
                return
            }
        }
    }

    private func drag(_ tab: TabItemView, from start: NSPoint) {
        guard let window, let image = tab.snapshot() else { return }
        let grab = tab.convert(start, from: nil).x
        let ghost = NSImageView(image: image)
        ghost.frame = convert(tab.bounds, from: tab)
        ghost.wantsLayer = true
        ghost.layer?.shadowOpacity = 0.22
        ghost.layer?.shadowRadius = 9
        ghost.layer?.shadowOffset = CGSize(width: 0, height: -8)
        addSubview(ghost)
        tab.alphaValue = 0
        let count = tabViews.count
        var index = tabViews.firstIndex(of: tab) ?? 0

        while let event = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if event.type == .leftMouseUp { break }
            stack.autoscroll(with: event)
            let x = convert(event.locationInWindow, from: nil).x - grab
            ghost.frame.origin.x = min(max(x, scroll.frame.minX), bounds.width - ghost.frame.width)
            let center = stack.convert(NSPoint(x: ghost.frame.midX, y: 0), from: self).x
            let target = Self.dropIndex(centerX: center, count: count)
            guard target != index else { continue }
            index = target
            stack.removeArrangedSubview(tab)
            stack.insertArrangedSubview(tab, at: index)
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.15
                context.allowsImplicitAnimation = true
                stack.layoutSubtreeIfNeeded()
            }
            content.needsDisplay = true
        }

        ghost.removeFromSuperview()
        tab.alphaValue = 1
        onMove?(tab.id, index)
    }
}

private enum TabColors {
    static let bar = dynamic(0xE8E8EA, 0x2A2A2D)
    static let border = dynamic(0xE5E5E5, 0x3A3A3D)
    static let hover = dynamic(0xDCDCDF, 0x3A3A3D)
    static let separator = dynamic(0xC4C4C8, 0x4A4A4E)
    static let text = dynamic(0x1F1F1F, 0xF2F2F2)
    static let muted = dynamic(0x6B6B6B, 0xA0A0A5)
    static let closeHover = dynamic(0xDEDEDE, 0x4A4A4E)

    private static func dynamic(_ light: Int, _ dark: Int) -> NSColor {
        NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
    }
}

/// macOS başlık çubuğundan sürüklemeyi uygulamaya sormadan başlatır; sekme yerine pencere kayar.
/// Fare sekme alanındayken bu kapatılır, boş yerden sürüklemeyi `TabBarView` kendisi başlatır.
private final class BarScrollView: NSScrollView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    override func mouseEntered(with event: NSEvent) {
        window?.isMovable = false
    }

    /// Sürükleme sürerken açılırsa pencere yarı yolda bırakılır.
    override func mouseExited(with event: NSEvent) {
        if NSEvent.pressedMouseButtons == 0 { window?.isMovable = true }
    }
}

/// Sekmelerin arasındaki ince çizgiler; aktif ya da üstüne gelinen sekmenin iki yanında çizilmez.
private final class BarContentView: NSView {
    var tabs: () -> [TabItemView] = { [] }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let tabs = tabs()
        TabColors.separator.setFill()
        for (i, tab) in tabs.enumerated() {
            let next = i + 1 < tabs.count ? tabs[i + 1] : nil
            if tab.isHighlighted || next?.isHighlighted == true { continue }
            let frame = convert(tab.bounds, from: tab)
            NSRect(x: frame.maxX + 2, y: frame.minY + 9, width: 1, height: TabBarView.tabHeight - 18).fill()
        }
    }
}

/// Fare üstüne gelince `isHovered` olur ve yeniden çizilir.
private class HoverView: NSView {
    private(set) var isHovered = false {
        didSet {
            needsDisplay = true
            hoverChanged()
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    func hoverChanged() {}

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
    }
}

/// Üstü yuvarlak sekme; aktif olan editörle aynı renkte ve gölgeli, diğerleri zeminle bir.
private final class TabItemView: HoverView {
    var onMouseDown: ((NSEvent) -> Void)?
    var onClose: (() -> Void)?
    var onHover: (() -> Void)?
    let id: UUID
    let isActive: Bool
    var isHighlighted: Bool { isActive || isHovered }
    private let label: NSTextField
    private let close = CloseButton()

    init(item: TabBarView.Item, isActive: Bool) {
        id = item.id
        self.isActive = isActive
        label = NSTextField(labelWithString: (item.isDirty ? "• " : "") + item.title)
        super.init(frame: .zero)
        wantsLayer = true
        toolTip = item.title
        if isActive {
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.22)
            shadow.shadowBlurRadius = 6
            shadow.shadowOffset = NSSize(width: 0, height: 2)
            self.shadow = shadow
        }

        label.font = .systemFont(ofSize: 13, weight: isActive ? .semibold : .medium)
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        close.target = self
        close.action = #selector(closeTapped)

        for view in [label, close] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        translatesAutoresizingMaskIntoConstraints = false
        // Aktif sekme alttaki çizgiyi örtmek için bir nokta aşağıda durur; görünüm ikisini de kapsar.
        let center = centerYAnchor.anchorWithOffset(to: label.centerYAnchor)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: TabBarView.tabWidth),
            heightAnchor.constraint(equalToConstant: TabBarView.tabHeight + 1),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            center.constraint(equalToConstant: isActive ? 0.5 : -0.5),
            close.leadingAnchor.constraint(greaterThanOrEqualTo: label.trailingAnchor, constant: 8),
            close.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            close.centerYAnchor.constraint(equalTo: label.centerYAnchor),
            close.widthAnchor.constraint(equalToConstant: 18),
            close.heightAnchor.constraint(equalToConstant: 18),
        ])
        hoverChanged()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hoverChanged() {
        label.textColor = isHighlighted ? TabColors.text : TabColors.muted
        close.isShown = isHighlighted
        onHover?()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard isHighlighted else { return }
        let rect = NSRect(x: 0, y: isActive ? 0 : 1, width: bounds.width, height: TabBarView.tabHeight)
        (isActive ? NSColor.textBackgroundColor : TabColors.hover).setFill()
        outline(rect).fill()
        if isActive {
            TabColors.border.setStroke()
            outline(rect.insetBy(dx: 0.5, dy: 0).offsetBy(dx: 0, dy: -0.5)).stroke()
        }
    }

    /// Altı açık, üst köşeleri yuvarlak.
    private func outline(_ rect: NSRect) -> NSBezierPath {
        let radius: CGFloat = 9
        let path = NSBezierPath()
        path.move(to: NSPoint(x: rect.minX, y: rect.minY))
        path.appendArc(from: NSPoint(x: rect.minX, y: rect.maxY), to: NSPoint(x: rect.midX, y: rect.maxY), radius: radius)
        path.appendArc(from: NSPoint(x: rect.maxX, y: rect.maxY), to: NSPoint(x: rect.maxX, y: rect.minY), radius: radius)
        path.line(to: NSPoint(x: rect.maxX, y: rect.minY))
        return path
    }

    override func mouseDown(with event: NSEvent) {
        onMouseDown?(event)
    }

    func snapshot() -> NSImage? {
        guard let rep = bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
        cacheDisplay(in: bounds, to: rep)
        let image = NSImage(size: bounds.size)
        image.addRepresentation(rep)
        return image
    }

    @objc private func closeTapped() {
        onClose?()
    }
}

/// Zemini yalnız üstüne gelince görünen düz düğme.
private class FlatButton: NSButton {
    private(set) var isHovered = false {
        didSet { needsDisplay = true }
    }

    init(label: String) {
        super.init(frame: .zero)
        isBordered = false
        title = ""
        setAccessibilityLabel(label)
        toolTip = label
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
    }

    /// Ortaya, kol uzunluğu `arm` olan artı; `diagonal` ise çarpı.
    func drawCross(arm: CGFloat, width: CGFloat, diagonal: Bool, color: NSColor, offset: CGFloat = 0) {
        let c = NSPoint(x: bounds.midX, y: bounds.midY + offset), path = NSBezierPath()
        let ends = diagonal ? [(-arm, -arm, arm, arm), (-arm, arm, arm, -arm)] : [(-arm, 0, arm, 0), (0, -arm, 0, arm)]
        for (x1, y1, x2, y2) in ends {
            path.move(to: NSPoint(x: c.x + x1, y: c.y + y1))
            path.line(to: NSPoint(x: c.x + x2, y: c.y + y2))
        }
        path.lineWidth = width
        path.lineCapStyle = .round
        color.setStroke()
        path.stroke()
    }
}

/// Sekmenin çarpısı; aktif olmayan sekmede yalnız fare üstündeyken görünür.
private final class CloseButton: FlatButton {
    var isShown = false {
        didSet { needsDisplay = true }
    }

    init() {
        super.init(label: "Close Tab")
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        guard isShown || isHovered else { return }
        if isHovered {
            TabColors.closeHover.setFill()
            NSBezierPath(ovalIn: bounds).fill()
        }
        drawCross(arm: 3, width: 1.4, diagonal: true, color: TabColors.text.withAlphaComponent(isHovered ? 1 : 0.6))
    }
}

/// En sondaki "+".
private final class NewTabButton: FlatButton {
    var onClick: (() -> Void)?

    init() {
        super.init(label: "New Tab")
        target = self
        action = #selector(clicked)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 28),
            heightAnchor.constraint(equalToConstant: 28),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        if isHovered {
            TabColors.hover.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
        }
        drawCross(arm: 5.5, width: 1.5, diagonal: false, color: isHovered ? TabColors.text : TabColors.muted, offset: 1.5)
    }

    @objc private func clicked() {
        onClick?()
    }
}
