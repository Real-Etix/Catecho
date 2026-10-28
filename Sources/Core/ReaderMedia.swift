import Foundation
import Darwin

struct ReaderMediaRequest: Codable, Sendable {
    static let maximumRequestBytes = 16 * 1024
    static let maximumFileBytes = 512 * 1024 * 1024
    let schemaVersion: Int
    let kind: String
    let value: String

    func validated() throws -> Self {
        guard schemaVersion == 1, (try JSONEncoder().encode(self)).count <= Self.maximumRequestBytes else {
            throw ReaderError("Unsupported or oversized media request.")
        }
        if kind == "url" { return Self(schemaVersion: 1, kind: kind, value: try Self.canonicalURL(value)) }
        guard kind == "file", value.hasPrefix("/"), !value.contains("\0") else { throw ReaderError("Choose a local audio or video file.") }
        var info = stat()
        guard lstat(value, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
              info.st_size > 0, info.st_size <= Self.maximumFileBytes else {
            throw ReaderError("Choose a regular audio or video file between 1 byte and 512 MiB. Symbolic links are not supported.")
        }
        return self
    }

    static func canonicalURL(_ value: String) throws -> String {
        let invalid = ReaderError("Paste a full HTTPS YouTube video or Bilibili BV video link. Playlists and short Bilibili links are not supported.")
        guard !value.contains(where: \.isWhitespace), var url = URLComponents(string: value), url.scheme?.lowercased() == "https",
              url.user == nil, url.password == nil, url.port == nil || url.port == 443, let host = url.host?.lowercased(), url.url != nil else { throw invalid }
        let query = url.queryItems ?? []
        guard !query.contains(where: { $0.name == "list" }) else { throw invalid }
        let parts = url.path.split(separator: "/").map(String.init)
        func matches(_ string: String, _ pattern: String) -> Bool { string.range(of: pattern, options: .regularExpression) != nil }
        var canonical: String
        if ["youtube.com", "www.youtube.com", "m.youtube.com", "youtu.be", "www.youtu.be"].contains(host) {
            let video: String?
            if ["youtu.be", "www.youtu.be"].contains(host), parts.count == 1 { video = parts[0] }
            else if parts.count == 2, parts[0] == "shorts" { video = parts[1] }
            else if parts == ["watch"], query.filter({ $0.name == "v" }).count == 1 { video = query.first(where: { $0.name == "v" })?.value }
            else { video = nil }
            guard let video, matches(video, "^[A-Za-z0-9_-]{11}$") else { throw invalid }
            canonical = "https://www.youtube.com/watch?v=" + video
        } else if ["bilibili.com", "www.bilibili.com", "m.bilibili.com"].contains(host) {
            let localized = parts.count == 3 && ["zh-Hant", "en"].contains(parts[0])
            let videoParts = localized ? Array(parts.dropFirst()) : parts
            guard videoParts.count == 2, videoParts[0] == "video", matches(videoParts[1], "^BV[A-Za-z0-9]{10}$") else { throw invalid }
            canonical = "https://www.bilibili.com/" + (localized ? parts[0] + "/" : "") + "video/" + videoParts[1]
            let page = query.filter { $0.name == "p" }
            if !page.isEmpty {
                guard page.count == 1, let raw = page[0].value, let part = Int(raw), part > 0, part <= 10_000 else { throw invalid }
                if part != 1 { canonical += "?p=\(part)" }
            }
        } else { throw invalid }
        url = URLComponents(string: canonical)!
        return url.string!
    }
}

protocol ReaderMediaReading: Sendable {
    func read(_ request: ReaderMediaRequest) async throws -> ReaderCapture
}

struct ReaderTranscript: Codable, Sendable {
    static let maximumTransportBytes = 1024 * 1024
    struct Segment: Codable, Sendable { let start: Double; let end: Double; let text: String }
    let schemaVersion: Int
    let title: String
    let sourceURL: String?
    let language: String?
    let method: String
    let segments: [Segment]

    func capture(for request: ReaderMediaRequest) throws -> ReaderCapture {
        let request = try request.validated()
        guard schemaVersion == 1, ["captions", "whisper"].contains(method), title.utf8.count <= 4096,
              (language?.utf8.count ?? 0) <= 64, !segments.isEmpty, segments.count <= 20_000,
              sourceURL == (request.kind == "url" ? request.value : nil) else {
            throw ReaderError("The media worker returned an invalid transcript or source.")
        }
        var normalizedSegments: [Segment] = []
        var previous = -1.0, bytes = 0
        for segment in segments {
            guard segment.start.isFinite, segment.end.isFinite, segment.start >= 0,
                  segment.end > segment.start, segment.end <= 7200, segment.start >= previous else {
                throw ReaderError("Transcript timestamps are invalid or exceed the two-hour limit.")
            }
            bytes += segment.text.utf8.count
            let normalized = segment.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !normalized.isEmpty, bytes <= ReaderCapture.maximumTextBytes else {
                throw ReaderError("The transcript is empty or exceeds 80,000 UTF-8 bytes. Choose shorter media.")
            }
            normalizedSegments.append(Segment(start: segment.start, end: segment.end, text: normalized))
            previous = segment.start
        }
        var renderedText: String?
        // Retry formatting only after every raw cue has passed the original limits.
        for (maximumGroupBytes, maximumGroupDuration) in [(600, 30.0), (1_200, 60.0), (2_400, 120.0)] {
            var paragraphs: [String] = []
            var start = 0.0, end = 0.0, text = ""
            func flush() {
                if !text.isEmpty { paragraphs.append("[\(Self.timestamp(start.rounded(.down)))–\(Self.timestamp(end.rounded(.up)))] \(text)") }
            }
            for segment in normalizedSegments {
                if !text.isEmpty && (text.utf8.count + segment.text.utf8.count + 1 > maximumGroupBytes || segment.end - start > maximumGroupDuration || segment.start - end > 5) {
                    flush(); text = ""
                }
                if text.isEmpty { start = segment.start; end = segment.end; text = segment.text }
                else { end = max(end, segment.end); text += " " + segment.text }
            }
            flush()
            let candidate = paragraphs.joined(separator: "\n\n")
            if candidate.utf8.count <= ReaderCapture.maximumTextBytes {
                renderedText = candidate
                break
            }
        }
        guard let renderedText else {
            throw ReaderError("The formatted transcript exceeds 80,000 UTF-8 bytes. Choose shorter media.")
        }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return try ReaderCapture(schemaVersion: 1, kind: .transcript,
            title: (name.isEmpty ? "Media" : name) + (method == "captions" ? " · captions" : " · local transcription"),
            text: renderedText, sourceURL: sourceURL).validated()
    }

    private static func timestamp(_ seconds: Double) -> String {
        let seconds = Int(seconds)
        return String(format: "%02d:%02d:%02d", seconds / 3600, (seconds / 60) % 60, seconds % 60)
    }
}

enum ReaderMediaTimestamp {
    static func link(for passage: ReaderPassage, in document: ReaderDocument) -> URL? {
        guard document.capture.kind == .transcript, let raw = document.capture.sourceURL,
              let canonical = try? ReaderMediaRequest.canonicalURL(raw), canonical == raw,
              passage.text.range(of: #"^\[\d{2}:\d{2}:\d{2}–\d{2}:\d{2}:\d{2}\] "#, options: .regularExpression) != nil,
              var url = URLComponents(string: canonical) else { return nil }
        let start = passage.text.dropFirst().prefix(8).split(separator: ":").compactMap { Int($0) }
        guard start.count == 3, start[1] < 60, start[2] < 60 else { return nil }
        let seconds = start[0] * 3600 + start[1] * 60 + start[2]
        guard seconds <= 7200 else { return nil }
        url.queryItems = (url.queryItems ?? []) + [URLQueryItem(name: "t", value: String(seconds))]
        return url.url
    }
}
