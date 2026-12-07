import Foundation

// Réponses de l'API de kick.com, lues avec `convertFromSnakeCase`
// (session_title → sessionTitle). Presque tout est facultatif : Kick omet
// des champs, les met à null ou change leur type selon la réponse. Les listes
// sont lues élément par élément : un élément d'une forme inattendue est écarté
// au lieu de faire échouer toute la réponse.

extension KeyedDecodingContainer {
    /// Valeur facultative qui ne fait jamais échouer la lecture (type inattendu : nil).
    func lenient<T: Decodable>(_ type: T.Type, _ key: Key) -> T? {
        (try? decodeIfPresent(type, forKey: key)) ?? nil
    }
}

/// Liste dont les éléments illisibles sont écartés.
struct LossyArray<Element: Decodable & Hashable>: Decodable, Hashable {
    let items: [Element]

    private struct Skip: Decodable {
        init(from decoder: Decoder) throws {}
    }

    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var out: [Element] = []
        while !container.isAtEnd {
            if let element = try? container.decode(Element.self) {
                out.append(element)
            } else {
                _ = try? container.decode(Skip.self)
            }
        }
        items = out
    }
}

/// Entier que Kick donne parfois en texte (« 195953 »).
struct FlexInt: Decodable, Hashable {
    let value: Int

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let i = try? c.decode(Int.self) {
            value = i
        } else if let s = try? c.decode(String.self), let i = Int(s) {
            value = i
        } else {
            value = 0
        }
    }
}

/// Booléen que Kick donne parfois sous une autre forme : `verified` vaut
/// `true` dans la fiche d'une chaîne, mais un objet dans la recherche.
struct FlexBool: Decodable, Hashable {
    let value: Bool

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let b = try? c.decode(Bool.self) {
            value = b
        } else if let i = try? c.decode(Int.self) {
            value = i != 0
        } else if let s = try? c.decode(String.self) {
            value = ["true", "1", "yes"].contains(s.lowercased())
        } else {
            value = !c.decodeNil()
        }
    }
}

/// Image de Kick : `src` (miniatures), `url` ou `responsive` (bannières),
/// parfois une simple adresse. `responsive` peut être une liste « srcset ».
struct KImage: Codable, Hashable {
    let src: String?
    let url: String?
    let responsive: String?

    enum CodingKeys: String, CodingKey {
        case src, url, responsive
    }

    init(src: String?, url: String? = nil, responsive: String? = nil) {
        self.src = src
        self.url = url
        self.responsive = responsive
    }

    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(), let text = try? single.decode(String.self) {
            src = text
            url = nil
            responsive = nil
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        src = c.lenient(String.self, .src)
        url = c.lenient(String.self, .url)
        responsive = c.lenient(String.self, .responsive)
    }

    var best: URL? {
        for text in [src, url, responsive] {
            if let found = KImage.firstURL(text) { return found }
        }
        return nil
    }

    /// Première adresse d'un texte (adresse seule ou liste « srcset »).
    static func firstURL(_ text: String?) -> URL? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        let first = text.split(separator: ",").first.map(String.init) ?? text
        let address = first.trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init) ?? first
        let fixed = address.hasPrefix("//") ? "https:" + address : address
        guard fixed.lowercased().hasPrefix("http") else { return nil }
        return URL(string: fixed)
    }
}

/// Catégorie parente (« IRL », « Games »), avec son icône.
struct KCategoryParent: Codable, Hashable {
    let name: String?
    let icon: String?
}

struct KCategory: Codable, Hashable, Identifiable {
    let id: Int
    let name: String
    let slug: String
    let viewers: Int?
    let banner: KImage?
    let tags: [String]?
    let category: KCategoryParent?
    /// Fiche détaillée seulement (KickAPI.category).
    let followersCount: Int?
    let description: String?

    enum CodingKeys: String, CodingKey {
        case id, name, slug, viewers, banner, tags, category, followersCount, description
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let n = try? c.decode(Int.self, forKey: .id) {
            id = n
        } else {
            id = Int(try c.decode(String.self, forKey: .id)) ?? 0
        }
        name = try c.decode(String.self, forKey: .name)
        slug = try c.decode(String.self, forKey: .slug)
        viewers = c.lenient(FlexInt.self, .viewers)?.value
        banner = c.lenient(KImage.self, .banner)
        tags = c.lenient([String].self, .tags)
        category = c.lenient(KCategoryParent.self, .category)
        followersCount = c.lenient(FlexInt.self, .followersCount)?.value
        description = c.lenient(String.self, .description)
    }
}

/// Utilisateur derrière une chaîne : son image s'appelle `profilepic` (liste
/// des lives), `profile_pic` (chaîne) ou `profilePic` (recherche).
struct KUser: Decodable, Hashable {
    let id: Int?
    let username: String?
    let profilepic: String?
    let profilePic: String?
    let bio: String?
    let twitter: String?
    let instagram: String?
    let youtube: String?
    let tiktok: String?
    let discord: String?
    let facebook: String?

    enum CodingKeys: String, CodingKey {
        case id, username, profilepic, profilePic, bio, twitter, instagram, youtube, tiktok, discord, facebook
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenient(FlexInt.self, .id)?.value
        username = c.lenient(String.self, .username)
        profilepic = c.lenient(String.self, .profilepic)
        profilePic = c.lenient(String.self, .profilePic)
        bio = c.lenient(String.self, .bio)
        twitter = c.lenient(String.self, .twitter)
        instagram = c.lenient(String.self, .instagram)
        youtube = c.lenient(String.self, .youtube)
        tiktok = c.lenient(String.self, .tiktok)
        discord = c.lenient(String.self, .discord)
        facebook = c.lenient(String.self, .facebook)
    }

    var avatarString: String? { profilePic ?? profilepic }
    var avatar: URL? { KImage.firstURL(avatarString) }
}

/// Chaîne d'un direct : `user` dans la liste de kick.com, `username` et
/// `profile_pic` dans celle de web.kick.com.
struct KChannelLite: Decodable, Hashable {
    let id: Int
    let slug: String
    let user: KUser?
    let username: String?
    let profilePic: String?
}

/// Un direct de la liste des lives (accueil, catégorie). Deux formes :
/// kick.com (`session_title`, `categories`, id du direct en nombre) et
/// web.kick.com (`title`, `translated_title`, `category`, id en texte).
struct KLive: Decodable, Hashable, Identifiable {
    /// Id du direct (kick.com) ou de la chaîne (web.kick.com) : sert à
    /// écarter les doublons d'une liste.
    let id: Int
    let channelId: Int?
    let sessionTitle: String?
    /// Titre traduit par Kick dans la langue de l'app (vide s'il n'y en a pas).
    let translatedTitle: String?
    let viewerCount: Int?
    let startTime: String?
    let language: String?
    let isMature: Bool?
    let thumbnail: KImage?
    let categories: [KCategory]
    let channel: KChannelLite?

    enum CodingKeys: String, CodingKey {
        case id, channelId, sessionTitle, title, translatedTitle, viewerCount, startTime, language, isMature
        case thumbnail, categories, category, channel
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let channel = c.lenient(KChannelLite.self, .channel)
        self.channel = channel
        if let number = c.lenient(Int.self, .id) {
            id = number
        } else if let number = channel?.id {
            id = number
        } else {
            throw DecodingError.dataCorruptedError(forKey: .id, in: c, debugDescription: "Direct sans identifiant")
        }
        channelId = c.lenient(Int.self, .channelId) ?? channel?.id
        sessionTitle = c.lenient(String.self, .sessionTitle) ?? c.lenient(String.self, .title)
        translatedTitle = c.lenient(String.self, .translatedTitle)
        viewerCount = c.lenient(FlexInt.self, .viewerCount)?.value
        startTime = c.lenient(String.self, .startTime)
        language = c.lenient(String.self, .language)
        isMature = c.lenient(Bool.self, .isMature)
        thumbnail = c.lenient(KImage.self, .thumbnail)
        if let list = c.lenient(LossyArray<KCategory>.self, .categories)?.items, !list.isEmpty {
            categories = list
        } else if let one = c.lenient(KCategory.self, .category) {
            categories = [one]
        } else {
            categories = []
        }
    }

    var slug: String { channel?.slug ?? "" }
    var name: String { channel?.user?.username ?? channel?.username ?? channel?.slug ?? "" }
    var avatar: URL? { channel?.user?.avatar ?? KImage.firstURL(channel?.profilePic) }
    var category: KCategory? { categories.first }
    var started: Date? { KDate.parse(startTime) }

    /// Titre affiché : traduit par Kick si le réglage le demande.
    func title(translated: Bool) -> String {
        if translated, let text = translatedTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            return text
        }
        return sessionTitle ?? ""
    }
}

/// Page de résultats (lives, catégories).
struct KPage<Item: Decodable & Hashable>: Decodable {
    let data: [Item]
    let nextPageUrl: String?

    enum CodingKeys: String, CodingKey {
        case data, nextPageUrl
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        data = try c.decode(LossyArray<Item>.self, forKey: .data).items
        nextPageUrl = try? c.decode(String.self, forKey: .nextPageUrl)
    }
}

/// Direct en cours d'une chaîne (`livestream` de la chaîne).
struct KLiveStream: Decodable, Hashable {
    let id: Int
    let sessionTitle: String?
    let viewerCount: Int?
    let startTime: String?
    let language: String?
    let isLive: Bool?
    let isMature: Bool?
    let categories: LossyArray<KCategory>?
    let thumbnail: KImage?

    var category: KCategory? { categories?.items.first }
    var started: Date? { KDate.parse(startTime) }
}

struct KChatroom: Decodable, Hashable {
    let id: Int
}

struct KChannel: Decodable, Hashable {
    let id: Int
    let userId: Int?
    let slug: String
    let playbackUrl: String?
    let followersCount: FlexInt?
    let verified: FlexBool?
    let user: KUser?
    let livestream: KLiveStream?
    let chatroom: KChatroom?
    let bannerImage: KImage?
    let offlineBannerImage: KImage?
    let recentCategories: LossyArray<KCategory>?

    var name: String { user?.username ?? slug }
    var isLive: Bool { livestream.map { $0.isLive ?? true } ?? false }
    var isVerified: Bool { verified?.value ?? false }
    var broadcasterId: Int? { userId ?? user?.id }
    var ref: ChannelRef { ChannelRef(slug: slug, name: name, avatar: user?.avatarString) }
    var banner: URL? { bannerImage?.best ?? offlineBannerImage?.best }

    /// Image du direct : celle de Kick, sinon l'aperçu que sert web.kick.com.
    var liveThumbnail: URL? {
        livestream?.thumbnail?.best ?? URL(string: "https://web.kick.com/api/v1/channels/\(id)/thumbnail.jpeg?height=720")
    }
}

struct KSearch: Decodable {
    let channels: [KSearchChannel]
    let categories: [KCategory]

    enum CodingKeys: String, CodingKey {
        case channels, categories
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        channels = (try? c.decode(LossyArray<KSearchChannel>.self, forKey: .channels))?.items ?? []
        categories = (try? c.decode(LossyArray<KCategory>.self, forKey: .categories))?.items ?? []
    }
}

struct KSearchChannel: Decodable, Hashable, Identifiable {
    let id: Int
    let slug: String
    let isLive: Bool?
    let followersCount: FlexInt?
    let verified: FlexBool?
    let user: KUser?

    var name: String { user?.username ?? slug }
}

/// VOD d'une chaîne : un ancien direct. `source` (playlist HLS) n'est plus
/// donnée par Kick : l'adresse est relue sur web.kick.com (KickAPI.vodURL).
struct KVod: Codable, Hashable, Identifiable {
    let id: Int
    let channelId: Int?
    let sessionTitle: String?
    let source: String?
    let duration: Int?          // millisecondes
    let startTime: String?
    let isLive: Bool?
    let thumbnail: KImage?
    let categories: [KCategory]?
    let video: KVideoMeta?

    enum CodingKeys: String, CodingKey {
        case id, channelId, sessionTitle, source, duration, startTime, isLive, thumbnail, categories, video
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        channelId = c.lenient(Int.self, .channelId)
        sessionTitle = c.lenient(String.self, .sessionTitle)
        source = c.lenient(String.self, .source)
        duration = c.lenient(Int.self, .duration)
        startTime = c.lenient(String.self, .startTime)
        isLive = c.lenient(Bool.self, .isLive)
        thumbnail = c.lenient(KImage.self, .thumbnail)
        categories = c.lenient(LossyArray<KCategory>.self, .categories)?.items
        video = c.lenient(KVideoMeta.self, .video)
    }

    var seconds: Double { Double(duration ?? 0) / 1000 }
    var started: Date? { KDate.parse(startTime) }
    var category: KCategory? { categories?.first }
}

struct KVideoMeta: Codable, Hashable {
    let uuid: String?
    let views: Int?
}

/// Enregistrement d'un direct sur web.kick.com (VOD, ou direct en cours) :
/// son adresse de lecture n'est donnée que par la fiche détaillée.
struct KRecording: Decodable, Hashable {
    let id: String
    let title: String?
    let startTime: String?
    let recordingUrl: String?
    let isLive: Bool?

    var started: Date? { KDate.parse(startTime) }
    var url: URL? {
        guard let text = recordingUrl, text.lowercased().hasPrefix("http") else { return nil }
        return URL(string: text)
    }
}

struct KRecordingList: Decodable {
    let data: LossyArray<KRecording>
}

struct KRecordingDetail: Decodable {
    let data: KRecording
}

struct KClipsPage: Decodable {
    let clips: [KClip]
    let nextCursor: String?

    enum CodingKeys: String, CodingKey {
        case clips, nextCursor
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        clips = (try? c.decode(LossyArray<KClip>.self, forKey: .clips))?.items ?? []
        nextCursor = try? c.decode(String.self, forKey: .nextCursor)
    }
}

struct KClip: Codable, Hashable, Identifiable {
    let id: String
    let title: String?
    let videoUrl: String?
    let clipUrl: String?
    let thumbnailUrl: String?
    let duration: Int?          // secondes
    let views: Int?
    let createdAt: String?
    let channel: KClipChannel?
    let category: KCategory?
    let isMature: Bool?

    enum CodingKeys: String, CodingKey {
        case id, title, videoUrl, clipUrl, thumbnailUrl, duration, views, createdAt, channel, category, isMature
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = c.lenient(String.self, .title)
        videoUrl = c.lenient(String.self, .videoUrl)
        clipUrl = c.lenient(String.self, .clipUrl)
        thumbnailUrl = c.lenient(String.self, .thumbnailUrl)
        duration = c.lenient(FlexInt.self, .duration)?.value
        views = c.lenient(FlexInt.self, .views)?.value
        createdAt = c.lenient(String.self, .createdAt)
        channel = c.lenient(KClipChannel.self, .channel)
        category = c.lenient(KCategory.self, .category)
        isMature = c.lenient(Bool.self, .isMature)
    }

    var thumbnail: URL? { KImage.firstURL(thumbnailUrl) }
    var playURL: URL? { KImage.firstURL(videoUrl) ?? KImage.firstURL(clipUrl) }
    var created: Date? { KDate.parse(createdAt) }
}

struct KClipChannel: Codable, Hashable {
    let slug: String?
    let username: String?
    let profilePicture: String?
}

// MARK: - Chat

struct KMessagesResponse: Decodable {
    let data: KMessagesData?
}

struct KMessagesData: Decodable {
    let messages: [KChatMessage]
    let cursor: String?
    /// Message épinglé du chat (dernière page seulement).
    let pinned: KPinned?

    enum CodingKeys: String, CodingKey {
        case messages, cursor, pinnedMessage
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        messages = (try? c.decode(LossyArray<KChatMessage>.self, forKey: .messages))?.items ?? []
        pinned = c.lenient(KPinned.self, .pinnedMessage)
        if let text = c.lenient(String.self, .cursor) {
            cursor = text
        } else if let number = c.lenient(Int64.self, .cursor) {
            cursor = String(number)
        } else {
            cursor = nil
        }
    }
}

/// Message auquel un message répond.
struct KReply: Hashable {
    let username: String
    let content: String
}

/// Message du chat, lu dans l'historique (`metadata` en texte JSON) ou en
/// temps réel (`metadata` en objet).
struct KChatMessage: Decodable, Hashable, Identifiable {
    let id: String
    let content: String?
    let createdAt: String?
    let type: String?
    let sender: KSender?
    let reply: KReply?
    let date: Date?
    /// Premier message du fil de réponses (envoi d'une réponse).
    let threadParentId: String?

    enum CodingKeys: String, CodingKey {
        case id, content, createdAt, type, sender, metadata, threadParentId
    }

    private struct Meta: Decodable {
        let originalSender: Person?
        let originalMessage: Original?
        struct Person: Decodable { let username: String? }
        struct Original: Decodable { let content: String? }
    }

    init(id: String, content: String?, createdAt: String?, type: String?, sender: KSender?, reply: KReply? = nil) {
        self.id = id
        self.content = content
        self.createdAt = createdAt
        self.type = type
        self.sender = sender
        self.reply = reply
        self.date = KDate.parse(createdAt)
        self.threadParentId = nil
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        content = c.lenient(String.self, .content)
        createdAt = c.lenient(String.self, .createdAt)
        type = c.lenient(String.self, .type)
        sender = c.lenient(KSender.self, .sender)
        date = KDate.parse(createdAt)
        threadParentId = c.lenient(String.self, .threadParentId)
        var meta: Meta?
        if let text = c.lenient(String.self, .metadata), let data = text.data(using: .utf8) {
            let d = JSONDecoder()
            d.keyDecodingStrategy = .convertFromSnakeCase
            meta = try? d.decode(Meta.self, from: data)
        } else {
            meta = c.lenient(Meta.self, .metadata)
        }
        if type == "reply", let meta, let original = meta.originalMessage {
            reply = KReply(username: meta.originalSender?.username ?? "?", content: original.content ?? "")
        } else {
            reply = nil
        }
    }
}

struct KSender: Decodable, Hashable {
    let id: Int?
    let username: String?
    let identity: KIdentity?
}

struct KIdentity: Decodable, Hashable {
    let color: String?
    let badges: [KBadge]

    enum CodingKeys: String, CodingKey {
        case color, badges
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        color = try? c.decode(String.self, forKey: .color)
        badges = (try? c.decode(LossyArray<KBadge>.self, forKey: .badges))?.items ?? []
    }
}

struct KBadge: Decodable, Hashable {
    let type: String?
    let text: String?
}

/// Dates de Kick : « 2026-10-27 13:16:23 » (UTC) ou ISO 8601, avec ou sans
/// fractions de seconde.
enum KDate {
    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static let plain: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    static func parse(_ text: String?) -> Date? {
        guard let text, !text.isEmpty else { return nil }
        let trimmed = text.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression)
        return iso.date(from: trimmed) ?? plain.date(from: trimmed)
    }
}
