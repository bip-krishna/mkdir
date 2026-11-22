import SwiftUI

@main
struct FolioApp: App {
    @State private var library: Library
    private let preferences: UserDefaults
    init() {
        #if DEBUG
        if let value = ProcessInfo.processInfo.environment["FOLIO_TEST_LIBRARY"], let id = UUID(uuidString: value) {
            preferences = UserDefaults(suiteName: "studio.folio.tests." + id.uuidString) ?? .standard
            _library = State(initialValue: Library(directory: URL.temporaryDirectory.appending(path: id.uuidString)))
            return
        }
        #endif
        preferences = .standard
        _library = State(initialValue: Library())
    }
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            Shelf().environment(library)
                .defaultAppStorage(preferences)
                .tint(FolioStyle.accent)
                .preferredColorScheme(.light)
                .onChange(of: phase, initial: true) { _, new in
                    if new == .active {
                        library.resumeLinkedSaves()
                        Task { await library.refreshDriveNotebooks() }
                    } else {
                        library.flushAll()
                    }
                }
                #if os(macOS)
                .frame(minWidth: 540, minHeight: 440)
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in library.flushAll() }
                #endif
        }
        #if os(macOS)
        .defaultSize(width: 1024, height: 740)
        #endif
    }
}
