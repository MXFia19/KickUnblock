import Foundation

// Appels de kick.com qui demandent un compte, lus comme le fait le site de
// Kick (session « Bearer »). Formats relevés sur le site : Kick peut les
// changer, tout est donc lu avec souplesse.

// MARK: - Compte

/// Compte connecté (GET /api/v1/user). L'adresse e-mail n'est pas lue.
struct KMe: Decodable, Hashable {
    let id: Int?
    let username: String?
    let avatar: URL?
    let slug: String?

    var isValid: Bool { !(username ?? "").isEmpty || id != nil }

    enum CodingKeys: String, CodingKey {
        case id, username, profilepic, profilePic, streamerChannel, data, user
    }

    private struct Channel: Decodable { let slug: String? }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Fiche à plat, ou rangée dans « data » ou « user ».
        if c.lenient(String.self, .username) == nil,
           let nested = c.lenient(KMe.self, .data) ?? c.lenient(KMe.self, .user) {
            self = nested
            return
        }
        id = c.lenient(FlexInt.self, .id)?.value
        username = c.lenient(String.self, .username)
        avatar = KImage.firstURL(c.lenient(String.self, .profilepic) ?? c.lenient(String.self, .profilePic))
        slug = c.lenient(Channel.self, .streamerChannel)?.slug
    }
}

/// Solde de Kicks (web.kick.com) : `data.balance.available`.
private struct KKicksResponse: Decodable {
    let data: Payload?
    struct Payload: Decodable { let balance: Balance? }
    struct Balance: Decodable { let available: FlexInt? }
}

// MARK: - Chaînes suivies

/// Page des chaînes suivies : `channels`, puis `nextCursor`.
struct KFollowedPage: Decodable {
    let channels: [KFollowed]
    let nextCursor: String?

    enum CodingKeys: String, CodingKey {
        case channels, nextCursor
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        channels = (try? c.decode(LossyArray<KFollowed>.self, forKey: .channels))?.items ?? []
        if let text = c.lenient(String.self, .nextCursor) {
            nextCursor = text
        } else if let number = c.lenient(Int.self, .nextCursor) {
            nextCursor = String(number)
        } else {
            nextCursor = nil
        }
    }
}

struct KFollowed: Decodable, Hashable {
    let channelSlug: String?
}

/// Ce que Kick sait du compte sur une chaîne (GET /api/v2/channels/{slug}/me).
struct KChannelMe: Decodable {
    let subscribed: Bool
    let following: Bool?
    let banned: Ban?
    let isModerator: Bool?

    struct Ban: Decodable {
        let expiresAt: String?
        let permanent: Bool?

        var until: Date? { KDate.parse(expiresAt) }
    }

    enum CodingKeys: String, CodingKey {
        case subscription, following, banned, isModerator
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // `subscription` : un objet quand l'abonnement existe, sinon null.
        subscribed = c.lenient(FlexBool.self, .subscription)?.value ?? false
        following = c.lenient(FlexBool.self, .following)?.value
        banned = c.lenient(Ban.self, .banned)
        isModerator = c.lenient(FlexBool.self, .isModerator)?.value
    }
}

// MARK: - Sondages et message épinglé

struct KPoll: Decodable, Hashable {
    struct Option: Decodable, Hashable, Identifiable {
        let id: Int
        let label: String
        var votes: Int

        enum CodingKeys: String, CodingKey {
            case id, label, title, text, votes
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            guard let id = c.lenient(FlexInt.self, .id)?.value else { throw KickError.decoding }
            self.id = id
            label = c.lenient(String.self, .label) ?? c.lenient(String.self, .title) ?? c.lenient(String.self, .text) ?? ""
            votes = c.lenient(FlexInt.self, .votes)?.value ?? 0
        }
    }

    let title: String
    var options: [Option]
    /// Secondes restantes quand le sondage a été reçu.
    let remaining: Int
    /// Secondes pendant lesquelles les résultats restent affichés.
    let resultDisplayDuration: Int
    var hasVoted: Bool
    var votedOptionId: Int?
    let received: Date

    var ends: Date { received.addingTimeInterval(Double(remaining)) }
    var hides: Date { ends.addingTimeInterval(Double(resultDisplayDuration)) }
    var totalVotes: Int { options.reduce(0) { $0 + max(0, $1.votes) } }

    enum CodingKeys: String, CodingKey {
        case title, options, remaining, resultDisplayDuration, hasVoted, votedOptionId
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        options = (try? c.decode(LossyArray<Option>.self, forKey: .options))?.items ?? []
        guard !options.isEmpty else { throw KickError.decoding }
        title = c.lenient(String.self, .title) ?? ""
        remaining = max(0, c.lenient(FlexInt.self, .remaining)?.value ?? 0)
        resultDisplayDuration = max(0, c.lenient(FlexInt.self, .resultDisplayDuration)?.value ?? 15)
        hasVoted = c.lenient(FlexBool.self, .hasVoted)?.value ?? false
        votedOptionId = c.lenient(FlexInt.self, .votedOptionId)?.value
        received = Date()
    }
}

/// `{"data": {"poll": …}}` (API) ou `{"poll": …}` (Pusher).
struct KPollResponse: Decodable {
    let poll: KPoll?

    enum CodingKeys: String, CodingKey {
        case data, poll
    }

    private struct Payload: Decodable { let poll: KPoll? }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        poll = c.lenient(KPoll.self, .poll) ?? c.lenient(Payload.self, .data)?.poll
    }
}

/// Message épinglé : dans l'historique du chat, ou annoncé par Pusher
/// (`duration` en minutes, `pinnedBy`).
struct KPinned: Decodable, Hashable {
    let message: KChatMessage
    let pinnedBy: String?
    let finish: Date?

    enum CodingKeys: String, CodingKey {
        case message, duration, finishAt, pinnedBy
    }

    private struct Person: Decodable { let username: String? }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        message = try c.decode(KChatMessage.self, forKey: .message)
        pinnedBy = c.lenient(Person.self, .pinnedBy)?.username
        if let date = KDate.parse(c.lenient(String.self, .finishAt)) {
            finish = date
        } else if let minutes = c.lenient(FlexInt.self, .duration)?.value, minutes > 0 {
            finish = Date().addingTimeInterval(Double(minutes) * 60)
        } else {
            finish = nil
        }
    }
}

// MARK: - Points de chaîne

private struct KPointsResponse: Decodable {
    let data: Payload?
    struct Payload: Decodable { let points: FlexInt? }
}

struct KReward: Decodable, Hashable, Identifiable {
    let id: String
    let title: String
    let cost: Int
    let description: String?
    let prompt: String?
    let backgroundColor: String?
    let isUserInputRequired: Bool
    let isPaused: Bool

    enum CodingKeys: String, CodingKey {
        case id, title, cost, description, prompt, backgroundColor, isUserInputRequired, isPaused
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let text = c.lenient(String.self, .id) {
            id = text
        } else if let number = c.lenient(Int.self, .id) {
            id = String(number)
        } else {
            throw KickError.decoding
        }
        title = c.lenient(String.self, .title) ?? ""
        cost = c.lenient(FlexInt.self, .cost)?.value ?? 0
        description = c.lenient(String.self, .description)
        prompt = c.lenient(String.self, .prompt)
        backgroundColor = c.lenient(String.self, .backgroundColor)
        isUserInputRequired = c.lenient(FlexBool.self, .isUserInputRequired)?.value ?? false
        isPaused = c.lenient(FlexBool.self, .isPaused)?.value ?? false
    }
}

/// Récompenses : `data` est une liste, ou un objet avec `rewards`.
private struct KRewardsResponse: Decodable {
    let rewards: [KReward]

    enum CodingKeys: String, CodingKey {
        case data, rewards
    }

    private struct Payload: Decodable {
        let rewards: LossyArray<KReward>?
    }

    init(from decoder: Decoder) throws {
        if let list = try? decoder.singleValueContainer().decode(LossyArray<KReward>.self) {
            rewards = list.items
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let list = c.lenient(LossyArray<KReward>.self, .data) {
            rewards = list.items
        } else if let list = c.lenient(Payload.self, .data)?.rewards ?? c.lenient(LossyArray<KReward>.self, .rewards) {
            rewards = list.items
        } else {
            rewards = []
        }
    }
}

// MARK: - Drops

struct KDropCampaign: Decodable, Hashable, Identifiable {
    struct Organization: Decodable, Hashable {
        let name: String?
        let logoUrl: String?
    }

    struct Category: Decodable, Hashable {
        let name: String?
        let slug: String?
        let imageUrl: String?
    }

    let id: String
    let name: String
    let status: String?
    let starts: Date?
    let ends: Date?
    let category: Category?
    let organization: Organization?
    let rewards: [KDropReward]
    let connectUrl: String?

    var isActive: Bool { status?.lowercased() == "in progress" }
    var isUpcoming: Bool {
        if let status = status?.lowercased(), status == "upcoming" || status == "scheduled" { return true }
        return (starts ?? .distantPast) > Date()
    }
    var isOver: Bool { status?.lowercased() == "expired" || (ends ?? .distantFuture) < Date() }
    var connectURL: URL? { KImage.firstURL(connectUrl) }

    enum CodingKeys: String, CodingKey {
        case id, name, status, startsAt, endsAt, category, organization, rewards, connectUrl
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = c.lenient(String.self, .name) ?? ""
        status = c.lenient(String.self, .status)
        starts = KDate.parse(c.lenient(String.self, .startsAt))
        ends = KDate.parse(c.lenient(String.self, .endsAt))
        category = c.lenient(Category.self, .category)
        organization = c.lenient(Organization.self, .organization)
        rewards = (try? c.decode(LossyArray<KDropReward>.self, forKey: .rewards))?.items ?? []
        connectUrl = c.lenient(String.self, .connectUrl)
    }
}

struct KDropReward: Decodable, Hashable, Identifiable {
    let id: String
    let name: String
    let imageUrl: String?
    /// Minutes de visionnage demandées.
    let requiredUnits: Int?

    /// L'image est parfois un chemin (« drops/reward-image/… ») sur le CDN de Kick.
    var image: URL? {
        guard let path = imageUrl?.trimmingCharacters(in: .whitespaces), !path.isEmpty else { return nil }
        if let url = KImage.firstURL(path) { return url }
        let trimmed = path.hasPrefix("/") ? String(path.dropFirst()) : path
        return URL(string: "https://ext.cdn.kick.com/" + trimmed)
    }

    enum CodingKeys: String, CodingKey {
        case id, name, imageUrl, requiredUnits
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = c.lenient(String.self, .name) ?? ""
        imageUrl = c.lenient(String.self, .imageUrl)
        requiredUnits = c.lenient(FlexInt.self, .requiredUnits)?.value
    }
}

/// Avancement d'une récompense pour le compte : `progress` de 0 à 1.
struct KDropProgress: Decodable, Hashable {
    let id: String
    let progress: Double
    let claimed: Bool

    enum CodingKeys: String, CodingKey {
        case id, progress, claimed
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        progress = min(max(c.lenient(Double.self, .progress) ?? 0, 0), 1)
        claimed = c.lenient(FlexBool.self, .claimed)?.value ?? false
    }
}

private struct KDropsResponse<T: Decodable & Hashable>: Decodable {
    let data: LossyArray<T>?
}

private struct KCampaignProgress: Decodable, Hashable {
    let rewards: LossyArray<KDropProgress>?
}

// MARK: - Requêtes

extension KickAPI {
    /// Jeton de la session, ou erreur « connecte-toi ».
    static func sessionToken() throws -> String {
        guard let token = SessionToken.current else { throw KickError.signedOut }
        return token
    }

    private static func json(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: object)
    }

    /// Compte du jeton donné (vérifié avant d'être gardé).
    static func me(token: String) async throws -> KMe {
        try await get("/api/v1/user", token: token)
    }

    static func kicksBalance() async throws -> Int? {
        let response: KKicksResponse = try await get("/api/v1/kicks/balance", host: web, token: sessionToken())
        return response.data?.balance?.available?.value
    }

    /// Pseudos des chaînes suivies sur Kick (20 pages au plus).
    static func followedSlugs() async throws -> [String] {
        let token = try sessionToken()
        var slugs: [String] = []
        var cursor: String?
        for _ in 0..<20 {
            var query: [URLQueryItem] = []
            if let cursor { query.append(URLQueryItem(name: "cursor", value: cursor)) }
            let page: KFollowedPage = try await get("/api/v2/channels/followed-page", query: query, token: token)
            for slug in page.channels.compactMap({ $0.channelSlug?.lowercased() }) where !slugs.contains(slug) {
                slugs.append(slug)
            }
            guard let next = page.nextCursor, !next.isEmpty, next != cursor, !page.channels.isEmpty else { break }
            cursor = next
        }
        return slugs
    }

    static func follow(_ slug: String) async throws {
        _ = try await send(address("/api/v2/channels/\(segment(slug))/follow"), method: "POST", token: sessionToken())
    }

    static func unfollow(_ slug: String) async throws {
        _ = try await send(address("/api/v2/channels/\(segment(slug))/follow"), method: "DELETE", token: sessionToken())
    }

    static func channelMe(_ slug: String) async throws -> KChannelMe {
        try await get("/api/v2/channels/\(segment(slug))/me", token: sessionToken())
    }

    // MARK: Chat

    /// Envoie un message (ou une réponse) ; rend le message créé si Kick le donne.
    static func sendMessage(chatroomId: Int, content: String, replyTo parent: ChatLine?) async throws -> KChatMessage? {
        var body: [String: Any] = [
            "content": content,
            "type": "message",
            "message_ref": String(Int64(Date().timeIntervalSince1970 * 1000)),
        ]
        if let parent {
            body["type"] = "reply"
            var sender: [String: Any] = ["username": parent.user]
            if let id = parent.userId { sender["id"] = id }
            body["metadata"] = [
                "original_message": ["id": parent.id, "content": parent.text],
                "original_sender": sender,
            ]
            body["thread_parent_id"] = parent.threadParentId ?? parent.id
        }
        let data = try await send(
            address("/api/v2/messages/send/\(chatroomId)"), method: "POST", body: json(body), token: sessionToken()
        )
        let response = try? decoder.decode(KSendResponse.self, from: data)
        if response?.status?.error == true {
            throw KickError.server(response?.status?.message ?? L("Kick did not send the message."))
        }
        return response?.data
    }

    /// Sondage en cours d'une chaîne, ou nil (Kick répond 404 quand il n'y en a pas).
    static func poll(_ slug: String) async throws -> KPoll? {
        do {
            let response: KPollResponse = try await get("/api/v2/channels/\(segment(slug))/polls", token: SessionToken.current)
            return response.poll
        } catch KickError.http(404) {
            return nil
        } catch KickError.server {
            // 404 avec un message (« Poll not found ») quand la session est envoyée.
            return nil
        }
    }

    static func vote(_ slug: String, option: Int) async throws {
        _ = try await send(
            address("/api/v2/channels/\(segment(slug))/polls/vote"), method: "POST", body: json(["id": option]), token: sessionToken()
        )
    }

    // MARK: Points de chaîne

    static func points(_ slug: String) async throws -> Int? {
        let response: KPointsResponse = try await get("/api/v2/channels/\(segment(slug))/points", token: sessionToken())
        return response.data?.points?.value
    }

    static func rewards(_ slug: String) async throws -> [KReward] {
        let response: KRewardsResponse = try await get(
            "/api/v2/channels/\(segment(slug))/rewards", query: [URLQueryItem(name: "is_enabled", value: "true")], token: sessionToken()
        )
        return response.rewards
    }

    static func redeem(_ slug: String, reward: String, message: String) async throws {
        var body: [String: Any] = ["transaction_id": UUID().uuidString.lowercased()]
        if !message.isEmpty { body["message"] = message }
        _ = try await send(
            address("/api/v2/channels/\(segment(slug))/rewards/\(segment(reward, lowercase: false))/redeem"),
            method: "POST", body: json(body), token: sessionToken()
        )
    }

    // MARK: Drops

    static func dropCampaigns() async throws -> [KDropCampaign] {
        let response: KDropsResponse<KDropCampaign> = try await get("/api/v1/drops/campaigns", host: web)
        return response.data?.items ?? []
    }

    /// Avancement du compte, par récompense.
    static func dropsProgress() async throws -> [KDropProgress] {
        let response: KDropsResponse<KCampaignProgress> = try await get("/api/v1/drops/progress", host: web, token: sessionToken())
        return (response.data?.items ?? []).flatMap { $0.rewards?.items ?? [] }
    }

    static func claimDrop(reward: String, campaign: String) async throws {
        _ = try await send(
            address("/api/v1/drops/claim", host: web), method: "POST",
            body: json(["reward_id": reward, "campaign_id": campaign]), token: sessionToken()
        )
    }
}

/// Réponse de l'envoi d'un message : `status` et le message créé.
private struct KSendResponse: Decodable {
    let status: Status?
    let data: KChatMessage?

    struct Status: Decodable {
        let error: Bool?
        let message: String?
    }

    enum CodingKeys: String, CodingKey {
        case status, data
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        status = c.lenient(Status.self, .status)
        data = c.lenient(KChatMessage.self, .data)
    }
}
