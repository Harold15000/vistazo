import AppKit
import Foundation
import PDFKit
import Vision

/// Normalizador de documentos para la base de conocimiento: PDF, PowerPoint, Word, Excel, imágenes y texto → Markdown
/// con una sección por diapositiva, página o apartado:
///
///     # <Colección> · <documento>
///     ## <documento> · diapositiva N · <título>
///
/// Es el formato que trocea `Knowledge.chunksOf`. Todo corre en el propio Mac (PDFKit, Vision, XML de Office).
struct NormResult: Sendable {
    var markdown = ""
    var method = ""
    var unit = "sección"
    var sections = 0
    var pages = 0
    var ocrPages: [Int] = []
    /// Avisos para el usuario (revisar el resultado) y notas informativas (lo que se arregló).
    var warnings: [String] = []
    var notes: [String] = []
    var ms = 0
    /// Secciones que deja cada lector; `normalize` las pinta con el nombre de la colección y del documento.
    var pendingSections: [NormSection]? = nil
}

struct NormError: LocalizedError {
    let message: String
    init(_ m: String) { message = m }
    var errorDescription: String? { message }
}

struct NormSection: Sendable {
    let n: Int
    let title: String
    let body: String
}

enum Normalizer {
    /// Súbelo cuando cambie la salida: los documentos ya normalizados se rehacen solos.
    static let version = 3
    typealias Progress = (Double) -> Void

    static let textExts: Set<String> = ["md", "markdown", "txt", "text"]
    static let imageExts: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "tif", "tiff", "gif", "bmp", "webp"]
    static let richExts: Set<String> = ["doc", "rtf", "rtfd", "odt", "html", "htm", "webarchive"]
    static let slideExts: Set<String> = ["pptx", "ppsx", "potx", "pptm"]
    static let keynoteExts: Set<String> = ["ppt", "pps", "key"]
    static let exts: Set<String> = textExts.union(imageExts).union(richExts).union(slideExts).union(keynoteExts)
        .union(["pdf", "docx", "docm", "xlsx", "xlsm", "pages"])

    static func displayName(_ url: URL) -> String {
        let stem = url.deletingPathExtension().lastPathComponent
        let t = stem.trimmingCharacters(in: CharacterSet(charactersIn: "_ ").union(.whitespaces))
        return t.isEmpty ? stem : t
    }

    static func normalize(_ url: URL, collection: String, progress: Progress = { _ in }) throws -> NormResult {
        let t0 = Date()
        let ext = url.pathExtension.lowercased()
        let name = displayName(url)
        var r: NormResult
        switch ext {
        case "pdf": r = try pdf(url, progress: progress)
        case _ where slideExts.contains(ext): r = try Office.pptx(url, progress: progress)
        case "docx", "docm": r = try Office.docx(url)
        case "xlsx", "xlsm": r = try Office.xlsx(url)
        case _ where keynoteExts.contains(ext):
            r = try viaApp(url, ids: ["com.apple.iWork.Keynote", "com.apple.Keynote"], app: "Keynote",
                           exportAs: "Microsoft PowerPoint", outExt: "pptx", progress: progress)
        case "pages":
            r = try viaApp(url, ids: ["com.apple.iWork.Pages", "com.apple.Pages"], app: "Pages",
                           exportAs: "Microsoft Word", outExt: "docx", progress: progress)
        case _ where richExts.contains(ext): r = try rich(url)
        case _ where imageExts.contains(ext): r = try image(url)
        case _ where textExts.contains(ext):
            let raw = readText(url)
            if raw.range(of: #"(?m)^##\s+\S"#, options: .regularExpression) != nil {
                // Ya normalizado (p. ej. el temario que trae la app): tal cual.
                r = NormResult(markdown: raw.hasSuffix("\n") ? raw : raw + "\n", method: "Markdown (tal cual)")
                let heads = raw.components(separatedBy: "\n").filter { $0.hasPrefix("## ") }
                r.sections = heads.count
                for u in ["diapositiva", "página", "hoja"] where heads.first?.contains(" · \(u) ") == true { r.unit = u }
                r.pages = r.sections
                r.ms = Int(Date().timeIntervalSince(t0) * 1000)
                return r
            }
            r = NormResult(method: "texto")
            r.markdown = render(collection: collection, name: name, unit: "parte",
                                sections: byParagraphs(raw.replacingOccurrences(of: "\r\n", with: "\n")))
            r.unit = "parte"
        default:
            throw NormError("Formato no admitido (.\(ext)). Guárdalo como PDF, PPTX o DOCX.")
        }
        if let secs = r.pendingSections {
            r.markdown = render(collection: collection, name: name, unit: r.unit, sections: secs)
            r.pendingSections = nil
        }
        r.sections = r.markdown.components(separatedBy: "\n").filter { $0.hasPrefix("## ") }.count
        if r.sections == 0 { r.warnings.append("No se encontró texto legible") }
        r.ms = Int(Date().timeIntervalSince(t0) * 1000)
        return r
    }

    // MARK: Salida

    static func render(collection: String, name: String, unit: String, sections: [NormSection]) -> String {
        var s = "# \(collection) · \(name)\n\n"
        for sec in sections {
            let body = sec.body.components(separatedBy: "\n").map { line -> String in
                // Que ninguna línea del cuerpo parezca un título de sección.
                line.hasPrefix("#") ? String(line.drop(while: { $0 == "#" })).trimmingCharacters(in: .whitespaces) : line
            }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !body.isEmpty else { continue }
            s += "## \(name) · \(unit) \(sec.n) · \(cleanTitle(sec.title))\n\(body)\n\n"
        }
        return s
    }

    static func cleanTitle(_ t: String) -> String {
        var s = t.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        s = s.replacingOccurrences(of: #"^[#•\-–·*\s]+"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        if s.count > 90 { s = String(s.prefix(90)).trimmingCharacters(in: .whitespaces) }
        return s.isEmpty ? "(sin título)" : s
    }

    /// Texto sin títulos: trozos de ~1.200 caracteres por párrafos.
    static func byParagraphs(_ text: String, size: Int = 1200) -> [NormSection] {
        var out: [NormSection] = [], cur: [String] = [], len = 0
        func flush() {
            let body = cur.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !body.isEmpty { out.append(NormSection(n: out.count + 1, title: firstLine(body), body: body)) }
            cur = []; len = 0
        }
        for p in text.components(separatedBy: "\n") {
            let t = p.trimmingCharacters(in: .whitespaces)
            if t.isEmpty { if len >= size { flush() }; continue }
            if len + t.count > size, len > 0 { flush() }
            cur.append(t); len += t.count
        }
        flush()
        return out
    }

    static func firstLine(_ s: String) -> String {
        s.components(separatedBy: "\n").first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
    }

    static func readText(_ url: URL) -> String {
        (try? String(contentsOf: url, encoding: .utf8)) ?? (try? String(contentsOf: url, encoding: .isoLatin1)) ?? ""
    }

    // MARK: Limpieza común (pies/cabeceras repetidos, números de página, guiones de corte)

    /// Líneas que salen en ≥ 1/3 de las páginas (mín. 4): pies y cabeceras.
    static func repeatedLines(_ pages: [[String]]) -> Set<String> {
        let n = pages.count
        guard n >= 4 else { return [] }
        var freq: [String: Int] = [:]
        for p in pages {
            for l in Set(p.map { $0.trimmingCharacters(in: .whitespaces) }) where !l.isEmpty && l.count < 100 {
                freq[l, default: 0] += 1
            }
        }
        let k = max(4, n / 3)
        // Avisos de copyright: basta con que se repitan.
        return Set(freq.filter { $0.value >= k || ($0.key.hasPrefix("©") && $0.value >= 2) }.keys)
    }

    static func cleanLines(_ lines: [String], drop rep: Set<String>) -> [String] {
        // Pies largos que a veces llegan pegados a otra línea (p. ej. al final de una tabla).
        let long = rep.filter { $0.count >= 25 }
        return lines.map { l -> String in
            var t = l
            for r in long where t.count > r.count && t.contains(r) { t = t.replacingOccurrences(of: r, with: " ") }
            return t.trimmingCharacters(in: .whitespaces)
        }
            .filter { l in
                !l.isEmpty && !rep.contains(l) && !l.hasPrefix("©")
                    && l.range(of: #"^\d{1,3}$"#, options: .regularExpression) == nil
            }
    }

    static func joinHyphens(_ s: String) -> String {
        s.replacingOccurrences(of: #"(\p{L})-\n(\p{Ll})"#, with: "$1$2", options: .regularExpression)
    }

    // MARK: PDF

    static func pdf(_ url: URL, progress: Progress) throws -> NormResult {
        guard let doc = PDFDocument(url: url) else { throw NormError("No se pudo abrir el PDF (¿dañado?)") }
        if doc.isLocked { throw NormError("El PDF está protegido con contraseña") }
        let n = doc.pageCount
        guard n > 0 else { throw NormError("El PDF no tiene páginas") }
        let raw = (0..<n).map { doc.page(at: $0)?.string ?? "" }
        let doubled = Math.isDoubled(raw.joined())
        let marked = raw.map { Math.fix($0, doubled: doubled, mark: true) }
        let plain = marked.map(Math.unmark)
        let rep = repeatedLines(plain.map { $0.components(separatedBy: "\n") })

        var r = NormResult()
        r.pages = n
        r.unit = isSlides(doc) ? "diapositiva" : "página"
        var secs: [NormSection] = []
        var fixedPages: [Int] = []
        for i in 0..<n {
            var text = marked[i]
            var lines = cleanLines(Math.unmark(text).components(separatedBy: "\n"), drop: rep)
            if lines.joined().count < 40, let page = doc.page(at: i), let img = renderPage(page) {
                // Diapositiva-imagen o página escaneada.
                let o = cleanLines(OCR.lines(img), drop: rep)
                if o.joined().count > lines.joined().count {
                    lines = o
                    r.ocrPages.append(i + 1)
                }
            } else if Math.hasMarks(text), let page = doc.page(at: i), let img = renderPage(page) {
                // Ecuaciones: el ToUnicode a veces trae mal algún dígito (un 9 que sale 1). Se contrasta con el OCR.
                let (t, k) = Math.crossCheck(text, ocr: OCR.lines(img).joined(separator: "\n"))
                if k > 0 {
                    text = t
                    fixedPages.append(i + 1)
                    lines = cleanLines(Math.unmark(text).components(separatedBy: "\n"), drop: rep)
                }
            }
            progress(Double(i + 1) / Double(n))
            guard !lines.isEmpty else { continue }
            let joined = joinHyphens(lines.joined(separator: "\n"))
            let body = Math.hasMarks(text) ? Math.tidy(joined) : joined
            secs.append(NormSection(n: i + 1, title: firstLine(body), body: body))
        }
        r.method = "PDFKit" + (doubled ? " + ecuaciones" : "") + (r.ocrPages.isEmpty ? "" : " + OCR")
        if !fixedPages.isEmpty {
            r.notes.append("Números de ecuación corregidos con OCR en \(r.unit == "diapositiva" ? "diapositivas" : "páginas") "
                              + fixedPages.map(String.init).joined(separator: ", "))
        }
        if !rep.isEmpty { r.notes.append("Pies repetidos quitados: \(rep.count)") }
        if r.ocrPages.count > n / 2 { r.warnings.append("Mayormente escaneado: texto por OCR, revísalo") }
        r.pendingSections = secs
        return r
    }

    static func isSlides(_ doc: PDFDocument) -> Bool {
        let attrs = doc.documentAttributes ?? [:]
        let who = [PDFDocumentAttribute.creatorAttribute, .producerAttribute]
            .compactMap { attrs[$0] as? String }.joined(separator: " ").lowercased()
        if ["powerpoint", "keynote", "impress", "google slides", "slides"].contains(where: who.contains) { return true }
        guard let b = doc.page(at: 0)?.bounds(for: .mediaBox) else { return false }
        return b.width > b.height * 1.2
    }

    /// Página a imagen (~2.000 px de ancho, fondo blanco) para el OCR.
    static func renderPage(_ page: PDFPage) -> CGImage? {
        let b = page.bounds(for: .mediaBox)
        guard b.width > 0, b.height > 0 else { return nil }
        let scale = min(4, 2000 / max(b.width, b.height) * (b.width >= b.height ? 1 : 1.4))
        let w = Int(b.width * scale), h = Int(b.height * scale)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.scaleBy(x: scale, y: scale)
        page.draw(with: .mediaBox, to: ctx)
        return ctx.makeImage()
    }

    // MARK: Word antiguo, RTF, ODT, HTML (NSAttributedString)

    static func rich(_ url: URL) throws -> NormResult {
        let ext = url.pathExtension.lowercased()
        let type: NSAttributedString.DocumentType? = [
            "doc": .docFormat, "rtf": .rtf, "rtfd": .rtfd, "odt": .openDocument, "html": .html, "htm": .html,
            "webarchive": .webArchive,
        ][ext]
        var opts: [NSAttributedString.DocumentReadingOptionKey: Any] = [:]
        if let type { opts[.documentType] = type }
        var a: NSAttributedString?
        let load = { a = try? NSAttributedString(url: url, options: opts, documentAttributes: nil) }
        // La importación de HTML usa WebKit: solo en el hilo principal.
        if type == .html || type == .webArchive, !Thread.isMainThread { DispatchQueue.main.sync(execute: load) } else { load() }
        guard let a, a.length > 0 else { throw NormError("No se pudo leer el documento (.\(ext))") }
        var r = NormResult(method: "NSAttributedString", unit: "sección")
        r.pendingSections = RichText.sections(a)
        r.pages = r.pendingSections?.count ?? 0
        return r
    }

    // MARK: Imágenes

    static func image(_ url: URL) throws -> NormResult {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { throw NormError("No se pudo abrir la imagen") }
        let lines = OCR.lines(img).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var r = NormResult(method: "OCR", unit: "imagen")
        r.pages = 1
        r.ocrPages = [1]
        let body = lines.joined(separator: "\n")
        r.pendingSections = body.isEmpty ? [] : [NormSection(n: 1, title: firstLine(body), body: body)]
        if body.isEmpty { r.warnings.append("La imagen no tiene texto legible") }
        return r
    }

    // MARK: Keynote / Pages (.ppt, .key, .pages): se convierten con la app de Apple si está instalada

    static func viaApp(_ url: URL, ids: [String], app: String, exportAs: String, outExt: String,
                       progress: Progress) throws -> NormResult {
        let ext = url.pathExtension.lowercased()
        let target = outExt == "pptx" ? "PDF o PPTX" : "PDF o DOCX"
        guard let bid = ids.first(where: { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }) else {
            throw NormError("Para leer .\(ext) hace falta \(app). Guárdalo como \(target) y añádelo de nuevo.")
        }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("vistazo-conv-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let out = tmp.appendingPathComponent("doc.\(outExt)")
        func q(_ s: String) -> String { s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") }
        let script = """
        tell application id "\(bid)"
            set d to open (POSIX file "\(q(url.path))")
            export d to (POSIX file "\(q(out.path))") as \(exportAs)
            close d saving no
        end tell
        """
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", script]
        let err = Pipe()
        p.standardError = err
        p.standardOutput = FileHandle.nullDevice
        do { try p.run() } catch { throw NormError("No se pudo abrir \(app): \(error.localizedDescription)") }
        let deadline = Date().addingTimeInterval(180)
        while p.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.2) }
        if p.isRunning { p.terminate(); throw NormError("\(app) tardó demasiado en convertirlo. Guárdalo como \(target).") }
        guard p.terminationStatus == 0, FileManager.default.fileExists(atPath: out.path) else {
            let msg = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw NormError("\(app) no pudo convertirlo (\(msg.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))). "
                            + "Guárdalo como \(target).")
        }
        var r = outExt == "pptx" ? try Office.pptx(out, progress: progress) : try Office.docx(out)
        r.method = "\(app) → \(outExt.uppercased()) → " + r.method
        return r
    }
}
