import Foundation

// Pages publiques de Kick ajoutées d'après son site : directs traduits et
// filtrés par langue, clips de tout Kick ou d'une catégorie, événements,
// classement des subs offerts, planning, liens et donateurs d'une chaîne.
// Tout se lit sans compte.

// MARK: - Directs (web.kick.com)

/// Tri des directs de web.kick.com.
enum LiveSort: String, CaseIterable, Identifiable {
    case mostViewers = "viewer_count_desc"
    case fewestViewers = "viewer_count_asc"
    case featured

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mostViewers: return L("Most viewers")
        case .fewestViewers: return L("Fewest viewers")
        case .featured: return L("Recommended by Kick")
        }
    }
}

struct KLivesResponse: Decodable {
    let data: Payload?

    struct Payload: Decodable {
        let livestreams: LossyArray<KLive>?
        let pagination: Pagination?
    }

    struct Pagination: Decodable {
        let nextCursor: String?
    }
}

/// Nombre de chaînes en direct et de spectateurs sur Kick.
struct KLiveTotals: Decodable, Hashable {
    let totalStreamers: Int?
    let totalViewers: Int?
}

struct KLiveTotalsResponse: Decodable {
    let data: KLiveTotals?
}

// MARK: - Chaînes les plus suivies

struct KTopChannel: Decodable, Hashable, Identifiable {
    let channelId: Int?
    let slug: String
    let username: String?
    let profilePic: String?
    let followersCount: Int?
    let isLive: Bool?
    let isVerified: Bool?

    var id: String { slug }
    var name: String { username ?? slug }
    var avatar: URL? { KImage.firstURL(profilePic) }
}

struct KTopChannelsResponse: Decodable {
    let data: LossyArray<KTopChannel>?
}

// MARK: - Événements

/// Événement de Kick (tournoi, serveur RP…) : plusieurs chaînes en direct.
/// `phase` : pre (à venir), live, post (terminé).
struct KEvent: Decodable, Hashable, Identifiable {
    let id: String
    let title: String?
    let description: String?
    let phase: String?
    let startTime: String?
    let endTime: String?
    let numLivestreams: Int?
    let viewCount: Int?
    let languages: [String]?
    let assets: Assets?
    let category: KCategory?
    let organiser: Organiser?

    struct Assets: Decodable, Hashable {
        let banner: String?
        let thumbnail: String?
        let promoBanner: String?
    }

    struct Organiser: Decodable, Hashable {
        let channel: Channel?
        let user: User?
    }

    struct Channel: Decodable, Hashable {
        let slug: String?
        let verified: Bool?
    }

    struct User: Decodable, Hashable {
        let username: String?
        let profilePictureUrl: String?
    }

    enum CodingKeys: String, CodingKey {
        case id, title, description, phase, startTime, endTime, numLivestreams, viewCount, languages, assets, category, organiser
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = c.lenient(String.self, .title)
        description = c.lenient(String.self, .description)
        phase = c.lenient(String.self, .phase)
        startTime = c.lenient(String.self, .startTime)
        endTime = c.lenient(String.self, .endTime)
        numLivestreams = c.lenient(FlexInt.self, .numLivestreams)?.value
        viewCount = c.lenient(FlexInt.self, .viewCount)?.value
        languages = c.lenient([String].self, .languages)
        assets = c.lenient(Assets.self, .assets)
        category = c.lenient(KCategory.self, .category)
        organiser = c.lenient(Organiser.self, .organiser)
    }

    var image: URL? {
        KImage.firstURL(assets?.thumbnail) ?? KImage.firstURL(assets?.banner) ?? KImage.firstURL(assets?.promoBanner)
    }
    var banner: URL? { KImage.firstURL(assets?.banner) ?? image }
    var started: Date? { KDate.parse(startTime) }
    var ends: Date? { KDate.parse(endTime) }
    var isLive: Bool { phase == "live" }
    var isUpcoming: Bool { phase == "pre" }
    var organiserSlug: String? { organiser?.channel?.slug }
    var organiserName: String? { organiser?.user?.username ?? organiser?.channel?.slug }
    var organiserAvatar: URL? { KImage.firstURL(organiser?.user?.profilePictureUrl) }
}

struct KEventsResponse: Decodable {
    let data: Payload?

    struct Payload: Decodable {
        let events: LossyArray<KEvent>?
    }
}

/// Chaîne en direct dans un événement.
struct KEventStream: Decodable, Hashable, Identifiable {
    let channel: Channel
    let livestream: Live?
    let user: User?

    struct Channel: Decodable, Hashable {
        let id: Int?
        let slug: String
        let verified: Bool?
    }

    struct Live: Decodable, Hashable {
        let title: String?
        let viewCount: Int?
        let language: String?
        let isMature: Bool?
        let thumbnail: KImage?
    }

    struct User: Decodable, Hashable {
        let username: String?
        let profilePictureUrl: String?
    }

    var id: String { channel.slug }
    var name: String { user?.username ?? channel.slug }
    var avatar: URL? { KImage.firstURL(user?.profilePictureUrl) }
}

struct KEventStreamsResponse: Decodable {
    let data: Payload?

    struct Payload: Decodable {
        let streams: LossyArray<KEventStream>?
    }
}

// MARK: - Classement des subs offerts

/// Période du classement ; Kick prend celle qui contient `start_time`.
enum LeaderboardPeriod: String, CaseIterable, Identifiable {
    case hourly, daily, weekly, monthly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hourly: return L("This hour")
        case .daily: return L("Today")
        case .weekly: return L("This week")
        case .monthly: return L("This month")
        }
    }
}

struct KLeaderboardEntry: Decodable, Hashable, Identifiable {
    let slug: String
    let username: String?
    let profilePicture: String?
    let rank: Int?
    let count: Int?
    let isLive: Bool?

    var id: String { slug }
    var name: String { username ?? slug }
    var avatar: URL? { KImage.firstURL(profilePicture) }
}

struct KLeaderboardResponse: Decodable {
    let data: Payload?

    struct Payload: Decodable {
        let leaderboards: LossyArray<Board>?
    }

    struct Board: Decodable, Hashable {
        let values: LossyArray<KLeaderboardEntry>?
    }
}

// MARK: - Planning, liens et donateurs d'une chaîne

/// Direct annoncé dans le planning d'une chaîne. Un direct qui revient
/// garde le même `id` à chaque date : la clé d'une date est `occurrence`.
struct KScheduleEvent: Decodable, Hashable {
    let id: String
    let title: String?
    let utcStartDatetime: String?
    let utcEndDatetime: String?
    let frequency: String?
    let category: Category?

    struct Category: Decodable, Hashable {
        let name: String?
        let thumbnail: String?
    }

    var occurrence: String { id + (utcStartDatetime ?? "") }
    var start: Date? { KDate.parse(utcStartDatetime) }
    var end: Date? { KDate.parse(utcEndDatetime) }

    var repeats: String? {
        switch frequency?.uppercased() {
        case "DAILY": return L("Every day")
        case "WEEKLY": return L("Every week")
        case "MONTHLY": return L("Every month")
        default: return nil
        }
    }
}

struct KScheduleResponse: Decodable {
    let data: Payload?

    struct Payload: Decodable {
        let events: LossyArray<KScheduleEvent>?
    }
}

/// Lien de la page « À propos » d'une chaîne (panneaux de kick.com).
struct KChannelLink: Decodable, Hashable, Identifiable {
    let id: Int
    let title: String?
    let description: String?
    let link: String?
    let order: Int?
    let image: KImage?

    var url: URL? {
        guard let text = link?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        let full = text.lowercased().hasPrefix("http") ? text : "https://" + text
        guard let url = URL(string: full), let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else {
            return nil
        }
        return url
    }

    /// Titre, sinon le nom du site.
    var label: String {
        if let title = title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty { return title }
        let host = url?.host ?? link ?? ""
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

/// Personnes qui ont offert le plus de subs à une chaîne.
struct KGifter: Decodable, Hashable {
    let username: String?
    let quantity: Int?
}

struct KGifters: Decodable, Hashable {
    let gifts: [KGifter]
    let giftsMonth: [KGifter]
    let giftsWeek: [KGifter]

    enum CodingKeys: String, CodingKey {
        case gifts, giftsMonth, giftsWeek
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        gifts = c.lenient(LossyArray<KGifter>.self, .gifts)?.items ?? []
        giftsMonth = c.lenient(LossyArray<KGifter>.self, .giftsMonth)?.items ?? []
        giftsWeek = c.lenient(LossyArray<KGifter>.self, .giftsWeek)?.items ?? []
    }

    var isEmpty: Bool { gifts.isEmpty && giftsMonth.isEmpty && giftsWeek.isEmpty }
}

struct KGiftersResponse: Decodable {
    let data: KGifters?
}

// MARK: - Requêtes

extension KickAPI {
    static let web = "https://web.kick.com"

    /// Date au format qu'attend web.kick.com (« 2026-12-07T12:00:00.000Z »).
    static func utc(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: date)
    }

    /// Code de langue que Kick utilise pour traduire les titres.
    static var displayLanguage: String { Settings.shared.isFrench ? "fr" : "en" }

    /// Directs de web.kick.com : titres traduits dans la langue de l'app,
    /// filtre par langues (plusieurs) et par catégorie, suite par curseur.
    static func lives(
        languages: [String],
        categoryId: Int?,
        sort: LiveSort,
        after: String?,
        limit: Int = 24
    ) async throws -> (lives: [KLive], next: String?) {
        var query = [
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "sort", value: sort.rawValue),
            URLQueryItem(name: "display_language", value: displayLanguage),
        ]
        for code in languages {
            query.append(URLQueryItem(name: "language", value: code))
        }
        if let categoryId { query.append(URLQueryItem(name: "category_id", value: String(categoryId))) }
        if let after { query.append(URLQueryItem(name: "after", value: after)) }
        let response: KLivesResponse = try await get("/api/v1/livestreams", query: query, host: web)
        let next = response.data?.pagination?.nextCursor
        return (response.data?.livestreams?.items ?? [], (next?.isEmpty ?? true) ? nil : next)
    }

    static func liveTotals() async throws -> KLiveTotals {
        let response: KLiveTotalsResponse = try await get("/api/v1/livestreams/live-totals", host: web)
        guard let totals = response.data else { throw KickError.decoding }
        return totals
    }

    /// Chaînes les plus suivies de Kick.
    static func topChannels() async throws -> [KTopChannel] {
        let response: KTopChannelsResponse = try await get("/api/v1/top-channels", host: web)
        return response.data?.items ?? []
    }

    /// Fiche d'une catégorie (abonnés, description).
    static func category(_ slug: String) async throws -> KCategory {
        try await get("/api/v1/subcategories/\(segment(slug, lowercase: false))")
    }

    /// Clips de tout Kick : `sort` view ou date, `time` day, week, month ou all.
    static func topClips(sort: String, time: String, cursor: String?) async throws -> KClipsPage {
        var query = [URLQueryItem(name: "sort", value: sort), URLQueryItem(name: "time", value: time)]
        if let cursor { query.append(URLQueryItem(name: "cursor", value: cursor)) }
        return try await get("/api/v2/clips", query: query)
    }

    /// Clips d'une catégorie.
    static func categoryClips(_ slug: String, sort: String, time: String, cursor: String?) async throws -> KClipsPage {
        var query = [URLQueryItem(name: "sort", value: sort), URLQueryItem(name: "time", value: time)]
        if let cursor { query.append(URLQueryItem(name: "cursor", value: cursor)) }
        return try await get("/api/v2/categories/\(segment(slug, lowercase: false))/clips", query: query)
    }

    static func events() async throws -> [KEvent] {
        let response: KEventsResponse = try await get("/api/v1/events/browse", host: web)
        return response.data?.events?.items ?? []
    }

    /// Chaînes en direct d'un événement.
    static func eventStreams(_ id: String) async throws -> [KEventStream] {
        let response: KEventStreamsResponse = try await get(
            "/api/v1/events/\(segment(id, lowercase: false))/streams",
            host: web
        )
        return response.data?.streams?.items ?? []
    }

    /// Chaînes qui ont reçu le plus de subs offerts sur la période en cours.
    static func leaderboard(_ period: LeaderboardPeriod, limit: Int = 50) async throws -> [KLeaderboardEntry] {
        let response: KLeaderboardResponse = try await get("/api/v1/analytics/leaderboard/channels", query: [
            URLQueryItem(name: "type", value: "gifted_subs"),
            URLQueryItem(name: "interval", value: period.rawValue),
            URLQueryItem(name: "start_time", value: utc(Date())),
            URLQueryItem(name: "limit", value: String(limit)),
        ], host: web)
        let entries = (response.data?.leaderboards?.items ?? []).flatMap { $0.values?.items ?? [] }
        return entries.sorted { ($0.rank ?? Int.max) < ($1.rank ?? Int.max) }
    }

    /// Directs annoncés d'une chaîne (id de la chaîne) sur les `days` jours à venir.
    static func schedule(channelId: Int, days: Int = 30) async throws -> [KScheduleEvent] {
        let now = Date()
        let response: KScheduleResponse = try await get("/api/v1/channels/\(channelId)/calendar/events", query: [
            URLQueryItem(name: "from_utc", value: utc(now)),
            URLQueryItem(name: "to_utc", value: utc(now.addingTimeInterval(Double(days) * 86_400))),
        ], host: web)
        let events = response.data?.events?.items ?? []
        return events
            .filter { ($0.end ?? $0.start ?? now) >= now }
            .sorted { ($0.start ?? .distantFuture) < ($1.start ?? .distantFuture) }
    }

    /// Liens de la page « À propos » d'une chaîne.
    static func channelLinks(_ slug: String) async throws -> [KChannelLink] {
        let list: LossyArray<KChannelLink> = try await get("/api/v1/channels/\(segment(slug))/links")
        return list.items.sorted { ($0.order ?? 0) < ($1.order ?? 0) }
    }

    /// Meilleurs donateurs de subs d'une chaîne (id de la chaîne).
    static func gifters(channelId: Int) async throws -> KGifters {
        let response: KGiftersResponse = try await get("/api/v1/channels/\(channelId)/subscriptions/leaderboard", host: web)
        guard let gifters = response.data else { throw KickError.decoding }
        return gifters
    }
}

// MARK: - Langues des directs

enum LiveLanguages {
    /// Langues que Kick propose dans le filtre des directs.
    static let all = [
        "af", "an", "ar", "ast", "az", "be", "bg", "bn", "bs", "ca", "cs", "da", "de", "el", "en", "en-IN", "es",
        "fa", "fi", "fil", "fr", "gd", "he", "hi", "hr", "hu", "hy", "id", "it", "ja", "ka", "ko", "ku", "la", "lt",
        "ml", "mn", "mr", "nb", "ne", "nl", "pa", "pl", "pt", "qu", "ro", "ru", "si", "sk", "so", "sq", "sr", "st",
        "sv", "ta", "te", "th", "tr", "uk", "ur", "uz", "vi", "zh",
    ]

    /// Langues proposées en premier : celle de l'app, puis les plus courantes sur Kick.
    static var popular: [String] {
        let app = KickAPI.displayLanguage
        let common = ["en", "es", "pt", "ar", "fr", "de", "tr", "ru", "it", "pl", "ja"]
        return [app] + common.filter { $0 != app }
    }

    /// Nom d'une langue dans la langue de l'app (« Français », « English »).
    static func name(_ code: String) -> String {
        let text = Settings.shared.locale.localizedString(forIdentifier: code) ?? code
        guard let first = text.first else { return code }
        return String(first).uppercased() + text.dropFirst()
    }
}
