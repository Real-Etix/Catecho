import Foundation
import ZIPFoundation

/// ZIPFoundation owns decompression; this layer validates ZIP names/metadata and EPUB semantics.
enum ReaderBookEPUB {
    static func extract(data: Data, limits: ReaderBookExtraction.Limits) throws -> ReaderBookDocument {
        let zip = try BookArchive(data: data, limits: limits)
        guard String(data: try zip.read("mimetype"), encoding: .utf8) == "application/epub+zip" else { throw ReaderBookError.malformedEPUB }
        let container = try BookXML.parse(zip.read("META-INF/container.xml"))
        let roots = container.descendants("rootfile").filter { $0.attributes["media-type"] == "application/oebps-package+xml" }
        guard roots.count == 1, let rootPath = roots[0].attributes["full-path"] else { throw ReaderBookError.malformedEPUB }
        let opfPath = try localPath(rootPath, relativeTo: "")
        let package = try BookXML.parse(zip.read(opfPath))
        guard package.name == "package", let version = package.attributes["version"], version.hasPrefix("2.") || version.hasPrefix("3."),
              let manifest = package.children.first(where: { $0.name == "manifest" }),
              let spine = package.children.first(where: { $0.name == "spine" }) else { throw ReaderBookError.malformedEPUB }
        struct Item { let path: String; let type: String; let properties: Set<String> }
        var items: [String: Item] = [:]
        for node in manifest.children where node.name == "item" {
            guard let id = node.attributes["id"], !id.isEmpty, items[id] == nil,
                  let href = node.attributes["href"], let type = node.attributes["media-type"] else { throw ReaderBookError.malformedEPUB }
            let path = try localPath(href, relativeTo: opfPath)
            items[id] = Item(path: path, type: type, properties: Set((node.attributes["properties"] ?? "").split(separator: " ").map(String.init)))
        }
        guard !items.isEmpty else { throw ReaderBookError.malformedEPUB }
        var reading: [Item] = [], seen = Set<String>()
        for node in spine.children {
            guard node.name == "itemref", let id = node.attributes["idref"], let item = items[id],
                  node.attributes["linear"] == nil || ["yes", "no"].contains(node.attributes["linear"]!) else { throw ReaderBookError.malformedEPUB }
            if node.attributes["linear"] == "no" || item.properties.contains("nav") { continue }
            guard item.type == "application/xhtml+xml" else { throw ReaderBookError.unsupportedMarkup }
            guard seen.insert(item.path).inserted else { throw ReaderBookError.malformedEPUB }
            reading.append(item)
        }
        guard !reading.isEmpty, reading.count <= limits.maximumEntries else { throw ReaderBookError.malformedEPUB }
        let readingPaths = Set(reading.map(\.path))
        if zip.contains("META-INF/encryption.xml") {
            let encryption = try BookXML.parse(zip.read("META-INF/encryption.xml"))
            for encrypted in encryption.descendants("encrypteddata") {
                let references = encrypted.descendants("cipherreference")
                guard !references.isEmpty else { throw ReaderBookError.encrypted }
                let algorithm = encrypted.descendants("encryptionmethod").first?.attributes["algorithm"]
                for reference in references {
                    guard let uri = reference.attributes["uri"] else { throw ReaderBookError.encrypted }
                    let path = try localPath(uri, relativeTo: "")
                    guard !readingPaths.contains(path), ["http://www.idpf.org/2008/embedding", "http://ns.adobe.com/pdf/enc#RC"].contains(algorithm ?? ""),
                          let font = items.values.first(where: { $0.path == path }),
                          font.type.hasPrefix("font/") || font.type.contains("font") || ["otf", "ttf", "woff", "woff2"].contains((path as NSString).pathExtension.lowercased()) else { throw ReaderBookError.encrypted }
                }
            }
        }
        var titles: [String: String] = [:]
        // EPUB3 navigation takes precedence over a compatibility NCX. Never let randomized
        // Dictionary iteration change titles (and therefore content identity) across helpers.
        let navigationItems = items.values.filter { $0.properties.contains("nav") || $0.type == "application/x-dtbncx+xml" }.sorted {
            if $0.properties.contains("nav") != $1.properties.contains("nav") { return $0.properties.contains("nav") }
            if $0.path != $1.path { return $0.path < $1.path }
            return $0.type < $1.type
        }
        for item in navigationItems {
            let navigation = try BookXML.parse(zip.read(item.path))
            if item.type == "application/x-dtbncx+xml" {
                for point in navigation.descendants("navpoint") {
                    if let src = point.descendants("content").first?.attributes["src"], let title = point.descendants("navlabel").first?.string {
                        if let path = try? localPath(src, relativeTo: item.path), titles[path] == nil { titles[path] = title.trimmingCharacters(in: .whitespacesAndNewlines) }
                    }
                }
            } else {
                for nav in navigation.descendants("nav") where nav.attributes["epub:type"]?.split(separator: " ").contains("toc") == true || nav.attributes["type"] == "toc" {
                    for link in nav.descendants("a") {
                        if let href = link.attributes["href"], let path = try? localPath(href, relativeTo: item.path), titles[path] == nil { titles[path] = link.string.trimmingCharacters(in: .whitespacesAndNewlines) }
                    }
                }
            }
        }
        // Styles are data only. Recognize simple hidden selectors from local stylesheets as well as inline styles.
        var stylesByPath: [String: String] = [:], styleBytes = 0
        for item in items.values where item.type == "text/css" {
            guard let css = String(data: try zip.read(item.path), encoding: .utf8), css.utf8.count <= limits.maximumEntryBytes else { throw ReaderBookError.unsupportedMarkup }
            guard css.utf8.count <= limits.maximumEntryBytes - styleBytes else { throw ReaderBookError.tooLarge }
            styleBytes += css.utf8.count; stylesByPath[item.path] = css
        }
        var builder = ReaderBookBuilder(maximumTextBytes: limits.maximumTextBytes)
        for (offset, item) in reading.enumerated() {
            let document = try BookXML.parse(zip.read(item.path))
            guard document.name == "html", document.namespace == "http://www.w3.org/1999/xhtml" || document.namespace.isEmpty,
                  let body = document.children.first(where: { $0.name == "body" }) else { throw ReaderBookError.unsupportedMarkup }
            var styles = ""
            for link in document.descendants("link") where (link.attributes["rel"] ?? "").lowercased().split(separator: " ").contains("stylesheet") {
                guard let href = link.attributes["href"] else { throw ReaderBookError.malformedEPUB }
                let path = try localPath(href, relativeTo: item.path)
                guard let css = stylesByPath[path], css.utf8.count <= limits.maximumEntryBytes - styles.utf8.count else { throw ReaderBookError.unsupportedMarkup }
                styles += css + "\n"
            }
            styles += document.descendants("style").map(\.string).joined(separator: "\n")
            guard styles.range(of: #"@import\b"#, options: [.regularExpression, .caseInsensitive]) == nil else { throw ReaderBookError.unsupportedMarkup }
            let content = try BookHTML(styles: styles)
            let blocks = try content.blocks(body)
            let heading = try document.descendants().first(where: { ["h1", "h2", "h3", "h4", "h5", "h6"].contains($0.name) && !content.hiddenInTree($0) }).map { try content.text($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            let title = [titles[item.path], heading].compactMap { $0 }.first { !$0.isEmpty } ?? "Section \(offset + 1)"
            guard title.utf8.count <= 1024 else { throw ReaderBookError.tooLarge }
            builder.sections.append(ReaderBookSection(id: offset + 1, title: title))
            builder.units.append(ReaderBookUnit(id: offset + 1, sectionID: offset + 1, locator: "Section \(offset + 1) · \(title)", pageNumber: nil))
            for block in blocks { try builder.append(block, unitID: offset + 1) }
        }
        let title = package.descendants("metadata").first?.descendants("title").first?.string.trimmingCharacters(in: .whitespacesAndNewlines)
        return ReaderBookDocument(schemaVersion: 1, format: .epub, title: title.flatMap { $0.isEmpty ? nil : $0 } ?? "EPUB book", sections: builder.sections, units: builder.units, sources: builder.sources)
    }

    /// Resolves an archive URL without ever giving it to a network or filesystem URL loader.
    static func localPath(_ href: String, relativeTo base: String) throws -> String {
        guard href.utf8.count <= 4096, !href.contains("\0"), !href.contains("\\"),
              let components = URLComponents(string: href), components.scheme == nil, components.host == nil,
              components.query == nil, let decoded = components.percentEncodedPath.removingPercentEncoding,
              !decoded.isEmpty, !decoded.hasPrefix("/"), !decoded.contains(":"), !decoded.contains("\\"), !decoded.contains("\0") else { throw ReaderBookError.unsafeArchive }
        var parts = base.isEmpty ? [] : Array(base.split(separator: "/").dropLast()).map(String.init)
        for part in decoded.split(separator: "/", omittingEmptySubsequences: false) {
            if part == ".." { guard !parts.isEmpty else { throw ReaderBookError.unsafeArchive }; parts.removeLast() }
            else if part == "." { continue }
            else { guard !part.isEmpty else { throw ReaderBookError.unsafeArchive }; parts.append(String(part)) }
        }
        guard !parts.isEmpty else { throw ReaderBookError.unsafeArchive }
        return parts.joined(separator: "/")
    }
}

private final class BookArchive {
    private let archive: Archive
    private let entries: [String: Entry]
    private let limits: ReaderBookExtraction.Limits
    init(data: Data, limits: ReaderBookExtraction.Limits) throws {
        self.limits = limits
        let names = try Self.preflight(data, limits: limits)
        do { archive = try Archive(data: data, accessMode: .read) } catch { throw ReaderBookError.malformedArchive }
        var entries: [String: Entry] = [:], count = 0, total = 0
        for entry in archive {
            count += 1
            guard count <= limits.maximumEntries, names.contains(entry.path), entry.type != .symlink, entries[entry.path] == nil else { throw ReaderBookError.unsafeArchive }
            entries[entry.path] = entry
            var actual = 0
            let crc: CRC32
            do {
                crc = try archive.extract(entry, bufferSize: 32768) { bytes in
                    guard bytes.count <= limits.maximumEntryBytes - actual, bytes.count <= limits.maximumTotalBytes - total else { throw ReaderBookError.tooLarge }
                    actual += bytes.count; total += bytes.count
                }
            } catch let error as ReaderBookError { throw error } catch { throw ReaderBookError.malformedArchive }
            guard UInt64(actual) == entry.uncompressedSize, crc == entry.checksum else { throw ReaderBookError.malformedArchive }
        }
        guard count == names.count else { throw ReaderBookError.malformedArchive }
        self.entries = entries
    }
    func contains(_ name: String) -> Bool { entries[name] != nil }
    func read(_ name: String) throws -> Data {
        guard let entry = entries[name], entry.type == .file else { throw ReaderBookError.malformedEPUB }
        var data = Data()
        do {
            let crc = try archive.extract(entry, bufferSize: 32768) { bytes in
                guard bytes.count <= limits.maximumEntryBytes - data.count else { throw ReaderBookError.tooLarge }
                data.append(bytes)
            }
            guard UInt64(data.count) == entry.uncompressedSize, crc == entry.checksum else { throw ReaderBookError.malformedArchive }
        } catch let error as ReaderBookError { throw error } catch { throw ReaderBookError.malformedArchive }
        return data
    }

    /// Validate directory/header coverage before ZIPFoundation's iterator can skip unsupported entries.
    /// ZIP64 and multipart archives are deliberately rejected; EPUB's small limits do not require them.
    private static func preflight(_ data: Data, limits: ReaderBookExtraction.Limits) throws -> Set<String> {
        func number(_ offset: Int, _ width: Int) throws -> Int {
            guard offset >= 0, offset <= data.count - width else { throw ReaderBookError.malformedArchive }
            return (0..<width).reduce(0) { $0 | (Int(data[offset + $1]) << ($1 * 8)) }
        }
        guard data.count >= 22 else { throw ReaderBookError.malformedArchive }
        var end: Int?
        for offset in stride(from: data.count - 22, through: max(0, data.count - 65557), by: -1) {
            if (try number(offset, 4)) == 0x06054b50, offset + 22 + (try number(offset + 20, 2)) == data.count { end = offset; break }
        }
        guard let end, (try number(end + 4, 2)) == 0, (try number(end + 6, 2)) == 0 else { throw ReaderBookError.malformedArchive }
        let count = (try number(end + 10, 2)), size = (try number(end + 12, 4)), start = (try number(end + 16, 4))
        guard count > 0, count < 65535, count <= limits.maximumEntries else { throw ReaderBookError.tooLarge }
        guard (try number(end + 8, 2)) == count, start + size == end else { throw ReaderBookError.malformedArchive }
        var cursor = start, names = Set<String>(), canonical = Set<String>(), advertised = 0, ranges: [Range<Int>] = []
        for _ in 0..<count {
            guard (try number(cursor, 4)) == 0x02014b50 else { throw ReaderBookError.malformedArchive }
            let flags = (try number(cursor + 8, 2)), compressed = (try number(cursor + 20, 4)), bytes = (try number(cursor + 24, 4))
            guard flags & 0x41 == 0 else { throw ReaderBookError.encrypted }
            guard bytes <= limits.maximumEntryBytes, bytes <= limits.maximumTotalBytes - advertised else { throw ReaderBookError.tooLarge }
            advertised += bytes
            let nameLength = (try number(cursor + 28, 2)), extra = (try number(cursor + 30, 2)), comment = (try number(cursor + 32, 2))
            let local = (try number(cursor + 42, 4))
            guard nameLength > 0, nameLength <= 4096, cursor + 46 + nameLength + extra + comment <= end,
                  let name = String(data: data[(cursor + 46)..<(cursor + 46 + nameLength)], encoding: .utf8),
                  !name.contains("\0"), !name.contains("\\"), !name.hasPrefix("/"), !name.contains(":"), !name.contains("%") else { throw ReaderBookError.unsafeArchive }
            let parts = name.split(separator: "/", omittingEmptySubsequences: false)
            guard !parts.dropLast(name.hasSuffix("/") ? 1 : 0).contains(where: { $0 == "." || $0 == ".." || $0.isEmpty }),
                  names.insert(name).inserted, canonical.insert(name.precomposedStringWithCanonicalMapping.lowercased()).inserted,
                  (try number(cursor + 34, 2)) == 0 else { throw ReaderBookError.unsafeArchive }
            let attributes = (try number(cursor + 38, 4))
            guard (attributes >> 16) & 0o170000 != 0o120000 else { throw ReaderBookError.unsafeArchive }
            guard (try number(local, 4)) == 0x04034b50, (try number(local + 6, 2)) == flags,
                  (try number(local + 8, 2)) == (try number(cursor + 10, 2)), (try number(local + 26, 2)) == nameLength else { throw ReaderBookError.malformedArchive }
            let localExtra = (try number(local + 28, 2)), dataStart = local + 30 + nameLength + localExtra
            guard local >= 0, dataStart + compressed <= start, local + 30 + nameLength <= data.count,
                  data[(local + 30)..<(local + 30 + nameLength)] == data[(cursor + 46)..<(cursor + 46 + nameLength)] else { throw ReaderBookError.malformedArchive }
            if flags & 8 == 0 {
                guard (try number(local + 18, 4)) == compressed, (try number(local + 22, 4)) == bytes,
                      (try number(local + 14, 4)) == (try number(cursor + 16, 4)) else { throw ReaderBookError.malformedArchive }
            }
            ranges.append(local..<(dataStart + compressed))
            cursor += 46 + nameLength + extra + comment
        }
        let sorted = ranges.sorted { $0.lowerBound < $1.lowerBound }
        guard cursor == end, zip(sorted, sorted.dropFirst()).allSatisfy({ $0.upperBound <= $1.lowerBound }) else { throw ReaderBookError.malformedArchive }
        return names
    }
}

private final class BookXML: NSObject, XMLParserDelegate {
    final class Node {
        let name: String, namespace: String, attributes: [String: String]
        weak var parent: Node?
        var children: [Node] = []
        var value = ""
        init(_ name: String, namespace: String = "", attributes: [String: String] = [:]) { self.name = name.lowercased(); self.namespace = namespace; self.attributes = Dictionary(uniqueKeysWithValues: attributes.map { ($0.key.lowercased(), $0.value) }) }
        var string: String { name == "#text" ? value : children.map(\.string).joined() }
        func descendants(_ name: String? = nil) -> [Node] { children.flatMap { node in (name == nil || node.name == name ? [node] : []) + node.descendants(name) } }
    }
    private var stack: [Node] = [], root: Node?, count = 0
    static func parse(_ data: Data) throws -> Node {
        // Reject entity declarations even though external resolution is disabled, bounding expansion too.
        guard let decoded = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16), !decoded.uppercased().contains("<!ENTITY") else { throw ReaderBookError.unsupportedMarkup }
        let delegate = BookXML(), parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true; parser.shouldReportNamespacePrefixes = false
        parser.shouldResolveExternalEntities = false; parser.externalEntityResolvingPolicy = .never; parser.delegate = delegate
        guard parser.parse(), let root = delegate.root, delegate.stack.isEmpty else { throw ReaderBookError.malformedEPUB }
        return root
    }
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String]) {
        count += 1
        guard count <= 100000, stack.count < 128, Set(attributeDict.keys.map { $0.lowercased() }).count == attributeDict.count else { parser.abortParsing(); return }
        let node = Node(elementName, namespace: namespaceURI ?? "", attributes: attributeDict)
        if let parent = stack.last { node.parent = parent; parent.children.append(node) }
        else if root == nil { root = node } else { parser.abortParsing(); return }
        stack.append(node)
    }
    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) { if !stack.isEmpty { stack.removeLast() } }
    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard let parent = stack.last else { return }
        if let last = parent.children.last, last.name == "#text" { last.value += string }
        else { count += 1; guard count <= 100000 else { parser.abortParsing(); return }; let node = Node("#text"); node.value = string; node.parent = parent; parent.children.append(node) }
    }
    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) { if let text = String(data: CDATABlock, encoding: .utf8) { self.parser(parser, foundCharacters: text) } else { parser.abortParsing() } }
    func parser(_ parser: XMLParser, foundInternalEntityDeclarationWithName name: String, value: String?) { parser.abortParsing() }
    func parser(_ parser: XMLParser, foundExternalEntityDeclarationWithName name: String, publicID: String?, systemID: String?) { parser.abortParsing() }
    func parser(_ parser: XMLParser, resolveExternalEntityName name: String, systemID: String?) -> Data? { parser.abortParsing(); return nil }
}

private struct BookHTML {
    private let hiddenSelectors: Set<String>
    private let skipped: Set<String> = ["script", "style", "form", "nav", "head", "noscript", "template", "button", "input", "select", "textarea"]
    private let blockTags: Set<String> = ["p", "pre", "h1", "h2", "h3", "h4", "h5", "h6", "li", "blockquote", "dt", "dd", "tr"]
    init(styles: String) throws {
        let styles = styles.replacingOccurrences(of: #"/\*[\s\S]*?\*/"#, with: "", options: .regularExpression)
        let pattern = #"([^{}]+)\{([^{}]*)\}"#
        let expression = try! NSRegularExpression(pattern: pattern)
        let source = styles as NSString
        var selectors = Set<String>()
        for match in expression.matches(in: styles, range: NSRange(location: 0, length: source.length)) {
            if Self.hiddenStyle(source.substring(with: match.range(at: 2))) {
                for selector in source.substring(with: match.range(at: 1)).split(separator: ",") {
                    let selector = selector.trimmingCharacters(in: .whitespacesAndNewlines)
                    let tokens = selector.split(whereSeparator: { $0.isWhitespace })
                    guard !tokens.isEmpty, tokens.allSatisfy({ $0.range(of: #"^(?:[A-Za-z_][A-Za-z0-9_-]*|\*)?(?:[.#][A-Za-z_][A-Za-z0-9_-]*)*$"#, options: .regularExpression) != nil }) else { throw ReaderBookError.unsupportedMarkup }
                    selectors.insert(selector)
                }
            }
        }
        hiddenSelectors = selectors
    }
    private static func hiddenStyle(_ style: String) -> Bool {
        let compact = style.lowercased().filter { !$0.isWhitespace }
        return ["display:none", "visibility:hidden", "visibility:collapse", "content-visibility:hidden"].contains { compact.contains($0) }
    }
    private func hidden(_ node: BookXML.Node) -> Bool {
        if skipped.contains(node.name) || node.attributes["hidden"] != nil || node.attributes["aria-hidden"]?.lowercased() == "true" || Self.hiddenStyle(node.attributes["style"] ?? "") { return true }
        return hiddenSelectors.contains { selectorMatches($0, node: node) }
    }
    private func selectorMatches(_ selector: String, node: BookXML.Node) -> Bool {
        var tokens = selector.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard let last = tokens.popLast(), simpleMatches(last, node: node) else { return false }
        var ancestor = node.parent
        for token in tokens.reversed() {
            while let candidate = ancestor, !simpleMatches(token, node: candidate) { ancestor = candidate.parent }
            guard let candidate = ancestor else { return false }
            ancestor = candidate.parent
        }
        return true
    }
    private func simpleMatches(_ selector: String, node: BookXML.Node) -> Bool {
        let expression = try! NSRegularExpression(pattern: #"[.#]?[A-Za-z_][A-Za-z0-9_-]*|\*"#)
        let source = selector as NSString
        return expression.matches(in: selector, range: NSRange(location:0,length:source.length)).allSatisfy { match in
            let token = source.substring(with:match.range)
            if token.hasPrefix("#") { return node.attributes["id"] == String(token.dropFirst()) }
            if token.hasPrefix(".") { return (node.attributes["class"] ?? "").split(whereSeparator: { $0.isWhitespace }).contains(Substring(token.dropFirst())) }
            return token == "*" || token.lowercased() == node.name
        }
    }
    func hiddenInTree(_ node: BookXML.Node) -> Bool { hidden(node) || node.parent.map(hiddenInTree) == true }
    func text(_ node: BookXML.Node) throws -> String {
        if hidden(node) { return "" }
        if node.name == "#text" { return node.value }
        try check(node)
        if node.name == "br" { return "\n" }
        var result = ""
        for child in node.children {
            if ["p", "div", "li", "tr"].contains(child.name), !result.isEmpty, !result.hasSuffix("\n") { result += "\n" }
            result += try text(child)
        }
        return result
    }
    func blocks(_ node: BookXML.Node) throws -> [String] {
        if hidden(node) { return [] }
        try check(node)
        if blockTags.contains(node.name) { return [try text(node)] }
        if node.name == "#text" { return [node.value] }
        var blocks: [String] = [], inline = ""
        func flush() { if !inline.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { blocks.append(inline) }; inline = "" }
        for child in node.children {
            if hidden(child) { continue }
            if blockTags.contains(child.name) || ["div", "section", "article", "main", "ul", "ol", "dl", "table", "thead", "tbody", "tfoot", "figure", "figcaption", "header", "footer", "aside"].contains(child.name) {
                flush(); blocks += try self.blocks(child)
            } else { inline += try text(child) }
        }
        flush()
        return blocks
    }
    private func check(_ node: BookXML.Node) throws {
        guard !["svg", "math", "iframe", "object", "embed", "canvas", "frameset"].contains(node.name),
              node.namespace.isEmpty || node.namespace == "http://www.w3.org/1999/xhtml" else { throw ReaderBookError.unsupportedMarkup }
    }
}
