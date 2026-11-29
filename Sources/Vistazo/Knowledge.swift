import AppKit
import Foundation
import PDFKit
import UniformTypeIdentifiers
import Vision

/// Base de conocimiento local (~/.config/vistazo/conocimiento): PDF, Word, RTF, Markdown o texto.
/// Se trocea por secciones (cada "## " o cada página de PDF) y se indexa con BM25. En cada pregunta, el texto de la
/// pantalla se lee en el propio Mac (OCR de Apple Vision) y solo los extractos más relevantes viajan con la captura.
/// Si la base es pequeña, va entera y no hace falta OCR.
struct KBChunk: Sendable {
    let source: String
    let text: String
    let len: Int
}

struct KBIndex: Sendable {
    var chunks: [KBChunk] = []
    var postings: [String: [(Int, Int)]] = [:]   // término → [(fragmento, frecuencia)]
    var avgLen = 1.0
    var files = 0
    var chars = 0
}

struct KBContext: Sendable {
    let block: String
    let count: Int
    let ocrMs: Int
    let mode: String   // "todo" | "búsqueda"
    var sources: [String] = []
}

@MainActor
final class Knowledge {
    static let shared = Knowledge()
    private(set) var index = KBIndex()
    private(set) var loading = false
    nonisolated static let exts: Set<String> = ["md", "markdown", "txt", "text", "pdf", "docx", "doc", "rtf", "odt", "html", "htm"]

    var summary: String {
        if loading { return "Cargando…" }
        if index.chunks.isEmpty { return "Vacía: añade PDF, Word o texto" }
        let d = index.files == 1 ? "1 documento" : "\(index.files) documentos"
        return "\(d) · \(index.chunks.count) fragmentos"
    }

    // MARK: Carga

    func reload(then done: (() -> Void)? = nil) {
        loading = true
        let dir = Paths.kb
        Task.detached(priority: .utility) {
            let t0 = Date()
            let idx = Knowledge.build(dir: dir)
            await MainActor.run {
                self.index = idx
                self.loading = false
                Log.w("conocimiento: \(idx.files) documentos, \(idx.chunks.count) fragmentos, \(idx.chars / 1000)k car. "
                      + "(\(Int(Date().timeIntervalSince(t0) * 1000)) ms)")
                done?()
            }
        }
    }

    /// Primera vez con una app que trae temario dentro (Resources/conocimiento-inicial): lo copia a la carpeta.
    func seedFromBundle() {
        let fm = FileManager.default
        guard let seed = Bundle.main.resourceURL?.appendingPathComponent("conocimiento-inicial"),
              let files = try? fm.contentsOfDirectory(at: seed, includingPropertiesForKeys: nil),
              !files.isEmpty else { return }
        let existing = ((try? fm.contentsOfDirectory(atPath: Paths.kb.path)) ?? []).filter { !$0.hasPrefix(".") }
        guard existing.isEmpty else { return }
        var n = 0
        for f in files where Knowledge.exts.contains(f.pathExtension.lowercased()) {
            if (try? fm.copyItem(at: f, to: Paths.kb.appendingPathComponent(f.lastPathComponent))) != nil { n += 1 }
        }
        Log.w("conocimiento: \(n) documentos copiados de la app (primera vez)")
    }

    /// Copia a la carpeta lo elegido en "Añadir documentos…": archivos sueltos, carpetas o .zip.
    func importItems(_ urls: [URL]) -> Int {
        let fm = FileManager.default
        var n = 0
        func take(_ u: URL) {
            let ext = u.pathExtension.lowercased()
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: u.path, isDirectory: &isDir) else { return }
            if isDir.boolValue {
                let items = (try? fm.contentsOfDirectory(at: u, includingPropertiesForKeys: nil,
                                                         options: [.skipsHiddenFiles])) ?? []
                items.forEach(take)
            } else if ext == "zip" {
                let tmp = fm.temporaryDirectory.appendingPathComponent("vistazo-kb-\(UUID().uuidString)")
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                p.arguments = ["-x", "-k", u.path, tmp.path]
                try? p.run()
                p.waitUntilExit()
                take(tmp)
                try? fm.removeItem(at: tmp)
            } else if Knowledge.exts.contains(ext), !u.lastPathComponent.hasPrefix(".") {
                let dst = Paths.kb.appendingPathComponent(u.lastPathComponent)
                try? fm.removeItem(at: dst)
                if (try? fm.copyItem(at: u, to: dst)) != nil { n += 1 }
            }
        }
        urls.forEach(take)
        return n
    }

    // MARK: Consulta

    /// Extractos para la pregunta de la captura (nil si no hay base o está desactivada).
    func context(for jpeg: Data) async -> KBContext? {
        let s = Settings.shared
        let idx = index
        guard s.kbEnabled, !idx.chunks.isEmpty else { return nil }
        let topK = max(1, s.kbTopK), maxChars = max(1000, s.kbMaxChars), fullMax = s.kbFullMax
        return await Task.detached(priority: .userInitiated) { () -> KBContext? in
            if idx.chars <= fullMax {
                return KBContext(block: Knowledge.format(idx.chunks), count: idx.chunks.count, ocrMs: 0, mode: "todo")
            }
            let t0 = Date()
            let screenText = Knowledge.ocr(jpeg)
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            guard screenText.count >= 12 else { return nil }
            let hits = Knowledge.search(idx, query: screenText, topK: topK, maxChars: maxChars)
            guard !hits.isEmpty else { return nil }
            return KBContext(block: Knowledge.format(hits), count: hits.count, ocrMs: ms, mode: "búsqueda",
                             sources: hits.map { String($0.source.prefix(40)) })
        }.value
    }

    nonisolated static func format(_ chunks: [KBChunk]) -> String {
        var s = "Extractos de la base de conocimiento del usuario (su temario). Si responden a la pregunta, "
            + "básate en ellos aunque difieran de lo que sabes; si no son relevantes, ignóralos.\n"
        for c in chunks { s += "\n[\(c.source)]\n\(c.text)\n" }
        return s + "---\n"
    }

    // MARK: OCR (Apple Vision, en el propio Mac)

    nonisolated static func ocr(_ jpeg: Data) -> String {
        guard let src = CGImageSourceCreateWithData(jpeg as CFData, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return "" }
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.usesLanguageCorrection = true
        req.recognitionLanguages = ["es-ES", "en-US"]
        try? VNImageRequestHandler(cgImage: img, options: [:]).perform([req])
        return (req.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    // MARK: Índice

    nonisolated static func build(dir: URL) -> KBIndex {
        let fm = FileManager.default
        let files = ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? [])
            .filter { exts.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        var idx = KBIndex()
        var chunks: [KBChunk] = []
        for f in files {
            let cs = chunksOf(f)
            if !cs.isEmpty { idx.files += 1 }
            chunks += cs
        }
        var total = 0
        for (i, c) in chunks.enumerated() {
            var tf: [String: Int] = [:]
            for t in tokens(c.source + " " + c.text) { tf[t, default: 0] += 1 }
            for (t, n) in tf { idx.postings[t, default: []].append((i, n)) }
            total += c.len
            idx.chars += c.text.count
        }
        idx.chunks = chunks
        idx.avgLen = chunks.isEmpty ? 1 : max(1, Double(total) / Double(chunks.count))
        return idx
    }

    nonisolated static func search(_ idx: KBIndex, query: String, topK: Int, maxChars: Int) -> [KBChunk] {
        let n = Double(idx.chunks.count)
        let k1 = 1.2, b = 0.75
        var score = [Double](repeating: 0, count: idx.chunks.count)
        for t in Set(tokens(query)) {
            guard let post = idx.postings[t] else { continue }
            let df = Double(post.count)
            let idf = log(1 + (n - df + 0.5) / (df + 0.5))
            for (ci, tf) in post {
                let dl = Double(idx.chunks[ci].len)
                let f = Double(tf)
                score[ci] += idf * f * (k1 + 1) / (f + k1 * (1 - b + b * dl / idx.avgLen))
            }
        }
        let ranked = score.indices.filter { score[$0] > 0 }.sorted { score[$0] > score[$1] }
        guard let best = ranked.first.map({ score[$0] }) else { return [] }
        var out: [KBChunk] = [], used = 0
        for i in ranked.prefix(topK * 2) where out.count < topK && score[i] >= best * 0.3 {
            let c = idx.chunks[i]
            if used + c.text.count > maxChars && !out.isEmpty { continue }
            if out.contains(where: { $0.text == c.text }) { continue }
            out.append(c)
            used += c.text.count
        }
        return out
    }

    // MARK: Lectura y troceo

    nonisolated static func chunksOf(_ url: URL) -> [KBChunk] {
        let ext = url.pathExtension.lowercased()
        let stem = url.deletingPathExtension().lastPathComponent
        if ext == "pdf" {
            guard let doc = PDFDocument(url: url) else { return [] }
            var pages: [String] = []
            for i in 0..<doc.pageCount { pages.append(doc.page(at: i)?.string ?? "") }
            let doubled = mathIsDoubled(pages.joined())
            var out: [KBChunk] = []
            for (i, p) in pages.enumerated() {
                let t = clean(fixMath(p, doubled: doubled))
                if t.count >= 20 { out += split(source: "\(stem) · página \(i + 1)", text: t) }
            }
            return out
        }
        var text: String
        if ["md", "markdown", "txt", "text"].contains(ext) {
            text = (try? String(contentsOf: url, encoding: .utf8)) ?? (try? String(contentsOf: url, encoding: .isoLatin1)) ?? ""
        } else {
            text = (try? NSAttributedString(url: url, options: [:], documentAttributes: nil))?.string ?? ""
        }
        text = text.replacingOccurrences(of: "\r\n", with: "\n")
        // Secciones por títulos markdown; si no hay, por párrafos.
        var out: [KBChunk] = []
        var title = "", body: [String] = []
        func flush() {
            let t = clean(body.joined(separator: "\n"))
            if t.count >= 20 {
                let src = title.isEmpty ? stem : (title.contains(stem) ? title : "\(stem) · \(title)")
                out += split(source: src, text: t)
            }
            body = []
        }
        var hasHeadings = false
        for line in text.components(separatedBy: "\n") {
            if let r = line.range(of: #"^#{1,3}\s+"#, options: .regularExpression) {
                hasHeadings = true
                flush()
                title = String(line[r.upperBound...]).trimmingCharacters(in: .whitespaces)
            } else {
                body.append(line)
            }
        }
        flush()
        if !hasHeadings, out.count == 1 { return split(source: stem, text: out[0].text) }
        return out
    }

    /// Parte una sección larga por párrafos en trozos de ~1.200 caracteres.
    nonisolated static func split(source: String, text: String, size: Int = 1200) -> [KBChunk] {
        guard text.count > size * 2 else { return [KBChunk(source: source, text: text, len: tokens(text).count + 1)] }
        var out: [KBChunk] = [], cur = "", part = 1
        let paras = text.components(separatedBy: "\n")
        for p in paras {
            if cur.count + p.count > size, !cur.isEmpty {
                out.append(KBChunk(source: "\(source) (\(part))", text: cur, len: tokens(cur).count + 1))
                part += 1
                cur = ""
            }
            cur += (cur.isEmpty ? "" : "\n") + p
        }
        if !cur.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            out.append(KBChunk(source: "\(source) (\(part))", text: cur, len: tokens(cur).count + 1))
        }
        return out
    }

    nonisolated static func clean(_ s: String) -> String {
        s.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    /// Ecuaciones de PowerPoint (Cambria Math): cada carácter llega duplicado ("𝟑𝟑" = 3). Si en el documento todos
    /// los tramos de letras matemáticas vienen a pares, se colapsan; y se pasan a caracteres normales.
    nonisolated static func mathIsDoubled(_ s: String) -> Bool {
        var runs = 0, even = 0, prev: UInt32 = 0, len = 0
        for u in s.unicodeScalars {
            let isMath = (0x1D400...0x1D7FF).contains(u.value)
            if isMath && u.value == prev { len += 1; continue }
            if len > 0 { runs += 1; if len % 2 == 0 { even += 1 } }
            prev = isMath ? u.value : 0
            len = isMath ? 1 : 0
        }
        if len > 0 { runs += 1; if len % 2 == 0 { even += 1 } }
        return runs >= 3 && Double(even) / Double(runs) >= 0.9
    }

    nonisolated static func fixMath(_ s: String, doubled: Bool) -> String {
        var out = String.UnicodeScalarView()
        var skipNext = false
        let scalars = Array(s.unicodeScalars)
        for (i, u) in scalars.enumerated() {
            if skipNext { skipNext = false; continue }
            guard (0x1D400...0x1D7FF).contains(u.value) else { out.append(u); continue }
            if doubled, i + 1 < scalars.count, scalars[i + 1] == u { skipNext = true }
            out.append(contentsOf: String(u).precomposedStringWithCompatibilityMapping.unicodeScalars)
        }
        return String(out)
    }

    // MARK: Términos (minúsculas, sin tildes, sin palabras vacías, raíz ligera)

    nonisolated static let stop: Set<String> = [
        "de", "la", "que", "el", "en", "y", "a", "los", "se", "del", "las", "un", "por", "con", "no", "una", "su", "para",
        "es", "al", "lo", "como", "mas", "o", "pero", "sus", "le", "ya", "entre", "cuando", "todo", "esta", "ser", "son",
        "dos", "tambien", "fue", "habia", "era", "muy", "hasta", "desde", "esta", "mi", "porque", "que", "solo", "han",
        "hay", "vez", "puede", "todos", "asi", "nos", "ni", "parte", "tiene", "uno", "donde", "bien", "mismo", "ese",
        "ahora", "cada", "e", "otro", "otros", "aunque", "esa", "eso", "hace", "otra", "tan", "durante", "siempre",
        "tanto", "ella", "si", "menos", "antes", "este", "estos", "estas", "les", "ante", "sobre", "sin", "segun", "u",
        "cual", "cuales", "quien", "the", "of", "and", "to", "in", "is", "for", "on", "that", "with", "as", "by", "an",
        "be", "are", "or", "it", "at", "from", "this", "which", "what",
    ]

    nonisolated static func tokens(_ s: String) -> [String] {
        let f = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
        var out: [String] = []
        for raw in f.split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
            var w = String(raw)
            guard w.count >= 2 || w.first?.isNumber == true, !stop.contains(w) else { continue }
            if w.first?.isLetter == true {
                if w.count > 3, w.hasSuffix("s") { w.removeLast() }
                if w.count > 4, let l = w.last, "aeo".contains(l) { w.removeLast() }
            }
            out.append(w)
        }
        return out
    }
}
