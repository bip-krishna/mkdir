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
        case .saving: return link.drive == nil ? "Saving to linked PDF…" : "Uploading to Google Drive…"
        case .conflict: return "PDF changed elsewhere"
        case .needsAccess: return "Check file access"
        case .waiting where link.automatic: return "Waiting to retry"
        default:
            if !link.automatic { return link.hasChanges ? "Paused · unsaved PDF changes" : "Auto-save paused" }
            if link.hasChanges { return "Changes queued" }
            if link.lastSave != nil { return link.drive == nil ? "Saved to linked PDF" : "Saved to Google Drive" }
            return "Auto-save is on"
        }
    }

    private var indicator: (symbol: String, tint: Color) {
        switch state {
        case .conflict, .needsAccess: ("exclamationmark.triangle", FolioStyle.butter)
        case .waiting: ("clock", FolioStyle.butter)
        case .saving: ("arrow.triangle.2.circlepath", FolioStyle.sky)
        default:
            if !link.automatic { ("pause", FolioStyle.lavender) }
            else if link.hasChanges { ("clock", FolioStyle.sky) }
            else { ("link", FolioStyle.mint) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Image(systemName: indicator.symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 29, height: 29)
                    .background(indicator.tint, in: RoundedRectangle(cornerRadius: 8))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(link.filename).font(.system(.caption, design: .rounded).weight(.semibold))
                        .lineLimit(1).truncationMode(.middle)
                    Text(status).font(.system(.caption, design: .rounded))
                        .foregroundStyle(FolioStyle.muted).accessibilityIdentifier("linkedSaveStatus")
                }
                Spacer(minLength: 2)
                Menu {
                    Toggle("Auto-save", isOn: Binding(get: { link.automatic }, set: { library.setAutomatic($0, for: id) }))
                    Button("Sync now") { Task { await library.syncNow(id) } }.disabled(!link.hasChanges || state == .saving)
                    if link.drive == nil {
                        Button("Reconnect to PDF…") { reconnecting = true }.disabled(state == .saving)
                    }
                    Divider()
                    Button("Unlink PDF…") { removing = true }.disabled(state == .saving)
                } label: {
                    HStack(spacing: 5) {
                        Text("Sync")
                        Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                    }
                    .font(.system(.caption, design: .rounded).weight(.semibold))
                    .padding(.horizontal, 10).frame(minHeight: 31)
                    .background(FolioStyle.sheet, in: Capsule())
                    .overlay { Capsule().strokeBorder(FolioStyle.line) }
                }
                .menuStyle(.button).buttonStyle(.plain)
                .accessibilityLabel("PDF sync options")
            }
            switch state {
            case .conflict:
                Text("Your edits are saved in Folio. Export a copy, or unlink this notebook and reopen the changed PDF.")
                    .font(.caption).foregroundStyle(FolioStyle.muted)
            case .needsAccess(let message), .waiting(let message):
                Text(message).font(.caption).foregroundStyle(FolioStyle.muted)
            default: EmptyView()
            }
        }
        .foregroundStyle(FolioStyle.ink)
        .padding(.horizontal, 14).padding(.vertical, 6)
        .background(FolioStyle.sheet)
        .overlay(alignment: .bottom) { Rectangle().fill(FolioStyle.line).frame(height: 1) }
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
