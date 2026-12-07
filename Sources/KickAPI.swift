import Foundation

enum KickError: LocalizedError {
    case refused
    case http(Int)
    case decoding
    case noVideo
    /// Action qui demande un compte, sans connexion.
    case signedOut
    /// Session refusée par Kick (401).
    case unauthorized
    /// Refus expliqué par Kick (mode lent, chat réservé aux abonnés…).
    case server(String)

    var errorDescription: String? {
        switch self {
        case .refused: return L("Kick refused the app's requests (error 403).")
        case .http(let code): return L("Kick returned an error (%d).", code)
        case .decoding: return L("Kick's response could not be read.")
        case .noVideo: return L("This VOD has no playable video.")
        case .signedOut: return L("Sign in to Kick in Settings to do this.")
        case .unauthorized: return L("Kick did not accept your session. Sign in again in Settings.")
        case .server(let text): return text
        }
    }
}

/// API de kick.com, lue comme le fait son site : requêtes simples de l'app
/// (URLSession et son User-Agent), sans imiter un navigateur ni l'app Kick.
enum KickAPI {
    static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }()

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()

    /// Morceau d'adresse sûr (pseudo d'une chaîne, identifiant).
    static func segment(_ text: String, lowercase: Bool = true) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.")
        let value = lowercase ? text.lowercased() : text
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    /// Hôtes à qui le jeton de session peut être envoyé.
    private static let sessionHosts: Set<String> = ["kick.com", "web.kick.com"]

    /// Corps d'une réponse réussie. `token` : session de l'utilisateur
    /// (« Authorization: Bearer », comme le site de Kick), envoyée seulement
    /// à kick.com et web.kick.com.
    static func send(_ url: URL, method: String = "GET", body: Data? = nil, token: String? = nil) async throws -> Data {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let token {
            guard let host = url.host?.lowercased(), sessionHosts.contains(host) else { throw KickError.http(0) }
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let (data, response) = try await session.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if (200..<300).contains(code) { return data }
        if token != nil {
            if code == 401 {
                Task { @MainActor in Account.shared.sessionRejected() }
                throw KickError.unauthorized
            }
            if let text = serverMessage(data) { throw KickError.server(text) }
        }
        if code == 403 { throw KickError.refused }
        throw KickError.http(code)
    }

    /// Réponse JSON d'une adresse complète (kick.com, web.kick.com, 7tv.io).
    static func fetch<T: Decodable>(_ url: URL, method: String = "GET", body: Data? = nil, token: String? = nil) async throws -> T {
        let data = try await send(url, method: method, body: body, token: token)
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw KickError.decoding
        }
    }

    static func address(_ path: String, query: [URLQueryItem] = [], host: String = "https://kick.com") throws -> URL {
        guard var comps = URLComponents(string: host + path) else { throw KickError.http(0) }
        if !query.isEmpty {
            comps.queryItems = query
            // URLComponents laisse « + » tel quel ; un serveur le lirait comme une espace.
            comps.percentEncodedQuery = comps.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        guard let url = comps.url else { throw KickError.http(0) }
        return url
    }

    static func get<T: Decodable>(
        _ path: String, query: [URLQueryItem] = [], host: String = "https://kick.com", token: String? = nil
    ) async throws -> T {
        try await fetch(address(path, query: query, host: host), token: token)
    }

    /// Message d'erreur lisible renvoyé par Kick (« status.message », « message »
    /// ou « error »), s'il y en a un.
    static func serverMessage(_ data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let status = object["status"] as? [String: Any]
        for value in [status?["message"], object["message"], object["error"]] {
            if let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty, text.count < 300 {
                return text
            }
        }
        return nil
    }

    /// Directs les plus regardés (toutes langues), ou ceux d'une catégorie.
    static func lives(page: Int, category: String?, limit: Int = 24) async throws -> KPage<KLive> {
        var query = [
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "sort", value: "desc"),
        ]
        if let category { query.append(URLQueryItem(name: "subcategory", value: category)) }
        return try await get("/stream/livestreams/en", query: query)
    }

    static func channel(_ slug: String) async throws -> KChannel {
        try await get("/api/v2/channels/\(segment(slug))")
    }

    /// VODs d'une chaîne (le direct en cours, s'il y en a un, est écarté).
    static func vods(_ slug: String) async throws -> [KVod] {
        let list: LossyArray<KVod> = try await get("/api/v2/channels/\(segment(slug))/videos")
        return list.items.filter { $0.isLive != true }
    }

    /// Clips d'une chaîne : `sort` view ou date, `time` day, week, month ou all.
    static func clips(_ slug: String, sort: String, time: String, cursor: String?) async throws -> KClipsPage {
        var query = [URLQueryItem(name: "sort", value: sort), URLQueryItem(name: "time", value: time)]
        if let cursor { query.append(URLQueryItem(name: "cursor", value: cursor)) }
        return try await get("/api/v2/channels/\(segment(slug))/clips", query: query)
    }

    static func search(_ text: String) async throws -> KSearch {
        try await get("/api/search", query: [URLQueryItem(name: "searched_word", value: text)])
    }

    static func categories(page: Int, limit: Int = 32) async throws -> KPage<KCategory> {
        try await get("/api/v1/subcategories", query: [
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "page", value: String(page)),
        ])
    }

    // MARK: - Enregistrements (VODs, revoir un direct depuis le début)

    /// Enregistrements d'une chaîne sur web.kick.com (sans adresse de lecture).
    static func recordings(channelId: Int) async throws -> [KRecording] {
        let list: KRecordingList = try await get("/api/v1/channels/\(channelId)/videos", host: "https://web.kick.com")
        return list.data.items
    }

    /// Fiche d'un enregistrement, avec son adresse de lecture.
    static func recording(channelId: Int, id: String) async throws -> KRecording {
        let detail: KRecordingDetail = try await get(
            "/api/v1/channels/\(channelId)/videos/\(segment(id, lowercase: false))",
            host: "https://web.kick.com"
        )
        return detail.data
    }

    /// Adresse de lecture d'une VOD : `source` si Kick la donne encore, sinon
    /// l'enregistrement de web.kick.com qui a commencé au même moment.
    static func vodURL(_ vod: KVod) async throws -> URL {
        if let source = KImage.firstURL(vod.source) { return source }
        guard let channelId = vod.channelId else { throw KickError.noVideo }
        let rows = try await recordings(channelId: channelId).filter { $0.isLive != true }
        let match: KRecording?
        if let start = vod.started {
            match = rows
                .compactMap { row -> (KRecording, Double)? in
                    guard let s = row.started else { return nil }
                    return (row, abs(s.timeIntervalSince(start)))
                }
                .filter { $0.1 < 120 }
                .min { $0.1 < $1.1 }?.0
        } else {
            match = rows.first { $0.title == vod.sessionTitle }
        }
        guard let match else { throw KickError.noVideo }
        guard let url = try await recording(channelId: channelId, id: match.id).url else { throw KickError.noVideo }
        return url
    }

    /// Enregistrement du direct en cours (pour le revoir depuis le début), s'il existe.
    static func liveRecordingURL(channelId: Int) async throws -> URL {
        guard let live = try await recordings(channelId: channelId).first(where: { $0.isLive == true }),
              let url = try await recording(channelId: channelId, id: live.id).url else { throw KickError.noVideo }
        return url
    }

    // MARK: - Chat

    /// Messages du chat d'une chaîne (id de la chaîne), du plus récent au plus
    /// ancien, 25 par page. `cursor` : microsecondes depuis 1970 ; donne les
    /// messages d'avant ce moment (relecture du chat des VODs).
    static func messages(
        channelId: Int, cursor: String? = nil
    ) async throws -> (messages: [KChatMessage], cursor: String?, pinned: KPinned?) {
        var query: [URLQueryItem] = []
        if let cursor { query.append(URLQueryItem(name: "cursor", value: cursor)) }
        let response: KMessagesResponse = try await get("/api/v2/channels/\(channelId)/messages", query: query)
        return (response.data?.messages ?? [], response.data?.cursor, response.data?.pinned)
    }

    /// Clé et serveur Pusher du chat en temps réel, tels que Kick les donne à
    /// son site (la clé change : elle n'est pas écrite dans l'app).
    static func chatCredentials(channelId: Int) async throws -> (key: String, cluster: String) {
        let body: [String: Any] = [
            "client": ["id": UUID().uuidString.lowercased(), "type": "web"],
            "capabilities": ["accepted_providers": [["provider": "pusher"]]],
        ]
        let data = try JSONSerialization.data(withJSONObject: body)
        guard let url = URL(string: "https://web.kick.com/api/v1/realtime/channels/\(channelId)/chat/connection") else {
            throw KickError.http(0)
        }
        let response: KRealtimeResponse = try await fetch(url, method: "POST", body: data)
        for connection in response.data?.connections ?? [] where connection.provider == "pusher" {
            if let key = connection.credentials?.appKey, let cluster = connection.credentials?.cluster,
               !key.isEmpty, !cluster.isEmpty {
                return (key, cluster)
            }
        }
        throw KickError.decoding
    }

    /// Phrase pour l'utilisateur.
    static func message(_ error: Error) -> String {
        if let e = error as? KickError { return e.errorDescription ?? L("Error.") }
        if let e = error as? URLError, e.code == .notConnectedToInternet { return L("No internet connection.") }
        return L("Kick is not responding: %@", error.localizedDescription)
    }
}

/// Réponse de la négociation du chat en temps réel.
struct KRealtimeResponse: Decodable {
    let data: Payload?

    struct Payload: Decodable {
        let connections: [Connection]?
    }

    struct Connection: Decodable {
        let provider: String?
        let credentials: Credentials?
    }

    struct Credentials: Decodable {
        let appKey: String?
        let cluster: String?
    }
}
