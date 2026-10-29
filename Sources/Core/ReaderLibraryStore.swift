import Foundation
import Darwin

actor ReaderLibraryStore: ReaderLibraryStoring {
    private let root: URL
    private let maximumItems: Int
    private let maximumBytes: Int

    init(root: URL, maximumItems: Int = 500, maximumBytes: Int = 64 * 1024 * 1024) {
        self.root = root
        self.maximumItems = maximumItems
        self.maximumBytes = maximumBytes
    }

    func save(capture: ReaderCapture, summary: ReaderSummary, language: String) async throws -> ReaderLibraryItem {
        try Task.checkCancellation()
        let item = try ReaderLibraryItem(capture: capture, summary: summary, language: language)
        guard maximumItems > 0, maximumBytes > 0 else { throw LibraryFiles.capacity }
        guard let directory = try LibraryFiles.openRoot(root, create: true) else { throw LibraryFiles.unavailable }
        let lock = try await directory.lock()
        defer { lock.release() }
        try Task.checkCancellation()
        let entries = try directory.entries()
        let name = item.id + ".json"
        if try directory.exists(name) {
            // Never replace corrupt, unsafe or newer-schema data at a content ID.
            return try readItem(directory, name)
        }
        let data = try JSONEncoder().encode(item)
        var bytes: Int64 = 0
        var count = 0
        for entry in entries where LibraryFiles.recordID(entry) != nil {
            let size = try directory.size(entry)
            count += 1
            bytes = bytes > Int64.max - size ? Int64.max : bytes + size
        }
        guard count < maximumItems, bytes <= Int64(maximumBytes),
              Int64(data.count) <= Int64(maximumBytes) - bytes else { throw LibraryFiles.capacity }
        try directory.publish(data, name: name)
        return item
    }

    func list(query: String) async throws -> ReaderLibraryListing {
        try Task.checkCancellation()
        guard let directory = try LibraryFiles.openRoot(root, create: false) else {
            return ReaderLibraryListing(items: [], unreadableCount: 0)
        }
        let names = try directory.entries().filter { LibraryFiles.recordID($0) != nil }
        guard maximumItems >= 0, maximumBytes >= 0, names.count <= maximumItems else { throw LibraryFiles.listingCapacity }
        var remainingBytes = Int64(maximumBytes)
        var records: [(name: String, size: Int)] = []
        // Account for every record-shaped entry before decoding or filtering,
        // including corrupt and unsafe files. Cooperating stores publish
        // immutable records atomically; each later read stays within this size.
        for name in names {
            try Task.checkCancellation()
            let size = try directory.size(name)
            guard size <= remainingBytes else { throw LibraryFiles.listingCapacity }
            remainingBytes -= size
            records.append((name, Int(size)))
        }
        var items: [ReaderLibraryItem] = []
        var unreadable = 0
        for record in records {
            try Task.checkCancellation()
            do {
                let item = try readItem(directory, record.name, maximumBytes: record.size)
                let searchable = [item.capture.title, item.capture.sourceURL ?? "", item.capture.text,
                                  item.summary.tldr] + item.summary.points.map(\.text)
                if query.isEmpty || searchable.contains(where: {
                    $0.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                }) { items.append(item) }
            } catch { unreadable += 1 }
        }
        items.sort { $0.savedAt == $1.savedAt ? $0.id < $1.id : $0.savedAt > $1.savedAt }
        return ReaderLibraryListing(items: items, unreadableCount: unreadable)
    }

    func remove(id: String) async throws {
        guard ReaderLibraryItem.validID(id) else { throw LibraryFiles.invalid }
        try Task.checkCancellation()
        guard let directory = try LibraryFiles.openRoot(root, create: false) else { return }
        let lock = try await directory.lock()
        defer { lock.release() }
        try Task.checkCancellation()
        // Bound mutations even if an unrelated directory entry flood occurred.
        _ = try directory.entries()
        let name = id + ".json"
        guard try directory.exists(name) else { return }
        try directory.remove(name)
    }
}

private enum LibraryFiles {
    static var unavailable: ReaderError { ReaderError("The local reading library is unavailable. Check its private storage permissions and try again.", code: "library_storage") }
    static var invalid: ReaderError { ReaderError("This saved reading cannot be safely accessed.", code: "library_invalid") }
    static var capacity: ReaderError { ReaderError("The local reading library is full. Remove saved readings before saving another.", code: "library_full") }
    static var listingCapacity: ReaderError { ReaderError("The local reading library exceeds its storage limits. Remove saved readings and try again.", code: "library_full") }
    static func recordID(_ name: String) -> String? { ReaderPrivateRecordFiles.recordID(name) }
    static func openRoot(_ root: URL, create: Bool) throws -> ReaderPrivateRecordFiles? {
        try ReaderPrivateRecordFiles.openRoot(root, create: create, policy: .init(
            maximumRecordBytes: ReaderLibraryItem.maximumRecordBytes, lockName: ".library.lock",
            unavailable: unavailable, invalid: invalid,
            busy: ReaderError("The local reading library is busy. Try again shortly.", code: "library_busy")))
    }
}

private func readItem(_ directory: ReaderPrivateRecordFiles, _ name: String, maximumBytes: Int? = nil) throws -> ReaderLibraryItem {
    do {
        let item = try JSONDecoder().decode(ReaderLibraryItem.self, from: directory.read(name, maximumBytes: maximumBytes)).validated()
        guard item.id == LibraryFiles.recordID(name) else { throw LibraryFiles.invalid }
        return item
    } catch { throw LibraryFiles.invalid }
}
