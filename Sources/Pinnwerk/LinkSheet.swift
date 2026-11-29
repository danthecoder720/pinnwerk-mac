import SwiftUI
import PinnwerkKit

/// Sheet „Neuer Link“ und „Link bearbeiten“ (S-018, S-019). Eine kurze Aufgabe:
/// ↩ übernimmt, Esc bricht ab. Der Fokus startet im Feld „Adresse“, weil man hier tippt.
/// Die Adresse wird nur geprüft, nie abgerufen.
struct LinkSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let request: LinkSheetRequest
    @State private var address = ""
    @State private var title = ""
    @FocusState private var focus: Field?

    private enum Field { case address, title }

    private var parsed: URL? { LinkAddress.parse(address) }
    private var showError: Bool { !address.trimmingCharacters(in: .whitespaces).isEmpty && parsed == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            Text(request.editing == nil ? "Neuer Link" : "Link bearbeiten")
                .font(.headline)
            Form {
                TextField("Adresse", text: $address, prompt: Text("https://"))
                    .focused($focus, equals: .address)
                    .accessibilityHint("Eine Adresse mit http, https oder mailto")
                if showError {
                    Label("Gib eine Adresse mit http://, https:// oder mailto: ein.", systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.red)
                        .labelStyle(.titleAndIcon)
                        .fixedSize(horizontal: false, vertical: true)
                }
                TextField("Titel (optional)", text: $title, prompt: Text(parsed.map { LinkAddress.domain(of: $0.absoluteString) } ?? ""))
                    .focused($focus, equals: .title)
            }
            .formStyle(.columns)
            HStack {
                Spacer()
                Button("Abbrechen", role: .cancel) { close() }
                    .keyboardShortcut(.cancelAction)
                Button(request.editing == nil ? "Hinzufügen" : "Sichern") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(parsed == nil)
            }
        }
        .padding(Space.xl)
        .frame(width: 460)
        .onAppear {
            address = request.address
            title = request.title
            focus = .address
        }
    }

    private func save() {
        guard let url = parsed else { return }
        model.finishLinkSheet(request, url: url, title: title)
    }

    private func close() {
        model.linkSheet = nil
        dismiss()
    }
}

/// Kurzer Hinweis unten auf der Fläche. Verschwindet nach vier Sekunden von selbst,
/// mit Knopf „Im Finder zeigen“ nach acht. Darüber steht laufende Arbeit mit Fortschrittsanzeige.
struct NoticeView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: Space.sm) {
            if let busy = model.busy {
                HStack(spacing: Space.sm) {
                    ProgressView().controlSize(.small)
                    Text(busy)
                }
                .padding(.horizontal, Space.lg)
                .padding(.vertical, Space.sm)
                .glassEffect(.regular, in: .capsule)
                .accessibilityElement(children: .combine)
            }
            if let notice = model.notice {
                HStack(spacing: Space.md) {
                    Label(notice, systemImage: "info.circle")
                    if let url = model.noticeReveal {
                        Button("Im Finder zeigen") {
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        }
                        .buttonStyle(.link)
                    }
                }
                .padding(.horizontal, Space.lg)
                .padding(.vertical, Space.sm)
                .glassEffect(.regular, in: .capsule)
                .task(id: notice) {
                    try? await Task.sleep(for: .seconds(model.noticeReveal == nil ? 4 : 8))
                    if model.notice == notice { model.notice = nil; model.noticeReveal = nil }
                }
            }
        }
        .padding(.bottom, Space.xl)
        .transition(.opacity)
    }
}
