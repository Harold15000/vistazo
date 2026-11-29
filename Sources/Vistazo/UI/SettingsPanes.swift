import AppKit
import SwiftUI

// MARK: - General

struct GeneralPane: View {
    @ObservedObject var store: SettingsStore

    var body: some View {
        Form {
            Section {
                Toggle(isOn: store.bind(\.enabled)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Vistazo activado").font(.headline)
                        Text(store.s.enabled
                             ? "Los atajos responden y la respuesta aparece en la cápsula."
                             : "Los atajos no hacen nada y la cápsula no aparece. El icono sigue en la barra.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.large)
            }
            Section("Inicio") {
                Toggle("Abrir al iniciar sesión", isOn: Binding(get: { store.autostartOn }, set: { store.setAutostart($0) }))
                VStack(alignment: .leading, spacing: 2) {
                    Toggle("Mostrar icono en la barra de menús", isOn: store.bind(\.menuIcon))
                    let k = HotKeys.displayName(for: "icon")
                    if !k.isEmpty {
                        Text("Si lo ocultas, \(k) lo vuelve a mostrar.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
            Section("Captura") {
                Picker("Qué capturar", selection: store.bind(\.target)) {
                    Text("Ventana activa").tag("window")
                    Text("Pantalla entera").tag("screen")
                }
                LabeledContent("Grabación de pantalla") {
                    if store.permission {
                        Label("Permitida", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        HStack(spacing: 8) {
                            Label("Falta el permiso", systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Button("Abrir Ajustes del sistema") { Capture.openPermissionSettings() }
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Atajos

struct ShortcutsPane: View {
    @ObservedObject var store: SettingsStore

    var body: some View {
        Form {
            Section {
                ForEach(HotKeys.actions, id: \.id) { a in
                    LabeledContent(a.title) { ShortcutRecorder(store: store, id: a.id) }
                }
            } header: {
                Text("Atajos de teclado")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if let err = store.shortcutError {
                        Label(err, systemImage: "exclamationmark.circle.fill")
                            .foregroundStyle(.red)
                    }
                    Text("Haz clic en un atajo y pulsa la combinación nueva. Esc cancela; ⌫ lo deja sin atajo.")
                        .foregroundStyle(.secondary)
                }
                .font(.callout)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
        .safeAreaInset(edge: .bottom) {
            HStack {
                Spacer()
                Button("Restaurar atajos") { store.resetShortcuts() }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
            .padding(.top, 4)
        }
        .onDisappear { store.stopRecording() }
    }
}

struct ShortcutRecorder: View {
    @ObservedObject var store: SettingsStore
    let id: String

    var body: some View {
        let rec = store.recording == id
        let sc = store.shortcut(id)
        HStack(spacing: 4) {
            Button {
                if rec { store.stopRecording() } else { store.startRecording(id) }
            } label: {
                Text(rec ? "Pulsa la combinación…" : (sc?.display ?? "Sin atajo"))
                    .font(rec || sc == nil ? .callout : .system(.body, design: .rounded).weight(.medium))
                    .foregroundStyle(rec ? Color.accentColor : (sc == nil ? Color.secondary : Color.primary))
                    .frame(width: 150)
                    .padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 5)
                        .fill(Color(nsColor: .controlBackgroundColor)))
                    .overlay(RoundedRectangle(cornerRadius: 5)
                        .strokeBorder(rec ? Color.accentColor : Color(nsColor: .separatorColor), lineWidth: rec ? 2 : 1))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Haz clic y pulsa la combinación nueva")
            Button {
                store.stopRecording()
                store.setShortcut(id, nil)
            } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Dejar sin atajo")
            .opacity(sc == nil || rec ? 0 : 1)
            .disabled(sc == nil || rec)
        }
    }
}

// MARK: - Apariencia

struct AppearancePane: View {
    @ObservedObject var store: SettingsStore

    var body: some View {
        let s = store.s
        Form {
            Section {
                CapsulePreview(opacity: s.opacity, textOpacity: s.textOpacity, fontSize: s.fontSize,
                               maxWidth: s.maxWidth, corner: s.corner)
                    .frame(height: 92)
                    .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
            }
            Section {
                slider("Opacidad del fondo", store.bind(\.opacity), 0.1...0.9, 0.05) { "\(Int(($0 * 100).rounded())) %" }
                slider("Opacidad del texto", store.bind(\.textOpacity), 0.3...1.0, 0.02) { "\(Int(($0 * 100).rounded())) %" }
                slider("Tamaño de letra", store.bind(\.fontSize), 10...18, 1) { "\(Int($0)) pt" }
                slider("Ancho máximo", store.bind(\.maxWidth), 260...640, 10) { "\(Int($0)) pt" }
                Picker("Posición", selection: store.bind(\.corner)) {
                    Text("Abajo a la derecha").tag("bottomRight")
                    Text("Abajo a la izquierda").tag("bottomLeft")
                    Text("Arriba a la derecha").tag("topRight")
                    Text("Arriba a la izquierda").tag("topLeft")
                }
                Picker("Ocultar sola", selection: store.bind(\.autoHide)) {
                    Text("Nunca").tag(0.0)
                    Text("A los 10 s").tag(10.0)
                    Text("A los 20 s").tag(20.0)
                    Text("A los 45 s").tag(45.0)
                }
            } footer: {
                Text("«Ver ejemplo» enseña la cápsula de verdad en tu pantalla, con estos valores.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
        .safeAreaInset(edge: .bottom) {
            HStack {
                Button("Restaurar valores por defecto") { store.resetAppearance() }
                Spacer()
                Button("Ver ejemplo") { store.showSample() }
                    .help("Enseña la cápsula de verdad en la pantalla con un texto de muestra")
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
            .padding(.top, 4)
        }
    }

    private func slider(_ title: String, _ v: Binding<Double>, _ r: ClosedRange<Double>, _ step: Double,
                        _ fmt: @escaping (Double) -> String) -> some View {
        LabeledContent(title) {
            HStack(spacing: 10) {
                // Sin `step` en el Slider (pinta una marca por paso); se redondea al guardar.
                Slider(value: Binding(get: { v.wrappedValue },
                                      set: { v.wrappedValue = min(r.upperBound, max(r.lowerBound, ($0 / step).rounded() * step)) }),
                       in: r)
                    .frame(width: 190)
                Text(fmt(v.wrappedValue))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 48, alignment: .trailing)
            }
        }
    }
}

/// Imita la cápsula de Overlay.swift (fondo negro redondeado de radio 7, texto blanco medio con sombra, márgenes 9×5)
/// sobre un «escritorio» de mentira para que se aprecie la transparencia.
struct CapsulePreview: View {
    let opacity: Double, textOpacity: Double, fontSize: Double, maxWidth: Double, corner: String

    var body: some View {
        GeometryReader { g in
            let align: Alignment = switch corner {
            case "bottomLeft": .bottomLeading
            case "topRight": .topTrailing
            case "topLeft": .topLeading
            default: .bottomTrailing
            }
            ZStack(alignment: align) {
                backdrop
                Text(SettingsStore.sample)
                    .font(.system(size: fontSize, weight: .medium))
                    .foregroundStyle(Color.white.opacity(textOpacity))
                    .shadow(color: .black.opacity(0.55), radius: 0.75, x: 0, y: 0.5)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: min(maxWidth, g.size.width - 42), alignment: .leading)
                    .fixedSize()
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color.black.opacity(opacity)))
                    .padding(18)
            }
            .frame(width: g.size.width, height: g.size.height)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(nsColor: .separatorColor)))
        }
    }

    /// Una ventana clara con líneas de texto: así se ve cómo deja pasar el fondo.
    private var backdrop: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.55, green: 0.68, blue: 0.86), Color(red: 0.78, green: 0.66, blue: 0.80)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(alignment: .leading, spacing: 6) {
                RoundedRectangle(cornerRadius: 2).fill(Color.black.opacity(0.55)).frame(width: 150, height: 7)
                ForEach(0..<3, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 2).fill(Color.black.opacity(0.25))
                        .frame(width: [300, 260, 320][i], height: 5)
                }
                Spacer()
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.white.opacity(0.92))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .padding(10)
        }
    }
}

// MARK: - Instrucciones

struct InstructionsPane: View {
    @ObservedObject var store: SettingsStore
    @State private var file = 0
    @State private var text = ""
    @State private var saved = ""
    @State private var confirmReset = false
    @FocusState private var focused: Bool

    private struct Doc { let title: String; let url: URL; let def: String; let help: String }
    private var docs: [Doc] {
        let s = Settings.shared
        return [
            Doc(title: "Instrucciones", url: s.promptFile, def: Defaults.prompt,
                help: "Lo que se le pide a la IA en cada respuesta normal."),
            Doc(title: "A fondo", url: s.deepPromptFile, def: Defaults.deepPrompt,
                help: "Lo que se le pide con el atajo «A fondo» (respuesta y el porqué)."),
            Doc(title: "Memoria", url: s.memoryFile, def: Defaults.memory,
                help: "Tu contexto fijo. Cada línea sin # delante se añade a todas las preguntas."),
        ]
    }

    var body: some View {
        let d = docs[file]
        VStack(alignment: .leading, spacing: 10) {
            Picker("", selection: $file) {
                ForEach(0..<docs.count, id: \.self) { Text(docs[$0].title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Text(d.help).font(.callout).foregroundStyle(.secondary)
            TextEditor(text: $text)
                .font(.system(size: 12, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(Color(nsColor: .textBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(nsColor: .separatorColor)))
                .focused($focused)
            HStack {
                Button("Restaurar por defecto…") { confirmReset = true }
                Spacer()
                Text(text == saved ? "Guardado" : "Sin guardar")
                    .font(.callout).foregroundStyle(.secondary)
                Button("Guardar") { save() }
                    .keyboardShortcut("s", modifiers: .command)
                    .disabled(text == saved)
            }
        }
        .padding(20)
        .onAppear {
            load()
            store.flushers["instructions"] = { save() }
        }
        .onDisappear {
            save()
            store.flushers["instructions"] = nil
        }
        .onChange(of: file) { old, _ in
            save(index: old)
            load()
        }
        .onChange(of: focused) { _, now in if !now { save() } }
        .alert("¿Restaurar «\(d.title)»?", isPresented: $confirmReset) {
            Button("Restaurar", role: .destructive) {
                text = d.def
                save()
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Se sustituye el texto actual por el que trae Vistazo. No se puede deshacer.")
        }
    }

    private func load() {
        let d = docs[file]
        text = (try? String(contentsOf: d.url, encoding: .utf8)) ?? d.def
        saved = text
    }

    private func save(index: Int? = nil) {
        guard text != saved else { return }
        let d = docs[index ?? file]
        do {
            try text.write(to: d.url, atomically: true, encoding: .utf8)
            saved = text
            NotificationCenter.default.post(name: .vistazoSettingsChanged, object: nil)
        } catch {
            Log.w("no pude guardar \(d.url.lastPathComponent): \(error)")
        }
    }
}

// MARK: - Acerca de

struct AboutPane: View {
    /// El icono de la app si corre desde su .app; si no (binario suelto, pruebas), el ojo de la barra de menús.
    @ViewBuilder private var icon: some View {
        if Bundle.main.bundleURL.pathExtension == "app", let img = NSApp?.applicationIconImage {
            Image(nsImage: img).resizable()
        } else {
            RoundedRectangle(cornerRadius: 16)
                .fill(LinearGradient(colors: [Color(white: 0.30), Color(white: 0.12)], startPoint: .top, endPoint: .bottom))
                .overlay(Image(systemName: "eye").font(.system(size: 32, weight: .medium)).foregroundStyle(.white))
        }
    }

    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            icon.frame(width: 72, height: 72)
            VStack(spacing: 4) {
                Text("Vistazo").font(.title2.weight(.semibold))
                Text("Versión \(AppDelegate.versionString)").foregroundStyle(.secondary)
            }
            Text("Captura la ventana, se la pasa a la IA y te enseña la respuesta en una cápsula discreta.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 360)
            Link("github.com/Harold15000/vistazo", destination: URL(string: "https://github.com/Harold15000/vistazo")!)
            HStack(spacing: 10) {
                Button("Mostrar carpeta de ajustes") {
                    NSWorkspace.shared.activateFileViewerSelecting([Settings.shared.file])
                }
                Button("Abrir registro") { NSWorkspace.shared.open(Log.url) }
                    .disabled(!FileManager.default.fileExists(atPath: Log.url.path))
            }
            .padding(.top, 4)
            Spacer()
            Text("Código abierto con licencia MIT").font(.footnote).foregroundStyle(.tertiary)
                .padding(.bottom, 14)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
    }
}
