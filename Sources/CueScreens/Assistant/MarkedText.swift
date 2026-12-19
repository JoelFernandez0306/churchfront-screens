import AppKit
import Foundation
import PDFKit

/// The words a pastor marked in their sermon notes: colored text (red, blue and so on)
/// and highlights, so "make slides from anything in red or highlighted in yellow" works.
/// The result is the whole document as text with each marked run wrapped as
/// `⟦red⟧words⟦/red⟧` or `⟦highlight yellow⟧words⟦/highlight⟧`, then the marked passages
/// listed in order.
///
/// Word (.docx) is read from its own XML (run colors `w:color`, highlights `w:highlight` and
/// shading `w:shd`, as the Office Open XML standard, ECMA-376, defines them), RTF, .doc and
/// OpenDocument through the system's text importer, Google Docs through Google's own Word
/// export, and PDF through its highlight annotations.
@MainActor
enum MarkedText {
    enum Failure: LocalizedError {
        case unreadable(String)
        var errorDescription: String? { if case .unreadable(let s) = self { return s }; return nil }
    }

    struct Run: Equatable {
        var text: String
        var mark: String?          // "red", "highlight yellow"; nil for plain words
    }

    static func read(_ pathOrLink: String) async throws -> String {
        if let ref = GoogleDocs.refs(in: pathOrLink).first, ref.kind == .document {
            let xml = try await googleDocx(ref.id)
            return render(try docx(xml))
        }
        let url = URL(fileURLWithPath: (pathOrLink as NSString).expandingTildeInPath)
        guard FileManager.default.fileExists(atPath: url.path) else { throw Failure.unreadable("There's no file at \(pathOrLink).") }
        if let ref = GoogleDocs.ref(fromShortcut: url), ref.kind == .document {
            let xml = try await googleDocx(ref.id)
            return render(try docx(xml))
        }
        switch url.pathExtension.lowercased() {
        case "docx":
            guard let xml = unzip(url, member: "word/document.xml") else { throw Failure.unreadable("I couldn't open \(url.lastPathComponent).") }
            return render(try docx(xml))
        case "rtf", "doc", "odt":
            let types: [String: NSAttributedString.DocumentType] = ["doc": .docFormat, "rtf": .rtf, "odt": .openDocument]
            guard let data = try? Data(contentsOf: url),
                  let s = try? NSAttributedString(data: data, options: [.documentType: types[url.pathExtension.lowercased()]!], documentAttributes: nil) else {
                throw Failure.unreadable("I couldn't read \(url.lastPathComponent).")
            }
            return render(runs(s))
        case "pdf":
            guard let doc = PDFDocument(url: url) else { throw Failure.unreadable("I couldn't open \(url.lastPathComponent).") }
            return pdf(doc)
        default:
            throw Failure.unreadable("Marks can be read from Word, RTF, OpenDocument, PDF highlights and Google Docs. For Pages, export it as Word first (File, Export To, Word).")
        }
    }

    // MARK: Colors

    /// A name for a text color, or nil for ordinary text (black, dark grey, white, automatic).
    nonisolated static func colorName(r: Double, g: Double, b: Double) -> String? {
        let mx = max(r, g, b), mn = min(r, g, b)
        guard mx - mn > 0.25, mx > 0.3 else { return nil }      // greys, black and white are plain text
        let h: Double
        if mx == r { h = ((g - b) / (mx - mn)).truncatingRemainder(dividingBy: 6) * 60 }
        else if mx == g { h = ((b - r) / (mx - mn) + 2) * 60 }
        else { h = ((r - g) / (mx - mn) + 4) * 60 }
        let hue = h < 0 ? h + 360 : h
        switch hue {
        case ..<15, 340...: return "red"
        case ..<45: return "orange"
        case ..<70: return "yellow"
        case ..<170: return "green"
        case ..<255: return "blue"
        default: return "purple"
        }
    }

    nonisolated static func hexName(_ hex: String) -> String? {
        let h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")).lowercased()
        guard h.count == 6, h != "auto", let v = Int(h, radix: 16) else { return nil }
        return colorName(r: Double((v >> 16) & 255) / 255, g: Double((v >> 8) & 255) / 255, b: Double(v & 255) / 255)
    }

    /// Word's named highlight colors (w:highlight).
    nonisolated static func highlightName(_ v: String) -> String? {
        let l = v.lowercased()
        guard l != "none", !l.isEmpty else { return nil }
        if l.contains("yellow") { return "yellow" }
        if l.contains("green") { return "green" }
        if l.contains("cyan") || l.contains("blue") { return "blue" }
        if l.contains("magenta") || l.contains("red") { return "pink" }
        if l == "white" { return nil }
        return l
    }

    // MARK: Word

    nonisolated static func docx(_ xml: Data) throws -> [Run] {
        let p = DocxRuns()
        let parser = XMLParser(data: xml)
        parser.delegate = p
        guard parser.parse() else { throw Failure.unreadable("That Word file couldn't be read.") }
        return merge(p.runs)
    }

    // MARK: Attributed text

    static func runs(_ s: NSAttributedString) -> [Run] {
        var out: [Run] = []
        s.enumerateAttributes(in: NSRange(location: 0, length: s.length)) { attrs, range, _ in
            let text = (s.string as NSString).substring(with: range)
            var marks: [String] = []
            if let c = (attrs[.foregroundColor] as? NSColor)?.usingColorSpace(.sRGB),
               let n = colorName(r: Double(c.redComponent), g: Double(c.greenComponent), b: Double(c.blueComponent)) { marks.append(n) }
            if let c = (attrs[.backgroundColor] as? NSColor)?.usingColorSpace(.sRGB), c.alphaComponent > 0.1,
               !(c.redComponent > 0.95 && c.greenComponent > 0.95 && c.blueComponent > 0.95) {
                marks.append("highlight " + (colorName(r: Double(c.redComponent), g: Double(c.greenComponent), b: Double(c.blueComponent)) ?? "grey"))
            }
            out.append(Run(text: text, mark: marks.isEmpty ? nil : marks.joined(separator: ", ")))
        }
        return merge(out)
    }

    // MARK: PDF

    static func pdf(_ doc: PDFDocument) -> String {
        var passages: [String] = []
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i) else { continue }
            for a in page.annotations where (a.type ?? "").lowercased() == "highlight" {
                let words = page.selection(for: a.bounds)?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if !words.isEmpty { passages.append(words) }
            }
        }
        let text = doc.string ?? ""
        if passages.isEmpty {
            return text + "\n\n(No highlights found in this PDF. Colored text in a PDF can't be told apart; send the Word or Google Doc to find red text.)"
        }
        return text + "\n\nMarked passages, in order:\n" + passages.enumerated().map { "\($0.offset + 1). [highlight] \($0.element)" }.joined(separator: "\n")
    }

    // MARK: Output

    /// Neighbouring runs with the same mark become one.
    nonisolated static func merge(_ runs: [Run]) -> [Run] {
        var out: [Run] = []
        for r in runs where !r.text.isEmpty {
            if let last = out.last, last.mark == r.mark { out[out.count - 1].text += r.text }
            else { out.append(r) }
        }
        return out
    }

    nonisolated static func render(_ runs: [Run]) -> String {
        var body = ""
        var passages: [(String, String)] = []
        for r in runs {
            guard let m = r.mark, !r.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { body += r.text; continue }
            let tag = m.hasPrefix("highlight") ? "highlight" : m
            body += "⟦\(m)⟧\(r.text)⟦/\(tag)⟧"
            passages.append((m, r.text.trimmingCharacters(in: .whitespacesAndNewlines)))
        }
        if passages.isEmpty { return body + "\n\n(Nothing in this document is in colored text or highlighted.)" }
        return body + "\n\nMarked passages, in order:\n"
            + passages.enumerated().map { "\($0.offset + 1). [\($0.element.0)] \($0.element.1)" }.joined(separator: "\n")
    }

    // MARK: Files

    private static func googleDocx(_ id: String) async throws -> Data {
        guard let url = URL(string: "https://docs.google.com/document/d/\(id)/export?format=docx") else { throw Failure.unreadable("Bad Google Docs link.") }
        var req = URLRequest(url: url)
        req.timeoutInterval = 30
        let (data, resp) = try await URLSession.shared.data(for: req)
        let http = resp as? HTTPURLResponse
        if http?.url?.host?.contains("accounts.google.com") == true || (http?.value(forHTTPHeaderField: "Content-Type") ?? "").contains("text/html") {
            throw Failure.unreadable("That Google Doc is private. Share it as \"Anyone with the link can view\", or download it as Word.")
        }
        guard http?.statusCode == 200 else { throw Failure.unreadable("Google didn't return that document (\(http?.statusCode ?? 0)).") }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("marked-\(UUID().uuidString).docx")
        try data.write(to: tmp)
        defer { try? FileManager.default.removeItem(at: tmp) }
        guard let xml = unzip(tmp, member: "word/document.xml") else { throw Failure.unreadable("Google's Word copy couldn't be opened.") }
        return xml
    }

    nonisolated static func unzip(_ zip: URL, member: String) -> Data? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        p.arguments = ["-p", zip.path, member]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()
        do { try p.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return p.terminationStatus == 0 && !data.isEmpty ? data : nil
    }
}

/// Walks a Word document's body: paragraphs (w:p), runs (w:r) with their color and highlight, and text (w:t).
private final class DocxRuns: NSObject, XMLParserDelegate {
    var runs: [MarkedText.Run] = []
    private var color: String?
    private var highlight: String?
    private var inRunProps = false
    private var inText = false
    private var text = ""

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName q: String?, attributes a: [String: String] = [:]) {
        let val = a["w:val"] ?? a["val"]
        switch name {
        case "w:r": color = nil; highlight = nil; text = ""
        case "w:rPr": inRunProps = true
        case "w:color" where inRunProps: color = val.flatMap(MarkedText.hexName)
        case "w:highlight" where inRunProps: highlight = val.flatMap(MarkedText.highlightName)
        case "w:shd" where inRunProps:
            if highlight == nil, let fill = a["w:fill"], fill.lowercased() != "auto", fill.lowercased() != "ffffff" {
                highlight = MarkedText.hexName(fill) ?? "grey"
            }
        case "w:t": inText = true
        case "w:tab": text += "\t"
        case "w:br", "w:cr": text += "\n"
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inText { text += string }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName q: String?) {
        switch name {
        case "w:rPr": inRunProps = false
        case "w:t": inText = false
        case "w:r":
            var marks: [String] = []
            if let c = color { marks.append(c) }
            if let h = highlight { marks.append("highlight " + h) }
            runs.append(MarkedText.Run(text: text, mark: marks.isEmpty ? nil : marks.joined(separator: ", ")))
            text = ""
        case "w:p": runs.append(MarkedText.Run(text: "\n", mark: nil))
        default: break
        }
    }
}
