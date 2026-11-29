import AppKit
import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case general, shortcuts, appearance, instructions, providers, knowledge, about
    var id: String { rawValue }

    var title: String {
        switch self {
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
            ?? (k == "acerca" ? .about : nil)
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
    }
}

struct SettingsRootView: View {
    @ObservedObject var store: SettingsStore

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            pane
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: SettingsWindow.size.width, height: SettingsWindow.size.height)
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

    /// `--render-settings <pestaña|all> <salida.png|carpeta> [light|dark]`: pinta la ventana a PNG a 2x.
    static func renderSettings(_ args: [String]) -> Int32 {
        guard args.count >= 2 else {
            print("uso: --render-settings <\(SettingsTab.allCases.map(\.rawValue).joined(separator: "|"))|all> "
                  + "<salida.png o carpeta> [light|dark]")
            return 2
        }
        let tabs: [SettingsTab]
        if args[0] == "all" { tabs = SettingsTab.allCases }
        else if let t = SettingsTab.parse(args[0]) { tabs = [t] }
        else { print("pestaña desconocida: \(args[0])"); return 2 }
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let appearance: NSAppearance? = args.count > 2
            ? NSAppearance(named: args[2] == "dark" ? .darkAqua : .aqua) : nil
        let out = URL(fileURLWithPath: args[1])
        let toDir = tabs.count > 1 || out.pathExtension.lowercased() != "png"
        if toDir { try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true) }
        let store = SettingsStore.shared
        var failed = false
        for t in tabs {
            store.tab = t
            let dest = toDir ? out.appendingPathComponent("ajustes-\(t.rawValue).png") : out
            if let png = render(SettingsRootView(store: store), appearance: appearance) {
                do { try png.write(to: dest); print("OK \(t.rawValue) → \(dest.path)") }
                catch { print("FALLO \(t.rawValue): \(error)"); failed = true }
            } else {
                print("FALLO \(t.rawValue): no se pudo pintar"); failed = true
            }
        }
        return failed ? 1 : 0
    }

    private static func render<V: View>(_ view: V, appearance: NSAppearance?) -> Data? {
        let size = SettingsWindow.size
        let w = NSWindow(contentRect: NSRect(origin: NSPoint(x: -20000, y: -20000), size: size),
                         styleMask: [.titled], backing: .buffered, defer: false)
        if let appearance { w.appearance = appearance }
        let host = NSHostingView(rootView: view)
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
