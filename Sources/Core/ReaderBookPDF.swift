import Foundation
import PDFKit

enum ReaderBookPDF {
    static func extract(data: Data, limits: ReaderBookExtraction.Limits) throws -> ReaderBookDocument {
        guard data.starts(with: Data("%PDF-".utf8)), let pdf = PDFDocument(data: data) else { throw ReaderBookError.invalidPDF }
        guard !pdf.isEncrypted, !pdf.isLocked else { throw ReaderBookError.encrypted }
        guard pdf.pageCount > 0 else { throw ReaderBookError.invalidPDF }
        guard pdf.pageCount <= limits.maximumPDFPages else { throw ReaderBookError.tooLarge }
        var builder = ReaderBookBuilder(maximumTextBytes: limits.maximumTextBytes)
        let boundaries = outlineBoundaries(pdf) ?? stride(from: 0, to: pdf.pageCount, by: 20).map {
            ($0, pdf.pageCount == 1 ? "Page 1" : "Pages \($0 + 1)–\(min($0 + 20, pdf.pageCount))")
        }
        builder.sections = boundaries.enumerated().map { ReaderBookSection(id: $0.offset + 1, title: $0.element.1) }
        var section = 0
        for pageIndex in 0..<pdf.pageCount {
            while section + 1 < boundaries.count && boundaries[section + 1].0 <= pageIndex { section += 1 }
            let page = pdf.page(at: pageIndex)
            var locator = "Page \(pageIndex + 1)"
            if let label = page?.label?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty, label != String(pageIndex + 1) {
                guard label.utf8.count <= 1024 - locator.utf8.count - " (label )".utf8.count else { throw ReaderBookError.tooLarge }
                locator += " (label \(label))"
            }
            let unit = ReaderBookUnit(id: pageIndex + 1, sectionID: section + 1, locator: locator, pageNumber: pageIndex + 1)
            builder.units.append(unit)
            try builder.append(page?.string ?? "", unitID: unit.id)
        }
        let title = (pdf.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String).flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 } ?? "PDF book"
        return ReaderBookDocument(schemaVersion: 1, format: .pdf, title: title, sections: builder.sections, units: builder.units, sources: builder.sources)
    }
    private static func outlineBoundaries(_ pdf: PDFDocument) -> [(Int, String)]? {
        guard let root = pdf.outlineRoot, root.numberOfChildren > 0, root.numberOfChildren <= pdf.pageCount else { return nil }
        var result: [(Int, String)] = []
        // Prefer one consistent level of chapters. Nested bookmarks do not duplicate pages.
        for index in 0..<root.numberOfChildren {
            guard let item = root.child(at: index), let page = item.destination?.page,
                  let label = item.label, !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, label.utf8.count <= 1024 else { return nil }
            let start = pdf.index(for: page)
            guard start >= 0, start < pdf.pageCount, (result.last.map { start > $0.0 } ?? (start == 0)) else { return nil }
            result.append((start, label))
        }
        return result.isEmpty ? nil : result
    }
}
