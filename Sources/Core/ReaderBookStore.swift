import Foundation

actor ReaderBookStore: ReaderBookStoring {
    private let root: URL
    private let maximumItems: Int
    private let maximumBytes: Int
    private let maximumRecordBytes: Int

    init(root: URL, maximumItems: Int = 20, maximumBytes: Int = 256 * 1024 * 1024,
         maximumRecordBytes: Int = ReaderBookLibraryItem.maximumRecordBytes) {
        self.root = root
        self.maximumItems = maximumItems
        self.maximumBytes = maximumBytes
        self.maximumRecordBytes = min(maximumRecordBytes, ReaderBookLibraryItem.maximumRecordBytes)
    }

    private var policy: ReaderPrivateRecordFiles.Policy {
        .init(maximumRecordBytes: maximumRecordBytes, lockName: ".books.lock",
              unavailable: ReaderError("The local book library is unavailable. Check its private storage permissions and try again.", code: "book_library_storage"),
              invalid: ReaderBookLibraryItem.invalidRecord,
              busy: ReaderError("The local book library is busy. Try again shortly.", code: "book_library_busy"))
    }
    private var capacity: ReaderError {
        ReaderError("The local book library exceeds its storage limits. Remove saved books and try again.", code: "book_library_full")
    }

    func save(document: ReaderBookDocument, result: ReaderBookResult) async throws -> ReaderBookLibraryItem {
        try Task.checkCancellation()
        let item = try ReaderBookLibraryItem(document: document, result: result)
        let data = try JSONEncoder().encode(item)
        guard data.count <= maximumRecordBytes else { throw policy.invalid }
        guard maximumItems > 0, maximumBytes > 0 else { throw capacity }
        guard let directory = try ReaderPrivateRecordFiles.openRoot(root, create: true, policy: policy) else { throw policy.unavailable }
        let lock = try await directory.lock()
        defer { lock.release() }
        try Task.checkCancellation()
        let entries = try directory.entries()
        let name = item.id + ".json"
        if try directory.exists(name) { return try readItem(directory, name) }
        var bytes: Int64 = 0
        var count = 0
        for entry in entries where ReaderPrivateRecordFiles.recordID(entry) != nil {
            let size = try directory.size(entry)
            count += 1
            bytes = bytes > Int64.max - size ? Int64.max : bytes + size
        }
        guard count < maximumItems, bytes <= Int64(maximumBytes),
              Int64(data.count) <= Int64(maximumBytes) - bytes else { throw capacity }
        try directory.publish(data, name: name)
        return item
    }

    func list(query: String) async throws -> ReaderBookLibraryListing {
        try Task.checkCancellation()
        guard let directory = try ReaderPrivateRecordFiles.openRoot(root, create: false, policy: policy) else {
            return ReaderBookLibraryListing(items: [], unreadableCount: 0)
        }
        let names = try directory.entries().filter { ReaderPrivateRecordFiles.recordID($0) != nil }
        guard maximumItems >= 0, maximumBytes >= 0, names.count <= maximumItems else { throw capacity }
        var remainingBytes = Int64(maximumBytes)
        var records: [(name: String, size: Int)] = []
        for name in names {
            try Task.checkCancellation()
            let size = try directory.size(name)
            guard size <= remainingBytes else { throw capacity }
            remainingBytes -= size
            records.append((name, Int(size)))
        }
        var items: [ReaderBookLibraryItem] = []
        var unreadable = 0
        for record in records {
            try Task.checkCancellation()
            do {
                let item = try readItem(directory, record.name, maximumBytes: record.size)
                let summaries = item.result.chunks.map(\.summary) + (item.result.overview.map { [$0] } ?? [])
                let searchable = [item.document.title] + item.document.sections.map(\.title) +
                    item.document.sources.map(\.text) + summaries.flatMap { [$0.tldr] + $0.points.map(\.text) }
                if query.isEmpty || searchable.contains(where: {
                    $0.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                }) { items.append(item) }
            } catch { unreadable += 1 }
        }
        items.sort { $0.savedAt == $1.savedAt ? $0.id < $1.id : $0.savedAt > $1.savedAt }
        return ReaderBookLibraryListing(items: items, unreadableCount: unreadable)
    }

    func remove(id: String) async throws {
        guard ReaderBookLibraryItem.validID(id) else { throw policy.invalid }
        try Task.checkCancellation()
        guard let directory = try ReaderPrivateRecordFiles.openRoot(root, create: false, policy: policy) else { return }
        let lock = try await directory.lock()
        defer { lock.release() }
        try Task.checkCancellation()
        _ = try directory.entries()
        let name = id + ".json"
        guard try directory.exists(name) else { return }
        try directory.remove(name)
    }

    private func readItem(_ directory: ReaderPrivateRecordFiles, _ name: String, maximumBytes: Int? = nil) throws -> ReaderBookLibraryItem {
        do {
            let data = try directory.read(name, maximumBytes: maximumBytes)
            let item = try JSONDecoder().decode(ReaderBookLibraryItem.self, from: data).validated()
            guard item.id == ReaderPrivateRecordFiles.recordID(name) else { throw policy.invalid }
            return item
        } catch { throw policy.invalid }
    }
}
