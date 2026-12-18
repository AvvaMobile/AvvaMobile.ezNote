import AppKit
import SwiftUI
import NotepadCore

/// Font ayarının tek kaynağı: Ayarlar penceresi ve ⌘+/⌘- bunu değiştirir, değişiklik kaydedilir ve editöre uygulanır.
final class FontModel: ObservableObject {
    @Published var settings: FontSettings {
        didSet { if settings != oldValue { onChange?(settings) } }
    }
    var onChange: ((FontSettings) -> Void)?

    init(settings: FontSettings) {
        self.settings = settings
    }
}

/// "Reload files changed by other apps" ayarı; değişince kaydedilir ve Workspace'e uygulanır.
final class ReloadModel: ObservableObject {
    @Published var autoReload: Bool {
        didSet { if autoReload != oldValue { onChange?(autoReload) } }
    }
    var onChange: ((Bool) -> Void)?

    init(autoReload: Bool) {
        self.autoReload = autoReload
    }
}

struct SettingsView: View {
    @ObservedObject var model: FontModel
    @ObservedObject var reload: ReloadModel
    private let families = NSFontManager.shared.availableFontFamilies

    var body: some View {
        Form {
            Picker("Font", selection: $model.settings.family) {
                Text("System (Monospaced)").tag(String?.none)
                Divider()
                ForEach(families, id: \.self) { Text($0).tag(String?.some($0)) }
            }
            Stepper(value: $model.settings.size, in: FontSettings.minSize...FontSettings.maxSize, step: 1) {
                Text("Size: \(Int(model.settings.size))")
            }
            Toggle("Reload files changed by other apps", isOn: $reload.autoReload)
        }
        .padding(20)
        .frame(width: 380)
    }
}
