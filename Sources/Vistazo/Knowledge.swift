import AppKit
import Combine
import CryptoKit
import Foundation
import Vision

/// Base de conocimiento local (~/.config/vistazo/conocimiento), organizada en colecciones (una subcarpeta por tema).
/// Cada colección guarda sus documentos originales y, en `.normalizado/`, un Markdown por documento (una sección por
/// diapositiva, página o apartado) y un manifiesto para no rehacer lo que no cambió. Se indexan con BM25 solo las
/// colecciones activas. En cada pregunta, el texto de la pantalla se lee en el propio Mac (OCR de Apple Vision) y solo
/// los extractos más relevantes viajan con la captura. Si la base es pequeña, va entera y no hace falta OCR.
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

enum KBDocState: String, Codable, Sendable { case ready, processing, warning, error }

struct KBDoc: Identifiable, Sendable, Hashable {
    var id: String { file }
    let file: String
    let name: String
    let url: URL
    var state: KBDocState
    var detail: String
    var sections = 0
    var unit = "sección"
    var chunks = 0
    var method = ""
    var warnings: [String] = []
    var md: URL?
}

struct KBCollectionInfo: Identifiable, Sendable, Hashable {
    var id: String { name }
    let name: String
    let url: URL
    var enabled: Bool
    var docs: [KBDoc]
    var chunks = 0
}

struct KBManifestEntry: Codable, Sendable {
    var origen: String
    var nombre: String
    var tamano: Int64
    var fecha: Date
    var hash: String
    var md: String
    var paginas = 0
    var secciones = 0
    var unidad = "sección"
    var metodo = ""
    var ocr: [Int] = []
    var avisos: [String] = []
    var notas: [String] = []
    var error: String?
    var ms = 0
    var version = Normalizer.version
    var normalizado = Date()
}

struct KBManifest: Codable, Sendable {
    var version = 1
    var documentos: [String: KBManifestEntry] = [:]
}

extension Settings {
    /// Colecciones desactivadas (por nombre). Las nuevas nacen activas.
    var kbDisabledCollections: [String] {
        get { raw["kbColeccionesInactivas"] as? [String] ?? [] }
        set { raw["kbColeccionesInactivas"] = newValue }
    }
}

@MainActor
final class Knowledge: ObservableObject {
    static let shared = Knowledge()
    nonisolated static let defaultCollection = "General"
    nonisolated static let seedCollection = "Temario"
    nonisolated static var exts: Set<String> { Normalizer.exts }

    @Published private(set) var collections: [KBCollectionInfo] = []
    @Published private(set) var loading = false
    @Published private(set) var busyDoc: String?      // "colección/archivo" que se está normalizando
    @Published private(set) var busyFraction = 0.0
    private(set) var index = KBIndex()
    private var again = false
    private var waiting: [() -> Void] = []

    var summary: String {
        if loading && index.chunks.isEmpty { return "Cargando…" }
        if index.chunks.isEmpty {
            return collections.contains(where: { !$0.docs.isEmpty }) ? "Sin colecciones activas" : "Vacía: añade PDF, Word o texto"
        }
        let d = index.files == 1 ? "1 documento" : "\(index.files) documentos"
        return "\(d) · " + KBStore.plural("fragmento", index.chunks.count)
    }

    // MARK: Carga

    func reload(then done: (() -> Void)? = nil) {
        if let done { waiting.append(done) }
        if loading { again = true; return }
        loading = true
        let root = Paths.kb
        let off = Set(Settings.shared.kbDisabledCollections)
        let seeds = Knowledge.seedNames(Knowledge.bundleSeed)
        Task.detached(priority: .utility) {
            let t0 = Date()
            KBStore.migrate(root: root, seedNames: seeds)
            let quick = KBStore.scan(root: root, disabled: off, dryRun: true)
            await MainActor.run { self.collections = Knowledge.merge(quick, counts: self.collections) }
            let cols = KBStore.scan(root: root, disabled: off, dryRun: false) { key, f in
                Task { @MainActor in
                    guard self.loading else { return }
                    self.busyDoc = key
                    self.busyFraction = f
                }
            }
            let (idx, done) = KBStore.buildIndex(cols)
            await MainActor.run {
                self.index = idx
                self.collections = done
                self.loading = false
                self.busyDoc = nil
                Log.w("conocimiento: \(done.count) colecciones, \(idx.files) documentos activos, \(idx.chunks.count) fragmentos, "
                      + "\(idx.chars / 1000)k car. (\(Int(Date().timeIntervalSince(t0) * 1000)) ms)")
                let cbs = self.waiting
                self.waiting = []
                if self.again { self.again = false; self.reload() }
                cbs.forEach { $0() }
            }
        }
    }

    /// Conserva los fragmentos ya contados mientras llega el recuento nuevo (para que la lista no parpadee).
    nonisolated static func merge(_ quick: [KBCollectionInfo], counts old: [KBCollectionInfo]) -> [KBCollectionInfo] {
        quick.map { c in
            var c = c
            if let o = old.first(where: { $0.name == c.name }) {
                c.chunks = o.chunks
                c.docs = c.docs.map { d in
                    var d = d
                    d.chunks = o.docs.first { $0.file == d.file }?.chunks ?? 0
                    return d
                }
            }
            return c
        }
    }

    /// Tras cualquier cambio desde Ajustes: guarda, recarga el índice y avisa al resto de la app.
    func changed() {
        Settings.shared.save()
        reload()
        NotificationCenter.default.post(name: .vistazoSettingsChanged, object: nil)
    }

    /// Solo para pintar la pestaña con datos de ejemplo (`--render-knowledge`).
    private(set) var previewSummary: String?

    func preview(_ cols: [KBCollectionInfo], busy: String? = nil, fraction: Double = 0) {
        collections = cols
        let active = cols.filter(\.enabled)
        previewSummary = KBStore.plural("documento", active.flatMap(\.docs).count) + " · "
            + KBStore.plural("fragmento", active.map(\.chunks).reduce(0, +))
        busyDoc = busy
        busyFraction = fraction
    }

    // MARK: Temario que trae la app

    nonisolated static var bundleSeed: URL? { Bundle.main.resourceURL?.appendingPathComponent("conocimiento-inicial") }

    nonisolated static func seedNames(_ dir: URL?) -> Set<String> {
        guard let dir else { return [] }
        return Set(((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { !$0.hasPrefix(".") })
    }

    /// Lo que trae la app en Resources/conocimiento-inicial va a la colección «Temario» (una vez por cada juego de
    /// archivos). Antes, los documentos sueltos de la raíz pasan a «General» (o a «Temario» si son los del paquete).
    func seedFromBundle() { seed(from: Knowledge.bundleSeed) }

    @discardableResult
    func seed(from dir: URL?) -> Int {
        let fm = FileManager.default
        let names = Knowledge.seedNames(dir)
        let moved = KBStore.migrate(root: Paths.kb, seedNames: names)
        if moved > 0 { Log.w("conocimiento: \(moved) documentos sueltos movidos a colecciones") }
        guard let dir, !names.isEmpty else { return 0 }
        let marker = names.sorted().joined(separator: "|")
        let s = Settings.shared
        guard s.raw["kbSemilla"] as? String != marker else { return 0 }
        let existing = Set(KBStore.collectionDirs(Paths.kb).flatMap { KBStore.docFiles($0).map(\.lastPathComponent) })
        let dest = Paths.kb.appendingPathComponent(Knowledge.seedCollection)
        try? fm.createDirectory(at: dest, withIntermediateDirectories: true)
        var n = 0
        for f in names.sorted() where !existing.contains(f) && Normalizer.exts.contains((f as NSString).pathExtension.lowercased()) {
            if (try? fm.copyItem(at: dir.appendingPathComponent(f), to: dest.appendingPathComponent(f))) != nil { n += 1 }
        }
        s.raw["kbSemilla"] = marker
        s.save()
        Log.w("conocimiento: \(n) documentos copiados de la app a «\(Knowledge.seedCollection)»")
        return n
    }

    // MARK: Colecciones

    nonisolated static func cleanName(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while t.hasPrefix(".") { t.removeFirst() }
        return String(t.prefix(60))
    }

    /// Crea una colección (devuelve su nombre final, sin pisar otra).
    @discardableResult
    func createCollection(_ name: String) -> String? {
        let base = Knowledge.cleanName(name)
        guard !base.isEmpty else { return nil }
        let url = KBStore.unique(Paths.kb.appendingPathComponent(base))
        guard (try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)) != nil else { return nil }
        changed()
        return url.lastPathComponent
    }

    @discardableResult
    func renameCollection(_ old: String, to new: String) -> Bool {
        let n = Knowledge.cleanName(new)
        guard !n.isEmpty, n != old else { return false }
        let src = Paths.kb.appendingPathComponent(old), dst = Paths.kb.appendingPathComponent(n)
        guard !FileManager.default.fileExists(atPath: dst.path),
              (try? FileManager.default.moveItem(at: src, to: dst)) != nil else { return false }
        let s = Settings.shared
        if s.kbDisabledCollections.contains(old) { s.kbDisabledCollections = s.kbDisabledCollections.filter { $0 != old } + [n] }
        changed()
        return true
    }

    /// A la papelera, con todo lo que tenga dentro.
    func deleteCollection(_ name: String) {
        let url = Paths.kb.appendingPathComponent(name)
        try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
        let s = Settings.shared
        s.kbDisabledCollections = s.kbDisabledCollections.filter { $0 != name }
        changed()
    }

    func setEnabled(_ name: String, _ on: Bool) {
        let s = Settings.shared
        var off = Set(s.kbDisabledCollections)
        if on { off.remove(name) } else { off.insert(name) }
        s.kbDisabledCollections = off.sorted()
        if let i = collections.firstIndex(where: { $0.name == name }) { collections[i].enabled = on }
        changed()
    }

    func removeDocument(_ doc: KBDoc) {
        try? FileManager.default.trashItem(at: doc.url, resultingItemURL: nil)
        if let md = doc.md { try? FileManager.default.removeItem(at: md) }
        changed()
    }

    /// Copia a la colección (por defecto «General») lo elegido: archivos sueltos, carpetas o .zip.
    func importItems(_ urls: [URL]) -> Int { importItems(urls, into: Knowledge.defaultCollection) }

    func importItems(_ urls: [URL], into collection: String) -> Int {
        KBStore.importItems(urls, into: Paths.kb.appendingPathComponent(Knowledge.cleanName(collection)))
    }

    // MARK: Consulta

    /// Extractos para la pregunta de la captura (nil si no hay base o está desactivada).
    func context(for jpeg: Data) async -> KBContext? {
        let s = Settings.shared
        let idx = index
        guard s.kbEnabled, !idx.chunks.isEmpty else { return nil }
        let topK = max(1, s.kbTopK), maxChars = max(1000, s.kbMaxChars), fullMax = s.kbFullMax
        return await Task.detached(priority: .userInitiated) { () -> KBContext? in
            Knowledge.contextNow(idx, jpeg: jpeg, topK: topK, maxChars: maxChars, fullMax: fullMax)
        }.value
    }

    /// El cálculo de `context(for:)` sin estado compartido (también lo usa `--ask … kb`).
    nonisolated static func contextNow(_ idx: KBIndex, jpeg: Data, topK: Int, maxChars: Int, fullMax: Int) -> KBContext? {
        guard !idx.chunks.isEmpty else { return nil }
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
    }

    /// «Probar búsqueda» de Ajustes: lo que se mandaría para un texto, con puntuación.
    func test(_ query: String) -> [(KBChunk, Double)] {
        let s = Settings.shared
        return Knowledge.scored(index, query: query, topK: max(1, s.kbTopK), maxChars: max(1000, s.kbMaxChars))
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
        return OCR.lines(img).joined(separator: "\n")
    }

    // MARK: Índice

    nonisolated static func index(of chunks: [KBChunk], files: Int) -> KBIndex {
        var idx = KBIndex()
        idx.files = files
        var total = 0
        for (i, c) in chunks.enumerated() {
            var tf: [String: Int] = [:]
            // El título de la sección (sin «documento · diapositiva N») pesa el doble.
            let title = c.source.components(separatedBy: " · ").last ?? ""
            for t in tokens(c.text + " " + title + " " + c.source) { tf[t, default: 0] += 1 }
            for (t, n) in tf { idx.postings[t, default: []].append((i, n)) }
            total += c.len
            idx.chars += c.text.count
        }
        idx.chunks = chunks
        idx.avgLen = chunks.isEmpty ? 1 : max(1, Double(total) / Double(chunks.count))
        return idx
    }

    nonisolated static func search(_ idx: KBIndex, query: String, topK: Int, maxChars: Int) -> [KBChunk] {
        scored(idx, query: query, topK: topK, maxChars: maxChars).map(\.0)
    }

    nonisolated static func scored(_ idx: KBIndex, query: String, topK: Int, maxChars: Int) -> [(KBChunk, Double)] {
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
        var out: [(KBChunk, Double)] = [], used = 0
        for i in ranked.prefix(topK * 2) where out.count < topK && score[i] >= best * 0.3 {
            let c = idx.chunks[i]
            if used + c.text.count > maxChars && !out.isEmpty { continue }
            if out.contains(where: { $0.0.text == c.text }) { continue }
            out.append((c, score[i]))
            used += c.text.count
        }
        return out
    }

    // MARK: Troceo del Markdown normalizado

    /// Una sección por cada «## » (o «# »/«### »); sin títulos, por párrafos. `name` es el nombre del documento.
    nonisolated static func chunksOf(_ url: URL, name: String? = nil) -> [KBChunk] {
        let stem = name ?? url.deletingPathExtension().lastPathComponent
        let text = Normalizer.readText(url).replacingOccurrences(of: "\r\n", with: "\n")
        return chunksOf(text: text, name: stem)
    }

    nonisolated static func chunksOf(text: String, name stem: String) -> [KBChunk] {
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
        for p in text.components(separatedBy: "\n") {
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

    /// Compatibilidad: ver `Math` en NormalizerFormats.swift.
    nonisolated static func mathIsDoubled(_ s: String) -> Bool { Math.isDoubled(s) }
    nonisolated static func fixMath(_ s: String, doubled: Bool) -> String { Math.fix(s, doubled: doubled) }

    // MARK: Términos (minúsculas, sin tildes, sin palabras vacías, raíz ligera)

    nonisolated static let stop: Set<String> = [
        "de", "la", "que", "el", "en", "y", "a", "los", "se", "del", "las", "un", "por", "con", "no", "una", "su", "para",
        "es", "al", "lo", "como", "mas", "o", "pero", "sus", "le", "ya", "entre", "cuando", "todo", "esta", "ser", "son",
        "dos", "tambien", "fue", "habia", "era", "muy", "hasta", "desde", "mi", "porque", "solo", "han",
        "hay", "vez", "puede", "todos", "asi", "nos", "ni", "parte", "tiene", "uno", "donde", "bien", "mismo", "ese",
        "ahora", "cada", "e", "otro", "otros", "aunque", "esa", "eso", "hace", "otra", "tan", "durante", "siempre",
        "tanto", "ella", "si", "menos", "antes", "este", "estos", "estas", "les", "ante", "sobre", "sin", "segun", "u",
        "cual", "cuales", "quien", "cuanto", "cuantos", "cuanta", "cuantas", "the", "of", "and", "to", "in", "is", "for",
        "on", "that", "with", "as", "by", "an", "be", "are", "or", "it", "at", "from", "this", "which", "what",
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

// MARK: - Almacén en disco (sin estado: se usa desde la app en segundo plano y desde la línea de órdenes)

enum KBStore {
    static let normDir = ".normalizado"
    static let manifestName = "manifiesto.json"
    /// Paquetes (carpetas que el Finder muestra como un archivo).
    static let packages: Set<String> = ["rtfd", "pages", "key", "numbers"]

    static func collectionDirs(_ root: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                                                       options: [.skipsHiddenFiles])) ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                && !packages.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    static func docFiles(_ dir: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isRegularFileKey],
                                                       options: [.skipsHiddenFiles])) ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
                || packages.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    static func unique(_ url: URL) -> URL {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return url }
        let dir = url.deletingLastPathComponent(), ext = url.pathExtension
        let stem = url.deletingPathExtension().lastPathComponent
        for k in 2...999 {
            let u = dir.appendingPathComponent(ext.isEmpty ? "\(stem) \(k)" : "\(stem) \(k).\(ext)")
            if !fm.fileExists(atPath: u.path) { return u }
        }
        return url
    }

    /// Documentos sueltos en la raíz (versiones anteriores) → «General»; los que vinieron con la app → «Temario».
    @discardableResult
    static func migrate(root: URL, seedNames: Set<String>) -> Int {
        let fm = FileManager.default
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
        var n = 0
        for f in docFiles(root) {
            let col = seedNames.contains(f.lastPathComponent) ? Knowledge.seedCollection : Knowledge.defaultCollection
            let dir = root.appendingPathComponent(col)
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            if (try? fm.moveItem(at: f, to: unique(dir.appendingPathComponent(f.lastPathComponent)))) != nil { n += 1 }
        }
        return n
    }

    static func importItems(_ urls: [URL], into dir: URL) -> Int {
        let fm = FileManager.default
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        var n = 0
        func take(_ u: URL) {
            let ext = u.pathExtension.lowercased()
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: u.path, isDirectory: &isDir), !u.lastPathComponent.hasPrefix(".") else { return }
            if isDir.boolValue && !packages.contains(ext) {
                let items = (try? fm.contentsOfDirectory(at: u, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
                items.forEach(take)
            } else if ext == "zip" {
                guard let tmp = try? Zip.extract(u) else { return }
                take(tmp)
                try? fm.removeItem(at: tmp)
            } else if Normalizer.exts.contains(ext), !u.lastPathComponent.hasPrefix("~$") {
                let dst = dir.appendingPathComponent(u.lastPathComponent)
                if dst.standardizedFileURL == u.standardizedFileURL { return }
                try? fm.removeItem(at: dst)
                if (try? fm.copyItem(at: u, to: dst)) != nil { n += 1 }
            }
        }
        urls.forEach(take)
        return n
    }

    static func sha256(_ url: URL) -> String {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue,
              let h = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? h.close() }
        var hasher = SHA256()
        while let d = try? h.read(upToCount: 1 << 20), !d.isEmpty { hasher.update(data: d) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func plural(_ unit: String, _ n: Int) -> String {
        if n == 1 { return "1 \(unit)" }
        let p = ["diapositiva": "diapositivas", "página": "páginas", "sección": "secciones", "hoja": "hojas",
                 "parte": "partes", "imagen": "imágenes"][unit] ?? unit + "s"
        return "\(n) \(p)"
    }

    static func doc(_ f: URL, _ e: KBManifestEntry, md: URL) -> KBDoc {
        let name = Normalizer.displayName(f)
        if let err = e.error {
            return KBDoc(file: f.lastPathComponent, name: name, url: f, state: .error, detail: err, method: e.metodo)
        }
        let base = plural(e.unidad, e.secciones)
        return KBDoc(file: f.lastPathComponent, name: name, url: f, state: e.avisos.isEmpty ? .ready : .warning,
                     detail: e.avisos.isEmpty ? "Listo · \(base)" : "\(base) · \(e.avisos[0])",
                     sections: e.secciones, unit: e.unidad, method: e.metodo, warnings: e.avisos + e.notas, md: md)
    }

    static func loadManifest(_ dir: URL) -> KBManifest {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let d = try? Data(contentsOf: dir.appendingPathComponent(manifestName)),
              let m = try? dec.decode(KBManifest.self, from: d) else { return KBManifest() }
        return m
    }

    static func saveManifest(_ m: KBManifest, _ dir: URL) {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let d = try? enc.encode(m) { try? d.write(to: dir.appendingPathComponent(manifestName), options: .atomic) }
    }

    /// Recorre las colecciones. Con `dryRun` no normaliza nada: lo pendiente sale como «Procesando…».
    static func scan(root: URL, disabled: Set<String>, dryRun: Bool,
                     progress: @escaping (String, Double) -> Void = { _, _ in }) -> [KBCollectionInfo] {
        collectionDirs(root).map { d in
            let name = d.lastPathComponent
            return KBCollectionInfo(name: name, url: d, enabled: !disabled.contains(name),
                                    docs: sync(d, collection: name, dryRun: dryRun) { f, x in progress("\(name)/\(f)", x) })
        }
    }

    static func sync(_ dir: URL, collection: String, dryRun: Bool,
                     progress: (String, Double) -> Void = { _, _ in }) -> [KBDoc] {
        let fm = FileManager.default
        let nd = dir.appendingPathComponent(normDir)
        if !dryRun { try? fm.createDirectory(at: nd, withIntermediateDirectories: true) }
        var man = loadManifest(nd)
        let files = docFiles(dir)
        var docs: [KBDoc] = []
        for f in files {
            let key = f.lastPathComponent
            let name = Normalizer.displayName(f)
            let md = nd.appendingPathComponent(key + ".md")
            let ext = f.pathExtension.lowercased()
            guard Normalizer.exts.contains(ext) else {
                docs.append(KBDoc(file: key, name: name, url: f, state: .error,
                                  detail: "Formato no admitido (.\(ext)). Guárdalo como PDF, PPTX o DOCX."))
                continue
            }
            let attrs = try? fm.attributesOfItem(atPath: f.path)
            let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
            let mtime = attrs?[.modificationDate] as? Date ?? .distantPast
            if var e = man.documentos[key], e.version == Normalizer.version, e.error != nil || fm.fileExists(atPath: md.path) {
                if e.tamano == size, abs(e.fecha.timeIntervalSince(mtime)) < 1 { docs.append(doc(f, e, md: md)); continue }
                if !dryRun, e.tamano == size, !e.hash.isEmpty, sha256(f) == e.hash {
                    e.fecha = mtime
                    man.documentos[key] = e
                    docs.append(doc(f, e, md: md))
                    continue
                }
            }
            if dryRun {
                docs.append(KBDoc(file: key, name: name, url: f, state: .processing, detail: "Procesando…"))
                continue
            }
            progress(key, 0)
            var e = KBManifestEntry(origen: key, nombre: name, tamano: size, fecha: mtime, hash: sha256(f), md: md.lastPathComponent)
            do {
                let r = try Normalizer.normalize(f, collection: collection) { progress(key, $0) }
                try r.markdown.write(to: md, atomically: true, encoding: .utf8)
                e.paginas = r.pages; e.secciones = r.sections; e.unidad = r.unit; e.metodo = r.method
                e.ocr = r.ocrPages; e.avisos = r.warnings; e.notas = r.notes; e.ms = r.ms
                if r.sections == 0 { e.error = "No se encontró texto legible" }
                Log.w("conocimiento: normalizado \(collection)/\(key): \(r.method), \(r.sections) secciones, \(r.ms) ms")
            } catch {
                e.error = error.localizedDescription
                try? fm.removeItem(at: md)
                Log.w("conocimiento: no se pudo normalizar \(collection)/\(key): \(error.localizedDescription)")
            }
            man.documentos[key] = e
            saveManifest(man, nd)
            docs.append(doc(f, e, md: md))
        }
        if !dryRun {
            let keep = Set(files.map(\.lastPathComponent))
            for k in man.documentos.keys where !keep.contains(k) { man.documentos[k] = nil }
            for m in (try? fm.contentsOfDirectory(atPath: nd.path)) ?? [] where m.hasSuffix(".md") {
                if !keep.contains(String(m.dropLast(3))) { try? fm.removeItem(at: nd.appendingPathComponent(m)) }
            }
            saveManifest(man, nd)
        }
        return docs
    }

    /// Índice con las colecciones activas; devuelve además las colecciones con su recuento de fragmentos.
    static func buildIndex(_ cols: [KBCollectionInfo]) -> (KBIndex, [KBCollectionInfo]) {
        var chunks: [KBChunk] = [], files = 0
        var out = cols
        for (ci, c) in cols.enumerated() {
            var total = 0
            for (di, d) in c.docs.enumerated() {
                guard let md = d.md, d.state == .ready || d.state == .warning else { continue }
                let cs = Knowledge.chunksOf(md, name: d.name)
                out[ci].docs[di].chunks = cs.count
                total += cs.count
                if c.enabled {
                    chunks += cs
                    if !cs.isEmpty { files += 1 }
                }
            }
            out[ci].chunks = total
        }
        return (Knowledge.index(of: chunks, files: files), out)
    }
}
