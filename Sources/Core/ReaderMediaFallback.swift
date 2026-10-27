import Foundation

struct ReaderMediaFallback: ReaderMediaReading {
    let publicReader: any ReaderMediaReading
    let chromeReader: any ReaderMediaReading

    func read(_ request: ReaderMediaRequest) async throws -> ReaderCapture {
        let request = try request.validated()
        do { return try await publicReader.read(request) }
        catch let error as ReaderError where request.kind == "url" && error.code == "access_unavailable" {
            try Task.checkCancellation()
            return try await chromeReader.read(request)
        }
    }
}
