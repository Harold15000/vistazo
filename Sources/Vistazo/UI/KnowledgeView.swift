import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Pestaña «Conocimiento» de Ajustes: colecciones (temas) con sus documentos normalizados y una caja para probar
/// qué fragmentos se mandarían con una pregunta. (Las órdenes de línea de órdenes están en KnowledgeCommands.swift.)
struct KnowledgeSettingsView: View {
    @ObservedObject private var kb = Knowledge.shared
    @State private var enabled = Settings.shared.kbEnabled
    @State private var selection: String?
    @State private var docSelection: String?
    @State private var query: String
    @State private var results: [(String, String, Double)]
    @State private var dropTarget = false
    @State private var naming: Naming?
    @State private var nameText = ""
    @State private var confirmDelete: String?
    @State private var confirmRemove: KBDoc?

    enum Naming: Identifiable {
        case create, rename(String)
        var id: String { if case .rename(let n) = self { return "r" + n } else { return "c" } }
    }

    init(initialSelection: String? = nil, sampleQuery: String = "", sampleResults: [(String, Double)] = []) {
        _selection = State(initialValue: initialSelection)
        _query = State(initialValue: sampleQuery)
        _results = State(initialValue: sampleResults.map { ($0.0, "", $0.1) })
    }

    private var current: KBCollectionInfo? {
        kb.collections.first { $0.name == selection } ?? kb.collections.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Toggle("Usar base de conocimiento", isOn: Binding(get: { enabled }, set: { v in
                    enabled = v
                    Settings.shared.kbEnabled = v
                    kb.changed()
                }))
                Spacer()
                Text(kb.previewSummary ?? kb.summary).font(.callout).foregroundStyle(.secondary)
            }
            Text("Crea una colección por asignatura y arrastra tus PDF, PowerPoint o Word; Vistazo usa solo las colecciones activadas.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 0) {
                collectionsPane.frame(width: 180)
                Divider()
                documentsPane
            }
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(nsColor: .separatorColor)))
            .disabled(!enabled)
            .opacity(enabled ? 1 : 0.6)
            searchBox
        }
        .padding(16)
        .onAppear { if kb.collections.isEmpty && !kb.loading { kb.reload() } }
        .sheet(item: $naming) { n in nameSheet(n) }
        .confirmationDialog("¿Eliminar la colección «\(confirmDelete ?? "")»?", isPresented: Binding(
            get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }), titleVisibility: .visible) {
            Button("Mover a la papelera", role: .destructive) {
                if let n = confirmDelete { kb.deleteCollection(n); selection = nil }
                confirmDelete = nil
            }
        } message: {
            Text("Sus documentos irán a la papelera y dejarán de consultarse.")
        }
        .confirmationDialog("¿Quitar «\(confirmRemove?.file ?? "")»?", isPresented: Binding(
            get: { confirmRemove != nil }, set: { if !$0 { confirmRemove = nil } }), titleVisibility: .visible) {
            Button("Mover a la papelera", role: .destructive) {
                if let d = confirmRemove { kb.removeDocument(d); docSelection = nil }
                confirmRemove = nil
            }
        }
    }

    // MARK: Colecciones

    private var collectionsPane: some View {
        VStack(spacing: 0) {
            List(selection: Binding(get: { current?.name }, set: { selection = $0; docSelection = nil })) {
                ForEach(kb.collections) { c in
                    HStack(spacing: 6) {
                        Toggle("", isOn: Binding(get: { c.enabled }, set: { kb.setEnabled(c.name, $0) }))
                            .labelsHidden()
                            .toggleStyle(.checkbox)
                            .help(c.enabled ? "Se consulta en cada pregunta" : "No se consulta")
                        VStack(alignment: .leading, spacing: 1) {
                            Text(c.name).lineLimit(1)
                            Text("\(c.docs.count) doc. · " + KBStore.plural("fragmento", c.chunks))
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .tag(c.name)
                    .contextMenu {
                        Button("Renombrar…") { nameText = c.name; naming = .rename(c.name) }
                        Button("Mostrar en Finder") { NSWorkspace.shared.activateFileViewerSelecting([c.url]) }
                        Divider()
                        Button("Eliminar…") { confirmDelete = c.name }
                    }
                }
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
            Divider()
            HStack(spacing: 2) {
                Button { nameText = ""; naming = .create } label: { Image(systemName: "plus").frame(width: 20, height: 18) }
                    .help("Nueva colección")
                Button { if let c = current { confirmDelete = c.name } } label: { Image(systemName: "minus").frame(width: 20, height: 18) }
                    .disabled(current == nil)
                    .help("Eliminar colección")
                Spacer()
                Button { if let c = current { nameText = c.name; naming = .rename(c.name) } } label: {
                    Image(systemName: "pencil").frame(width: 20, height: 18)
                }
                .disabled(current == nil)
                .help("Renombrar colección")
            }
            .buttonStyle(.borderless)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
        }
    }

    private func nameSheet(_ n: Naming) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if case .rename(let old) = n {
                Text("Renombrar «\(old)»").font(.headline)
            } else {
                Text("Nueva colección").font(.headline)
                Text("Agrupa los documentos de un tema (una asignatura, un proyecto…).")
                    .font(.callout).foregroundStyle(.secondary)
            }
            TextField("Nombre", text: $nameText).frame(width: 280)
            HStack {
                Spacer()
                Button("Cancelar") { naming = nil }.keyboardShortcut(.cancelAction)
                Button(n.id == "c" ? "Crear" : "Renombrar") {
                    if case .rename(let old) = n {
                        if kb.renameCollection(old, to: nameText) { selection = Knowledge.cleanName(nameText) }
                    } else if let made = kb.createCollection(nameText) {
                        selection = made
                    }
                    naming = nil
                }
                .keyboardShortcut(.defaultAction)
                .disabled(Knowledge.cleanName(nameText).isEmpty)
            }
        }
        .padding(20)
    }

    // MARK: Documentos

    private var selectedDoc: KBDoc? { current?.docs.first { $0.file == docSelection } }

    private var documentsPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(current?.name ?? "Sin colecciones").font(.headline).lineLimit(1)
                Spacer()
                Button("Añadir documentos…") { addDocuments() }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            Divider()
            Group {
                if let c = current, !c.docs.isEmpty {
                    List(selection: $docSelection) {
                        ForEach(c.docs) { d in docRow(d).tag(d.file).contextMenu { docMenu(d) } }
                    }
                    .listStyle(.inset)
                    .scrollContentBackground(.hidden)
                } else {
                    VStack(spacing: 6) {
                        Spacer()
                        Text("Arrastra aquí PDF, PowerPoint, Word, Excel, imágenes o texto")
                            .foregroundStyle(.secondary)
                        Text("Se convierten a texto en este Mac, una sección por diapositiva o página.")
                            .font(.caption).foregroundStyle(.tertiary)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                }
            }
            .frame(maxHeight: .infinity)
            .overlay(dropTarget ? RoundedRectangle(cornerRadius: 4).stroke(Color.accentColor, lineWidth: 2).padding(2) : nil)
            .onDrop(of: [UTType.fileURL], isTargeted: $dropTarget, perform: drop)
            Divider()
            HStack(spacing: 12) {
                Button("Ver texto") { if let d = selectedDoc { openText(d) } }
                    .disabled(selectedDoc?.md == nil || selectedDoc?.state == .error)
                Button("Mostrar en Finder") { if let d = selectedDoc { NSWorkspace.shared.activateFileViewerSelecting([d.url]) } }
                    .disabled(selectedDoc == nil)
                Spacer()
                Button("Quitar") { confirmRemove = selectedDoc }.disabled(selectedDoc == nil)
            }
            .buttonStyle(.borderless)
            .font(.callout)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
        }
    }

    private func docRow(_ d: KBDoc) -> some View {
        let busy = kb.busyDoc == "\(current?.name ?? "")/\(d.file)"
        return HStack(spacing: 8) {
            Group {
                switch d.state {
                case .processing: ProgressView().controlSize(.small).scaleEffect(0.7)
                case .ready: Image(systemName: "checkmark.circle").foregroundStyle(.green)
                case .warning: Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                case .error: Image(systemName: "xmark.octagon").foregroundStyle(.red)
                }
            }
            .frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(d.file).lineLimit(1).truncationMode(.middle)
                Text(busy ? "Procesando… \(Int(kb.busyFraction * 100)) %" : d.detail)
                    .font(.caption)
                    .foregroundStyle(d.state == .error ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                    .lineLimit(1)
                    .help(d.warnings.isEmpty ? d.detail : d.warnings.joined(separator: "\n"))
            }
            Spacer(minLength: 4)
            if d.chunks > 0 {
                Text("\(d.chunks)").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    .help("Fragmentos en el índice")
            }
        }
        .padding(.vertical, 1)
    }

    @ViewBuilder
    private func docMenu(_ d: KBDoc) -> some View {
        Button("Ver texto") { openText(d) }.disabled(d.md == nil || d.state == .error)
        Button("Mostrar en Finder") { NSWorkspace.shared.activateFileViewerSelecting([d.url]) }
        Divider()
        Button("Quitar…") { confirmRemove = d }
    }

    private func openText(_ d: KBDoc) {
        guard let md = d.md else { return }
        let textEdit = URL(fileURLWithPath: "/System/Applications/TextEdit.app")
        NSWorkspace.shared.open([md], withApplicationAt: textEdit, configuration: NSWorkspace.OpenConfiguration())
    }

    private var targetCollection: String { current?.name ?? Knowledge.defaultCollection }

    private func addDocuments() {
        let p = NSOpenPanel()
        p.title = "Añadir a «\(targetCollection)»"
        p.message = "PDF, PowerPoint, Word, Excel, imágenes, texto, carpetas o un .zip"
        p.prompt = "Añadir"
        p.canChooseFiles = true
        p.canChooseDirectories = true
        p.allowsMultipleSelection = true
        guard p.runModal() == .OK else { return }
        add(p.urls)
    }

    private func add(_ urls: [URL]) {
        let col = targetCollection
        if kb.importItems(urls, into: col) > 0 {
            selection = col
            kb.changed()
        } else {
            NSSound.beep()
        }
    }

    private func drop(_ providers: [NSItemProvider]) -> Bool {
        let box = URLBox()
        let g = DispatchGroup()
        for p in providers where p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            g.enter()
            _ = p.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
                if let data, let u = URL(dataRepresentation: data, relativeTo: nil) { box.append(u) }
                g.leave()
            }
        }
        g.notify(queue: .main) { if !box.urls.isEmpty { add(box.urls) } }
        return true
    }

    // MARK: Probar búsqueda

    private var searchBox: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Probar búsqueda").foregroundStyle(.secondary)
                TextField("Escribe una pregunta o un texto de la pantalla", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(runSearch)
                Button("Buscar", action: runSearch).disabled(query.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if !results.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(results.enumerated()), id: \.offset) { _, r in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(String(format: "%.1f", r.2)).monospacedDigit().foregroundStyle(.secondary)
                                    .frame(width: 30, alignment: .trailing)
                                Text(r.0).lineLimit(1).truncationMode(.middle).help(r.1)
                            }
                            .font(.callout)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 44)
            } else {
                Text("Muestra los fragmentos que se mandarían con la captura si en pantalla aparece ese texto.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func runSearch() {
        results = kb.test(query).map { ($0.0.source, String($0.0.text.prefix(400)), $0.1) }
        if results.isEmpty { results = [("Sin resultados en las colecciones activas", "", 0)] }
    }
}

/// URLs que llegan de varios hilos al soltar archivos.
private final class URLBox: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [URL] = []
    func append(_ u: URL) { lock.lock(); items.append(u); lock.unlock() }
    var urls: [URL] { lock.lock(); defer { lock.unlock() }; return items }
}
