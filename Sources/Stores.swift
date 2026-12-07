import Foundation

/// Chaîne retenue (historique, VOD) : pseudo, nom, image.
struct ChannelRef: Codable, Hashable {
    let slug: String
    let name: String
    let avatar: String?

    var avatarURL: URL? { KImage.firstURL(avatar) }
}

/// Liste gardée sur l'iPhone, en JSON dans les réglages de l'app.
enum Saved {
    static func load<T: Decodable>(_ key: String, as type: T.Type) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    static func save<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data, forKey: key) }
    }
}

/// Chaînes suivies (pseudos en minuscules). Sans compte : gardées sur
/// l'iPhone. Connecté : celles du compte Kick, suivies et quittées sur Kick ;
/// la liste de l'iPhone est mise de côté et revient à la déconnexion.
final class Follows: ObservableObject {
    static let shared = Follows()
    static let key = "follows"
    private static let localKey = "follows.local"
    @Published private(set) var slugs: [String]
    /// Échec d'une action sur Kick (affiché par RootView).
    @Published var error: String?
    @Published private(set) var syncing = false
    @Published private(set) var importing = false

    init() {
        slugs = UserDefaults.standard.stringArray(forKey: Follows.key) ?? []
    }

    func isFollowed(_ slug: String) -> Bool { slugs.contains(slug.lowercased()) }

    private func store(_ list: [String]) {
        slugs = list
        UserDefaults.standard.set(list, forKey: Follows.key)
    }

    private func apply(_ slug: String, follow: Bool) {
        var list = slugs.filter { $0 != slug }
        if follow { list.insert(slug, at: 0) }
        store(list)
    }

    func toggle(_ slug: String) {
        let s = slug.lowercased()
        let follow = !isFollowed(s)
        apply(s, follow: follow)
        guard SessionToken.current != nil else { return }
        Task { @MainActor in
            do {
                if follow { try await KickAPI.follow(s) } else { try await KickAPI.unfollow(s) }
            } catch {
                // Refusé par Kick : la liste revient comme avant.
                self.apply(s, follow: !follow)
                self.error = L("Kick did not update this follow: %@", KickAPI.message(error))
            }
        }
    }

    // MARK: Compte Kick

    /// Chaînes de l'iPhone qui ne sont pas suivies sur Kick.
    var localOnly: [String] {
        let local = UserDefaults.standard.stringArray(forKey: Follows.localKey) ?? []
        return local.filter { !slugs.contains($0) }
    }

    @MainActor
    func signedIn() async {
        if UserDefaults.standard.stringArray(forKey: Follows.localKey) == nil {
            UserDefaults.standard.set(slugs, forKey: Follows.localKey)
        }
        await syncFromKick()
    }

    @MainActor
    func syncFromKick() async {
        guard SessionToken.current != nil, !syncing else { return }
        syncing = true
        defer { syncing = false }
        // En cas d'échec, la dernière liste reste affichée.
        if let list = try? await KickAPI.followedSlugs() {
            store(list)
        }
    }

    func signedOut() {
        let local = UserDefaults.standard.stringArray(forKey: Follows.localKey)
        UserDefaults.standard.removeObject(forKey: Follows.localKey)
        store(local ?? [])
    }

    /// Suit sur Kick les chaînes suivies sur l'iPhone, une par une.
    @MainActor
    func importLocal() async {
        guard SessionToken.current != nil, !importing else { return }
        importing = true
        defer { importing = false }
        for slug in localOnly {
            do {
                try await KickAPI.follow(slug)
                apply(slug, follow: true)
            } catch {
                self.error = L("Kick did not follow %@: %@", slug, KickAPI.message(error))
                return
            }
            try? await Task.sleep(nanoseconds: 400_000_000)
        }
    }
}

/// Chaînes regardées récemment (20 au plus).
final class History: ObservableObject {
    static let shared = History()
    private let key = "history"
    @Published private(set) var channels: [ChannelRef]

    init() {
        channels = Saved.load(key, as: [ChannelRef].self) ?? []
    }

    func add(_ ref: ChannelRef) {
        channels.removeAll { $0.slug == ref.slug }
        channels.insert(ref, at: 0)
        if channels.count > 20 { channels.removeLast(channels.count - 20) }
        Saved.save(channels, key)
    }

    func clear() {
        channels = []
        Saved.save(channels, key)
    }
}

/// Où chaque VOD s'est arrêtée (secondes), 200 gardées.
enum VodProgress {
    private static let key = "vodProgress"

    static func get(_ id: Int) -> Double? {
        UserDefaults.standard.dictionary(forKey: key)?[String(id)] as? Double
    }

    static func set(_ id: Int, _ seconds: Double) {
        var all = UserDefaults.standard.dictionary(forKey: key) ?? [:]
        all[String(id)] = seconds
        if all.count > 200, let first = all.keys.first { all.removeValue(forKey: first) }
        UserDefaults.standard.set(all, forKey: key)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }

    /// Part déjà vue (0 à 1), si la VOD a été commencée.
    static func fraction(_ vod: KVod) -> Double? {
        guard let seconds = get(vod.id), vod.seconds > 0 else { return nil }
        return min(1, seconds / vod.seconds)
    }
}

/// VOD commencée, pour « Reprendre » dans la bibliothèque.
struct WatchedVod: Codable, Hashable, Identifiable {
    let vod: KVod
    let channel: ChannelRef

    var id: Int { vod.id }
}

/// VODs commencées et pas finies (20 au plus), la plus récente d'abord.
final class ContinueWatching: ObservableObject {
    static let shared = ContinueWatching()
    private let key = "continueWatching"
    @Published private(set) var items: [WatchedVod]

    init() {
        items = Saved.load(key, as: [WatchedVod].self) ?? []
    }

    func add(_ vod: KVod, _ channel: ChannelRef) {
        items.removeAll { $0.id == vod.id }
        items.insert(WatchedVod(vod: vod, channel: channel), at: 0)
        if items.count > 20 { items.removeLast(items.count - 20) }
        Saved.save(items, key)
    }

    func remove(_ id: Int) {
        items.removeAll { $0.id == id }
        Saved.save(items, key)
    }

    func clear() {
        items = []
        Saved.save(items, key)
    }
}

/// Clips enregistrés, gardés sur l'iPhone.
final class SavedClips: ObservableObject {
    static let shared = SavedClips()
    private let key = "savedClips"
    @Published private(set) var clips: [KClip]

    init() {
        clips = Saved.load(key, as: [KClip].self) ?? []
    }

    func contains(_ clip: KClip) -> Bool { clips.contains { $0.id == clip.id } }

    func toggle(_ clip: KClip) {
        if contains(clip) {
            clips.removeAll { $0.id == clip.id }
        } else {
            clips.insert(clip, at: 0)
        }
        Saved.save(clips, key)
    }
}

/// Recherches récentes (10 au plus).
final class SearchHistory: ObservableObject {
    static let shared = SearchHistory()
    private let key = "searchHistory"
    @Published private(set) var terms: [String]

    init() {
        terms = UserDefaults.standard.stringArray(forKey: key) ?? []
    }

    func add(_ term: String) {
        let t = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count >= 2 else { return }
        terms.removeAll { $0.lowercased() == t.lowercased() }
        terms.insert(t, at: 0)
        if terms.count > 10 { terms.removeLast(terms.count - 10) }
        UserDefaults.standard.set(terms, forKey: key)
    }

    func clear() {
        terms = []
        UserDefaults.standard.set(terms, forKey: key)
    }
}

/// Directs choisis pour le multi-live (4 au plus).
final class MultiView: ObservableObject {
    static let shared = MultiView()
    static let limit = 4
    @Published private(set) var slugs: [String] = []

    func contains(_ slug: String) -> Bool { slugs.contains(slug.lowercased()) }

    /// Ajoute ou retire ; false si le multi-live est déjà plein.
    @discardableResult
    func toggle(_ slug: String) -> Bool {
        let s = slug.lowercased()
        if let i = slugs.firstIndex(of: s) {
            slugs.remove(at: i)
            return true
        }
        guard slugs.count < MultiView.limit else { return false }
        slugs.append(s)
        return true
    }

    func clear() { slugs = [] }
}

/// Écran à ouvrir depuis l'extérieur (notification d'un direct).
final class AppRouter: ObservableObject {
    static let shared = AppRouter()
    @Published var pendingLive: String?

    func openLive(_ slug: String) {
        pendingLive = slug.lowercased()
    }
}
