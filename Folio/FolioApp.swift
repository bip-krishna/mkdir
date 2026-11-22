import SwiftUI

@main
struct FolioApp: App {
    @State private var library: Library
    init() {
        #if DEBUG
        if let value = ProcessInfo.processInfo.environment["FOLIO_TEST_LIBRARY"], let id = UUID(uuidString: value) {
            _library = State(initialValue: Library(directory: URL.temporaryDirectory.appending(path: id.uuidString)))
            return
        }
        #endif
        _library = State(initialValue: Library())
    }
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            Shelf().environment(library).tint(.vermilion)
                .onChange(of: phase) { _, new in
                    if new == .active { library.resumeLinkedSaves() } else { library.flushAll() }
                }
                #if os(macOS)
                .frame(minWidth: 540, minHeight: 440)
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in library.flushAll() }
                #endif
        }
    }
}
