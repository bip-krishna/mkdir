import SwiftUI

struct LinkedPDFBar: View {
    @Environment(Library.self) private var library
    let id: UUID
    let link: PDFLink
    @State private var reconnecting = false
    @State private var removing = false

    private var state: PDFSyncState? { library.syncState[id] }

    private var status: String {
        switch state {
        case .saving: return "Saving to linked PDF…"
        case .conflict: return "PDF changed elsewhere"
        case .needsAccess: return "Check file access"
        case .waiting where link.automatic: return "Waiting to retry"
        default:
            if !link.automatic { return link.hasChanges ? "Paused · unsaved PDF changes" : "Auto-save paused" }
            if link.hasChanges { return "Changes queued" }
            if link.lastSave != nil { return "Saved to linked PDF" }
            return "Auto-save is on"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(systemName: "link")
                VStack(alignment: .leading, spacing: 2) {
                    Text(link.filename).font(.caption.bold()).lineLimit(1).truncationMode(.middle)
                    Text(status).font(.caption).accessibilityIdentifier("linkedSaveStatus")
                }
                Spacer()
                Menu {
                    Toggle("Auto-save", isOn: Binding(get: { link.automatic }, set: { library.setAutomatic($0, for: id) }))
                    Button("Sync now") { Task { await library.syncNow(id) } }.disabled(!link.hasChanges || state == .saving)
                    Button("Reconnect to PDF…") { reconnecting = true }.disabled(state == .saving)
                    Divider()
                    Button("Unlink PDF…") { removing = true }.disabled(state == .saving)
                } label: { Label("Sync", systemImage: "arrow.triangle.2.circlepath") }
                .accessibilityLabel("PDF sync options")
            }
            switch state {
            case .conflict:
                Text("Your edits are saved in Folio. Export a copy, or unlink this notebook and reopen the changed PDF.")
                    .font(.caption).foregroundStyle(.secondary)
            case .needsAccess(let message), .waiting(let message):
                Text(message).font(.caption).foregroundStyle(.secondary)
            default: EmptyView()
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 6)
        .pickPDF(isPresented: $reconnecting) { result in
            Task {
                do { try await library.reconnect(id, to: result.get()) }
                catch where (error as NSError).code == NSUserCancelledError {}
                catch { library.problem = error.localizedDescription }
            }
        }
        .confirmationDialog("Stop saving back to this PDF?", isPresented: $removing, titleVisibility: .visible) {
            Button("Unlink and keep notebook", role: .destructive) { library.unlink(id) }
        } message: {
            Text("You can keep editing the local notebook. Pending edits will stay in Folio.")
        }
    }
}
