import AppKit
import SwiftUI

extension Settings {
    /// Ya se probó la pregunta de ejemplo desde Primeros pasos (con alguna IA conectada).
    var demoTried: Bool {
        get { raw["demoTried"] as? Bool ?? false }
        set { raw["demoTried"] = newValue }
    }
}

/// Pestaña «Primeros pasos»: lista de comprobación con el estado real y un botón directo en cada paso.
struct StartPane: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject private var center = ProviderStatusCenter.shared
    @ObservedObject private var kb = Knowledge.shared
    @State private var thumb = DemoQuestion.image()

    private enum Step { case permission, provider, demo }

    private var key: String { HotKeys.displayName(for: "toggle") }
    private var connected: [ProviderKind] { center.connected }

    /// El primer paso imprescindible sin hacer: su botón va resaltado.
    private var next: Step? {
        if !store.permission { return .permission }
        if connected.isEmpty { return center.resolved ? .provider : nil }
        if switchTo != nil { return nil }
        if !store.s.demoTried { return .demo }
        return nil
    }

    var body: some View {
        Form {
            Section {
                permissionRow
                providerRow
                demoRow
                shortcutRow
                knowledgeRow
                autostartRow
            } header: {
                intro
            }
        }
        .formStyle(.grouped)
        .onAppear {
            store.recheckPermission()
            center.refresh()
            if kb.collections.isEmpty && !kb.loading { kb.reload() }
        }
        .task {
            // El permiso se concede en Ajustes del sistema: se mira cada 2 s mientras esta pestaña esté a la vista.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                store.recheckPermission()
            }
        }
    }

    // MARK: Cabecera

    @ViewBuilder
    private var intro: some View {
        Group {
            if key.isEmpty {
                Text("Asigna un atajo en Atajos para empezar a usar Vistazo.")
            } else {
                Text("Pon la pregunta delante y pulsa \(Text(key).fontWeight(.semibold).foregroundStyle(.primary)); vuelve a pulsarlo para ocultar.")
            }
        }
        .font(.body)
        .fontWeight(.regular)
        .foregroundStyle(.secondary)
        .textCase(nil)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.bottom, 4)
    }

    // MARK: Pasos

    private var permissionRow: some View {
        row(done: store.permission, title: "Permiso de Grabación de pantalla") {
            Text(store.permission
                 ? "Concedido: Vistazo puede ver la ventana que tienes delante."
                 : "Hace falta para ver la pregunta. Al concederlo, Vistazo se reinicia solo.")
        } trailing: {
            if !store.permission {
                action("Conceder", prominent: next == .permission) {
                    Capture.requestPermission()
                    Capture.openPermissionSettings()
                }
                .help("Abre Ajustes del sistema › Privacidad y seguridad › Grabación de pantalla")
            }
        }
    }

    /// El modelo por defecto es de un proveedor que no puede responder, pero hay otro conectado: se ofrece cambiar.
    private var switchTo: (from: ProviderKind, to: ProviderKind)? {
        guard let from = center.unavailable(store.s.model), let to = connected.first else { return nil }
        return (from, to)
    }

    private var providerRow: some View {
        row(done: !connected.isEmpty, title: "Conectar una IA") {
            if !connected.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        ForEach(connected) { ProviderIcon(kind: $0, size: 16) }
                        Text("\(connected.count) \(connected.count == 1 ? "conectado" : "conectados"): \(names(connected))")
                            .lineLimit(1)
                    }
                    if let sw = switchTo {
                        Text("Tu modelo por defecto es de \(sw.from.name), que no está conectado.")
                            .foregroundStyle(.orange)
                    }
                }
            } else if !center.resolved {
                Text("Comprobando…")
            } else {
                Text("Claude, ChatGPT, Antigravity o Grok, con tu suscripción.")
            }
        } trailing: {
            if let sw = switchTo {
                action("Usar \(sw.to.name)", prominent: true) { use(sw.to) }
                    .help("Pone \(sw.to.name) como modelo por defecto (y a fondo, si tampoco está conectado)")
            } else {
                action("Ir a Proveedores", prominent: next == .provider) {
                    if connected.isEmpty { store.openGuides.insert(.claude) }
                    store.tab = .providers
                }
            }
        }
    }

    private var demoRow: some View {
        let blocked = center.resolved && center.usable.isEmpty
        return row(done: store.s.demoTried, title: "Probar Vistazo") {
            Text(blocked
                 ? "Conecta antes una IA (paso anterior)."
                 : "Resuelve una pregunta de ejemplo y enseña la respuesta en la cápsula.")
        } trailing: {
            HStack(spacing: 10) {
                Image(nsImage: thumb)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 48, height: 30)
                    .clipShape(RoundedRectangle(cornerRadius: 3))
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color(nsColor: .separatorColor)))
                    .help("Pregunta de ejemplo: \(DemoQuestion.question)")
                action("Probar ahora", prominent: next == .demo) { runDemo() }
                    .disabled(blocked)
                    .help("Resuelve la pregunta de ejemplo con tu IA y enseña la cápsula de verdad")
            }
        }
    }

    private var shortcutRow: some View {
        row(done: !key.isEmpty, title: "Tu atajo principal") {
            Text(key.isEmpty ? "Sin atajo: asígnale uno para poder usar Vistazo." : "Resuelve lo que tienes delante; otra pulsación lo oculta.")
        } trailing: {
            HStack(spacing: 10) {
                if !key.isEmpty {
                    Text(key)
                        .font(.system(.body, design: .rounded).weight(.medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Color(nsColor: .controlBackgroundColor)))
                        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color(nsColor: .separatorColor)))
                }
                action("Cambiar", prominent: false) { store.tab = .shortcuts }
            }
        }
    }

    private var knowledgeRow: some View {
        let docs = kb.collections.reduce(0) { $0 + $1.docs.count }
        let cols = kb.collections.filter { !$0.docs.isEmpty }.count
        return row(done: docs > 0, title: "Añadir tu temario (opcional)") {
            Text(docs > 0
                 ? "\(docs) \(docs == 1 ? "documento" : "documentos") en \(cols) \(cols == 1 ? "colección" : "colecciones")."
                 : "Vistazo consultará tus apuntes al responder.")
        } trailing: {
            action("Ir a Conocimiento", prominent: false) { store.tab = .knowledge }
        }
    }

    private var autostartRow: some View {
        row(done: store.autostartOn, title: "Abrir al iniciar sesión") {
            Text("Vistazo arranca solo al encender el Mac.")
        } trailing: {
            Toggle("Abrir al iniciar sesión", isOn: Binding(get: { store.autostartOn }, set: { store.setAutostart($0) }))
                .toggleStyle(.switch)
                .labelsHidden()
        }
    }

    // MARK: Piezas

    private func row<D: View, T: View>(done: Bool, title: String, @ViewBuilder detail: () -> D,
                                       @ViewBuilder trailing: () -> T) -> some View {
        HStack(spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 17))
                .foregroundStyle(done ? AnyShapeStyle(Color.green) : AnyShapeStyle(.tertiary))
                .frame(width: 20)
                .accessibilityLabel(done ? "Hecho" : "Pendiente")
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                detail()
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func action(_ title: String, prominent: Bool, _ run: @escaping () -> Void) -> some View {
        if prominent {
            Button(title, action: run).buttonStyle(.borderedProminent)
        } else {
            Button(title, action: run)
        }
    }

    private func names(_ ks: [ProviderKind]) -> String {
        let n = ks.map(\.name)
        guard n.count > 1 else { return n.first ?? "" }
        return n.dropLast().joined(separator: ", ") + " y " + n[n.count - 1]
    }

    /// Modelo por defecto (y el «a fondo», si tampoco puede responder) al primero del proveedor `k`.
    private func use(_ k: ProviderKind) {
        guard let first = Catalog.models(k).first else { return }
        store.objectWillChange.send()
        store.s.model = first.id
        if center.unavailable(store.s.deepModel) != nil { store.s.deepModel = first.id }
        store.commit()
    }

    private func runDemo() {
        NotificationCenter.default.post(name: .vistazoRunDemo, object: nil)
        guard !connected.isEmpty, !store.s.demoTried else { return }
        store.objectWillChange.send()
        store.s.demoTried = true
        // Sin commit(): avisar de un cambio de ajustes volvería a precalentar el modelo justo cuando responde.
        store.s.save()
    }
}
