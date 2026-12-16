import AppKit

/// Kapat, küçült ve büyüt düğmelerini sekme çubuğunun dikey ortasına indirir.
/// macOS pencere boyutu ya da odak değişince onları eski yerine koyar; her seferinde yeniden taşınır.
final class WindowButtons: NSObject {
    static let left: CGFloat = 16

    private weak var window: NSWindow?
    private let barHeight: CGFloat
    /// İki düğmenin başlangıçları arası. Açılışta bir kez ölçülür; tam ekrandan çıkarken macOS geçici olarak daraltır.
    private var step: CGFloat = 0
    private var isPlacing = false

    init(window: NSWindow, barHeight: CGFloat) {
        self.window = window
        self.barHeight = barHeight
        super.init()
        let buttons = buttons
        if buttons.count == 3 { step = buttons[1].frame.minX - buttons[0].frame.minX }
        for view in [container].compactMap({ $0 }) + (buttons as [NSView]) {
            view.postsFrameChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(place), name: NSView.frameDidChangeNotification, object: view)
        }
        place()
    }

    private var buttons: [NSButton] {
        [.closeButton, .miniaturizeButton, .zoomButton].compactMap { window?.standardWindowButton($0) }
    }

    /// Düğmeleri taşıyan başlık çubuğu; düğmeler dışına taşarsa tıklanmaz, o yüzden o da uzar.
    private var container: NSView? { window?.standardWindowButton(.closeButton)?.superview?.superview }

    @objc func place() {
        guard !isPlacing, let window, !window.styleMask.contains(.fullScreen), let container, let parent = container.superview else { return }
        isPlacing = true
        defer { isPlacing = false }
        let frame = NSRect(x: 0, y: parent.bounds.height - barHeight, width: parent.bounds.width, height: barHeight)
        if container.frame != frame { container.frame = frame }
        let buttons = buttons
        guard buttons.count == 3 else { return }
        for (i, button) in buttons.enumerated() {
            let origin = NSPoint(x: Self.left + CGFloat(i) * step, y: ((barHeight - button.frame.height) / 2).rounded())
            if button.frame.origin != origin { button.setFrameOrigin(origin) }
        }
    }
}
