import Foundation
import AppKit
import PDFKit
import Darwin

func expectFailure(_ name: String, _ body: () throws -> Void) {
    do { try body(); fatalError("Expected rejection: \(name)") } catch { }
}

func makePDF(_ url: URL, texts: [String], locked: Bool = false) {
    let doc = PDFDocument()
    for (index, text) in texts.enumerated() {
        let bytes = NSMutableData()
        var rect = CGRect(x: 0, y: 0, width: 400, height: 400)
        let consumer = CGDataConsumer(data: bytes)!
        let context = CGContext(consumer: consumer, mediaBox: &rect, nil)!
        context.beginPDFPage(nil)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        (text as NSString).draw(at: NSPoint(x: 25, y: 300), withAttributes: [.font: NSFont.systemFont(ofSize: 14)])
        NSGraphicsContext.restoreGraphicsState()
        context.endPDFPage(); context.closePDF()
        doc.insert(PDFDocument(data: bytes as Data)!.page(at: 0)!, at: index)
    }
    if locked { precondition(doc.write(to: url, withOptions: [.userPasswordOption:"secret", .ownerPasswordOption:"owner"])) }
    else { precondition(doc.write(to: url)) }
}

@main struct ExtractionTests {
    static func main() async throws {
        if ReaderBookExtraction.runHelperIfRequested() { return }
        setbuf(stdout, nil)
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let fixtureEPUB = root.appendingPathComponent("ordered.epub")
        let doc = try ReaderBookExtraction.extract(url: fixtureEPUB)
        precondition(doc.units.map(\.id) == [1, 2])
        let text = doc.sources.map(\.text).joined(separator: "\n")
        precondition(text.contains("    return midpoint") && text.contains("English 中文"))
        precondition(!text.contains("SECRET") && !text.contains("Navigation boilerplate"))
        precondition(doc.sources.first?.unitID == 1 && doc.sources.last?.unitID == 2)
        precondition(doc.sections.map(\.title) == ["第一章 Search", "Second chapter"])
        precondition(doc.title == "Synthetic 算法" && doc.unreadableUnitIDs.isEmpty)
        let validated = try doc.validated(); precondition(validated.id == doc.id)
        let pretty = try ReaderBookExtraction.extract(url:root.appendingPathComponent("prettyspine.epub"))
        precondition(pretty.id == doc.id && pretty.units.map(\.id) == [1,2])
        for name in ["spinetext", "spineelement"] {
            expectFailure(name) { _ = try ReaderBookExtraction.extract(url:root.appendingPathComponent(name + ".epub")) }
        }
        print("PASS pretty-printed spine preserves text/identity and rejects unexpected structural content")
        for name in ["csslater", "cssinline", "cssspecificity", "cssdeclarations", "cssexact", "cssinlineimportant", "cssdocumentorder"] {
            let visible = try ReaderBookExtraction.extract(url:root.appendingPathComponent(name + ".epub"))
            let passages = visible.sources.filter { $0.unitID == 1 }.map(\.text).joined(separator:"\n")
            precondition(passages.contains("Retained paragraph") && passages.contains("Visible chapter text"), name)
        }
        for name in ["cssmedia", "csssupports", "cssvar", "cssall", "cssvisibilityoverride", "cssmediatag"] {
            do { _ = try ReaderBookExtraction.extract(url:root.appendingPathComponent(name + ".epub"));fatalError("Unsupported CSS accepted: \(name)") }
            catch { precondition(error as? ReaderBookError == .unsupportedMarkup, name) }
        }
        let important = try ReaderBookExtraction.extract(url:root.appendingPathComponent("cssimportant.epub"))
        precondition(!important.sources.filter { $0.unitID == 1 }.map(\.text).joined().contains("Visible chapter text"))
        print("PASS CSS visible overrides, specificity, document/declaration order, exact syntax and explicit condition rejection")
        let navtitles = try ReaderBookExtraction.extract(url:root.appendingPathComponent("navtitles.epub"))
        precondition(navtitles.sections.map(\.title) == ["Navigation first", "Navigation second"])
        let ncxtitles = try ReaderBookExtraction.extract(url:root.appendingPathComponent("ncxtitles.epub"))
        precondition(ncxtitles.sections.map(\.title) == ["NCX first", "NCX second"])
        let unusedCSS = try ReaderBookExtraction.extract(url:root.appendingPathComponent("unusedcss.epub"))
        precondition(unusedCSS.sources.map(\.text).joined().contains("English 中文"))
        let linkedCSS = try ReaderBookExtraction.extract(url:root.appendingPathComponent("linkedcss.epub"))
        precondition(!linkedCSS.sources.filter { $0.unitID == 1 }.map(\.text).joined().contains("English 中文"))
        precondition(linkedCSS.sources.filter { $0.unitID == 2 }.map(\.text).joined().contains("Second in spine"))
        expectFailure("remote stylesheet") { _ = try ReaderBookExtraction.extract(url:root.appendingPathComponent("remotecss.epub")) }
        print("PASS EPUB source map, spine order, Chinese/English, navigation/NCX titles, hidden text and indentation")

        for name in ["traversal", "absolute", "dot", "backslash", "ambiguous", "duplicate", "missing", "malformed", "badspine", "remote", "escaping", "unsupported", "entity", "drm", "symlink", "encryptedzip", "badcrc"] {
            expectFailure(name) { _ = try ReaderBookExtraction.extract(url: root.appendingPathComponent(name + ".epub")) }
        }
        expectFailure("wrong type") { _ = try ReaderBookExtraction.extract(url: root.appendingPathComponent("wrong.txt")) }
        _ = try ReaderBookExtraction.extract(url: root.appendingPathComponent("font.epub"))
        let empty = try ReaderBookExtraction.extract(url: root.appendingPathComponent("empty.epub"))
        precondition(empty.unreadableUnitIDs == [1])
        print("PASS unsafe/malformed/encrypted EPUBs rejected; font obfuscation and textless units supported")

        var limits = ReaderBookExtraction.Limits()
        limits.maximumEntries = 5
        expectFailure("entry cap") { _ = try ReaderBookExtraction.extract(url: fixtureEPUB, limits: limits) }
        limits = .init(); limits.maximumEntryBytes = 64
        expectFailure("entry bytes cap") { _ = try ReaderBookExtraction.extract(url: fixtureEPUB, limits: limits) }
        limits = .init(); limits.maximumTotalBytes = 100
        expectFailure("total bytes cap") { _ = try ReaderBookExtraction.extract(url: fixtureEPUB, limits: limits) }
        let large = try ReaderBookExtraction.extract(url: root.appendingPathComponent("large.epub"))
        let largeText = large.sources.filter { $0.unitID == 1 }.map(\.text).joined()
        precondition(largeText == String(repeating: "中🙂 \n", count: 4000))
        precondition(large.sources.allSatisfy { $0.text.utf8.count <= 8000 })
        limits = .init(); limits.maximumTextBytes = large.sources.reduce(0) { $0 + $1.text.utf8.count }
        _ = try ReaderBookExtraction.extract(url: root.appendingPathComponent("large.epub"), limits: limits)
        limits.maximumTextBytes -= 1
        expectFailure("text exact cap") { _ = try ReaderBookExtraction.extract(url: root.appendingPathComponent("large.epub"), limits: limits) }
        let whitespace = try ReaderBookExtraction.extract(url: root.appendingPathComponent("whitespace.epub"))
        precondition(whitespace.sources.filter { $0.unitID == 1 }.map(\.text).joined() == "begin" + String(repeating:" ",count:16000) + "end")
        let compound = try ReaderBookExtraction.extract(url: root.appendingPathComponent("compoundhidden.epub"))
        precondition(!compound.sources.map(\.text).joined().contains("CSS SECRET"))
        for name in ["duplicateattributes", "entityutf16", "entityutf16nobom"] {
            expectFailure(name) { _ = try ReaderBookExtraction.extract(url:root.appendingPathComponent(name + ".epub")) }
        }
        limits = .init(); limits.maximumEntryBytes = 1024
        do { _ = try ReaderBookExtraction.extract(url:root.appendingPathComponent("lying.epub"),limits:limits);fatalError("actual decompression cap missing") } catch { precondition(error as? ReaderBookError == .tooLarge) }
        print("PASS archive/text caps, exact limit, Unicode splitting without text loss")

        let pdfURL = root.appendingPathComponent("synthetic.pdf")
        makePDF(pdfURL, texts: ["First physical page 中文", "", "Third physical page"])
        let pdf = try ReaderBookExtraction.extract(url: pdfURL)
        precondition(pdf.units.map(\.pageNumber) == [1,2,3])
        precondition(pdf.units.map(\.locator) == ["Page 1", "Page 2", "Page 3"])
        precondition(pdf.unreadableUnitIDs == [2])
        precondition(pdf.sources.first?.text.contains("First physical page") == true)
        precondition(pdf.sources.last?.unitID == 3)
        let labeled = try ReaderBookExtraction.extract(url:root.appendingPathComponent("labels.pdf"))
        precondition(labeled.units.map(\.pageNumber) == [1,2,3] && labeled.units[2].locator == "Page 3 (label iv)")
        print("PASS PDF printed labels accompany unchanged physical page numbers")
        let lockedURL = root.appendingPathComponent("locked.pdf")
        makePDF(lockedURL, texts: ["Locked synthetic"], locked: true)
        expectFailure("locked PDF") { _ = try ReaderBookExtraction.extract(url: lockedURL) }
        let emptyURL = root.appendingPathComponent("zero.pdf")
        expectFailure("empty PDF") { _ = try ReaderBookExtraction.extract(url: emptyURL) }
        limits = .init(); limits.maximumPDFPages = 2
        expectFailure("PDF page cap") { _ = try ReaderBookExtraction.extract(url: pdfURL, limits: limits) }
        let outlined = PDFDocument(url: pdfURL)!, outline = PDFOutline(), one = PDFOutline(), two = PDFOutline()
        one.label = "Beginning"; one.destination = PDFDestination(page: outlined.page(at:0)!, at:.zero)
        two.label = "Later"; two.destination = PDFDestination(page: outlined.page(at:2)!, at:.zero)
        outline.insertChild(one, at: 0); outline.insertChild(two, at:1); outlined.outlineRoot = outline
        let outlineURL = root.appendingPathComponent("outline.pdf"); outlined.write(to:outlineURL)
        let mapped = try ReaderBookExtraction.extract(url:outlineURL)
        precondition(mapped.sections.map(\.title) == ["Beginning", "Later"] && mapped.units.map(\.sectionID) == [1,1,2])
        let longURL = root.appendingPathComponent("long.pdf")
        makePDF(longURL,texts:[String](repeating:"",count:21))
        let long = try ReaderBookExtraction.extract(url:longURL)
        precondition(long.sections.map(\.title) == ["Pages 1–20", "Pages 21–21"] && long.units[20].sectionID == 2 && long.unreadableUnitIDs.count == 21)
        two.destination = PDFDestination(page: outlined.page(at:0)!,at:.zero)
        outlined.write(to:outlineURL)
        let nonmonotonic = try ReaderBookExtraction.extract(url:outlineURL)
        precondition(nonmonotonic.sections.map(\.title) == ["Pages 1–3"])
        print("PASS PDF exact physical pages, textless coverage, outline/fallback ranges, encryption and bounds")

        var invalid = ReaderBookDocument(schemaVersion: 1, format: .epub, title: "Bad", sections: doc.sections, units: doc.units, sources: [ReaderBookSource(id: 2, unitID: 1, text: "bad")])
        expectFailure("noncontiguous sources") { _ = try invalid.validated() }
        invalid = ReaderBookDocument(schemaVersion: 1, format: .epub, title: "Bad", sections: doc.sections, units: doc.units, sources: [ReaderBookSource(id: 1, unitID: 9, text: "bad")])
        expectFailure("dangling sources") { _ = try invalid.validated() }
        let repeated = try ReaderBookExtraction.extract(url: fixtureEPUB); precondition(doc.id == repeated.id)
        let tinyEnvelope = try ReaderBookEnvelope(document:doc,failure:nil).encoded(maximumBytes:256)
        let overflow = try JSONDecoder().decode(ReaderBookEnvelope.self,from:tinyEnvelope)
        precondition(overflow.failure == .tooLarge && overflow.document == nil)
        print("PASS document validation, stable path-free identity and bounded typed envelopes")

        let importer = ReaderBookImporter(executableURL: URL(fileURLWithPath: CommandLine.arguments[0]))
        for _ in 0..<8 {
            let navigation = try await importer.extract(url:root.appendingPathComponent("bothnavigation.epub"))
            precondition(navigation.sections.map(\.title) == ["Navigation first", "Navigation second"])
        }
        let imported = try await importer.extract(url: fixtureEPUB)
        precondition(imported.id == doc.id)
        let link = root.appendingPathComponent("link.epub")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: fixtureEPUB)
        do { _ = try await importer.extract(url: link); fatalError("symlink accepted") } catch { }
        print("PASS owned helper transport, validated document and input symlink refusal")
        try await testProcessCleanup(root: root, fixture: fixtureEPUB)
    }

    static func testProcessCleanup(root: URL, fixture: URL) async throws {
        let fake = root.appendingPathComponent("fake-helper")
        let trace = root.appendingPathComponent("process-trace")
        let script = """
        #!/usr/bin/python3
        import os, pathlib, signal, subprocess, time
        signal.signal(signal.SIGTERM, signal.SIG_IGN)
        child = subprocess.Popen(['/bin/sleep', '60'])
        pathlib.Path(\(String(reflecting:trace.path))).write_text(str(os.getpid())+' '+str(child.pid)+'\\n'+os.getcwd())
        while True: time.sleep(1)
        """
        try script.write(to:fake, atomically:true, encoding:.utf8)
        try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:fake.path)
        func verify() throws {
            let data = try String(contentsOf:trace,encoding:.utf8).components(separatedBy:"\n")
            precondition(!FileManager.default.fileExists(atPath:data[1]))
            for value in data[0].split(separator:" ") {
                let pid = pid_t(value)!
                // An orphan zombie cannot execute or touch files; it is launchd's to reap.
                let process = Process();process.executableURL=URL(fileURLWithPath:"/bin/ps");process.arguments=["-o","stat=","-p",String(pid)]
                let pipe=Pipe();process.standardOutput=pipe;try process.run();process.waitUntilExit()
                let state=String(data:pipe.fileHandleForReading.readDataToEndOfFile(),encoding:.utf8)!.trimmingCharacters(in:.whitespacesAndNewlines)
                precondition(state.isEmpty || state.hasPrefix("Z"))
            }
        }
        let timed = ReaderBookImporter(executableURL:fake,timeout:1.5)
        do { _ = try await timed.extract(url:fixture);fatalError("timeout missing") } catch { precondition(error as? ReaderBookError == .timeout, "Unexpected timeout error: \(error)") }
        try verify(); try FileManager.default.removeItem(at:trace)
        let task=Task { try await ReaderBookImporter(executableURL:fake).extract(url:fixture) }
        for _ in 0..<300 {
            if FileManager.default.fileExists(atPath:trace.path) { break }
            try await Task.sleep(for:.milliseconds(10))
        }
        precondition(FileManager.default.fileExists(atPath:trace.path))
        task.cancel()
        do { _ = try await task.value; fatalError("cancellation missing") } catch is CancellationError { }
        try verify()
        print("PASS timeout and Task cancellation await descendants and private-directory cleanup")
        try FileManager.default.removeItem(at:trace)
        for mode in ["typed", "json", "version", "oversized", "symlink", "stdout"] {
            let payload = """
            #!/usr/bin/python3
            import os, pathlib, signal, subprocess, sys, time
            child = subprocess.Popen(['/bin/sleep','60'])
            pathlib.Path(\(String(reflecting:trace.path))).write_text(str(os.getpid())+' '+str(child.pid)+'\\n'+os.getcwd())
            assert os.stat('.').st_mode & 0o777 == 0o700
            assert os.stat(sys.argv[2]).st_mode & 0o777 == 0o600
            assert pathlib.Path(sys.argv[2]).read_bytes()[:2] == b'PK'
            mode = \(String(reflecting:mode))
            if mode == 'typed': pathlib.Path(sys.argv[3]).write_text('{"schemaVersion":1,"failure":"encrypted"}')
            elif mode == 'json': pathlib.Path(sys.argv[3]).write_text('invalid')
            elif mode == 'version': pathlib.Path(sys.argv[3]).write_text('{"schemaVersion":2,"failure":"encrypted"}')
            elif mode == 'oversized':
                with open(sys.argv[3],'wb') as f: f.truncate(16*1024*1024+1)
            elif mode == 'symlink': pathlib.Path(sys.argv[3]).symlink_to(sys.argv[2])
            elif mode == 'stdout':
                os.write(1, b'x'*(300*1024))
                time.sleep(60)
            """
            try payload.write(to:fake,atomically:true,encoding:.utf8)
            try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:fake.path)
            do { _ = try await ReaderBookImporter(executableURL:fake,timeout:5).extract(url:fixture);fatalError("invalid helper accepted") }
            catch { if mode == "typed" { precondition(error as? ReaderBookError == .encrypted) } }
            try verify(); try FileManager.default.removeItem(at:trace)
        }
        print("PASS bounded/sanitized helper failures, output limits, snapshot privacy and parent-exit cleanup")
    }
}
