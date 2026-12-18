import Foundation

/// Açık sekmelerin dosyalarını izler; biri yazılınca, üstüne başka dosya taşınınca ya da silinince `onChange` çağrılır.
/// Neyin değiştiğine Workspace karar verir; izleyici yalnız "bak" der.
public final class FileWatcher {
    private var wanted: Set<URL> = []
    private var sources: [URL: DispatchSourceFileSystemObject] = [:]
    private let queue: DispatchQueue
    private let delay: TimeInterval
    private let onChange: () -> Void
    private var scheduled = false

    public init(queue: DispatchQueue = .main, delay: TimeInterval = 0.1, onChange: @escaping () -> Void) {
        self.queue = queue
        self.delay = delay
        self.onChange = onChange
    }

    deinit {
        sources.values.forEach { $0.cancel() }
    }

    /// İzlenecek dosyalar: listeden çıkanlar bırakılır, yeniler ve henüz açılamamış olanlar açılır.
    public func watch(_ urls: Set<URL>) {
        for (url, source) in sources where !urls.contains(url) {
            source.cancel()
            sources[url] = nil
        }
        wanted = urls
        for url in urls where sources[url] == nil { start(url) }
    }

    private func start(_ url: URL) {
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .extend, .attrib, .delete, .rename, .revoke], queue: queue
        )
        source.setEventHandler { [weak self, weak source] in
            guard let self, let source else { return }
            if !source.data.isDisjoint(with: [.delete, .rename, .revoke]) {
                // Çoğu editör yeni dosyayı yazıp eskisinin üstüne taşır: izlenen eski dosya gider, yol yeniden açılmalı.
                source.cancel()
                sources[url] = nil
            }
            schedule()
        }
        source.setCancelHandler { close(fd) }
        sources[url] = source
        source.resume()
    }

    /// Bir kayıt birkaç olay üretir; hepsi tek bildirime iner. Bu arada üstüne taşınan dosyaların yolu yeniden açılır.
    private func schedule() {
        guard !scheduled else { return }
        scheduled = true
        queue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            scheduled = false
            for url in wanted where sources[url] == nil { start(url) }
            onChange()
        }
    }
}
