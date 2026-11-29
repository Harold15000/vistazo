import Foundation

// MARK: - Modelos (movido desde Config.swift)

/// Un modelo elegible. `id` tiene la forma "proveedor:modelo" y es lo que se guarda en config.json:
/// "claude:fable", "chatgpt" (codex con el modelo por defecto de la cuenta), "codex:<slug>", "agy:<slug>", "grok:<modelo>".
struct ModelChoice: Hashable {
    let id: String
    let provider: String  // "claude" | "codex" | "agy" | "grok"
    let model: String
    let label: String
}

enum Catalog {
    static let claude: [ModelChoice] = [
        ModelChoice(id: "claude:fable", provider: "claude", model: "fable", label: "Claude Fable"),
        ModelChoice(id: "claude:sonnet", provider: "claude", model: "sonnet", label: "Claude Sonnet"),
        ModelChoice(id: "claude:opus", provider: "claude", model: "opus", label: "Claude Opus"),
        ModelChoice(id: "claude:haiku", provider: "claude", model: "haiku", label: "Claude Haiku"),
    ]
    static let chatgpt = ModelChoice(id: "chatgpt", provider: "codex", model: "", label: "ChatGPT")

    /// Modelos de un proveedor: los fijos más los que haya devuelto su CLI la última vez que se refrescó.
    static func models(_ k: ProviderKind) -> [ModelChoice] {
        switch k {
        case .claude: return claude
        case .codex: return [chatgpt] + Settings.shared.providerModels(k).map { choice(k, $0) }
        case .agy, .grok: return Settings.shared.providerModels(k).map { choice(k, $0) }
        }
    }

    static func choice(_ k: ProviderKind, _ model: String) -> ModelChoice {
        if k == .codex && model.isEmpty { return chatgpt }
        return ModelChoice(id: "\(k.rawValue):\(model)", provider: k.rawValue, model: model, label: "\(k.short) \(pretty(k, model))")
    }

    static func pretty(_ k: ProviderKind, _ m: String) -> String {
        switch k {
        case .claude: return m.prefix(1).uppercased() + m.dropFirst()
        case .codex: return m.uppercased().replacingOccurrences(of: "GPT-", with: "")
        case .agy: return m.replacingOccurrences(of: "gemini-", with: "").replacingOccurrences(of: "-", with: " ")
        case .grok: return m.replacingOccurrences(of: "grok-", with: "")
        }
    }

    static var all: [ModelChoice] { ProviderKind.allCases.flatMap { models($0) } }

    /// Los de proveedores con el CLI instalado (Claude siempre, como hasta ahora: es el de por defecto).
    static var available: [ModelChoice] {
        ProviderKind.allCases.filter { $0 == .claude || $0.binary() != nil }.flatMap { models($0) }
    }

    /// Acepta los ids de siempre ("claude:fable", "chatgpt") y cualquier "proveedor:modelo" aunque el modelo no esté
    /// en la lista (p. ej. uno nuevo escrito a mano en config.json). Lo desconocido cae en Claude Fable.
    static func find(_ id: String) -> ModelChoice {
        if let c = all.first(where: { $0.id == id }) { return c }
        let parts = id.split(separator: ":", maxSplits: 1).map(String.init)
        if parts.count == 2, let k = ProviderKind(rawValue: parts[0]), !parts[1].isEmpty { return choice(k, parts[1]) }
        if let k = ProviderKind(rawValue: id) { return models(k).first ?? choice(k, k.defaultModels.first ?? "") }
        return claude[0]
    }
}
