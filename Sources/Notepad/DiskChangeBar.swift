import AppKit

/// Açık dosya başka bir uygulamada değişince sekme çubuğunun altında çıkan şerit.
final class DiskChangeBar: NSView {
    static let height: CGFloat = 34
    var onReload: (() -> Void)?
    var onKeep: (() -> Void)?
    let label = NSTextField(labelWithString: "")
    private(set) lazy var reloadButton = NSButton(title: "Reload", target: self, action: #selector(reload))
    private(set) lazy var keepButton = NSButton(title: "Keep Mine", target: self, action: #selector(keep))

    var message: String {
        get { label.stringValue }
        set { label.stringValue = newValue }
    }

    init() {
        super.init(frame: .zero)
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        for button in [reloadButton, keepButton] {
            button.controlSize = .small
            button.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        }
        for view in [label, reloadButton, keepButton] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: reloadButton.leadingAnchor, constant: -8),
            reloadButton.trailingAnchor.constraint(equalTo: keepButton.leadingAnchor, constant: -6),
            reloadButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            keepButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            keepButton.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Renkler her çizimde okunur; açık/koyu görünüm değişince kendiliğinden uyar.
    /// Önce opak zemin: arkada ne olursa olsun sarı ton aynı görünsün.
    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()
        NSColor.systemYellow.withAlphaComponent(0.18).setFill()
        bounds.fill(using: .sourceOver)
        NSColor.separatorColor.setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
    }

    @objc private func reload() { onReload?() }
    @objc private func keep() { onKeep?() }
}
