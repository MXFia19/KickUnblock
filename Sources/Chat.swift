import Foundation

/// Morceau d'un message : un mot, ou une emote (Kick « [emote:ID:NOM] » ou 7TV).
enum ChatToken: Hashable {
    case text(String)
    case emote(URL, String, Double)     // image, nom, largeur / hauteur

    private static let regex = try? NSRegularExpression(pattern: #"\[emote:(\d+):([^\]]*)\]"#)

    static func parse(_ text: String, emotes: [String: ThirdPartyEmote]) -> [ChatToken] {
        guard let regex else { return words(text, emotes) }
        var out: [ChatToken] = []
        var last = text.startIndex
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        for match in regex.matches(in: text, range: range) {
            guard let whole = Range(match.range, in: text),
                  let id = Range(match.range(at: 1), in: text),
                  let name = Range(match.range(at: 2), in: text) else { continue }
            out += words(String(text[last..<whole.lowerBound]), emotes)
            if let url = URL(string: "https://files.kick.com/emotes/\(text[id])/fullsize") {
                out.append(.emote(url, String(text[name]), 1))
            }
            last = whole.upperBound
        }
        out += words(String(text[last...]), emotes)
        return out
    }

    /// Texte lisible : les emotes deviennent leur nom.
    static func plain(_ text: String) -> String {
        parse(text, emotes: [:]).map { token -> String in
            switch token {
            case .text(let word): return word
            case .emote(_, let name, _): return name
            }
        }.joined(separator: " ")
    }

    private static func words(_ text: String, _ emotes: [String: ThirdPartyEmote]) -> [ChatToken] {
        text.split(separator: " ", omittingEmptySubsequences: true).map { part in
            let word = String(part)
            if let emote = emotes[word] { return .emote(emote.url, word, emote.ratio) }
            return .text(word)
        }
    }
}

/// Ligne du chat prête à afficher.
struct ChatLine: Identifiable, Hashable {
    let id: String
    let userId: Int?
    let user: String
    let color: String?
    let badges: [String]
    let text: String
    let tokens: [ChatToken]
    let reply: KReply?
    let date: Date?
    let system: Bool
    let threadParentId: String?

    init(_ message: KChatMessage, emotes: [String: ThirdPartyEmote]) {
        id = message.id
        userId = message.sender?.id
        user = message.sender?.username ?? "?"
        color = message.sender?.identity?.color
        badges = message.sender?.identity?.badges.compactMap(\.type) ?? []
        text = message.content ?? ""
        tokens = ChatToken.parse(text, emotes: emotes)
        reply = message.reply
        date = message.date
        system = false
        threadParentId = message.threadParentId
    }

    /// Annonce (abonnement, cadeau, host).
    init(system text: String) {
        id = "system-" + UUID().uuidString
        userId = nil
        user = ""
        color = nil
        badges = []
        self.text = text
        tokens = [.text(text)]
        reply = nil
        date = Date()
        system = true
        threadParentId = nil
    }

    private init(copy line: ChatLine, tokens: [ChatToken]) {
        id = line.id
        userId = line.userId
        user = line.user
        color = line.color
        badges = line.badges
        text = line.text
        self.tokens = tokens
        reply = line.reply
        date = line.date
        system = line.system
        threadParentId = line.threadParentId
    }

    func tokenized(_ emotes: [String: ThirdPartyEmote]) -> ChatLine {
        system ? self : ChatLine(copy: self, tokens: ChatToken.parse(text, emotes: emotes))
    }
}

/// Trame du serveur Pusher : `event`, et `data` (texte JSON).
struct PusherFrame {
    let event: String
    let data: String?

    init?(_ text: String) {
        guard let object = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
              let event = object["event"] as? String else { return nil }
        self.event = event
        if let string = object["data"] as? String {
            data = string
        } else if let value = object["data"], JSONSerialization.isValidJSONObject(value),
                  let encoded = try? JSONSerialization.data(withJSONObject: value) {
            data = String(decoding: encoded, as: UTF8.self)
        } else {
            data = nil
        }
    }

    static func subscribe(_ channel: String) -> String {
        let frame: [String: Any] = ["event": "pusher:subscribe", "data": ["auth": "", "channel": channel]]
        guard let data = try? JSONSerialization.data(withJSONObject: frame) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    static let ping = #"{"event":"pusher:ping","data":{}}"#
    static let pong = #"{"event":"pusher:pong","data":{}}"#
}

/// Événements Pusher du chat (autres que les messages).
private struct PusherDeleted: Decodable {
    let message: Ref?
    struct Ref: Decodable { let id: String }
}

private struct PusherBanned: Decodable {
    let user: User?
    struct User: Decodable {
        let id: Int?
        let username: String?
    }
}

private struct PusherSub: Decodable {
    let username: String?
    let months: Int?
}

private struct PusherGift: Decodable {
    let gifterUsername: String?
    let giftedUsernames: [String]?
}

private struct PusherHost: Decodable {
    let hostUsername: String?
    let numberViewers: Int?
}

/// Chat d'un direct ou d'une VOD.
/// - Direct : historique, puis temps réel par Pusher (la clé est demandée à
///   Kick) ; si la connexion échoue, derniers messages relus toutes les 3 s.
/// - VOD : messages de l'historique de Kick jusqu'à la position de la vidéo.
@MainActor
final class ChatModel: ObservableObject {
    enum Status: Equatable {
        case idle, connecting, realtime, polling, replay
    }

    @Published private(set) var lines: [ChatLine] = []
    @Published private(set) var status = Status.idle
    @Published private(set) var error: String?
    /// Message épinglé par la chaîne.
    @Published private(set) var pinned: KPinned?
    /// Sondage en cours (ou ses résultats, encore affichés un moment).
    @Published private(set) var poll: KPoll?
    // Écrire dans le chat (compte Kick connecté)
    @Published private(set) var chatroomId: Int?
    @Published private(set) var slug: String?
    @Published var replyTo: ChatLine?
    @Published private(set) var sending = false
    /// Échec d'un envoi, d'un vote ou d'un achat de récompense.
    @Published var actionError: String?
    /// Points de chaîne du compte.
    @Published private(set) var points: Int?
    /// Faux quand on lit plus haut dans le chat : on garde alors plus de messages.
    var following = true

    private var emotes: [String: ThirdPartyEmote] = [:]
    private var seen = Set<String>()
    private var recent: [String: Date] = [:]
    private var pending: [ChatLine] = []
    private var flushTask: Task<Void, Never>?
    private var task: Task<Void, Never>?
    private var emoteTask: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?
    private var pinnedTask: Task<Void, Never>?
    /// Sondage masqué par l'utilisateur : ses mises à jour ne le remontrent pas.
    private var dismissedPoll: String?
    private var socket: URLSessionWebSocketTask?

    // Relecture d'une VOD
    private var replayChannel: Int?
    private var replayStart: Date?
    private var replayBuffer: [ChatLine] = []
    private var replayFetchedUpTo: Date?
    private var replayTarget: Date?
    private var replayLoading = false
    private var replayGeneration = 0

    private var settings: Settings { Settings.shared }

    // MARK: Direct

    func startLive(channelId: Int, chatroomId: Int?, broadcasterId: Int?, slug: String? = nil) {
        stop()
        clear()
        status = .connecting
        self.chatroomId = chatroomId
        self.slug = slug
        loadEmotes(broadcasterId)
        task = Task { [weak self] in
            await self?.runLive(channelId: channelId, chatroomId: chatroomId)
        }
    }

    private func runLive(channelId: Int, chatroomId: Int?) async {
        await loadHistory(channelId)
        await loadPoll()
        await loadPoints()
        guard let chatroomId else {
            await poll(channelId)
            return
        }
        var failures = 0
        while !Task.isCancelled {
            var connected = false
            if let credentials = try? await KickAPI.chatCredentials(channelId: channelId), !Task.isCancelled {
                connected = await runSocket(key: credentials.key, cluster: credentials.cluster, chatroomId: chatroomId)
            }
            if Task.isCancelled { return }
            failures = connected ? 0 : failures + 1
            if failures >= 3 {
                await poll(channelId)
                return
            }
            status = .connecting
            try? await Task.sleep(nanoseconds: UInt64(2 * (failures + 1)) * 1_000_000_000)
            if Task.isCancelled { return }
            // Messages écrits pendant la coupure.
            await loadHistory(channelId)
        }
    }

    /// Connexion Pusher ; rend la main quand elle se ferme. Vrai si l'abonnement
    /// au chat a réussi.
    private func runSocket(key: String, cluster: String, chatroomId: Int) async -> Bool {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-")
        let safeKey = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
        let safeCluster = cluster.addingPercentEncoding(withAllowedCharacters: allowed) ?? cluster
        guard let url = URL(string: "wss://ws-\(safeCluster).pusher.com/app/\(safeKey)?protocol=7&client=js&version=8.4.0&flash=false") else {
            return false
        }
        let socket = URLSession.shared.webSocketTask(with: url)
        self.socket = socket
        socket.resume()
        let pinger = Task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                if Task.isCancelled { return }
                try? await socket.send(.string(PusherFrame.ping))
            }
        }
        defer {
            pinger.cancel()
            socket.cancel(with: .goingAway, reason: nil)
            if self.socket === socket { self.socket = nil }
        }
        var subscribed = false
        while !Task.isCancelled {
            let message: URLSessionWebSocketTask.Message
            do {
                message = try await socket.receive()
            } catch {
                break
            }
            let text: String
            switch message {
            case .string(let string): text = string
            case .data(let data): text = String(decoding: data, as: UTF8.self)
            @unknown default: continue
            }
            guard let frame = PusherFrame(text) else { continue }
            switch frame.event {
            case "pusher:connection_established":
                try? await socket.send(.string(PusherFrame.subscribe("chatrooms.\(chatroomId).v2")))
            case "pusher_internal:subscription_succeeded":
                subscribed = true
                status = .realtime
                error = nil
            case "pusher:ping":
                try? await socket.send(.string(PusherFrame.pong))
            default:
                handle(frame)
            }
        }
        return subscribed
    }

    private func handle(_ frame: PusherFrame) {
        guard let data = frame.data?.data(using: .utf8) else { return }
        let decoder = KickAPI.decoder
        switch frame.event {
        case #"App\Events\ChatMessageEvent"#:
            if let message = try? decoder.decode(KChatMessage.self, from: data) { receive([message], onlyNewer: false) }
        case #"App\Events\MessageDeletedEvent"#:
            if let event = try? decoder.decode(PusherDeleted.self, from: data), let id = event.message?.id {
                pending.removeAll { $0.id == id }
                lines.removeAll { $0.id == id }
            }
        case #"App\Events\UserBannedEvent"#:
            guard let user = (try? decoder.decode(PusherBanned.self, from: data))?.user else { return }
            let name = user.username?.lowercased()
            let banned: (ChatLine) -> Bool = { line in
                if line.system { return false }
                if let id = user.id, line.userId == id { return true }
                if let name, line.user.lowercased() == name { return true }
                return false
            }
            pending.removeAll(where: banned)
            lines.removeAll(where: banned)
        case #"App\Events\ChatroomClearEvent"#:
            pending.removeAll()
            lines.removeAll()
        case #"App\Events\PinnedMessageCreatedEvent"#:
            if let event = try? decoder.decode(KPinned.self, from: data) { setPinned(event) }
        case #"App\Events\PinnedMessageDeletedEvent"#:
            setPinned(nil)
        case #"App\Events\PollUpdateEvent"#:
            if let event = try? decoder.decode(KPollResponse.self, from: data), let poll = event.poll { show(poll) }
        case #"App\Events\PollDeleteEvent"#:
            dismissedPoll = nil
            hidePoll()
        case #"App\Events\SubscriptionEvent"#:
            guard settings.subAlerts, let event = try? decoder.decode(PusherSub.self, from: data),
                  let name = event.username else { return }
            let months = event.months ?? 1
            announce(months > 1 ? L("%@ subscribed for %d months", name, months) : L("%@ subscribed", name))
        case #"App\Events\GiftedSubscriptionsEvent"#:
            guard settings.subAlerts, let event = try? decoder.decode(PusherGift.self, from: data) else { return }
            let count = max(1, event.giftedUsernames?.count ?? 1)
            let gifter = event.gifterUsername ?? "?"
            announce(count == 1 ? L("%@ gifted a sub", gifter) : L("%@ gifted %d subs", gifter, count))
        case #"App\Events\StreamHostEvent"#:
            guard settings.subAlerts, let event = try? decoder.decode(PusherHost.self, from: data),
                  let host = event.hostUsername else { return }
            announce(L("%@ is hosting with %@ viewers", host, Fmt.count(event.numberViewers ?? 0)))
        default:
            break
        }
    }

    private func announce(_ text: String) {
        pending.append(ChatLine(system: text))
        scheduleFlush()
    }

    /// Derniers messages (deux pages), affichés tout de suite.
    private func loadHistory(_ channelId: Int) async {
        guard let first = try? await KickAPI.messages(channelId: channelId) else { return }
        setPinned(first.pinned)
        var all = first.messages
        if lines.isEmpty, let cursor = first.cursor,
           let second = try? await KickAPI.messages(channelId: channelId, cursor: cursor) {
            all += second.messages
        }
        receive(all, onlyNewer: true)
        flush()
    }

    /// Relecture toutes les 3 s, quand le temps réel ne marche pas.
    private func poll(_ channelId: Int) async {
        status = .polling
        while !Task.isCancelled {
            do {
                let page = try await KickAPI.messages(channelId: channelId)
                receive(page.messages, onlyNewer: true)
                if pinned?.message.id != page.pinned?.message.id { setPinned(page.pinned) }
                error = nil
            } catch {
                if !Task.isCancelled { self.error = KickAPI.message(error) }
            }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
        }
    }

    /// Ajoute des messages (sans doublon, filtrés). `onlyNewer` : l'historique
    /// ne remet pas des messages plus anciens que le dernier affiché.
    private func receive(_ messages: [KChatMessage], onlyNewer: Bool) {
        let newest = (pending.last ?? lines.last)?.date
        let fresh = messages
            .filter { $0.type == nil || $0.type == "message" || $0.type == "reply" }
            .sorted { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }
        for message in fresh {
            if onlyNewer, let newest, let date = message.date, date < newest { continue }
            guard seen.insert(message.id).inserted else { continue }
            let line = ChatLine(message, emotes: emotes)
            guard allows(line) else { continue }
            pending.append(line)
        }
        scheduleFlush()
    }

    /// Les messages arrivent par paquets (un affichage toutes les 0,25 s).
    private func scheduleFlush() {
        guard flushTask == nil, !pending.isEmpty else { return }
        flushTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            self?.flush()
        }
    }

    private func flush() {
        flushTask?.cancel()
        flushTask = nil
        guard !pending.isEmpty else { return }
        lines += pending
        pending = []
        let limit = following ? 250 : 800
        if lines.count > limit { lines.removeFirst(lines.count - limit) }
        if seen.count > 6000 { seen = Set(lines.map(\.id)) }
    }

    // MARK: Écrire, sondages, points (compte Kick)

    /// Envoie un message, ou une réponse à `replyTo`. Vrai si Kick l'a accepté.
    func send(_ text: String) async -> Bool {
        let content = text
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let chatroomId, !content.isEmpty, !sending else { return false }
        sending = true
        defer { sending = false }
        let parent = replyTo
        do {
            let message = try await KickAPI.sendMessage(chatroomId: chatroomId, content: String(content.prefix(500)), replyTo: parent)
            // Une autre réponse choisie pendant l'envoi est gardée.
            if replyTo?.id == parent?.id { replyTo = nil }
            actionError = nil
            if let message { receive([message], onlyNewer: false) }
            return true
        } catch {
            actionError = KickAPI.message(error)
            return false
        }
    }

    private func loadPoll() async {
        guard let slug, let found = try? await KickAPI.poll(slug), !Task.isCancelled else { return }
        show(found)
    }

    /// Sondage reçu ; le vote déjà fait est gardé (Pusher ne le connaît pas).
    private func show(_ new: KPoll) {
        if let dismissedPoll, dismissedPoll == new.title { return }
        var poll = new
        if let old = self.poll, old.title == poll.title, old.hasVoted, !poll.hasVoted {
            poll.hasVoted = true
            poll.votedOptionId = old.votedOptionId
        }
        self.poll = poll
        pollTask?.cancel()
        let delay = min(max(0, poll.hides.timeIntervalSinceNow), 86_400)
        pollTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            if !Task.isCancelled { self?.poll = nil }
        }
    }

    func hidePoll() {
        pollTask?.cancel()
        pollTask = nil
        poll = nil
    }

    /// Masqué par l'utilisateur jusqu'au prochain sondage.
    func dismissPoll() {
        dismissedPoll = poll?.title
        hidePoll()
    }

    /// Message épinglé, retiré tout seul à la fin de sa durée.
    private func setPinned(_ value: KPinned?) {
        pinned = value
        pinnedTask?.cancel()
        pinnedTask = nil
        guard let end = value?.finish else { return }
        let delay = min(max(0, end.timeIntervalSinceNow), 86_400)
        pinnedTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            if !Task.isCancelled { self?.pinned = nil }
        }
    }

    func vote(_ option: Int) async {
        guard let slug, var current = poll, !current.hasVoted, current.ends > Date() else { return }
        let before = current
        current.hasVoted = true
        current.votedOptionId = option
        if let i = current.options.firstIndex(where: { $0.id == option }) { current.options[i].votes += 1 }
        poll = current
        do {
            try await KickAPI.vote(slug, option: option)
        } catch {
            if poll?.title == before.title { poll = before }
            actionError = KickAPI.message(error)
        }
    }

    func loadPoints() async {
        guard let slug, SessionToken.current != nil else {
            points = nil
            return
        }
        if let value = try? await KickAPI.points(slug), !Task.isCancelled { points = value }
    }

    // MARK: Filtres

    /// Pseudos et mots masqués, commandes de bots, messages répétés.
    private func allows(_ line: ChatLine, checkRepeats: Bool = true) -> Bool {
        if line.system { return true }
        let user = line.user.lowercased()
        if settings.blockedUsers.contains(user) { return false }
        let lower = line.text.lowercased()
        if !settings.blockedWords.isEmpty {
            let words = Set(lower.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty })
            for word in settings.blockedWords {
                if word.contains(" ") ? lower.contains(word) : words.contains(word) { return false }
            }
        }
        if settings.hideCommands, lower.trimmingCharacters(in: .whitespaces).hasPrefix("!") { return false }
        if checkRepeats, settings.hideRepeats {
            let now = line.date ?? Date()
            let key = "\(line.userId.map(String.init) ?? user)|\(lower.split(whereSeparator: \.isWhitespace).joined(separator: " "))"
            if let last = recent[key], abs(now.timeIntervalSince(last)) < 30 { return false }
            recent[key] = now
            if recent.count > 3000 { recent = recent.filter { abs(now.timeIntervalSince($0.value)) < 30 } }
        }
        return true
    }

    /// Après un blocage : retire les messages désormais masqués.
    func applyFilters() {
        lines.removeAll { !allows($0, checkRepeats: false) }
        replayBuffer.removeAll { !allows($0, checkRepeats: false) }
    }

    // MARK: Emotes 7TV

    private func loadEmotes(_ broadcasterId: Int?) {
        emoteTask?.cancel()
        emotes = [:]
        guard settings.sevenTV else { return }
        emoteTask = Task { [weak self] in
            let map = await SevenTVStore.shared.emotes(kickUserId: broadcasterId)
            guard !Task.isCancelled, let self, !map.isEmpty else { return }
            self.emotes = map
            self.lines = self.lines.map { $0.tokenized(map) }
            self.pending = self.pending.map { $0.tokenized(map) }
            self.replayBuffer = self.replayBuffer.map { $0.tokenized(map) }
        }
    }

    // MARK: VOD

    func startReplay(channelId: Int, startedAt: Date, broadcasterId: Int?) {
        stop()
        clear()
        status = .replay
        replayChannel = channelId
        replayStart = startedAt
        loadEmotes(broadcasterId)
    }

    /// Position de la VOD (secondes) : messages écrits jusqu'à ce moment.
    func replay(at seconds: Double) {
        guard let start = replayStart, let channelId = replayChannel, seconds.isFinite, seconds >= 0 else { return }
        let target = start.addingTimeInterval(seconds)
        if let last = replayTarget,
           target < last.addingTimeInterval(-5) || target > last.addingTimeInterval(90) {
            // Saut dans la vidéo : le chat repart de ce moment.
            replayGeneration += 1
            task?.cancel()
            task = nil
            replayLoading = false
            replayBuffer = []
            replayFetchedUpTo = nil
            seen = []
            lines = []
        }
        replayTarget = target
        showReplay(upTo: target)
        let behind = replayFetchedUpTo.map { target.timeIntervalSince($0) > 4 } ?? true
        guard behind, !replayLoading else { return }
        replayLoading = true
        let generation = replayGeneration
        task = Task { [weak self] in
            await self?.fetchReplay(channelId: channelId, until: target, generation: generation)
        }
    }

    private func fetchReplay(channelId: Int, until target: Date, generation: Int) async {
        let floor = replayFetchedUpTo ?? target.addingTimeInterval(-60)
        var cursor: String? = String(Int64(target.timeIntervalSince1970 * 1_000_000))
        var collected: [KChatMessage] = []
        for _ in 0..<4 {
            guard let current = cursor, !Task.isCancelled else { break }
            guard let page = try? await KickAPI.messages(channelId: channelId, cursor: current) else { break }
            collected += page.messages
            let oldest = page.messages.compactMap(\.date).min()
            if page.messages.isEmpty || (oldest.map { $0 <= floor } ?? true) || page.cursor == current { break }
            cursor = page.cursor
        }
        guard generation == replayGeneration, !Task.isCancelled else { return }
        replayLoading = false
        replayFetchedUpTo = max(target, replayFetchedUpTo ?? target)
        let fresh = collected
            .filter { $0.type == nil || $0.type == "message" || $0.type == "reply" }
            .filter { ($0.date ?? .distantPast) > floor }
            .filter { seen.insert($0.id).inserted }
            .map { ChatLine($0, emotes: emotes) }
            .filter { allows($0) }
        replayBuffer += fresh
        replayBuffer.sort { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }
        if let current = replayTarget {
            let keepFrom = current.addingTimeInterval(-600)
            replayBuffer.removeAll { ($0.date ?? .distantPast) < keepFrom }
            showReplay(upTo: current)
        }
    }

    private func showReplay(upTo target: Date) {
        let visible = replayBuffer.filter { ($0.date ?? .distantPast) <= target }.suffix(200)
        if visible.map(\.id) != lines.map(\.id) { lines = Array(visible) }
    }

    // MARK: Arrêt

    /// Chat vidé (passage du direct à la relecture, ou l'inverse).
    private func clear() {
        lines = []
        seen = []
        recent = [:]
        error = nil
        setPinned(nil)
        hidePoll()
        dismissedPoll = nil
        replyTo = nil
        actionError = nil
        points = nil
        chatroomId = nil
        slug = nil
    }

    func stop() {
        task?.cancel()
        task = nil
        emoteTask?.cancel()
        emoteTask = nil
        pollTask?.cancel()
        pollTask = nil
        pinnedTask?.cancel()
        pinnedTask = nil
        flushTask?.cancel()
        flushTask = nil
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        pending = []
        status = .idle
        replayGeneration += 1
        replayLoading = false
        replayChannel = nil
        replayStart = nil
        replayTarget = nil
        replayFetchedUpTo = nil
        replayBuffer = []
    }
}
