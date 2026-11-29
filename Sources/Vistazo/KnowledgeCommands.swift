import AppKit
import SwiftUI

/// Órdenes de línea de órdenes del frente de conocimiento (`Vistazo --orden …`).
@MainActor
enum KnowledgeCommands {
    static let all: [String: CLI.Handler] = [
        "normalize": normalize,
        "kb-add": add,
        "kb-list": list,
        "kb-search": search,
        "kb-seed": seed,
        "kb-enable": enable,
        "render-knowledge": render,
    ]

    private static func err(_ s: String) -> Int32 {
        FileHandle.standardError.write((s + "\n").data(using: .utf8)!)
        return 2
    }

    /// `--normalize <archivo|carpeta> <carpeta_salida> [colección]`
    static func normalize(_ a: [String]) -> Int32 {
        guard a.count >= 2 else { return err("uso: --normalize <archivo|carpeta> <carpeta_salida> [colección]") }
        let src = URL(fileURLWithPath: a[0]), out = URL(fileURLWithPath: a[1])
        let col = a.count > 2 ? a[2] : out.lastPathComponent
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        var files: [URL] = []
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: src.path, isDirectory: &isDir), isDir.boolValue,
           !KBStore.packages.contains(src.pathExtension.lowercased()) {
            let e = FileManager.default.enumerator(at: src, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
            while let u = e?.nextObject() as? URL {
                if Normalizer.exts.contains(u.pathExtension.lowercased()) {
                    files.append(u)
                    if KBStore.packages.contains(u.pathExtension.lowercased()) { e?.skipDescendants() }
                }
            }
            files.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        } else {
            files = [src]
        }
        var rc: Int32 = 0
        for f in files {
            do {
                let r = try Normalizer.normalize(f, collection: col)
                let dst = out.appendingPathComponent(f.lastPathComponent + ".md")
                try r.markdown.write(to: dst, atomically: true, encoding: .utf8)
                print("\(f.lastPathComponent): \(r.method) · \(r.sections) secciones (\(r.unit)) · \(r.pages) págs"
                      + " · OCR: \(r.ocrPages.isEmpty ? "ninguna" : r.ocrPages.map(String.init).joined(separator: ","))"
                      + (r.warnings.isEmpty ? "" : " · avisos: " + r.warnings.joined(separator: "; "))
                      + (r.notes.isEmpty ? "" : " · notas: " + r.notes.joined(separator: "; "))
                      + " · \(r.markdown.count) car. · \(r.ms) ms → \(dst.lastPathComponent)")
            } catch {
                print("\(f.lastPathComponent): ERROR \(error.localizedDescription)")
                rc = 1
            }
        }
        return rc
    }

    private static func scanAll() -> (KBIndex, [KBCollectionInfo]) {
        KBStore.migrate(root: Paths.kb, seedNames: Knowledge.seedNames(Knowledge.bundleSeed))
        let cols = KBStore.scan(root: Paths.kb, disabled: Set(Settings.shared.kbDisabledCollections), dryRun: false)
        return KBStore.buildIndex(cols)
    }

    private static func printCollections(_ cols: [KBCollectionInfo]) {
        for c in cols {
            print("[\(c.enabled ? "activa" : "inactiva")] \(c.name) · \(c.docs.count) documentos · \(c.chunks) fragmentos")
            for d in c.docs {
                print("    \(d.file): \(d.state.rawValue) · \(d.detail) · \(d.chunks) fragmentos"
                      + (d.method.isEmpty ? "" : " · \(d.method)"))
            }
        }
    }

    /// `--kb-add <colección> <archivos…>`
    static func add(_ a: [String]) -> Int32 {
        guard a.count >= 2 else { return err("uso: --kb-add <colección> <archivos|carpetas|zip…>") }
        let n = Knowledge.shared.importItems(a.dropFirst().map { URL(fileURLWithPath: $0) }, into: a[0])
        print("copiados \(n) documentos a «\(Knowledge.cleanName(a[0]))»")
        let (idx, cols) = scanAll()
        printCollections(cols)
        print("índice: \(idx.files) documentos activos, \(idx.chunks.count) fragmentos, \(idx.chars) car.")
        return n > 0 ? 0 : 1
    }

    static func list(_ a: [String]) -> Int32 {
        let (idx, cols) = scanAll()
        printCollections(cols)
        print("índice: \(idx.files) documentos activos, \(idx.chunks.count) fragmentos, \(idx.chars) car.")
        return 0
    }

    /// `--kb-search "<pregunta>"`
    static func search(_ a: [String]) -> Int32 {
        guard !a.isEmpty else { return err("uso: --kb-search \"<pregunta>\"") }
        let (idx, _) = scanAll()
        let s = Settings.shared
        let hits = Knowledge.scored(idx, query: a.joined(separator: " "), topK: max(1, s.kbTopK), maxChars: max(1000, s.kbMaxChars))
        if hits.isEmpty { print("sin resultados"); return 1 }
        for (c, sc) in hits {
            print(String(format: "%6.2f  ", sc) + c.source)
            print("        " + c.text.replacingOccurrences(of: "\n", with: " ⏎ ").prefix(220))
        }
        return 0
    }

    /// Extractos para una imagen, igual que en la app (`--ask … kb`): OCR de la captura + búsqueda en las colecciones activas.
    static func context(for jpeg: Data) -> KBContext? {
        let s = Settings.shared
        guard s.kbEnabled else { return nil }
        let (idx, _) = scanAll()
        return Knowledge.contextNow(idx, jpeg: jpeg, topK: max(1, s.kbTopK), maxChars: max(1000, s.kbMaxChars),
                                    fullMax: s.kbFullMax)
    }

    /// `--kb-seed <carpeta>`: como seedFromBundle, con la carpeta que se le diga (pruebas).
    static func seed(_ a: [String]) -> Int32 {
        let dir = a.first.map { URL(fileURLWithPath: $0) } ?? Knowledge.bundleSeed
        let n = Knowledge.shared.seed(from: dir)
        print("semilla: \(n) documentos copiados")
        let (_, cols) = scanAll()
        printCollections(cols)
        return 0
    }

    /// `--kb-enable <colección> on|off`
    static func enable(_ a: [String]) -> Int32 {
        guard a.count == 2 else { return err("uso: --kb-enable <colección> on|off") }
        let s = Settings.shared
        var off = Set(s.kbDisabledCollections)
        if a[1] == "off" { off.insert(a[0]) } else { off.remove(a[0]) }
        s.kbDisabledCollections = off.sorted()
        s.save()
        return list([])
    }

    /// `--render-knowledge <salida.png> [ancho alto]`: pinta la pestaña con datos de ejemplo a 2x.
    static func render(_ a: [String]) -> Int32 {
        guard let path = a.first else { return err("uso: --render-knowledge <salida.png> [ancho alto]") }
        let w = a.count > 2 ? Double(a[1]) ?? 600 : 600, h = a.count > 2 ? Double(a[2]) ?? 400 : 400
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let kb = Knowledge.shared
        let cols = sampleCollections()
        kb.preview(cols, busy: "Biología/Tema 4 - Genética.pdf", fraction: 0.6)
        let view = KnowledgeSettingsView(initialSelection: "Biología", sampleQuery: "¿Dónde ocurre la fase luminosa de la fotosíntesis?",
                                         sampleResults: [
                                            ("Tema 3 - Fotosíntesis · diapositiva 12 · Fase luminosa", 8.42),
                                            ("Tema 3 - Fotosíntesis · diapositiva 13 · Los tilacoides", 7.10),
                                         ])
            .frame(width: w, height: h)
            .background(Color(nsColor: .windowBackgroundColor))
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: w, height: h)
        let win = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        win.contentView = host
        let look = NSAppearance(named: a.contains("--oscuro") ? .darkAqua : .aqua)
        win.appearance = look
        host.appearance = look
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        host.layoutSubtreeIfNeeded()
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(w * 2), pixelsHigh: Int(h * 2),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return 1 }
        rep.size = NSSize(width: w, height: h)
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { return 1 }
        do { try png.write(to: URL(fileURLWithPath: path)) } catch { return err("no se pudo escribir \(path)") }
        print("pestaña pintada en \(path) (\(Int(w * 2))x\(Int(h * 2)))")
        return 0
    }

    static func sampleCollections() -> [KBCollectionInfo] {
        let base = URL(fileURLWithPath: "/tmp/ejemplo")
        func d(_ f: String, _ st: KBDocState, _ detail: String, _ ch: Int) -> KBDoc {
            KBDoc(file: f, name: Normalizer.displayName(URL(fileURLWithPath: f)), url: base.appendingPathComponent(f),
                  state: st, detail: detail, chunks: ch, md: base.appendingPathComponent(f + ".md"))
        }
        return [
            KBCollectionInfo(name: "Biología", url: base, enabled: true, docs: [
                d("Tema 1 - La célula.pdf", .ready, "Listo · 42 diapositivas", 42),
                d("Tema 2 - Metabolismo.pptx", .ready, "Listo · 36 diapositivas", 36),
                d("Tema 3 - Fotosíntesis.pdf", .warning, "28 diapositivas · Mayormente escaneado: texto por OCR, revísalo", 28),
                d("Tema 4 - Genética.pdf", .processing, "Procesando…", 0),
                d("Apuntes de clase.docx", .ready, "Listo · 14 secciones", 15),
                d("Presentación antigua.ppt", .error, "Para leer .ppt hace falta Keynote. Guárdalo como PDF o PPTX.", 0),
            ], chunks: 121),
            KBCollectionInfo(name: "General", url: base, enabled: true, docs: [d("Notas.md", .ready, "Listo · 3 partes", 3)], chunks: 3),
            KBCollectionInfo(name: "Inglés B2", url: base, enabled: false, docs: [d("Vocabulario.xlsx", .ready, "Listo · 2 hojas", 4)], chunks: 4),
        ]
    }
}
