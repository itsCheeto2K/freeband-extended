import Foundation

/// Atomic pending-import queue shared between the app and future Share Extension target.
/// Uses the App Group container (`group.dev.cobanov.freeband`) when available, and safely
/// falls back to the app's Application Support directory for unsigned sideloaded builds.
final class ExternalImportQueue {
    static let appGroupID = "group.dev.cobanov.freeband"
    private static let fileName = "pending_external_imports.json"

    static let shared = ExternalImportQueue()

    private var fileURL: URL {
        let fm = FileManager.default
        let base: URL
        if let groupURL = fm.containerURL(forSecurityApplicationGroupIdentifier: Self.appGroupID) {
            base = groupURL
        } else {
            base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? fm.temporaryDirectory
        }
        try? fm.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent(Self.fileName)
    }

    func enqueue(_ item: ExternalLocationImport) {
        var current = loadAll()
        // Prevent duplicate imports with the same stable ID
        current.removeAll { $0.id == item.id }
        current.append(item)
        saveAtomically(current)
    }

    func dequeueAll() -> [ExternalLocationImport] {
        let items = loadAll()
        guard !items.isEmpty else { return [] }
        saveAtomically([])
        return items
    }

    private func loadAll() -> [ExternalLocationImport] {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([ExternalLocationImport].self, from: data) else {
            return []
        }
        return decoded
    }

    private func saveAtomically(_ items: [ExternalLocationImport]) {
        guard let data = try? JSONEncoder().encode(items) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
