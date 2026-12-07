import AVKit
import Combine
import SwiftUI

/// Ce que lit le lecteur.
enum WatchSource: Hashable {
    case live(String)               // pseudo de la chaîne
    case vod(KVod, ChannelRef)
    case clip(KClip)
}

/// Garde le lecteur pendant l'image dans l'image, même après avoir quitté
/// son écran ; la vidéo s'arrête quand le PiP se ferme hors de l'écran.
/// Lecteur d'iOS (AVPlayerViewController) ou lecteur maison
/// (AVPictureInPictureController).
final class PiPKeeper: NSObject, AVPlayerViewControllerDelegate, AVPictureInPictureControllerDelegate {
    static let shared = PiPKeeper()
    private(set) var active = false
    /// Contrôleur en PiP en premier, puis ce qui doit vivre avec lui.
    private var kept: [AnyObject] = []

    private func keep(_ objects: [AnyObject]) {
        active = true
        kept = objects
    }

    private func release(_ owner: AnyObject) {
        guard kept.first === owner else { return }
        active = false
        kept = []
    }

    /// Autre vidéo ouverte : le PiP du lecteur maison se ferme.
    func closePiP(except player: AVPlayer) {
        guard let controller = kept.first as? AVPictureInPictureController,
              controller.playerLayer.player !== player else { return }
        controller.stopPictureInPicture()
    }

    // MARK: Lecteur d'iOS

    func playerViewControllerWillStartPictureInPicture(_ playerViewController: AVPlayerViewController) {
        keep([playerViewController])
    }

    func playerViewControllerDidStopPictureInPicture(_ playerViewController: AVPlayerViewController) {
        if playerViewController.view.window == nil { playerViewController.player?.pause() }
        release(playerViewController)
    }

    func playerViewController(
        _ playerViewController: AVPlayerViewController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        completionHandler(playerViewController.view.window != nil)
    }

    // MARK: Lecteur maison

    private func onScreen(_ controller: AVPictureInPictureController) -> Bool {
        (controller.playerLayer.delegate as? UIView)?.window != nil
    }

    func pictureInPictureControllerWillStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        var objects: [AnyObject] = [pictureInPictureController, pictureInPictureController.playerLayer]
        if let view = pictureInPictureController.playerLayer.delegate as? UIView { objects.append(view) }
        keep(objects)
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        release(pictureInPictureController)
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        if !onScreen(pictureInPictureController) { pictureInPictureController.playerLayer.player?.pause() }
        release(pictureInPictureController)
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        completionHandler(onScreen(pictureInPictureController))
    }
}

/// Lecteur d'iOS (plein écran, image dans l'image, AirPlay, vitesse des VODs,
/// sous-titres quand Kick en donne). Sans commandes : tuiles du multi-live.
struct VideoPlayerView: UIViewControllerRepresentable {
    let player: AVPlayer
    var controls = true

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.videoGravity = .resizeAspect
        controller.showsPlaybackControls = controls
        controller.allowsPictureInPicturePlayback = controls
        controller.canStartPictureInPictureAutomaticallyFromInline = controls && Settings.shared.autoPiP
        if controls { controller.delegate = PiPKeeper.shared }
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        if controller.player !== player { controller.player = player }
        controller.canStartPictureInPictureAutomaticallyFromInline = controls && Settings.shared.autoPiP
    }
}

/// Vidéo à lire, limitée à la qualité maximale des réglages.
func makeItem(_ url: URL, maxHeight: Int = Settings.shared.maxQuality) -> AVPlayerItem {
    let item = AVPlayerItem(url: url)
    if maxHeight > 0 { applyQuality(maxHeight, to: item) }
    return item
}

/// Qualité maximale d'une vidéo, même en cours de lecture (0 : automatique).
func applyQuality(_ maxHeight: Int, to item: AVPlayerItem) {
    guard maxHeight > 0 else {
        item.preferredMaximumResolution = .zero
        item.preferredPeakBitRate = 0
        return
    }
    item.preferredMaximumResolution = CGSize(width: Double(maxHeight) * 16 / 9, height: Double(maxHeight))
    let rates: [Int: Double] = [1080: 8_000_000, 720: 4_500_000, 480: 2_000_000, 360: 1_000_000, 160: 400_000]
    item.preferredPeakBitRate = rates[maxHeight] ?? 0
}

/// Lecteur avec la qualité maximale des réglages.
func makePlayer(_ url: URL, maxHeight: Int = Settings.shared.maxQuality) -> AVPlayer {
    AVPlayer(playerItem: makeItem(url, maxHeight: maxHeight))
}

@MainActor
final class WatchModel: ObservableObject {
    @Published private(set) var player: AVPlayer?
    @Published private(set) var channel: KChannel?
    @Published private(set) var error: String?
    @Published private(set) var ended = false
    @Published private(set) var sleepAt: Date?
    @Published private(set) var resumedAt: Double?
    /// Direct revu depuis son début (enregistrement en cours de Kick).
    @Published private(set) var rewound = false
    /// Passage du direct à son début, ou l'inverse.
    @Published private(set) var switching = false
    /// Message bref posé sur la vidéo.
    @Published private(set) var notice: String?
    /// Position de la vidéo, chaque seconde (relecture du chat).
    var onTick: (@MainActor (Double) -> Void)?

    private var liveSlug: String?
    private var vodId: Int?
    private var vodLength: Double = 0
    private var lastSaved: Double = 0
    private var refreshTask: Task<Void, Never>?
    private var sleepTask: Task<Void, Never>?
    private var noticeTask: Task<Void, Never>?
    private var timeObserver: Any?

    /// Flux du direct (adresse relue à chaque ouverture : son jeton expire),
    /// de la VOD (reprise où elle s'était arrêtée) ou du clip.
    func start(_ source: WatchSource) async {
        guard player == nil, error == nil else { return }
        switch source {
        case .live(let slug):
            liveSlug = slug
            ended = false
            do {
                let c = try await KickAPI.channel(slug)
                channel = c
                History.shared.add(c.ref)
                guard c.isLive, let text = c.playbackUrl, let url = URL(string: text) else {
                    error = L("This channel is not live.")
                    return
                }
                play(makePlayer(url))
                refresh(slug)
            } catch {
                self.error = KickAPI.message(error)
            }
        case .vod(let vod, let ref):
            vodId = vod.id
            vodLength = vod.seconds
            History.shared.add(ref)
            ContinueWatching.shared.add(vod, ref)
            do {
                let url = try await KickAPI.vodURL(vod)
                let p = makePlayer(url)
                if Settings.shared.resumeVods, let saved = VodProgress.get(vod.id), saved > 30,
                   vod.seconds == 0 || saved < vod.seconds - 30 {
                    _ = await p.seek(to: CMTime(seconds: saved, preferredTimescale: 1))
                    resumedAt = saved
                    lastSaved = saved
                    Task { [weak self] in
                        try? await Task.sleep(nanoseconds: 8_000_000_000)
                        self?.resumedAt = nil
                    }
                }
                play(p)
            } catch {
                self.error = KickAPI.message(error)
            }
            // Fiche de la chaîne : image, badge vérifié, emotes 7TV du chat.
            channel = try? await KickAPI.channel(ref.slug)
        case .clip(let clip):
            if let slug = clip.channel?.slug {
                History.shared.add(ChannelRef(slug: slug, name: clip.channel?.username ?? slug, avatar: clip.channel?.profilePicture))
            }
            guard let url = clip.playURL else {
                error = L("This clip has no playable video.")
                return
            }
            play(makePlayer(url))
            if let slug = clip.channel?.slug { channel = try? await KickAPI.channel(slug) }
        }
    }

    private func play(_ p: AVPlayer) {
        player = p
        timeObserver = p.addPeriodicTimeObserver(forInterval: CMTime(seconds: 1, preferredTimescale: 600), queue: .main) { [weak self] time in
            let seconds = time.seconds
            Task { @MainActor [weak self] in self?.tick(seconds) }
        }
        p.play()
        applyCaptions()
    }

    /// Sous-titres automatiques de Kick dans la langue de l'app (réglage),
    /// quand le flux en a.
    private func applyCaptions() {
        guard Settings.shared.autoCaptions, let item = player?.currentItem else { return }
        let code = KickAPI.displayLanguage
        Task { [weak item] in
            guard let item, let group = try? await item.asset.loadMediaSelectionGroup(for: .legible) else { return }
            let match = group.options.first { option in
                let tag = (option.extendedLanguageTag ?? option.locale?.identifier ?? "").lowercased()
                return tag == code || tag.hasPrefix(code + "-") || tag.hasPrefix(code + "_")
            }
            if let match { item.select(match, in: group) }
        }
    }

    /// Chaque seconde : chat de la VOD, et avancement gardé toutes les 10 s.
    private func tick(_ seconds: Double) {
        guard seconds.isFinite, seconds >= 0 else { return }
        onTick?(seconds)
        if let id = vodId, seconds > 5, abs(seconds - lastSaved) >= 10 {
            VodProgress.set(id, seconds)
            lastSaved = seconds
        }
    }

    /// Spectateurs et titre relus chaque minute ; direct fini : lecteur arrêté
    /// (sauf si on le revoit depuis le début).
    private func refresh(_ slug: String) {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                guard !Task.isCancelled, let c = try? await KickAPI.channel(slug) else { continue }
                guard let self else { return }
                self.channel = c
                if !c.isLive {
                    self.ended = true
                    if !self.rewound { self.player?.pause() }
                    return
                }
            }
        }
    }

    /// Direct revu depuis son début : l'enregistrement que Kick fait pendant
    /// le direct, lu comme une VOD (on peut y avancer et reculer).
    func watchFromStart() async {
        guard let c = channel, let player, !switching, !rewound else { return }
        switching = true
        defer { switching = false }
        do {
            let url = try await KickAPI.liveRecordingURL(channelId: c.id)
            player.replaceCurrentItem(with: makeItem(url))
            rewound = true
            player.play()
            applyCaptions()
        } catch {
            show(L("This live can't be watched from the start yet."))
        }
    }

    /// Retour au direct (adresse relue : son jeton expire).
    func backToLive() async {
        guard let slug = liveSlug, let player, !switching, rewound else { return }
        switching = true
        defer { switching = false }
        let fresh = try? await KickAPI.channel(slug)
        if let fresh { channel = fresh }
        guard let c = fresh ?? channel, c.isLive, let text = c.playbackUrl, let url = URL(string: text) else {
            ended = true
            show(L("The stream has ended."))
            return
        }
        player.replaceCurrentItem(with: makeItem(url))
        rewound = false
        // Vitesse choisie pour la rediffusion : le direct reprend à 1×.
        player.defaultRate = 1
        player.play()
        applyCaptions()
    }

    /// Fin de la vidéo : revu depuis le début, on rejoint le direct.
    func itemEnded(_ item: AVPlayerItem?) {
        guard rewound, let item, item === player?.currentItem else { return }
        Task { await self.backToLive() }
    }

    private func show(_ text: String) {
        notice = text
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }

    func setSleep(minutes: Int?) {
        sleepTask?.cancel()
        sleepTask = nil
        guard let minutes else {
            sleepAt = nil
            return
        }
        sleepAt = Date().addingTimeInterval(Double(minutes) * 60)
        sleepTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(minutes) * 60_000_000_000)
            guard !Task.isCancelled else { return }
            self?.player?.pause()
            self?.sleepAt = nil
        }
    }

    func restart() {
        player?.seek(to: .zero)
        resumedAt = nil
    }

    /// Avancement de la VOD ; finie : retirée de « Reprendre ».
    private func saveProgress() {
        guard let id = vodId, let seconds = player?.currentTime().seconds, seconds.isFinite, seconds > 5 else { return }
        VodProgress.set(id, seconds)
        if vodLength > 0, seconds > vodLength - 60 { ContinueWatching.shared.remove(id) }
    }

    func stop() {
        saveProgress()
        refreshTask?.cancel()
        refreshTask = nil
        sleepTask?.cancel()
        sleepTask = nil
        noticeTask?.cancel()
        noticeTask = nil
        sleepAt = nil
        notice = nil
        if let observer = timeObserver {
            player?.removeTimeObserver(observer)
            timeObserver = nil
        }
        player?.pause()
        player = nil
        rewound = false
    }
}

struct WatchView: View {
    let source: WatchSource
    @StateObject private var model = WatchModel()
    @StateObject private var chat = ChatModel()
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var multi = MultiView.shared
    @ObservedObject private var follows = Follows.shared
    @ObservedObject private var savedClips = SavedClips.shared
    @ObservedObject private var account = Account.shared
    @State private var wide = false
    @State private var webPage: WebPage?
    @Environment(\.dismiss) private var dismiss

    private var isLive: Bool {
        if case .live = source { return true }
        return false
    }

    private var clip: KClip? {
        if case .clip(let clip) = source { return clip }
        return nil
    }

    /// Chat possible : direct, ou VOD avec la relecture du chat.
    private var chatAvailable: Bool {
        switch source {
        case .live: return true
        case .vod: return settings.chatReplay
        case .clip: return false
        }
    }

    private var chatShown: Bool { chatAvailable && settings.chatVisible }

    /// Paysage sur iPhone avec le lecteur maison : plein écran, sans barre
    /// de navigation ; ses boutons passent sur la vidéo.
    private var immersive: Bool { wide && settings.customPlayer && Rotation.available }

    private var slug: String? {
        switch source {
        case .live(let s): return s
        case .vod(_, let ref): return ref.slug
        case .clip(let clip): return clip.channel?.slug
        }
    }

    var body: some View {
        GeometryReader { geo in
            let landscape = geo.size.width > geo.size.height
            Group {
                if landscape {
                    landscapeLayout(geo.size)
                } else {
                    portraitLayout
                }
            }
            .onAppear { wide = landscape }
            .onChange(of: landscape) { wide = $0 }
        }
        .background {
            if immersive { Color.black.ignoresSafeArea() }
        }
        .pageBackground()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar { toolbar }
        .toolbar(immersive ? .hidden : .automatic, for: .navigationBar)
        .statusBarHidden(immersive)
        .persistentSystemOverlays(immersive ? .hidden : .automatic)
        .task {
            let chatModel = chat
            model.onTick = { [weak chatModel] seconds in chatModel?.replay(at: seconds) }
            await model.start(source)
            configureChat()
        }
        .onChange(of: settings.chatVisible) { _ in configureChat() }
        .onChange(of: model.rewound) { _ in configureChat() }
        .onReceive(
            NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification).receive(on: DispatchQueue.main)
        ) { note in
            model.itemEnded(note.object as? AVPlayerItem)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            Rotation.deviceTurned()
        }
        .onDisappear {
            chat.stop()
            Rotation.release()
            if !PiPKeeper.shared.active { model.stop() }
        }
        .sheet(item: $webPage) { page in
            WebSheet(page: page)
        }
    }

    /// Chat du direct en temps réel ; relecture pour une VOD ou un direct
    /// revu depuis le début.
    private func configureChat() {
        guard chatShown else {
            chat.stop()
            return
        }
        switch source {
        case .live:
            guard let c = model.channel, c.isLive || model.rewound else { return }
            if model.rewound, let start = c.livestream?.started {
                chat.startReplay(channelId: c.id, startedAt: start, broadcasterId: c.broadcasterId)
            } else {
                chat.startLive(channelId: c.id, chatroomId: c.chatroom?.id, broadcasterId: c.broadcasterId, slug: c.slug)
            }
        case .vod(let vod, _):
            guard let channelId = vod.channelId ?? model.channel?.id, let start = vod.started else {
                chat.stop()
                return
            }
            chat.startReplay(channelId: channelId, startedAt: start, broadcasterId: model.channel?.broadcasterId)
        case .clip:
            chat.stop()
        }
    }

    // MARK: Mises en page

    private var portraitLayout: some View {
        VStack(spacing: 0) {
            video.aspectRatio(16 / 9, contentMode: .fit)
            infoStrip
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            if chatShown {
                ChatView(model: chat)
                    .background(Theme.surface)
                    .overlay(alignment: .top) {
                        Rectangle().fill(Theme.stroke).frame(height: 1)
                    }
            } else {
                Spacer(minLength: 0)
            }
        }
    }

    /// Paysage : la vidéo en grand ; le chat à côté, posé dessus ou masqué.
    @ViewBuilder
    private func landscapeLayout(_ size: CGSize) -> some View {
        let mode = chatShown ? settings.landscapeChat : .hidden
        switch mode {
        case .side:
            HStack(spacing: 0) {
                video
                ChatView(model: chat)
                    .frame(width: min(340, size.width * 0.34))
                    .background(Theme.surface)
            }
        case .overlay:
            video.overlay(alignment: .leading) {
                ChatView(model: chat, overlay: true)
                    .frame(width: min(320, size.width * 0.32), height: size.height * 0.62)
                    .padding(.leading, 8)
                    .allowsHitTesting(false)
            }
        case .hidden:
            video
        }
    }

    // MARK: Vidéo

    private var video: some View {
        ZStack {
            Color.black
            if let player = model.player {
                if settings.customPlayer {
                    KickPlayerView(
                        player: player,
                        live: isLive,
                        rewound: model.rewound,
                        fullscreen: immersive,
                        title: channelName,
                        subtitle: videoTitle,
                        onBack: { dismiss() },
                        onBackToLive: { Task { await model.backToLive() } },
                        onFullscreen: { Rotation.set(landscape: !wide) }
                    ) {
                        playerButtons
                    }
                } else {
                    VideoPlayerView(player: player)
                }
            } else if let error = model.error {
                VStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.title2)
                        .foregroundColor(Theme.accent)
                    Text(error)
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                        .foregroundColor(.white.opacity(0.75))
                }
                .padding()
            } else {
                ProgressView().tint(.white)
            }
            if model.ended && !model.rewound {
                endedCard
            }
            if model.switching {
                ProgressView()
                    .tint(.white)
                    .padding(16)
                    .background(.black.opacity(0.6), in: Circle())
            }
        }
        .overlay(alignment: .top) {
            if let notice = model.notice {
                Text(notice)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(.black.opacity(0.75), in: Capsule())
                    .foregroundColor(.white)
                    .padding(.top, immersive ? 50 : 10)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .topLeading) {
            if let resumed = model.resumedAt {
                Button {
                    model.restart()
                } label: {
                    Label("\(L("Resumed at %@", Fmt.clock(Int(resumed)))) · \(L("Start over"))", systemImage: "backward.end.fill")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.black.opacity(0.7), in: Capsule())
                        .foregroundColor(.white)
                }
                .padding(10)
                .padding(.top, immersive ? 40 : 0)
            }
        }
    }

    private var endedCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "moon.stars.fill").font(.title2)
            Text(L("The stream has ended.")).font(.subheadline.weight(.semibold))
            if let slug {
                NavigationLink(value: Route.channel(slug)) {
                    Text(L("See the channel"))
                }
                .buttonStyle(PillButtonStyle())
            }
        }
        .padding(18)
        .background(.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .foregroundColor(.white)
    }

    // MARK: Infos sous la vidéo

    private var channelName: String {
        if let name = model.channel?.name { return name }
        switch source {
        case .live(let slug): return slug
        case .vod(_, let ref): return ref.name
        case .clip(let clip): return clip.channel?.username ?? clip.channel?.slug ?? ""
        }
    }

    private var avatarURL: URL? {
        if let url = model.channel?.user?.avatar { return url }
        switch source {
        case .live: return nil
        case .vod(_, let ref): return ref.avatarURL
        case .clip(let clip): return KImage.firstURL(clip.channel?.profilePicture)
        }
    }

    private var videoTitle: String? {
        switch source {
        case .live: return model.channel?.livestream?.sessionTitle
        case .vod(let vod, _): return vod.sessionTitle
        case .clip(let clip): return clip.title
        }
    }

    private var infoStrip: some View {
        VStack(alignment: .leading, spacing: 10) {
            channelLine
            if let text = videoTitle, !text.isEmpty {
                Text(text)
                    .font(.system(size: 16, weight: .bold))
                    .lineLimit(2)
            }
            pills
            rewindButton
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var channelLine: some View {
        if let slug {
            HStack(spacing: 10) {
                NavigationLink(value: Route.channel(slug)) {
                    HStack(spacing: 10) {
                        Avatar(url: avatarURL, size: 40, live: isLive && model.player != nil && !model.ended)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text(channelName)
                                    .font(.headline)
                                    .lineLimit(1)
                                if model.channel?.isVerified == true {
                                    Image(systemName: "checkmark.seal.fill")
                                        .font(.caption)
                                        .foregroundColor(Theme.accent)
                                }
                            }
                            if let followers = model.channel?.followersCount?.value {
                                Text(L("%@ followers", Fmt.count(followers)))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .buttonStyle(.plain)
                Spacer(minLength: 8)
                let followed = follows.isFollowed(slug)
                Button {
                    follows.toggle(slug)
                } label: {
                    Label(followed ? L("Followed") : L("Follow"), systemImage: followed ? "heart.fill" : "heart")
                }
                .buttonStyle(PillButtonStyle(filled: !followed))
            }
        }
    }

    private var pills: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                switch source {
                case .live:
                    if let live = model.channel?.livestream {
                        if model.rewound {
                            InfoPill(text: L("From the start"), systemImage: "backward.end.fill")
                        }
                        if let viewers = live.viewerCount {
                            InfoPill(text: L("%@ viewers", Fmt.count(viewers)), systemImage: "eye.fill")
                        }
                        if let start = live.started, !model.ended {
                            TimelineView(.periodic(from: Date(), by: 1)) { context in
                                InfoPill(text: Fmt.uptime(start, now: context.date) ?? "", systemImage: "clock")
                            }
                        }
                        if let category = live.category { categoryPill(category) }
                        if let language = live.language, !language.isEmpty {
                            InfoPill(text: language, systemImage: "globe")
                        }
                        if live.isMature == true { InfoPill(text: "18+") }
                    }
                case .vod(let vod, _):
                    if let started = vod.started {
                        InfoPill(text: Fmt.relative(started), systemImage: "calendar")
                    }
                    if vod.seconds > 0 {
                        InfoPill(text: Fmt.clock(Int(vod.seconds)), systemImage: "clock")
                    }
                    if let views = vod.video?.views {
                        InfoPill(text: L("%@ views", Fmt.count(views)), systemImage: "eye.fill")
                    }
                    if let category = vod.category { categoryPill(category) }
                case .clip(let clip):
                    if let views = clip.views {
                        InfoPill(text: L("%@ views", Fmt.count(views)), systemImage: "play.fill")
                    }
                    if let created = clip.created {
                        InfoPill(text: Fmt.relative(created), systemImage: "calendar")
                    }
                    if let category = clip.category { categoryPill(category) }
                }
            }
        }
    }

    private func categoryPill(_ category: KCategory) -> some View {
        NavigationLink(value: Route.category(category)) {
            InfoPill(text: category.name, systemImage: "gamecontroller.fill")
        }
        .buttonStyle(.plain)
    }

    /// « Revoir depuis le début » / « Retour au direct ».
    @ViewBuilder
    private var rewindButton: some View {
        if isLive, model.player != nil, model.rewound || (model.channel?.isLive == true && !model.ended) {
            Button {
                Task {
                    if model.rewound { await model.backToLive() } else { await model.watchFromStart() }
                }
            } label: {
                Label(
                    model.rewound ? L("Back to live") : L("Watch from the start"),
                    systemImage: model.rewound ? "dot.radiowaves.left.and.right" : "backward.end.fill"
                )
            }
            .buttonStyle(PillButtonStyle(filled: model.rewound))
            .disabled(model.switching)
        }
    }

    // MARK: Barre du haut

    private var title: String {
        switch source {
        case .live(let slug): return model.channel?.name ?? slug
        case .vod(_, let ref): return ref.name
        case .clip(let clip): return clip.channel?.username ?? L("Clip")
        }
    }

    private var sleepLabel: String {
        model.sleepAt.map { L("Stops at %@", Fmt.time($0)) } ?? L("Sleep timer")
    }

    private var shareURL: URL? {
        switch source {
        case .live(let slug):
            return URL(string: "https://kick.com/\(slug)")
        case .vod(let vod, let ref):
            if let uuid = vod.video?.uuid { return URL(string: "https://kick.com/\(ref.slug)/videos/\(uuid)") }
            return URL(string: "https://kick.com/\(ref.slug)")
        case .clip(let clip):
            return URL(string: "https://kick.com/\(clip.channel?.slug ?? "")?clip=\(clip.id)")
        }
    }

    private var chatIcon: String {
        guard settings.chatVisible else { return "bubble.left" }
        return wide ? settings.landscapeChat.symbol : "bubble.left.fill"
    }

    private var chatButtonLabel: String {
        if wide && settings.chatVisible { return L("Chat: %@", settings.landscapeChat.title) }
        return settings.chatVisible ? L("Hide chat") : L("Show chat")
    }

    private func toggleChat() {
        // Paysage : à côté → sur la vidéo → masqué ; portrait : affiché ou non.
        if wide && settings.chatVisible {
            settings.landscapeChat = settings.landscapeChat.next
        } else {
            settings.chatVisible.toggle()
        }
    }

    /// Menu « … » : dans la barre de navigation, ou sur la vidéo en plein écran.
    @ViewBuilder
    private var moreItems: some View {
        if immersive, isLive, model.player != nil, model.rewound || (model.channel?.isLive == true && !model.ended) {
            Button {
                Task {
                    if model.rewound { await model.backToLive() } else { await model.watchFromStart() }
                }
            } label: {
                Label(
                    model.rewound ? L("Back to live") : L("Watch from the start"),
                    systemImage: model.rewound ? "dot.radiowaves.left.and.right" : "backward.end.fill"
                )
            }
            .disabled(model.switching)
        }
        if isLive, let slug {
            Button {
                multi.toggle(slug)
            } label: {
                Label(multi.contains(slug) ? L("Remove from multi-view") : L("Add to multi-view"), systemImage: "rectangle.grid.2x2")
            }
            .disabled(!multi.contains(slug) && multi.slugs.count >= MultiView.limit)
        }
        if account.signedIn, let slug {
            Button {
                webPage = WebPage.kick(KickAPI.segment(slug))
            } label: {
                Label(L("Subscribe or gift subs on kick.com"), systemImage: "star")
            }
        }
        Menu {
            Button(L("Off")) { model.setSleep(minutes: nil) }
            ForEach([15, 30, 60, 90, 120], id: \.self) { minutes in
                Button(L("%d min", minutes)) { model.setSleep(minutes: minutes) }
            }
        } label: {
            Label(sleepLabel, systemImage: "moon.zzz")
        }
        if let url = shareURL {
            ShareLink(item: url) {
                Label(L("Share"), systemImage: "square.and.arrow.up")
            }
            Link(destination: url) {
                Label(L("Open on kick.com"), systemImage: "safari")
            }
        }
    }

    /// Boutons de la barre de navigation, posés sur la vidéo en plein écran.
    @ViewBuilder
    private var playerButtons: some View {
        if chatAvailable {
            Button {
                toggleChat()
            } label: {
                PlayerIcon(symbol: chatIcon)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(chatButtonLabel)
        }
        if let clip {
            let saved = savedClips.contains(clip)
            Button {
                savedClips.toggle(clip)
            } label: {
                PlayerIcon(symbol: saved ? "bookmark.fill" : "bookmark")
            }
            .buttonStyle(.plain)
            .accessibilityLabel(saved ? L("Remove from saved clips") : L("Save clip"))
        }
        Menu {
            moreItems
        } label: {
            PlayerIcon(symbol: "ellipsis.circle")
        }
        .accessibilityLabel(L("More"))
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .navigationBarTrailing) {
            if chatAvailable {
                Button {
                    toggleChat()
                } label: {
                    Image(systemName: chatIcon)
                }
                .accessibilityLabel(chatButtonLabel)
            }
            if let clip {
                let saved = savedClips.contains(clip)
                Button {
                    savedClips.toggle(clip)
                } label: {
                    Image(systemName: saved ? "bookmark.fill" : "bookmark")
                }
                .accessibilityLabel(saved ? L("Remove from saved clips") : L("Save clip"))
            }
            Menu {
                moreItems
            } label: {
                Image(systemName: "ellipsis.circle")
            }
        }
    }
}
