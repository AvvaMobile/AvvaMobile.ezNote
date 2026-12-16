import AppKit
import NotepadCore

/// Her sekmeye ayrı bir NSTextView (geri al geçmişi ve imleç sekmede kalsın); yalnız seçili olan görünür.
final class EditorView: NSView {
    weak var textDelegate: NSTextViewDelegate?
    var onOpenFiles: (([URL]) -> Void)?
    private var views: [UUID: NSScrollView] = [:]
    private(set) var undoManagers: [UUID: UndoManager] = [:]
    private var settings: FontSettings

    init(font: FontSettings) {
        settings = font
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError() }

    func textView(for id: UUID) -> NSTextView? {
        views[id]?.documentView as? NSTextView
    }

    /// Sekmenin kendi geri al geçmişi; text view'lar bunu `undoManager(for:)` delegesiyle alır.
    func undoManager(for id: UUID) -> UndoManager {
        if let manager = undoManagers[id] { return manager }
        let manager = UndoManager()
        undoManagers[id] = manager
        return manager
    }

    func id(of textView: NSTextView) -> UUID? {
        views.first { $0.value.documentView === textView }?.key
    }

    /// Kapanan sekmelerin görünümlerini atar, yenilerini açar, seçiliyi gösterir; metni dışarıdan değişeni günceller.
    func sync(tabs: [TabDocument], activeID: UUID?) {
        let ids = Set(tabs.map(\.id))
        for (id, view) in views where !ids.contains(id) {
            view.removeFromSuperview()
            views[id] = nil
        }
        for id in undoManagers.keys where !ids.contains(id) {
            undoManagers[id] = nil
        }
        for doc in tabs {
            let scroll = scrollView(for: doc)
            let textView = scroll.documentView as! NSTextView
            let folder = doc.kind.url.deletingLastPathComponent()
            (textView as? MarkdownTextView)?.setBaseURL(folder)
            if textView.string != doc.text {
                if let markdown = textView as? MarkdownTextView {
                    markdown.load(doc.text, baseURL: folder)
                } else {
                    textView.string = doc.text
                }
                // Dışarıdan gelen metinde eski geri al adımları geçersiz aralıklara dokunur.
                undoManagers[doc.id]?.removeAllActions()
            }
            scroll.isHidden = doc.id != activeID
        }
    }

    func apply(_ settings: FontSettings) {
        self.settings = settings
        let font = Self.nsFont(settings)
        for view in views.values {
            if let markdown = view.documentView as? MarkdownTextView {
                markdown.apply(settings)
                continue
            }
            guard let textView = view.documentView as? NSTextView else { continue }
            textView.font = font
            textView.typingAttributes[.font] = font
        }
    }

    static func nsFont(_ settings: FontSettings) -> NSFont {
        let size = CGFloat(settings.size)
        if let family = settings.family,
           let font = NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: size) {
            return font
        }
        return .monospacedSystemFont(ofSize: size, weight: .regular)
    }

    /// Sekmenin görünümü; Farklı Kaydet ile uzantı .md olduysa ya da .md'den çıktıysa yenisi kurulur.
    private func scrollView(for doc: TabDocument) -> NSScrollView {
        let isMarkdown = Markdown.isMarkdown(doc.kind.url)
        guard let old = views[doc.id] else { return makeScrollView(for: doc.id, markdown: isMarkdown) }
        guard let oldText = old.documentView as? NSTextView, (oldText is MarkdownTextView) != isMarkdown else { return old }
        let selection = oldText.selectedRange(), hadFocus = window?.firstResponder === oldText
        // Eski adımlar eski görünümü hedefler.
        undoManagers[doc.id]?.removeAllActions()
        old.removeFromSuperview()
        let new = makeScrollView(for: doc.id, markdown: isMarkdown), newText = new.documentView as! NSTextView
        newText.string = oldText.string
        (newText as? MarkdownTextView)?.load(oldText.string, baseURL: doc.kind.url.deletingLastPathComponent())
        newText.setSelectedRange(selection)
        if hadFocus { window?.makeFirstResponder(newText) }
        return new
    }

    private func makeScrollView(for id: UUID, markdown: Bool) -> NSScrollView {
        let scroll = markdown ? MarkdownTextView(settings: settings).makeScrollView() : FileDropTextView.scrollableTextView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.borderType = .noBorder
        let textView = scroll.documentView as! FileDropTextView
        textView.onOpenFiles = { [weak self] in self?.onOpenFiles?($0) }
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.isAutomaticTextCompletionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        if !markdown {
            let font = Self.nsFont(settings)
            textView.textContainerInset = NSSize(width: 6, height: 8)
            textView.font = font
            textView.typingAttributes[.font] = font
        }
        textView.delegate = textDelegate

        addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        views[id] = scroll
        return scroll
    }
}
