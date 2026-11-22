import SwiftUI

@main
struct FolioApp: App {
    @State private var library = Library()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            Shelf().environment(library).tint(.vermilion)
                .onChange(of: phase) { _, new in
                    if new != .active { library.flushAll() }
                }
                #if os(macOS)
                .frame(minWidth: 540, minHeight: 440)
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in library.flushAll() }
                #endif
        }
    }
}
