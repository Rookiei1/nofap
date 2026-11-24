import SwiftUI
import UserNotifications

@main
struct NoFapApp: App {
    @StateObject private var store: TimerStore

    init() {
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: ["nofap.glance"])
        let directory = Self.storeDirectory()
        _store = StateObject(wrappedValue: TimerStore(directory: directory, now: Self.previewStart()))
    }

    private static func storeDirectory() -> URL {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-NoFapUseTemporaryStore") {
            let temp = FileManager.default.temporaryDirectory
                .appendingPathComponent("NoFapUITest-\(UUID().uuidString)", isDirectory: true)
            try? FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
            return temp
        }
        #endif
        return (try? TimerFiles.liveDirectory()) ?? FileManager.default.temporaryDirectory
    }

    /// Debug screenshots only. Release builds ignore the argument, and an existing save is never replaced.
    private static func previewStart() -> Date {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-NoFapOffsetSeconds"),
           arguments.indices.contains(index + 1),
           let seconds = TimeInterval(arguments[index + 1]),
           seconds >= 0 {
            return Date().addingTimeInterval(-seconds)
        }
        #endif
        return Date()
    }

    var body: some Scene {
        WindowGroup {
            HomeView(store: store)
                .preferredColorScheme(.dark)
        }
    }
}
