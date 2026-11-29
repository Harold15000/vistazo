import AppKit
import SwiftUI

// MARK: - Iconos

/// Iconos de los proveedores al tamaño justo. Son vectoriales (PDF de ProviderLogos): salen nítidos a 1x y a 2x.
@MainActor
enum ProviderIcons {
    private static var cache: [String: NSImage] = [:]

    /// `provider`: "claude", "codex", "agy", "grok" (o los alias que acepta ProviderLogos).
    static func image(_ provider: String, size: CGFloat) -> NSImage? {
        let key = "\(provider)@\(size)"
        if let im = cache[key] { return im }
        guard let src = ProviderLogos.image(provider), let im = src.copy() as? NSImage else { return nil }
        im.size = NSSize(width: size, height: size)
        cache[key] = im
        return im
    }
}

/// Icono de un proveedor (azulejo redondeado). Si faltara el logo, su inicial sobre gris.
struct ProviderIcon: View {
    let kind: ProviderKind
    var size: CGFloat = 28

    var body: some View {
        Group {
            if let img = ProviderIcons.image(kind.rawValue, size: size) {
                Image(nsImage: img)
            } else {
                RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                    .fill(Color.gray.gradient)
                    .overlay(Text(String(kind.name.prefix(1)))
                        .font(.system(size: size * 0.45, weight: .semibold)).foregroundStyle(.white))
            }
        }
        .frame(width: size, height: size)
        // Filo muy suave: el azulejo negro de Grok no se pierde sobre el fondo oscuro.
        .overlay(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5))
        .accessibilityLabel(kind.name)
    }
}

// MARK: - Qué hace falta y cómo se conecta cada uno

extension ProviderKind {
    /// Acepta el id (claude, codex, agy, grok) o el nombre (chatgpt, openai, antigravity, gemini, xai…).
    static func parse(_ s: String) -> ProviderKind? {
        switch s.lowercased() {
        case "claude", "anthropic": return .claude
        case "codex", "chatgpt", "openai": return .codex
        case "agy", "antigravity", "gemini", "google": return .agy
        case "grok", "xai", "x": return .grok
        default: return nil
        }
    }

    private static func url(_ s: String) -> URL { URL(string: s)! }

    var plansURL: URL {
        switch self {
        case .claude: return Self.url("https://claude.com/pricing")
        case .codex: return Self.url("https://chatgpt.com/pricing")
        case .agy: return Self.url("https://antigravity.google")
        case .grok: return Self.url("https://grok.com/plans")
        }
    }

    var docsURL: URL {
        switch self {
        case .claude: return Self.url("https://docs.claude.com/en/docs/claude-code/overview")
        case .codex: return Self.url("https://developers.openai.com/codex/cli")
        case .agy: return Self.url("https://antigravity.google/docs/cli")
        case .grok: return Self.url("https://docs.x.ai/build/overview")
        }
    }

    /// Solo ChatGPT: su app para Mac ya trae codex.
    var appDownloadURL: URL? { self == .codex ? Self.url("https://chatgpt.com/download") : nil }

    /// Programa que usa Vistazo por debajo.
    var cliName: String {
        switch self {
        case .claude: return "Claude Code"
        case .codex: return "Codex"
        case .agy: return "Antigravity CLI"
        case .grok: return "Grok CLI"
        }
    }

    /// Paso 1: la cuenta que hace falta.
    var accountTitle: String {
        switch self {
        case .claude: return "Suscripción Claude Pro o Max"
        case .codex: return "Suscripción ChatGPT Plus o Pro"
        case .agy: return "Cuenta de Google"
        case .grok: return "SuperGrok o X Premium+"
        }
    }

    var accountDetail: String {
        switch self {
        case .claude: return "Vistazo usa tu suscripción, sin claves de API."
        case .codex: return "Vistazo usa tu cuenta de ChatGPT, sin claves de API."
        case .agy: return "El uso disponible depende del plan de tu cuenta."
        case .grok: return "Hace falta una de las dos suscripciones."
        }
    }

    var installDetail: String {
        switch self {
        case .codex: return "Ya viene con la app de ChatGPT para Mac. Sin la app, Instalar lo pone desde Terminal."
        default: return "Abre Terminal con el instalador oficial; puede pedirte que confirmes."
        }
    }

    var connectDetail: String {
        let who: String
        switch self {
        case .claude: who = "tu cuenta de Claude"
        case .codex: who = "tu cuenta de ChatGPT"
        case .agy: who = "tu cuenta de Google"
        case .grok: who = "tu cuenta de X o de Grok"
        }
        return "Abre Terminal y el navegador; entra con \(who). Vistazo lo detecta solo."
    }

    /// Para hacerlo a mano en Terminal (los mismos comandos que lanza Vistazo).
    var manualInstall: String {
        switch self {
        case .codex: return "brew install --cask codex"
        default: return installCommand
        }
    }

    var manualLogin: String {
        switch self {
        case .claude: return "claude auth login --claudeai"
        case .codex: return "codex login"
        case .agy: return "agy acp --login"
        case .grok: return "grok login"
        }
    }
}

// MARK: - Estado compartido (Proveedores y Primeros pasos)

/// Estado de los proveedores para toda la ventana de Ajustes. Tras Instalar o Conectar vuelve a mirar solo cada pocos
/// segundos (2 min como mucho) hasta que el proveedor llega al estado esperado.
@MainActor
final class ProviderStatusCenter: ObservableObject {
    static let shared = ProviderStatusCenter()
    enum Goal { case install, connect }

    @Published private(set) var status: [ProviderKind: ProviderStatus] = [:]
    @Published private(set) var checking: Set<ProviderKind> = []
    @Published private(set) var watching: [ProviderKind: Goal] = [:]
    private var timers: [ProviderKind: Timer] = [:]
    private var since: [ProviderKind: Date] = [:]
    static let pollEvery = 3.0
    static var pollFor = 120.0   // `--providers-watch` lo acorta para probarlo

    init() {
        for k in ProviderKind.allCases { if let c = ProviderRegistry.cached(k) { status[k] = c } }
    }

    /// Para pintar con un estado dado (`--render-providers`, `--render-settings --missing`).
    func preload(_ st: [ProviderKind: ProviderStatus]) { status = st }
    /// Solo al pintar: deja el estado quieto (sin comprobaciones nuevas a medio dibujo).
    var frozen = false

    var connected: [ProviderKind] { ProviderKind.allCases.filter { status[$0]?.session == .connected } }
    /// Instalados y sin «Sin sesión» comprobado (los de sesión dudosa también pueden responder).
    var usable: [ProviderKind] {
        ProviderKind.allCases.filter { k in status[k].map { $0.installed && $0.session != .disconnected } ?? false }
    }

    /// Proveedor del modelo `id` («claude:fable», «chatgpt»…) si se sabe que no puede responder (sin instalar o sin sesión).
    func unavailable(_ id: String) -> ProviderKind? {
        guard let k = ProviderKind(rawValue: Catalog.find(id).provider), let st = status[k] else { return nil }
        return !st.installed || st.session == .disconnected ? k : nil
    }
    /// Ya se sabe el estado de los cuatro y no hay ninguna comprobación en marcha.
    var resolved: Bool { checking.isEmpty && ProviderKind.allCases.allSatisfy { status[$0] != nil } }

    func refresh(force: Bool = false) {
        for k in ProviderKind.allCases { refresh(k, force: force) }
    }

    func refresh(_ k: ProviderKind, force: Bool = false) {
        guard !checking.contains(k), !frozen else { return }
        // Lo comprobado hace menos de 15 s vale (lo mismo que la caché de ProviderRegistry): sin parpadeo de «Comprobando».
        if !force, let s = status[k], Date().timeIntervalSince(s.checked) < 15, s.path == k.binary() { return }
        checking.insert(k)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let st = ProviderRegistry.status(k, force: force)
            DispatchQueue.main.async { self?.update(k, st) }
        }
    }

    private func update(_ k: ProviderKind, _ st: ProviderStatus) {
        status[k] = st
        checking.remove(k)
        if let g = watching[k], g == .install ? st.installed : (st.session == .connected) { stopWatching(k) }
    }

    /// Vuelve a mirar `k` cada `pollEvery` s durante `pollFor` s, o hasta que llegue a `goal`.
    func watch(_ k: ProviderKind, for goal: Goal) {
        timers[k]?.invalidate()
        watching[k] = goal
        since[k] = Date()
        timers[k] = Timer.scheduledTimer(withTimeInterval: Self.pollEvery, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll(k) }
        }
    }

    private func poll(_ k: ProviderKind) {
        guard watching[k] != nil else { return }
        if Date().timeIntervalSince(since[k] ?? .distantPast) > Self.pollFor { stopWatching(k); return }
        refresh(k, force: true)
    }

    func stopWatching(_ k: ProviderKind) {
        timers[k]?.invalidate()
        timers[k] = nil
        watching[k] = nil
        since[k] = nil
    }

    /// Abre Terminal con el instalador oficial y se queda mirando hasta que aparezca instalado.
    func install(_ k: ProviderKind) {
        ProviderRegistry.install(k)
        watch(k, for: .install)
    }

    /// Abre Terminal (y el navegador) para iniciar sesión y se queda mirando hasta que salga «Conectado».
    func connect(_ k: ProviderKind) {
        guard k.binary() != nil else { install(k); return }
        ProviderRegistry.connect(k)
        watch(k, for: .connect)
    }
}

// MARK: - Guía «Cómo conectar»

/// Pasos numerados, con un botón directo en cada uno. El paso que toca ahora lleva el número resaltado.
struct ProviderGuideView: View {
    let kind: ProviderKind
    @ObservedObject var model: ProvidersModel
    @ObservedObject private var center = ProviderStatusCenter.shared
    @ObservedObject private var store = SettingsStore.shared
    @State private var copied: String?

    private var manual: Bool { store.openManual.contains(kind) }

    private var st: ProviderStatus? { center.status[kind] }
    private var installed: Bool { st?.installed ?? false }
    private var connected: Bool { st?.session == .connected }
    private var testResult: String? { model.tests[kind] }
    private var testOK: Bool {
        guard let t = testResult else { return false }
        return !t.hasPrefix("Error") && !t.hasPrefix("Probando")
    }

    /// Paso que toca ahora (0: ninguno).
    private var current: Int {
        guard let st else { return 0 }
        if !st.installed { return 2 }
        if st.session == .disconnected { return 3 }
        return testOK ? 0 : 4
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            step(1, done: connected, title: kind.accountTitle, detail: kind.accountDetail) {
                Button("Ver planes") { NSWorkspace.shared.open(kind.plansURL) }
                    .help(kind.plansURL.absoluteString)
            }
            step(2, done: installed, title: "Instalar \(kind.cliName)", detail: kind.installDetail,
                 link: kind.appDownloadURL.map { ("Descargar la app de ChatGPT", $0) }) {
                Button(installed ? "Reinstalar" : "Instalar") { center.install(kind) }
                    .help("Abre Terminal con el instalador oficial")
            }
            step(3, done: connected, title: "Iniciar sesión", detail: kind.connectDetail) {
                Button(connected ? "Reconectar" : "Conectar") { center.connect(kind) }
                    .disabled(!installed)
                    .help(connected ? "Vuelve a iniciar sesión (por ejemplo, con otra cuenta)"
                          : "Abre Terminal y el navegador para iniciar sesión")
            }
            step(4, done: testOK, title: "Probar",
                 detail: testResult ?? "Resuelve una pregunta de prueba con tu cuenta.",
                 detailColor: (testResult ?? "").hasPrefix("Error") ? .red : .secondary) {
                Button("Probar") { model.probe(kind) }
                    .disabled(!installed || st?.session == .disconnected || model.testing.contains(kind))
                    .help("Resuelve una pregunta de prueba con este proveedor")
            }
            HStack(spacing: 16) {
                Link(destination: kind.docsURL) {
                    Label("Documentación", systemImage: "book")
                }
                .help(kind.docsURL.absoluteString)
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        if manual { store.openManual.remove(kind) } else { store.openManual.insert(kind) }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text("Si prefieres hacerlo a mano")
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8, weight: .bold))
                            .rotationEffect(.degrees(manual ? 180 : 0))
                    }
                }
                .buttonStyle(.link)
                Spacer(minLength: 0)
            }
            .font(.subheadline)
            .padding(.leading, 28)
            if manual { manualCommands.padding(.leading, 28) }
        }
        .task(id: copied) {
            guard copied != nil else { return }
            try? await Task.sleep(for: .seconds(1.5))
            copied = nil
        }
    }

    private func step<B: View>(_ n: Int, done: Bool, title: String, detail: String, detailColor: Color = .secondary,
                               link: (String, URL)? = nil, @ViewBuilder button: () -> B) -> some View {
        HStack(alignment: .top, spacing: 10) {
            badge(n, done: done, current: n == current)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout.weight(.medium))
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(detailColor)
                    .fixedSize(horizontal: false, vertical: true)
                if let link {
                    Link(destination: link.1) {
                        Label(link.0, systemImage: "arrow.down.circle")
                    }
                    .font(.subheadline)
                    .padding(.top, 2)
                    .help(link.1.absoluteString)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            button()
                .controlSize(.small)
                .frame(width: 84, alignment: .trailing)
        }
    }

    @ViewBuilder
    private func badge(_ n: Int, done: Bool, current: Bool) -> some View {
        if done {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 16))
                .foregroundStyle(.green)
                .frame(width: 18, height: 18)
        } else {
            Text("\(n)")
                .font(.system(size: 10.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(current ? Color.white : Color.secondary)
                .frame(width: 18, height: 18)
                .background(Circle().fill(current ? Color.accentColor : Color.clear))
                .overlay(Circle().strokeBorder(current ? Color.clear : Color.secondary.opacity(0.5), lineWidth: 1))
        }
    }

    private var manualCommands: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("En Terminal, pega estos comandos uno a uno:")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            command("Instalar", kind.manualInstall)
            command("Iniciar sesión", kind.manualLogin)
        }
    }

    private func command(_ title: String, _ cmd: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .center, spacing: 8) {
                Text(cmd)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color(nsColor: .textBackgroundColor)))
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color(nsColor: .separatorColor)))
                Button(copied == cmd ? "Copiado" : "Copiar") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(cmd, forType: .string)
                    copied = cmd
                }
                .controlSize(.small)
                .frame(width: 84, alignment: .trailing)
            }
        }
    }
}
