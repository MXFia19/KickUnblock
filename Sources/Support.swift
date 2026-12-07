import SwiftUI

enum Fmt {
    /// 1 234 → « 1.2K » (anglais) ou « 1,2 k » (français).
    static func count(_ n: Int?) -> String {
        guard let n else { return "" }
        let french = Settings.shared.isFrench
        let text: String
        if n >= 1_000_000 {
            text = String(format: "%.1f", Double(n) / 1_000_000) + (french ? " M" : "M")
        } else if n >= 10_000 {
            text = String(format: "%.0f", Double(n) / 1_000) + (french ? " k" : "K")
        } else if n >= 1_000 {
            text = String(format: "%.1f", Double(n) / 1_000) + (french ? " k" : "K")
        } else {
            text = "\(n)"
        }
        return french ? text.replacingOccurrences(of: ".", with: ",") : text
    }

    static func clock(_ seconds: Int) -> String {
        let h = seconds / 3600, m = (seconds % 3600) / 60, s = seconds % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// Temps écoulé depuis le début d'un direct (« 2:14:05 »).
    static func uptime(_ start: Date?, now: Date = Date()) -> String? {
        guard let start else { return nil }
        return clock(max(0, Int(now.timeIntervalSince(start))))
    }

    static func relative(_ date: Date?) -> String {
        guard let date else { return "" }
        let f = RelativeDateTimeFormatter()
        f.locale = Settings.shared.locale
        f.unitsStyle = .short
        return f.localizedString(for: date, relativeTo: Date())
    }

    static func time(_ date: Date?) -> String {
        guard let date else { return "" }
        let f = DateFormatter()
        f.locale = Settings.shared.locale
        f.timeStyle = .short
        return f.string(from: date)
    }

    /// Date et heure (« 9 déc. 2026 à 18:00 »).
    static func dateTime(_ date: Date?) -> String {
        guard let date else { return "" }
        let f = DateFormatter()
        f.locale = Settings.shared.locale
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: date)
    }

    /// Jour d'un planning : « Aujourd'hui », « Demain » ou « Lundi 14 décembre ».
    static func day(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return L("Today") }
        if calendar.isDateInTomorrow(date) { return L("Tomorrow") }
        let f = DateFormatter()
        f.locale = Settings.shared.locale
        f.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        let text = f.string(from: date)
        guard let first = text.first else { return text }
        return String(first).uppercased() + text.dropFirst()
    }

    /// Éléments non vides, séparés par « · ».
    static func joined(_ parts: [String?]) -> String {
        parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// Mise en page « au fil du texte » : mots et emotes du chat.
struct FlowLayout: Layout {
    var spacing: CGFloat = 4
    var lineSpacing: CGFloat = 2

    private func size(of view: LayoutSubview, maxWidth: CGFloat) -> CGSize {
        let s = view.sizeThatFits(.unspecified)
        return s.width > maxWidth ? view.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil)) : s
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let s = size(of: view, maxWidth: maxWidth)
            if x > 0 && x + s.width > maxWidth {
                y += line + lineSpacing
                x = 0
                line = 0
            }
            x += s.width + spacing
            line = max(line, s.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: min(widest, maxWidth), height: y + line)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, line: CGFloat = 0
        for view in subviews {
            let s = size(of: view, maxWidth: bounds.width)
            if x > bounds.minX && x + s.width > bounds.maxX {
                y += line + lineSpacing
                x = bounds.minX
                line = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            line = max(line, s.height)
        }
    }
}

/// Lien d'un réseau social de la page « À propos » (pseudo ou adresse).
enum Social {
    static func url(_ kind: String, _ value: String?) -> URL? {
        guard let raw = value?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else { return nil }
        if raw.lowercased().hasPrefix("http") { return URL(string: raw) }
        let handle = raw.hasPrefix("@") ? String(raw.dropFirst()) : raw
        let encoded = handle.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? handle
        switch kind {
        case "twitter": return URL(string: "https://x.com/\(encoded)")
        case "instagram": return URL(string: "https://instagram.com/\(encoded)")
        case "youtube": return URL(string: "https://www.youtube.com/@\(encoded)")
        case "tiktok": return URL(string: "https://www.tiktok.com/@\(encoded)")
        case "discord": return URL(string: "https://discord.gg/\(encoded)")
        case "facebook": return URL(string: "https://facebook.com/\(encoded)")
        default: return nil
        }
    }
}
