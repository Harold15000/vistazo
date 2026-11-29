import AppKit
import Foundation
import Vision

// MARK: - Ecuaciones de PowerPoint (Cambria Math)

/// Los PDF exportados de PowerPoint con ecuaciones traen cada carácter matemático duplicado en el ToUnicode
/// («𝟑𝟑» = 3, «𝟓𝟓𝟎𝟎» = 50) y en letras del rango U+1D400–U+1D7FF. Se colapsa el par y se normalizan SOLO esos
/// caracteres (NFKC al texto entero convertiría ² en 2).
enum Math {
    static let open: Unicode.Scalar = "\u{E000}"
    static let close: Unicode.Scalar = "\u{E001}"

    static func isMath(_ u: Unicode.Scalar) -> Bool { (0x1D400...0x1D7FF).contains(u.value) }

    /// ¿Los tramos de caracteres matemáticos del documento vienen a pares? (≥ 90 % de tramos de longitud par.)
    static func isDoubled(_ s: String) -> Bool {
        var runs = 0, even = 0, prev: UInt32 = 0, len = 0
        for u in s.unicodeScalars {
            let m = isMath(u)
            if m && u.value == prev { len += 1; continue }
            if len > 0 { runs += 1; if len % 2 == 0 { even += 1 } }
            prev = m ? u.value : 0
            len = m ? 1 : 0
        }
        if len > 0 { runs += 1; if len % 2 == 0 { even += 1 } }
        return runs >= 3 && Double(even) / Double(runs) >= 0.9
    }

    /// Colapsa los pares (si `doubled`) y pasa los caracteres matemáticos a normales. Con `mark`, rodea cada tramo
    /// matemático con U+E000…U+E001 (para contrastarlo luego con el OCR). «𝟒𝟒𝟎𝟎𝟎𝟎. 𝟎𝟎𝟎𝟎𝟎𝟎» → «400.000».
    static func fix(_ s: String, doubled: Bool, mark: Bool = false) -> String {
        let sc = Array(s.unicodeScalars)
        var out = String.UnicodeScalarView()
        var i = 0, inRun = false
        while i < sc.count {
            let u = sc[i]
            guard isMath(u) else { out.append(u); i += 1; continue }
            if !inRun, mark { out.append(open) }
            inRun = true
            out.append(contentsOf: String(u).precomposedStringWithCompatibilityMapping.unicodeScalars)
            i += (doubled && i + 1 < sc.count && sc[i + 1] == u) ? 2 : 1
            // Separador de miles dentro de la cifra: «400» «.» « » «000».
            if i < sc.count, sc[i] == "." || sc[i] == "," {
                var j = i + 1
                while j < sc.count, sc[j] == " " { j += 1 }
                if j < sc.count, isMath(sc[j]), String(sc[j]).precomposedStringWithCompatibilityMapping.first?.isNumber == true,
                   let last = out.last, ("0"..."9").contains(last) {
                    out.append(sc[i])
                    i = j
                    continue
                }
            }
            if i >= sc.count || !isMath(sc[i]) {
                if mark { out.append(close) }
                inRun = false
            }
        }
        return String(out)
    }

    static func unmark(_ s: String) -> String {
        s.replacingOccurrences(of: "\u{E000}", with: "").replacingOccurrences(of: "\u{E001}", with: "")
    }

    static func hasMarks(_ s: String) -> Bool { s.unicodeScalars.contains(open) }

    static let numRE = try! NSRegularExpression(pattern: #"\d{1,3}(?:[.,]\d{3})+(?:,\d+)?|\d+(?:[.,]\d+)?"#)

    static func numbers(_ s: String) -> [String] {
        let ns = s as NSString
        return numRE.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
    }

    static func shape(_ s: String) -> String { String(s.map { $0.isNumber ? "9" : $0 }) }

    /// Cifras de ecuación que el OCR de la página no ve y para las que hay un único candidato con la misma forma
    /// (mismos dígitos y separadores) que el OCR sí ve y el texto no tiene: se sustituyen. Devuelve cuántas cambió.
    static func crossCheck(_ marked: String, ocr: String) -> (String, Int) {
        let o = ocr.replacingOccurrences(of: #"(\d)([.,]) (\d{3})"#, with: "$1$2$3", options: .regularExpression)
        let ocrNums = Set(numbers(o))
        let pdfNums = Set(numbers(unmark(marked)))
        var out = marked, changed = 0
        let segRE = try! NSRegularExpression(pattern: "\u{E000}([^\u{E001}]*)\u{E001}")
        let ns = marked as NSString
        for m in segRE.matches(in: marked, range: NSRange(location: 0, length: ns.length)).reversed() {
            let seg = ns.substring(with: m.range(at: 1))
            var fixed = seg
            for num in numbers(seg) where num.filter(\.isNumber).count >= 2 && !ocrNums.contains(num) {
                let c = ocrNums.filter { shape($0) == shape(num) && !pdfNums.contains($0) }
                if c.count == 1, let rep = c.first {
                    fixed = fixed.replacingOccurrences(of: num, with: rep)
                    changed += 1
                }
            }
            if fixed != seg {
                out = (out as NSString).replacingCharacters(in: m.range(at: 1), with: fixed)
            }
        }
        return (out, changed)
    }

    /// Espacios que la ecuación se come: «=5%de» → «=5 % de», «OTS(Alta» → «OTS (Alta».
    static func tidy(_ s: String) -> String {
        var t = s.replacingOccurrences(of: #"(\d)%(?=\p{L})"#, with: "$1 % ", options: .regularExpression)
        t = t.replacingOccurrences(of: #"(\d)%"#, with: "$1 %", options: .regularExpression)
        t = t.replacingOccurrences(of: #"([\p{L}€%])\((?=[\p{L}\d])"#, with: "$1 (", options: .regularExpression)
        t = t.replacingOccurrences(of: #"(?<=[\p{L}\d)])=(?=\S)"#, with: " = ", options: .regularExpression)
        t = t.replacingOccurrences(of: #"(?<=\S)=(?=\S)"#, with: " = ", options: .regularExpression)
        t = t.replacingOccurrences(of: #"(?<=\S)= "#, with: " = ", options: .regularExpression)
        t = t.replacingOccurrences(of: #"(?<=[\p{L}\d€%)])(?=[−×÷])|(?<=[−×÷])(?=[\d(])"#, with: " ", options: .regularExpression)
        return t.replacingOccurrences(of: #"[ \t]{2,}"#, with: " ", options: .regularExpression)
    }
}

// MARK: - OCR (Apple Vision, en el propio Mac)

enum OCR {
    static func lines(_ img: CGImage) -> [String] {
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.usesLanguageCorrection = true
        req.recognitionLanguages = ["es-ES", "en-US"]
        try? VNImageRequestHandler(cgImage: img, options: [:]).perform([req])
        return (req.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    }
}

// MARK: - Secciones a partir de títulos y párrafos

enum DocItem {
    case heading(Int, String)
    case line(String)
}

enum Sections {
    /// Una sección por título (con su ruta: «Capítulo › Apartado»); si no hay títulos, trozos por párrafos.
    static func build(_ items: [DocItem]) -> [NormSection] {
        let heads = items.filter { if case .heading = $0 { return true } else { return false } }.count
        let lines = items.filter { if case .line = $0 { return true } else { return false } }.count
        if heads == 0 || heads > max(3, lines) {
            let text = items.map { switch $0 { case .heading(_, let t), .line(let t): return t } }.joined(separator: "\n")
            return Normalizer.byParagraphs(text)
        }
        var out: [NormSection] = []
        var stack: [(Int, String)] = []
        var body: [String] = []
        var title = ""
        func flush() {
            let b = body.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !b.isEmpty {
                let t = title.isEmpty ? Normalizer.firstLine(b) : title
                // Secciones muy largas: se parten (cada trozo conserva el título).
                for (k, part) in Normalizer.byParagraphs(b, size: 2400).enumerated() {
                    out.append(NormSection(n: out.count + 1, title: k == 0 ? t : "\(t) (\(k + 1))", body: part.body))
                }
            }
            body = []
        }
        for it in items {
            switch it {
            case .heading(let lvl, let t):
                flush()
                stack = stack.filter { $0.0 < lvl } + [(lvl, t)]
                title = stack.suffix(2).map(\.1).joined(separator: " › ")
                body = [stack.map(\.1).joined(separator: " › ")]
            case .line(let t):
                body.append(t)
            }
        }
        flush()
        // Fuera las secciones que solo traen el título (un título seguido directamente de un subtítulo).
        let full = out.filter { $0.body.contains("\n") }
        return (full.isEmpty ? out : full).enumerated().map { NormSection(n: $0.offset + 1, title: $0.element.title, body: $0.element.body) }
    }
}

// MARK: - Texto enriquecido (NSAttributedString: .doc, .rtf, .odt, .html)

enum RichText {
    static func sections(_ a: NSAttributedString) -> [NormSection] {
        struct Para { var text: String; var size: CGFloat; var bold: Bool; var cell: (ObjectIdentifier, Int, Int)?; var list: Bool }
        let ns = a.string as NSString
        var paras: [Para] = []
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: [.byParagraphs]) { sub, range, _, _ in
            let t = (sub ?? "").trimmingCharacters(in: .whitespaces)
            guard !t.isEmpty, range.length > 0 else { return }
            let font = a.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont
            var allBold = true
            a.enumerateAttribute(.font, in: range) { v, r, _ in
                let s = ns.substring(with: r).trimmingCharacters(in: .whitespaces)
                if !s.isEmpty, !((v as? NSFont)?.fontDescriptor.symbolicTraits.contains(.bold) ?? false) { allBold = false }
            }
            let style = a.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle
            var cell: (ObjectIdentifier, Int, Int)?
            if let tb = style?.textBlocks.last as? NSTextTableBlock {
                cell = (ObjectIdentifier(tb.table), tb.startingRow, tb.startingColumn)
            }
            paras.append(Para(text: t, size: font?.pointSize ?? 12, bold: allBold, cell: cell,
                              list: !(style?.textLists.isEmpty ?? true)))
        }
        // Tamaño del cuerpo: el más frecuente (por caracteres).
        var bySize: [CGFloat: Int] = [:]
        for p in paras where p.cell == nil { bySize[p.size.rounded(), default: 0] += p.text.count }
        let bodySize = bySize.max { $0.value < $1.value }?.key ?? 12
        func isHeading(_ p: Para) -> Bool {
            guard p.cell == nil, !p.list, p.text.count <= 120, !p.text.hasSuffix("."), !p.text.hasSuffix(",") else { return false }
            return p.size.rounded() >= bodySize * 1.15 || (p.bold && p.text.count <= 90 && p.size.rounded() >= bodySize)
        }
        let headSizes = Array(Set(paras.filter(isHeading).map { $0.size.rounded() })).sorted(by: >)
        var items: [DocItem] = []
        var row: [String] = [], rowKey: (ObjectIdentifier, Int)?
        func flushRow() {
            if !row.isEmpty { items.append(.line(row.joined(separator: " | "))) }
            row = []; rowKey = nil
        }
        for p in paras {
            if let c = p.cell {
                if let k = rowKey, k.0 != c.0 || k.1 != c.1 { flushRow() }
                rowKey = (c.0, c.1)
                row.append(p.text)
                continue
            }
            flushRow()
            if isHeading(p) {
                items.append(.heading((headSizes.firstIndex(of: p.size.rounded()) ?? 0) + 1, p.text))
            } else {
                items.append(.line(p.list && !p.text.hasPrefix("•") ? "• " + p.text : p.text))
            }
        }
        flushRow()
        return Sections.build(items)
    }
}

// MARK: - ZIP y XML de Office

enum Zip {
    /// Descomprime con /usr/bin/ditto en una carpeta temporal (la borra quien llama).
    static func extract(_ url: URL) throws -> URL {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("vistazo-zip-\(UUID().uuidString)")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-x", "-k", url.path, tmp.path]
        p.standardError = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else {
            try? FileManager.default.removeItem(at: tmp)
            throw NormError("No se pudo descomprimir (¿archivo dañado o protegido con contraseña?)")
        }
        return tmp
    }
}

extension XMLNode {
    /// Descendientes con ese nombre local (sin prefijo), en orden del documento.
    /// (Recorrido a mano: el XPath «.//» de XMLNode no se limita al subárbol del nodo.)
    func all(_ local: String) -> [XMLElement] {
        var out: [XMLElement] = []
        func visit(_ n: XMLNode) {
            for c in n.children ?? [] {
                if let e = c as? XMLElement {
                    if e.localName == local { out.append(e) }
                    visit(e)
                }
            }
        }
        visit(self)
        return out
    }

    /// Descendientes con cualquiera de esos nombres locales, en orden del documento.
    func all(in locals: Set<String>) -> [XMLElement] {
        var out: [XMLElement] = []
        func visit(_ n: XMLNode) {
            for c in n.children ?? [] {
                if let e = c as? XMLElement {
                    if locals.contains(e.localName ?? "") { out.append(e) }
                    visit(e)
                }
            }
        }
        visit(self)
        return out
    }

    func kids(_ local: String) -> [XMLElement] {
        (children ?? []).compactMap { $0 as? XMLElement }.filter { $0.localName == local }
    }

    func kid(_ local: String) -> XMLElement? { kids(local).first }
}

extension XMLElement {
    /// Atributo por nombre local; `rel: true` busca el del espacio de relaciones (r:id, r:embed).
    func attr(_ local: String, rel: Bool = false) -> String? {
        (attributes ?? []).first { a in
            let isRel = (a.uri ?? "").contains("officeDocument/2006/relationships") || (a.name ?? "").hasPrefix("r:")
            return a.localName == local && isRel == rel
        }?.stringValue
    }
}

enum Office {
    static func xml(_ url: URL) -> XMLDocument? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try? XMLDocument(contentsOf: url, options: [])
    }

    struct Rel { let type: String; let url: URL }

    static func rels(_ part: URL, root: URL) -> [String: Rel] {
        let f = part.deletingLastPathComponent().appendingPathComponent("_rels")
            .appendingPathComponent(part.lastPathComponent + ".rels")
        guard let d = xml(f) else { return [:] }
        var out: [String: Rel] = [:]
        for r in d.all("Relationship") {
            guard let id = r.attr("Id"), let t = r.attr("Target"), r.attr("TargetMode") != "External" else { continue }
            let target = t.removingPercentEncoding ?? t
            let u = target.hasPrefix("/") ? root.appendingPathComponent(String(target.dropFirst()))
                : part.deletingLastPathComponent().appendingPathComponent(target).standardizedFileURL
            out[id] = Rel(type: r.attr("Type") ?? "", url: u)
        }
        return out
    }

    /// Texto de un párrafo de DrawingML (a:p) o de Word (w:p): tramos, tabuladores y saltos.
    static func paraText(_ p: XMLElement) -> String {
        var s = ""
        for n in p.all(in: ["t", "tab", "br", "cr"]) {
            switch n.localName {
            case "t": s += n.stringValue ?? ""
            case "tab": s += "\t"
            default: s += " "
            }
        }
        return s.replacingOccurrences(of: #"[ \t]+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    // MARK: PPTX

    static func pptx(_ url: URL, progress: Normalizer.Progress) throws -> NormResult {
        let root = try Zip.extract(url)
        defer { try? FileManager.default.removeItem(at: root) }
        let presURL = root.appendingPathComponent("ppt/presentation.xml")
        guard let pres = xml(presURL) else { throw NormError("No parece una presentación de PowerPoint (.pptx)") }
        let prels = rels(presURL, root: root)
        let slideURLs = pres.all("sldId").compactMap { $0.attr("id", rel: true) }.compactMap { prels[$0]?.url }
        var r = NormResult(method: "PPTX", unit: "diapositiva")
        r.pages = slideURLs.count
        guard !slideURLs.isEmpty else { throw NormError("La presentación no tiene diapositivas") }

        struct Slide { var n: Int; var title: String; var lines: [String]; var notes: [String]; var images: [URL]; var hidden: Bool }
        var slides: [Slide] = []
        for (i, su) in slideURLs.enumerated() {
            guard let sd = xml(su), let rootEl = sd.rootElement() else { continue }
            let srels = rels(su, root: root)
            var title: [String] = [], lines: [String] = []
            func walk(_ el: XMLElement) {
                for c in (el.children ?? []).compactMap({ $0 as? XMLElement }) {
                    switch c.localName {
                    case "sp":
                        let ph = c.all("ph").first
                        let type = ph?.attr("type") ?? ""
                        if ["sldNum", "dt", "ftr", "hdr"].contains(type) { continue }
                        let isTitle = type == "title" || type == "ctrTitle"
                        let isBody = ph != nil && !isTitle && type != "subTitle"
                        guard let tx = c.kid("txBody") else { continue }
                        for p in tx.kids("p") {
                            let t = paraText(p)
                            guard !t.isEmpty else { continue }
                            if isTitle { title.append(t); continue }
                            let ppr = p.kid("pPr")
                            let noBullet = ppr?.kid("buNone") != nil
                            let bullet = ppr?.kid("buChar") != nil || ppr?.kid("buAutoNum") != nil || (isBody && !noBullet)
                            let lvl = Int(ppr?.attr("lvl") ?? "0") ?? 0
                            lines.append((bullet ? String(repeating: "  ", count: min(lvl, 3)) + "• " : "") + t)
                        }
                    case "graphicFrame":
                        for tbl in c.all("tbl") {
                            for tr in tbl.kids("tr") {
                                let cells = tr.kids("tc").map { tc in tc.all("p").map(paraText).filter { !$0.isEmpty }.joined(separator: " ") }
                                if cells.contains(where: { !$0.isEmpty }) { lines.append(cells.joined(separator: " | ")) }
                            }
                        }
                    case "grpSp":
                        walk(c)
                    default: break
                    }
                }
            }
            if let tree = rootEl.all("spTree").first { walk(tree) }
            var notes: [String] = []
            if let nrel = srels.values.first(where: { $0.type.hasSuffix("/notesSlide") }), let nd = xml(nrel.url) {
                for sp in nd.all("sp") where sp.all("ph").first?.attr("type") == "body" {
                    notes += sp.all("p").map(paraText).filter { !$0.isEmpty }
                }
            }
            let embeds = Set(rootEl.all("blip").compactMap { $0.attr("embed", rel: true) })
            let images = embeds.compactMap { srels[$0]?.url }.sorted { $0.path < $1.path }
            slides.append(Slide(n: i + 1, title: title.joined(separator: " "), lines: lines, notes: notes, images: images,
                                hidden: rootEl.attr("show") == "0"))
        }
        let rep = Normalizer.repeatedLines(slides.map { $0.lines })
        var secs: [NormSection] = []
        for (k, var s) in slides.enumerated() {
            s.lines = s.lines.filter { !rep.contains($0.trimmingCharacters(in: .whitespaces)) }
            if s.lines.joined().count < 40, !s.images.isEmpty {
                var o: [String] = []
                for img in s.images {
                    guard let src = CGImageSourceCreateWithURL(img as CFURL, nil),
                          let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { continue }
                    o += OCR.lines(cg).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                }
                if !o.isEmpty { s.lines += o; r.ocrPages.append(s.n) }
            }
            progress(Double(k + 1) / Double(slides.count))
            var body = (s.title.isEmpty ? [] : [s.title]) + s.lines
            if !s.notes.isEmpty { body.append("Notas: " + s.notes.joined(separator: " ")) }
            guard !body.isEmpty else { continue }
            let title = s.title.isEmpty ? (s.lines.first ?? "") : s.title
            secs.append(NormSection(n: s.n, title: title, body: Normalizer.joinHyphens(body.joined(separator: "\n"))))
        }
        let hidden = slides.filter(\.hidden).map { String($0.n) }
        if !hidden.isEmpty { r.notes.append("Diapositivas ocultas incluidas: " + hidden.joined(separator: ", ")) }
        if !rep.isEmpty { r.notes.append("Pies repetidos quitados: \(rep.count)") }
        if !r.ocrPages.isEmpty { r.method += " + OCR" }
        r.pendingSections = secs
        return r
    }

    // MARK: DOCX

    static func docx(_ url: URL) throws -> NormResult {
        let root = try Zip.extract(url)
        defer { try? FileManager.default.removeItem(at: root) }
        guard let d = xml(root.appendingPathComponent("word/document.xml")), let body = d.rootElement()?.all("body").first else {
            throw NormError("No parece un documento de Word (.docx)")
        }
        // Estilos: id → nivel de título (Heading 1 / Título 1 / outlineLvl).
        var styleLevel: [String: Int] = [:]
        var listStyles: Set<String> = []
        if let st = xml(root.appendingPathComponent("word/styles.xml")) {
            for s in st.all("style") where s.attr("type") == "paragraph" {
                guard let id = s.attr("styleId") else { continue }
                if s.kid("pPr")?.kid("numPr") != nil { listStyles.insert(id) }
                let name = (s.kid("name")?.attr("val") ?? id).lowercased()
                if let lv = s.kid("pPr")?.kid("outlineLvl")?.attr("val"), let n = Int(lv), n < 9 { styleLevel[id] = n + 1; continue }
                if let m = name.range(of: #"^(heading|título|titulo|encabezado)\s*(\d)$"#, options: .regularExpression) {
                    styleLevel[id] = Int(String(name[m].last!)) ?? 1
                } else if name == "title" || name == "título" || name == "titulo" {
                    styleLevel[id] = 1
                }
            }
        }
        var items: [DocItem] = []
        var boldShort: [Int] = []   // índices de párrafos cortos en negrita (por si no hay estilos de título)
        func para(_ p: XMLElement) {
            let t = paraText(p)
            guard !t.isEmpty else { return }
            let ppr = p.kid("pPr")
            if let sid = ppr?.kid("pStyle")?.attr("val"), let lv = styleLevel[sid] {
                items.append(.heading(lv, t)); return
            }
            if let lv = ppr?.kid("outlineLvl")?.attr("val"), let n = Int(lv), n < 9 { items.append(.heading(n + 1, t)); return }
            let runs = p.kids("r").filter { !paraText($0).isEmpty }
            let bold = !runs.isEmpty && runs.allSatisfy { r in
                guard let b = r.kid("rPr")?.kid("b") else { return false }
                return !["0", "false"].contains(b.attr("val") ?? "1")
            }
            if bold, t.count <= 90, !t.hasSuffix(".") { boldShort.append(items.count) }
            let isList = ppr?.kid("numPr") != nil || listStyles.contains(ppr?.kid("pStyle")?.attr("val") ?? "")
            items.append(.line(isList ? "• " + t : t))
        }
        func walk(_ el: XMLElement) {
            for c in (el.children ?? []).compactMap({ $0 as? XMLElement }) {
                switch c.localName {
                case "p": para(c)
                case "tbl":
                    for tr in c.kids("tr") {
                        let cells = tr.kids("tc").map { $0.all("p").map(paraText).filter { !$0.isEmpty }.joined(separator: " ") }
                        if cells.contains(where: { !$0.isEmpty }) { items.append(.line(cells.joined(separator: " | "))) }
                    }
                case "sdt": if let sc = c.kid("sdtContent") { walk(sc) }
                default: break
                }
            }
        }
        walk(body)
        let hasHeadings = items.contains { if case .heading = $0 { return true } else { return false } }
        if !hasHeadings {
            for i in boldShort { if case .line(let t) = items[i] { items[i] = .heading(1, t) } }
        }
        var r = NormResult(method: "DOCX" + (hasHeadings ? " (estilos de título)" : boldShort.isEmpty ? "" : " (títulos en negrita)"),
                           unit: "sección")
        let secs = Sections.build(items)
        r.pages = secs.count
        r.pendingSections = secs
        return r
    }

    // MARK: XLSX (cada hoja como tabla de texto)

    static func xlsx(_ url: URL) throws -> NormResult {
        let root = try Zip.extract(url)
        defer { try? FileManager.default.removeItem(at: root) }
        let wbURL = root.appendingPathComponent("xl/workbook.xml")
        guard let wb = xml(wbURL) else { throw NormError("No parece un libro de Excel (.xlsx)") }
        let wrels = rels(wbURL, root: root)
        let shared = xml(root.appendingPathComponent("xl/sharedStrings.xml"))?.all("si").map { si in
            si.all("t").map { $0.stringValue ?? "" }.joined()
        } ?? []
        var r = NormResult(method: "XLSX", unit: "hoja")
        var secs: [NormSection] = []
        var truncated: [String] = []
        for (k, sh) in wb.all("sheet").enumerated() where sh.attr("state") != "hidden" {
            let name = sh.attr("name") ?? "Hoja \(k + 1)"
            guard let rid = sh.attr("id", rel: true), let su = wrels[rid]?.url, let sd = xml(su) else { continue }
            var rows: [String] = []
            for row in sd.all("row") {
                if rows.count >= 3000 { truncated.append(name); break }
                let vals: [String] = row.kids("c").map { c in
                    let v = c.kid("v")?.stringValue ?? ""
                    switch c.attr("t") {
                    case "s": return Int(v).flatMap { $0 < shared.count ? shared[$0] : nil } ?? ""
                    case "inlineStr": return c.all("t").map { $0.stringValue ?? "" }.joined()
                    case "b": return v == "1" ? "VERDADERO" : "FALSO"
                    default: return v
                    }
                }.map { $0.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces) }
                if vals.contains(where: { !$0.isEmpty }) { rows.append(vals.filter { !$0.isEmpty }.joined(separator: " | ")) }
            }
            guard !rows.isEmpty else { continue }
            secs.append(NormSection(n: k + 1, title: name, body: ([name] + rows).joined(separator: "\n")))
        }
        r.pages = secs.count
        if !truncated.isEmpty { r.warnings.append("Hojas recortadas a 3.000 filas: " + truncated.joined(separator: ", ")) }
        r.pendingSections = secs
        return r
    }
}
