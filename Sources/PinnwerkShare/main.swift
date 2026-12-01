import AppKit
import Synchronization
import UniformTypeIdentifiers

// „An Pinnwerk senden“ (S-072): Teilen-Erweiterung für Safari, Fotos, Finder und andere Apps.
// Sie legt Links, Texte und Bilder in eine eigene Zwischenablage und öffnet pinnwerk://share.
// Pinnwerk holt sie dort ab und legt sie in „Unsortiert“. Kein Netzwerk, keine eigene Ablage.

@_silgen_name("NSExtensionMain")
func NSExtensionMain(_ argc: Int32, _ argv: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> Int32

/// Ein geteilter Inhalt, so wie er in die Zwischenablage kommt.
enum SharedEntry: Sendable {
    case link(String, title: String)
    case text(String)
    case image(Data)
}

@objc(ShareViewController)
final class ShareViewController: NSViewController {
    static let pasteboardName = NSPasteboard.Name("com.danielhengst.pinnwerk.share")

    override func loadView() {
        let label = NSTextField(labelWithString: "An Pinnwerk senden …")
        label.font = .systemFont(ofSize: 13)
        label.textColor = .secondaryLabelColor
        let box = NSView(frame: CGRect(x: 0, y: 0, width: 260, height: 64))
        label.frame = CGRect(x: 20, y: 22, width: 220, height: 20)
        box.addSubview(label)
        view = box
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        let title = items.first?.attributedContentText?.string ?? items.first?.attributedTitle?.string ?? ""
        let providers = items.flatMap { $0.attachments ?? [] }
        let collected = Mutex<[(Int, SharedEntry)]>([])
        let group = DispatchGroup()
        for (index, provider) in providers.enumerated() {
            group.enter()
            Self.load(provider, title: title) { entry in
                if let entry { collected.withLock { $0.append((index, entry)) } }
                group.leave()
            }
        }
        group.notify(queue: .main) { [weak self] in
            let entries = collected.withLock { $0 }.sorted { $0.0 < $1.0 }.map(\.1)
            MainActor.assumeIsolated { self?.finish(entries) }
        }
    }

    private func finish(_ entries: [SharedEntry]) {
        if !entries.isEmpty {
            let pasteboard = NSPasteboard(name: Self.pasteboardName)
            pasteboard.clearContents()
            let items = entries.map { entry -> NSPasteboardItem in
                let item = NSPasteboardItem()
                switch entry {
                case .link(let url, let title):
                    item.setString(url, forType: .URL)
                    if !title.isEmpty { item.setString(title, forType: NSPasteboard.PasteboardType("public.url-name")) }
                case .text(let text):
                    item.setString(text, forType: .string)
                case .image(let data):
                    item.setData(data, forType: .tiff)
                }
                return item
            }
            pasteboard.writeObjects(items)
            if let url = URL(string: "pinnwerk://share") { NSWorkspace.shared.open(url) }
        }
        extensionContext?.completeRequest(returningItems: nil)
    }

    /// Bild vor Link vor Text: Ein Foto aus „Fotos“ kommt als Bild, eine Seite aus Safari als Link.
    nonisolated static func load(_ provider: NSItemProvider, title: String, done: @escaping @Sendable (SharedEntry?) -> Void) {
        if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                // Als TIFF weiterreichen, damit HEIC und andere Formate sicher ankommen.
                guard let data, let tiff = NSImage(data: data)?.tiffRepresentation else { return done(nil) }
                done(.image(tiff))
            }
        } else if provider.canLoadObject(ofClass: URL.self) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return done(nil) }
                done(.link(url.absoluteString, title: url.isFileURL ? "" : title))
            }
        } else if provider.canLoadObject(ofClass: String.self) {
            _ = provider.loadObject(ofClass: String.self) { text, _ in
                guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return done(nil) }
                done(.text(text))
            }
        } else {
            done(nil)
        }
    }
}

exit(NSExtensionMain(CommandLine.argc, CommandLine.unsafeArgv))
