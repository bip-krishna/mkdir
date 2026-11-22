import AuthenticationServices
import SwiftUI

struct DriveShelf: View {
    @Environment(Library.self) private var library
    @Environment(\.webAuthenticationSession) private var browser
    let open: (UUID) -> Void
    @State private var account: DriveAccount?
    @State private var files: [DrivePDF] = []
    @State private var notebooks: [DriveNotebookFile] = []
    @State private var query = ""
    @State private var busy = false
    @State private var problem: String?

    private var results: [DrivePDF] {
        query.isEmpty ? files : files.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "externaldrive.fill.badge.icloud").font(.title2)
                    .frame(width: 46, height: 46).background(FolioStyle.mint, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Google Drive").font(FolioStyle.display(25)).accessibilityAddTraits(.isHeader)
                    if let email = account?.emailAddress {
                        Text(email).font(.caption).foregroundStyle(FolioStyle.muted)
                    }
                }
                Spacer(minLength: 0)
                if busy { ProgressView().controlSize(.small).accessibilityLabel("Working with Google Drive") }
            }
            if let configuration = DriveAuthorization.configured {
                controls(configuration)
                if account != nil {
                    notebookList
                    Text("PDFs").font(FolioStyle.display(21)).accessibilityAddTraits(.isHeader)
                    TextField("Find a PDF", text: $query)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("searchDrivePDFs")
                    if results.isEmpty && !busy && problem == nil {
                        Text(files.isEmpty ? "Choose the PDFs you want to open in Folio." : "No PDFs match your search.")
                            .font(.subheadline).foregroundStyle(FolioStyle.muted)
                    }
                    LazyVStack(spacing: 0) {
                        ForEach(results) { file in
                            Divider().overlay(FolioStyle.line)
                            row(file)
                        }
                    }
                } else if !busy {
                    Text("Sign in once to link PDFs and sync notebooks with Google Drive.")
                        .font(.subheadline).foregroundStyle(FolioStyle.muted)
                }
            } else {
                Text("Google Drive needs an OAuth client ID in this build.")
                    .font(.subheadline).foregroundStyle(FolioStyle.muted)
                    .accessibilityIdentifier("driveNeedsConfiguration")
                Link("Set up Google Drive", destination: URL(string: "https://github.com/bip-krishna/mkdir#direct-google-drive-access")!)
                    .font(.subheadline.weight(.semibold))
            }
            if let problem {
                Label(problem, systemImage: "exclamationmark.circle")
                    .font(.subheadline).foregroundStyle(FolioStyle.ink)
                    .accessibilityIdentifier("driveProblem")
            }
        }
        .padding(16)
        .background(FolioStyle.sheet, in: RoundedRectangle(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(FolioStyle.line).allowsHitTesting(false) }
        .task {
            await work { try await reload() }
        }
    }

    private func controls(_ configuration: DriveAuthorization) -> some View {
        HStack(spacing: 8) {
            Button {
                Task { await work { try await connect(configuration, purpose: account == nil ? .signIn : .choosePDFs) } }
            } label: {
                Label(account == nil ? "Sign in with Google" : "Choose PDFs…", systemImage: account == nil ? "link" : "plus")
                    .font(.subheadline.weight(.semibold)).padding(.horizontal, 10).frame(minHeight: 44)
                    .background(FolioStyle.sky, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("connectGoogleDrive")
            if account != nil {
                Button {
                    Task { await work { try await reload() } }
                } label: {
                    Image(systemName: "arrow.clockwise").frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Refresh Google Drive files")
                Menu {
                    Button("Reconnect Google Drive") {
                        Task { await work { try await connect(configuration, purpose: .signIn) } }
                    }
                    Button("Disconnect Google Drive", role: .destructive) {
                        Task {
                            await work {
                                try await library.googleDrive.disconnect()
                                account = nil
                                files = []
                                notebooks = []
                                query = ""
                            }
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle").frame(width: 44, height: 44)
                }
                .menuStyle(.button).menuIndicator(.hidden).buttonStyle(.plain)
                .accessibilityLabel("Google Drive connection")
            }
        }
        .disabled(busy)
    }

    private var notebookList: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Folio notebooks").font(FolioStyle.display(21)).accessibilityAddTraits(.isHeader)
            if notebooks.isEmpty && !busy {
                Text("To sync a notebook, open it and choose Sync with Google Drive from the cloud button.")
                    .font(.subheadline).foregroundStyle(FolioStyle.muted)
            }
            ForEach(notebooks) { file in
                Divider().overlay(FolioStyle.line)
                HStack(spacing: 8) {
                    Button {
                        Task { await activateNotebook(file, asCopy: false) }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "book.closed").frame(width: 26).foregroundStyle(FolioStyle.muted)
                            Text(file.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.forward").font(.caption)
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("driveNotebook-" + file.id)
                    Menu {
                        Button("Import Drive version as a copy") {
                            Task { await activateNotebook(file, asCopy: true) }
                        }
                    } label: {
                        Image(systemName: "ellipsis").frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain).menuStyle(.button).menuIndicator(.hidden)
                    .accessibilityLabel("Options for \(file.title)")
                }
                .disabled(busy)
            }
        }
    }

    private func activateNotebook(_ file: DriveNotebookFile, asCopy: Bool) async {
        guard let account else { return }
        await work {
            let id = try await library.openDriveNotebook(file, accountID: account.permissionId, asCopy: asCopy)
            open(id)
        }
    }

    private func row(_ file: DrivePDF) -> some View {
        HStack(spacing: 8) {
            Button {
                Task { await activate(file, asCopy: !file.canEdit) }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "doc.text")
                        .frame(width: 26).foregroundStyle(FolioStyle.muted)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(file.name).font(.subheadline.weight(.semibold)).lineLimit(2)
                        if !file.canDownload || !file.canEdit {
                            Text(file.canDownload ? "Read-only · Opens a copy" : "Download restricted")
                                .font(.caption).foregroundStyle(FolioStyle.muted)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.forward").font(.caption)
                }
                .padding(.vertical, 5)
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(busy || !file.canDownload)
            .accessibilityIdentifier("drivePDF-" + file.id)
            if file.canEdit && file.canDownload {
                Menu {
                    Button("Import a copy") { Task { await activate(file, asCopy: true) } }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44)
                }
                .menuStyle(.button).menuIndicator(.hidden).buttonStyle(.plain)
                .disabled(busy)
                .accessibilityLabel("Options for \(file.name)")
            }
        }
    }

    private func activate(_ file: DrivePDF, asCopy: Bool) async {
        guard let account else { return }
        await work {
            let source = DrivePDFSource(accountID: account.permissionId, fileID: file.id)
            let notebook = try await library.openDrivePDF(source, asCopy: asCopy)
            open(notebook)
        }
    }

    private func reload() async throws {
        account = try await library.googleDrive.account()
        guard let account else {
            files = []
            notebooks = []
            return
        }
        async let pdfs = library.googleDrive.list()
        async let notes = library.googleDrive.listNotebooks(accountID: account.permissionId)
        (files, notebooks) = try await (pdfs, notes)
        await library.refreshDriveNotebooks(notebooks, accountID: account.permissionId)
    }

    private func connect(_ configuration: DriveAuthorization, purpose: DriveAuthorization.Purpose) async throws {
        let expected = account?.permissionId
        let attempt = try configuration.begin(purpose, loginHint: account?.emailAddress)
        let callback: URL
        if #available(iOS 17.4, macOS 14.4, *) {
            callback = try await browser.authenticate(using: attempt.url, callback: .customScheme(configuration.callbackScheme), additionalHeaderFields: [:])
        } else {
            callback = try await browser.authenticate(using: attempt.url, callbackURLScheme: configuration.callbackScheme)
        }
        let connected = try await library.googleDrive.connect(attempt: attempt, callback: callback, expectedAccountID: expected)
        account = connected
        library.resumeDriveSaves(account: connected)
        try await reload()
    }

    private func work(_ operation: () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        problem = nil
        defer { busy = false }
        do { try await operation() }
        catch DriveIssue.cancelled {}
        catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {}
        catch is CancellationError {}
        catch { problem = error.localizedDescription }
    }
}
