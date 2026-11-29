import Foundation

/// Registro mínimo en ~/Library/Logs/vistazo.log (tiempos y errores; el texto de las respuestas solo si se pide).
enum Log {
    private static let q = DispatchQueue(label: "vistazo.log")
    static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/vistazo.log")
    private static let fmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()

    /// Espera a que se escriba lo pendiente (antes de un exit).
    static func flush() { q.sync {} }

    static func w(_ s: String) {
        let line = "\(fmt.string(from: Date())) \(s)\n"
        q.async {
            guard let data = line.data(using: .utf8) else { return }
            let fm = FileManager.default
            if let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? NSNumber, size.intValue > 2_000_000 {
                let old = url.deletingPathExtension().appendingPathExtension("old.log")
                try? fm.removeItem(at: old)
                try? fm.moveItem(at: url, to: old)
            }
            if let h = try? FileHandle(forWritingTo: url) {
                defer { try? h.close() }
                _ = try? h.seekToEnd()
                try? h.write(contentsOf: data)
            } else {
                try? data.write(to: url)
            }
        }
    }
}
