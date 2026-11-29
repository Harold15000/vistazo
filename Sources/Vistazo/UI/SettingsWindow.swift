import AppKit
import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case start, general, shortcuts, appearance, instructions, providers, knowledge, about
    var id: String { rawValue }

    var title: String {
        switch self {
        case .start: "Primeros pasos"
        case .general: "General"
        case .shortcuts: "Atajos"
        case .appearance: "Apariencia"
        case .instructions: "Instrucciones"
        case .providers: "Proveedores"
        case .knowledge: "Conocimiento"
        case .about: "Acerca de"
        }
    }

    var symbol: String {
        switch self {
        case .start: "checklist"
        case .general: "gearshape"
        case .shortcuts: "keyboard"
        case .appearance: "paintbrush"
        case .instructions: "text.alignleft"
        case .providers: "cpu"
        case .knowledge: "books.vertical"
        case .about: "info.circle"
        }
    }

    /// Acepta el id inglés o el título en español («atajos», «apariencia»…).
    static func parse(_ s: String) -> SettingsTab? {
        let k = s.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        return allCases.first { $0.rawValue == k || $0.title.lowercased().folding(options: .diacriticInsensitive, locale: nil) == k }
            ?? (k == "acerca" ? .about : k == "primeros" || k == "inicio" ? .start : nil)
    }
}

/// Ventana «Ajustes de Vistazo»: SwiftUI dentro de una NSWindow que maneja AppKit (la app es .accessory).
@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    static let shared = SettingsWindow()
    static let size = NSSize(width: 700, height: 500)
    private var window: NSWindow?

    func show(tab: String? = nil) {
        let store = SettingsStore.shared
        if let tab, let t = SettingsTab.parse(tab) { store.tab = t }
        store.refresh()
        if window == nil {
            let w = NSWindow(contentRect: NSRect(origin: .zero, size: SettingsWindow.size),
                             styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            w.title = "Ajustes de Vistazo"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsRootView(store: store))
            w.setContentSize(SettingsWindow.size)
            w.delegate = self
            w.center()
            w.setFrameAutosaveName("VistazoSettings")
            window = w
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
        if let w = window {
            Log.w("ajustes: ventana \(Int(w.frame.width))x\(Int(w.frame.height)) contenido "
                  + "\(Int(w.contentLayoutRect.width))x\(Int(w.contentLayoutRect.height)) pantalla \(w.screen?.backingScaleFactor ?? 0)x")
        }
    }

    func windowWillClose(_ notification: Notification) {
        SettingsStore.shared.flush()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        SettingsStore.shared.refresh()
        // Al volver de Terminal (instalar o iniciar sesión), el estado de los proveedores se pone al día solo.
        let tab = SettingsStore.shared.tab
        if tab == .start || tab == .providers { ProviderStatusCenter.shared.refresh() }
    }
}

struct SettingsRootView: View {
    @ObservedObject var store: SettingsStore
    /// Alto de la ventana (solo cambia en `--render-settings --height`, para revisar contenido largo de una vez).
    var height = SettingsWindow.size.height

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            pane
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: SettingsWindow.size.width, height: height)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(SettingsTab.allCases) { t in
                Button { store.tab = t } label: {
                    HStack(spacing: 8) {
                        Image(systemName: t.symbol)
                            .frame(width: 18)
                            .foregroundStyle(store.tab == t ? Color.white : Color.accentColor)
                        Text(t.title)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .foregroundStyle(store.tab == t ? Color.white : Color.primary)
                    .background(RoundedRectangle(cornerRadius: 6)
                        .fill(store.tab == t ? Color.accentColor : Color.clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.top, 14)
        .frame(width: 180)
        .frame(maxHeight: .infinity)
        .background(Color(nsColor: .underPageBackgroundColor).opacity(0.5))
    }

    @ViewBuilder private var pane: some View {
        switch store.tab {
        case .start: StartPane(store: store)
        case .general: GeneralPane(store: store)
        case .shortcuts: ShortcutsPane(store: store)
        case .appearance: AppearancePane(store: store)
        case .instructions: InstructionsPane(store: store)
        case .providers: ProvidersSettingsView()
        case .knowledge: KnowledgeSettingsView()
        case .about: AboutPane()
        }
    }
}

// MARK: - Línea de órdenes

@MainActor
enum UICommands {
    static let all: [String: CLI.Handler] = [
        "render-settings": renderSettings,
        "hotkey-selftest": { _ in HotKeys.selftest() ? 0 : 1 },
    ]

    /// `--render-settings <pestaña|all> <salida.png|carpeta> [light|dark] [--wait N] [--expand <proveedor>]
    /// [--manual <proveedor>] [--height N]`: pinta la ventana a PNG a 2x.
    /// - `--wait N` (o VISTAZO_RENDER_WAIT=N): espera hasta N s a que se sepa el estado real de los proveedores (y se
    ///   cargue el conocimiento) antes de pintar.
    /// - `--expand claude`: abre su guía «Cómo conectar»; `--manual claude`, además, «Si prefieres hacerlo a mano».
    /// - `--height N`: ventana más alta, para revisar de una vez el contenido largo.
    /// - `--missing <proveedor|all>`: lo pinta como «No instalado» (para revisar cómo lo ve alguien que empieza).
    /// - VISTAZO_RENDER_DEMO=1 (fotos del README): controles como en una ventana activa, permiso de grabación concedido
    ///   y «Abrir al iniciar sesión» activado; solo en el dibujo, sin tocar nada de verdad.
    static func renderSettings(_ args: [String]) -> Int32 {
        guard args.count >= 2 else {
            print("uso: --render-settings <\(SettingsTab.allCases.map(\.rawValue).joined(separator: "|"))|all> "
                  + "<salida.png o carpeta> [light|dark] [--wait N] [--expand <proveedor>] [--manual <proveedor>] [--height N] [--missing <proveedor|all>]")
            return 2
        }
        let tabs: [SettingsTab]
        if args[0] == "all" { tabs = SettingsTab.allCases }
        else if let t = SettingsTab.parse(args[0]) { tabs = [t] }
        else { print("pestaña desconocida: \(args[0])"); return 2 }
        let env = ProcessInfo.processInfo.environment
        var appearanceName: NSAppearance.Name?
        var wait = Double(env["VISTAZO_RENDER_WAIT"] ?? "") ?? 0
        var expand: Set<ProviderKind> = []
        var manual: Set<ProviderKind> = []
        var height = SettingsWindow.size.height
        var missing: Set<ProviderKind> = []
        var i = 2
        while i < args.count {
            let a = args[i]
            switch a {
            case "dark": appearanceName = .darkAqua
            case "light": appearanceName = .aqua
            case "--wait" where i + 1 < args.count: wait = Double(args[i + 1]) ?? wait; i += 1
            case "--height" where i + 1 < args.count: height = Double(args[i + 1]).map { CGFloat($0) } ?? height; i += 1
            case "--missing" where i + 1 < args.count:
                if args[i + 1] == "all" { missing = Set(ProviderKind.allCases) }
                else if let k = ProviderKind.parse(args[i + 1]) { missing.insert(k) }
                i += 1
            case "--expand" where i + 1 < args.count, "--manual" where i + 1 < args.count:
                if let k = ProviderKind.parse(args[i + 1]) {
                    expand.insert(k)
                    if a == "--manual" { manual.insert(k) }
                } else { print("proveedor desconocido: \(args[i + 1])") }
                i += 1
            default:
                if a.hasPrefix("wait="), let w = Double(a.dropFirst(5)) { wait = w } else { print("ignoro «\(a)»") }
            }
            i += 1
        }
        let demo = env["VISTAZO_RENDER_DEMO"] == "1"
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let appearance = appearanceName.flatMap { NSAppearance(named: $0) }
        let out = URL(fileURLWithPath: args[1])
        let toDir = tabs.count > 1 || out.pathExtension.lowercased() != "png"
        if toDir { try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true) }
        SettingsStore.renderDemo = demo
        let store = SettingsStore.shared
        store.refresh()
        store.openGuides = expand
        store.openManual = manual
        if wait > 0 { settle(wait) }
        let center = ProviderStatusCenter.shared
        if !missing.isEmpty {
            var st = center.status
            for k in missing { st[k] = ProviderStatus(kind: k, path: nil) }
            center.preload(st)
        }
        center.frozen = wait > 0 || !missing.isEmpty
        var failed = false
        for t in tabs {
            store.tab = t
            let dest = toDir ? out.appendingPathComponent("ajustes-\(t.rawValue).png") : out
            let size = NSSize(width: SettingsWindow.size.width, height: height)
            if let png = render(SettingsRootView(store: store, height: height), size: size, appearance: appearance, active: demo) {
                do { try png.write(to: dest); print("OK \(t.rawValue) → \(dest.path)") }
                catch { print("FALLO \(t.rawValue): \(error)"); failed = true }
            } else {
                print("FALLO \(t.rawValue): no se pudo pintar"); failed = true
            }
        }
        return failed ? 1 : 0
    }

    /// Espera (como mucho `seconds`) a que se sepa el estado real de los proveedores y a que cargue el conocimiento.
    private static func settle(_ seconds: Double) {
        let center = ProviderStatusCenter.shared
        center.refresh(force: true)
        if Knowledge.shared.collections.isEmpty && !Knowledge.shared.loading { Knowledge.shared.reload() }
        let t0 = Date()
        while Date().timeIntervalSince(t0) < seconds, !(center.resolved && !Knowledge.shared.loading) {
            _ = CFRunLoopRunInMode(.defaultMode, 0.05, false)
        }
        _ = CFRunLoopRunInMode(.defaultMode, 0.1, false)   // deja guardar las listas de modelos
        let st = ProviderKind.allCases.map { "\($0.name): \(center.status[$0]?.summary ?? "sin respuesta")" }
        print("estado (\(String(format: "%.1f", Date().timeIntervalSince(t0))) s): " + st.joined(separator: " · "))
    }

    /// Ventana solo para pintar: se declara activa para que los controles (interruptores, botón principal) salgan con el
    /// color de acento, como en la ventana de verdad. Los métodos con «_» son los que AppKit consulta para ese aspecto;
    /// solo se usan en este dibujo fuera de pantalla.
    private final class ActiveWindow: NSWindow {
        override var isKeyWindow: Bool { true }
        override var isMainWindow: Bool { true }
        @objc func _hasActiveControls() -> Bool { true }
        @objc func _hasActiveAppearance() -> Bool { true }
        @objc func _hasActiveAppearanceIgnoringKeyFocus() -> Bool { true }
        @objc func _hasKeyAppearance() -> Bool { true }
        @objc func _hasMainAppearance() -> Bool { true }
        @objc func hasKeyAppearance() -> Bool { true }
        @objc func hasMainAppearance() -> Bool { true }
    }

    private static func render<V: View>(_ view: V, size: NSSize, appearance: NSAppearance?, active: Bool = false) -> Data? {
        let frame = NSRect(origin: NSPoint(x: -20000, y: -20000), size: size)
        let w = active ? ActiveWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
            : NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
        if let appearance { w.appearance = appearance }
        let host: NSView = active ? NSHostingView(rootView: view.environment(\.controlActiveState, .key))
            : NSHostingView(rootView: view)
        host.frame = NSRect(origin: .zero, size: size)
        w.contentView = host
        w.orderFrontRegardless()
        for _ in 0..<6 {
            host.layoutSubtreeIfNeeded()
            host.display()
            RunLoop.main.run(until: Date().addingTimeInterval(0.08))
        }
        let scale = 2
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale,
                                         pixelsHigh: Int(size.height) * scale, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = size
        // Fondo de ventana debajo (cacheDisplay no pinta el fondo de la NSWindow).
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        w.effectiveAppearance.performAsCurrentDrawingAppearance {
            NSColor.windowBackgroundColor.setFill()
            NSRect(origin: .zero, size: size).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        host.cacheDisplay(in: host.bounds, to: rep)
        w.orderOut(nil)
        return rep.representation(using: .png, properties: [:])
    }
}
