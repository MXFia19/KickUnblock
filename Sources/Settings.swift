import Foundation
import SwiftUI

/// Langue de l'app : celle de l'iPhone (anglais, ou français s'il est en
/// français), ou choisie dans les réglages.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system, en, fr
    var id: String { rawValue }
}

/// Couleur d'accent de l'interface.
enum AccentChoice: String, CaseIterable, Identifiable {
    case green, lime, blue, purple, pink, orange, gold
    var id: String { rawValue }

    var color: Color {
        switch self {
        case .green: return Color(red: 0.18, green: 0.84, blue: 0.40)
        case .lime: return Color(red: 0.55, green: 0.98, blue: 0.20)
        case .blue: return Color(red: 0.24, green: 0.62, blue: 1.00)
        case .purple: return Color(red: 0.62, green: 0.40, blue: 1.00)
        case .pink: return Color(red: 1.00, green: 0.33, blue: 0.56)
        case .orange: return Color(red: 1.00, green: 0.55, blue: 0.22)
        case .gold: return Color(red: 1.00, green: 0.78, blue: 0.24)
        }
    }

    /// Texte posé sur l'accent : noir sur les couleurs claires, blanc sinon.
    var onColor: Color {
        switch self {
        case .purple, .pink, .blue: return .white
        default: return .black
        }
    }

    var title: String {
        switch self {
        case .green: return L("Green")
        case .lime: return L("Lime")
        case .blue: return L("Blue")
        case .purple: return L("Purple")
        case .pink: return L("Pink")
        case .orange: return L("Orange")
        case .gold: return L("Gold")
        }
    }
}

/// Fond de l'interface.
enum BackgroundChoice: String, CaseIterable, Identifiable {
    case carbon, black
    var id: String { rawValue }

    var title: String { self == .carbon ? L("Carbon") : L("Pure black") }
}

/// Chat à côté de la vidéo en paysage.
enum LandscapeChat: String, CaseIterable, Identifiable {
    case side, overlay, hidden
    var id: String { rawValue }

    var title: String {
        switch self {
        case .side: return L("Beside the video")
        case .overlay: return L("Over the video")
        case .hidden: return L("Hidden")
        }
    }

    var symbol: String {
        switch self {
        case .side: return "sidebar.right"
        case .overlay: return "square.stack"
        case .hidden: return "eye.slash"
        }
    }

    var next: LandscapeChat {
        switch self {
        case .side: return .overlay
        case .overlay: return .hidden
        case .hidden: return .side
        }
    }
}

/// Réglages, gardés sur l'iPhone.
final class Settings: ObservableObject {
    static let shared = Settings()
    private let store = UserDefaults.standard

    // Apparence
    @Published var language: AppLanguage { didSet { store.set(language.rawValue, forKey: "language") } }
    @Published var accent: AccentChoice { didSet { store.set(accent.rawValue, forKey: "accent") } }
    @Published var background: BackgroundChoice { didSet { store.set(background.rawValue, forKey: "background") } }
    @Published var startTab: AppTab { didSet { store.set(startTab.rawValue, forKey: "startTab") } }

    // Lecture
    /// Hauteur d'image maximale (0 : automatique).
    @Published var maxQuality: Int { didSet { store.set(maxQuality, forKey: "maxQuality") } }
    @Published var resumeVods: Bool { didSet { store.set(resumeVods, forKey: "resumeVods") } }
    @Published var autoPiP: Bool { didSet { store.set(autoPiP, forKey: "autoPiP") } }
    /// Lecteur maison (commandes de l'app) ; sinon le lecteur d'iOS.
    @Published var customPlayer: Bool { didSet { store.set(customPlayer, forKey: "customPlayer") } }
    /// Sous-titres automatiques de Kick dans la langue de l'app, quand il y en a.
    @Published var autoCaptions: Bool { didSet { store.set(autoCaptions, forKey: "autoCaptions") } }

    // Chat
    @Published var chatVisible: Bool { didSet { store.set(chatVisible, forKey: "chatVisible") } }
    @Published var chatTimestamps: Bool { didSet { store.set(chatTimestamps, forKey: "chatTimestamps") } }
    @Published var chatFontSize: Double { didSet { store.set(chatFontSize, forKey: "chatFontSize") } }
    @Published var landscapeChat: LandscapeChat { didSet { store.set(landscapeChat.rawValue, forKey: "landscapeChat") } }
    @Published var chatReplay: Bool { didSet { store.set(chatReplay, forKey: "chatReplay") } }
    @Published var sevenTV: Bool { didSet { store.set(sevenTV, forKey: "sevenTV") } }
    @Published var animatedEmotes: Bool { didSet { store.set(animatedEmotes, forKey: "animatedEmotes") } }
    @Published var hideCommands: Bool { didSet { store.set(hideCommands, forKey: "hideCommands") } }
    @Published var hideRepeats: Bool { didSet { store.set(hideRepeats, forKey: "hideRepeats") } }
    @Published var subAlerts: Bool { didSet { store.set(subAlerts, forKey: "subAlerts") } }
    /// Pseudos masqués dans le chat (minuscules).
    @Published var blockedUsers: [String] { didSet { store.set(blockedUsers, forKey: "blockedUsers") } }
    /// Mots masqués dans le chat (minuscules).
    @Published var blockedWords: [String] { didSet { store.set(blockedWords, forKey: "blockedWords") } }

    // Parcourir, notifications
    @Published var hideMature: Bool { didSet { store.set(hideMature, forKey: "hideMature") } }
    @Published var liveAlerts: Bool { didSet { store.set(liveAlerts, forKey: "liveAlerts") } }
    /// Langues des directs affichés (vide : toutes).
    @Published var liveLanguages: [String] { didSet { store.set(liveLanguages, forKey: "liveLanguages") } }
    /// Titres des directs traduits par Kick dans la langue de l'app.
    @Published var translateTitles: Bool { didSet { store.set(translateTitles, forKey: "translateTitles") } }

    init() {
        language = AppLanguage(rawValue: store.string(forKey: "language") ?? "") ?? .system
        accent = AccentChoice(rawValue: store.string(forKey: "accent") ?? "") ?? .green
        background = BackgroundChoice(rawValue: store.string(forKey: "background") ?? "") ?? .carbon
        startTab = AppTab(rawValue: store.string(forKey: "startTab") ?? "") ?? .home
        maxQuality = store.integer(forKey: "maxQuality")
        resumeVods = store.object(forKey: "resumeVods") as? Bool ?? true
        autoPiP = store.object(forKey: "autoPiP") as? Bool ?? true
        customPlayer = store.object(forKey: "customPlayer") as? Bool ?? true
        autoCaptions = store.bool(forKey: "autoCaptions")
        chatVisible = store.object(forKey: "chatVisible") as? Bool ?? true
        chatTimestamps = store.bool(forKey: "chatTimestamps")
        chatFontSize = store.object(forKey: "chatFontSize") as? Double ?? 15
        landscapeChat = LandscapeChat(rawValue: store.string(forKey: "landscapeChat") ?? "") ?? .side
        chatReplay = store.object(forKey: "chatReplay") as? Bool ?? true
        sevenTV = store.object(forKey: "sevenTV") as? Bool ?? true
        animatedEmotes = store.object(forKey: "animatedEmotes") as? Bool ?? true
        hideCommands = store.bool(forKey: "hideCommands")
        hideRepeats = store.object(forKey: "hideRepeats") as? Bool ?? true
        subAlerts = store.object(forKey: "subAlerts") as? Bool ?? true
        blockedUsers = store.stringArray(forKey: "blockedUsers") ?? []
        blockedWords = store.stringArray(forKey: "blockedWords") ?? []
        hideMature = store.bool(forKey: "hideMature")
        liveAlerts = store.bool(forKey: "liveAlerts")
        // Ancien réglage : une seule langue choisie dans l'accueil.
        liveLanguages = store.stringArray(forKey: "liveLanguages") ?? store.string(forKey: "homeLanguage").map { [$0] } ?? []
        translateTitles = store.object(forKey: "translateTitles") as? Bool ?? true
    }

    var isFrench: Bool {
        switch language {
        case .fr: return true
        case .en: return false
        case .system: return Locale.preferredLanguages.first?.hasPrefix("fr") ?? false
        }
    }

    var locale: Locale { Locale(identifier: isFrench ? "fr_FR" : "en_US") }

    /// Identité de l'apparence : l'interface est refaite quand elle change.
    var lookId: String { "\(language.rawValue)-\(accent.rawValue)-\(background.rawValue)" }

    func toggleLiveLanguage(_ code: String) {
        if let index = liveLanguages.firstIndex(of: code) {
            liveLanguages.remove(at: index)
        } else {
            liveLanguages.append(code)
        }
    }

    func block(user: String) {
        let u = user.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().replacingOccurrences(of: "@", with: "")
        guard !u.isEmpty, !blockedUsers.contains(u) else { return }
        blockedUsers.append(u)
    }

    func block(word: String) {
        let w = word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !w.isEmpty, !blockedWords.contains(w) else { return }
        blockedWords.append(w)
    }
}
