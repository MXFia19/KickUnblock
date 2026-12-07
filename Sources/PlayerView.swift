import AVKit
import Combine
import SwiftUI

// MARK: - Image de la vidéo

/// Vue UIKit dont le calque est celui de la vidéo.
final class PlayerLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer? { layer as? AVPlayerLayer }
    /// Image dans l'image ; PiPKeeper garde la vidéo tant qu'elle y est.
    var pip: AVPictureInPictureController?
}

/// Image de la vidéo, sans commandes, avec l'image dans l'image.
struct PlayerSurface: UIViewRepresentable {
    let player: AVPlayer
    var gravity: AVLayerVideoGravity = .resizeAspect
    var pip: PlayerPiP?

    func makeUIView(context: Context) -> PlayerLayerView {
        let view = PlayerLayerView()
        view.backgroundColor = .black
        view.clipsToBounds = true
        view.playerLayer?.player = player
        view.playerLayer?.videoGravity = gravity
        if let pip, AVPictureInPictureController.isPictureInPictureSupported(),
           let layer = view.playerLayer, let controller = AVPictureInPictureController(playerLayer: layer) {
            controller.delegate = PiPKeeper.shared
            controller.canStartPictureInPictureAutomaticallyFromInline = Settings.shared.autoPiP
            view.pip = controller
            pip.bind(controller)
        }
        return view
    }

    func updateUIView(_ view: PlayerLayerView, context: Context) {
        guard let layer = view.playerLayer else { return }
        if layer.player !== player { layer.player = player }
        if layer.videoGravity != gravity { layer.videoGravity = gravity }
        view.pip?.canStartPictureInPictureAutomaticallyFromInline = Settings.shared.autoPiP
    }
}

/// État de l'image dans l'image, pour son bouton.
@MainActor
final class PlayerPiP: ObservableObject {
    @Published private(set) var possible = false
    @Published private(set) var active = false
    private weak var controller: AVPictureInPictureController?
    private var watchers: [AnyCancellable] = []

    func bind(_ controller: AVPictureInPictureController) {
        self.controller = controller
        watchers = [
            controller.publisher(for: \.isPictureInPicturePossible)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] value in self?.possible = value },
            controller.publisher(for: \.isPictureInPictureActive)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] value in self?.active = value },
        ]
    }

    func toggle() {
        guard let controller else { return }
        if controller.isPictureInPictureActive {
            controller.stopPictureInPicture()
        } else {
            controller.startPictureInPicture()
        }
    }
}

/// AirPlay (bouton d'iOS).
struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .white
        view.activeTintColor = UIColor(Theme.accent)
        view.prioritizesVideoDevices = true
        return view
    }

    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}

// MARK: - Plein écran

/// Plein écran du lecteur maison : l'écran passe en paysage (ou revient en
/// portrait) même avec le verrouillage de la rotation, puis suit de nouveau
/// l'iPhone dès qu'il est tenu dans ce sens.
@MainActor
enum Rotation {
    private static var forced: UIInterfaceOrientationMask?
    private static var listening = false

    /// Sens permis, lus par AppDelegate.
    static var mask: UIInterfaceOrientationMask {
        forced ?? (UIDevice.current.userInterfaceIdiom == .pad ? .all : .allButUpsideDown)
    }

    static var available: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    static func set(landscape: Bool) {
        guard available else { return }
        if !listening {
            UIDevice.current.beginGeneratingDeviceOrientationNotifications()
            listening = true
        }
        let target: UIInterfaceOrientationMask = landscape ? .landscape : .portrait
        forced = target
        apply(target)
        // iPhone déjà tenu dans ce sens : rien à imposer ensuite.
        deviceTurned()
    }

    /// L'iPhone tourné dans le sens imposé : il décide de nouveau.
    static func deviceTurned() {
        guard let current = forced else { return }
        let device = UIDevice.current.orientation
        if (current == .landscape && device.isLandscape) || (current == .portrait && device.isPortrait) {
            unlock()
        }
    }

    /// Lecteur quitté : paysage imposé, iPhone tenu droit → retour au portrait.
    static func release() {
        guard let was = forced else { return }
        unlock()
        if was == .landscape && !UIDevice.current.orientation.isLandscape {
            apply(.portrait)
        }
    }

    private static func unlock() {
        forced = nil
        if listening {
            UIDevice.current.endGeneratingDeviceOrientationNotifications()
            listening = false
        }
        apply(nil)
    }

    private static func apply(_ orientation: UIInterfaceOrientationMask?) {
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            if let orientation {
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: orientation)) { _ in }
            }
        }
    }
}

// MARK: - État de la lecture

/// Choix du menu du lecteur.
enum PlayerOptions {
    static let qualities = [0, 1080, 720, 480, 360, 160]
    static let speeds: [Float] = [0.5, 0.75, 1, 1.25, 1.5, 2]

    static func speedName(_ speed: Float) -> String {
        if speed == 1 { return L("Normal") }
        let text = String(format: "%g×", Double(speed))
        return Settings.shared.isFrench ? text.replacingOccurrences(of: ".", with: ",") : text
    }
}

/// Position de la vidéo, relue deux fois par seconde (barre de progression).
@MainActor
final class PlayerClock: ObservableObject {
    @Published var time: Double = 0
    /// Partie où l'on peut se déplacer (nil : direct sans retour en arrière).
    @Published var range: ClosedRange<Double>?
    /// Vidéo chargée jusqu'à…
    @Published var loaded: Double = 0
    /// Flux sans fin (direct, ou direct revu pendant qu'il continue).
    @Published var endless = false
    /// Retard pris sur le direct (secondes).
    @Published var behind: Double = 0
    /// Position choisie pendant qu'on fait glisser la barre.
    @Published var scrub: Double?
    /// Écart normal avec le bord du direct, mesuré pendant la lecture.
    var baseline: Double?

    func reset() {
        time = 0
        range = nil
        loaded = 0
        endless = false
        behind = 0
        scrub = nil
        baseline = nil
    }
}

/// Lecture observée : lecture ou pause, chargement, sous-titres, AirPlay,
/// qualité affichée ; et les gestes (avancer, reculer, retour au direct).
@MainActor
final class PlayerState: ObservableObject {
    @Published private(set) var playing = false
    @Published private(set) var buffering = false
    @Published private(set) var seekable = false
    @Published private(set) var finished = false
    @Published private(set) var external = false
    @Published private(set) var height = 0
    @Published private(set) var speed: Float = 1
    @Published private(set) var captions: [AVMediaSelectionOption] = []
    @Published private(set) var caption: AVMediaSelectionOption?
    let clock = PlayerClock()

    private weak var player: AVPlayer?
    private weak var item: AVPlayerItem?
    private var captionGroup: AVMediaSelectionGroup?
    private var timeObserver: Any?
    private var statusWatcher: AnyCancellable?

    func attach(_ player: AVPlayer) {
        detach()
        self.player = player
        statusWatcher = player.publisher(for: \.timeControlStatus)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in self?.statusChanged(status) }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.tick() }
        }
        tick()
    }

    func detach() {
        if let timeObserver { player?.removeTimeObserver(timeObserver) }
        timeObserver = nil
        statusWatcher = nil
        player = nil
        item = nil
        captionGroup = nil
    }

    private func set<T: Equatable>(_ path: ReferenceWritableKeyPath<PlayerState, T>, _ value: T) {
        if self[keyPath: path] != value { self[keyPath: path] = value }
    }

    private func statusChanged(_ status: AVPlayer.TimeControlStatus) {
        set(\.playing, status != .paused)
        set(\.buffering, status == .waitingToPlayAtSpecifiedRate)
    }

    private func tick() {
        guard let player else { return }
        let current = player.currentItem
        if current !== item {
            item = current
            clock.reset()
            loadCaptions(current)
        }
        set(\.external, player.isExternalPlaybackActive)
        set(\.speed, player.defaultRate)
        guard let item = current, item.status == .readyToPlay else {
            set(\.seekable, false)
            set(\.finished, false)
            return
        }
        set(\.height, Int(item.presentationSize.height))
        if let group = captionGroup {
            set(\.caption, item.currentMediaSelection.selectedMediaOption(in: group))
        }

        let now = player.currentTime().seconds
        guard now.isFinite else { return }
        let duration = item.duration
        let endless = duration.isIndefinite
        var range: ClosedRange<Double>?
        if duration.isNumeric, duration.seconds.isFinite, duration.seconds > 0 {
            range = 0...duration.seconds
        } else if let window = item.seekableTimeRanges.last?.timeRangeValue {
            let start = window.start.seconds, end = CMTimeRangeGetEnd(window).seconds
            if start.isFinite, end.isFinite, end - start >= 60 { range = start...end }
        }

        // Retard sur le direct : écart avec le bord du flux, moins l'écart normal.
        var behind: Double = 0
        if endless, let window = item.seekableTimeRanges.last?.timeRangeValue {
            let end = CMTimeRangeGetEnd(window).seconds
            if end.isFinite {
                let gap = max(0, end - now)
                if playing, clock.scrub == nil { clock.baseline = min(clock.baseline ?? gap, gap) }
                behind = max(0, gap - (clock.baseline ?? gap))
            }
        }

        var loaded = now
        for value in item.loadedTimeRanges {
            let r = value.timeRangeValue
            let start = r.start.seconds, end = CMTimeRangeGetEnd(r).seconds
            if start.isFinite, end.isFinite, start <= now + 1, end >= now { loaded = end }
        }

        if clock.time != now { clock.time = now }
        if clock.range != range { clock.range = range }
        if abs(clock.loaded - loaded) > 0.5 { clock.loaded = loaded }
        if clock.endless != endless { clock.endless = endless }
        if abs(clock.behind - behind) > 1 || (behind == 0 && clock.behind != 0) { clock.behind = behind }
        set(\.seekable, range != nil)
        set(\.finished, !endless && range.map { now >= $0.upperBound - 0.5 } == true && !playing)
    }

    // MARK: Gestes

    func togglePlay() {
        guard let player else { return }
        if player.timeControlStatus == .paused {
            if finished, let start = clock.range?.lowerBound {
                seek(to: start)
            }
            player.play()
        } else {
            player.pause()
        }
    }

    func seek(to seconds: Double) {
        guard let player, seconds.isFinite else { return }
        var target = seconds
        if let range = clock.range {
            target = min(max(seconds, range.lowerBound), max(range.lowerBound, range.upperBound - 1))
        }
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        clock.time = target
        set(\.finished, false)
    }

    func skip(_ seconds: Double) {
        guard clock.range != nil else { return }
        seek(to: clock.time + seconds)
    }

    /// Retard rattrapé : retour au bord du direct (avec l'écart normal).
    func goLive() {
        guard let player else { return }
        if let window = player.currentItem?.seekableTimeRanges.last?.timeRangeValue {
            let end = CMTimeRangeGetEnd(window)
            let target = CMTimeSubtract(end, CMTime(seconds: clock.baseline ?? 0, preferredTimescale: 600))
            player.seek(to: target)
        }
        clock.behind = 0
        player.play()
    }

    func setSpeed(_ value: Float) {
        guard let player else { return }
        player.defaultRate = value
        if player.timeControlStatus != .paused { player.rate = value }
        set(\.speed, value)
    }

    func setQuality(_ height: Int) {
        Settings.shared.maxQuality = height
        if let item = player?.currentItem { applyQuality(height, to: item) }
    }

    func selectCaption(_ option: AVMediaSelectionOption?) {
        guard let item = player?.currentItem, let group = captionGroup else { return }
        item.select(option, in: group)
        set(\.caption, option)
    }

    private func loadCaptions(_ item: AVPlayerItem?) {
        captionGroup = nil
        set(\.captions, [])
        set(\.caption, nil)
        guard let item else { return }
        Task { [weak self, weak item] in
            guard let item, let group = try? await item.asset.loadMediaSelectionGroup(for: .legible) else { return }
            guard let self, self.item === item else { return }
            self.captionGroup = group
            self.set(\.captions, group.options.filter { !$0.hasMediaCharacteristic(.containsOnlyForcedSubtitles) })
            self.set(\.caption, item.currentMediaSelection.selectedMediaOption(in: group))
        }
    }
}

// MARK: - Lecteur maison

/// Touchers rapprochés du même côté : 10 s de plus à chaque fois.
private struct TapStreak {
    let date: Date
    let right: Bool
    let count: Int
}

private struct SkipFlash: Equatable {
    let right: Bool
    let seconds: Int
}

/// Icône des boutons posés sur la vidéo.
struct PlayerIcon: View {
    let symbol: String
    var size: CGFloat = 18

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size, weight: .semibold))
            .foregroundColor(.white)
            .frame(width: 40, height: 40)
            .contentShape(Rectangle())
    }
}

/// Lecteur maison : commandes posées sur la vidéo, masquées pendant la
/// lecture. Toucher deux fois à gauche ou à droite : 10 s en arrière ou en
/// avant. Pincer : la vidéo remplit l'écran.
struct KickPlayerView<Extras: View>: View {
    let player: AVPlayer
    /// Direct : badge « EN DIRECT », qui ramène au direct.
    let live: Bool
    /// Direct revu depuis le début.
    let rewound: Bool
    /// Plein écran (paysage) : barre du haut avec retour, titre et `extras`.
    let fullscreen: Bool
    let title: String
    let subtitle: String?
    let onBack: (() -> Void)?
    let onBackToLive: (() -> Void)?
    let onFullscreen: (() -> Void)?
    let extras: Extras

    @StateObject private var state = PlayerState()
    @StateObject private var pip = PlayerPiP()
    @ObservedObject private var settings = Settings.shared
    @State private var shown = true
    @State private var fill = false
    @State private var hideTask: Task<Void, Never>?
    @State private var streak: TapStreak?
    @State private var flash: SkipFlash?
    @State private var flashTask: Task<Void, Never>?

    init(
        player: AVPlayer,
        live: Bool = false,
        rewound: Bool = false,
        fullscreen: Bool = false,
        title: String = "",
        subtitle: String? = nil,
        onBack: (() -> Void)? = nil,
        onBackToLive: (() -> Void)? = nil,
        onFullscreen: (() -> Void)? = nil,
        @ViewBuilder extras: () -> Extras
    ) {
        self.player = player
        self.live = live
        self.rewound = rewound
        self.fullscreen = fullscreen
        self.title = title
        self.subtitle = subtitle
        self.onBack = onBack
        self.onBackToLive = onBackToLive
        self.onFullscreen = onFullscreen
        self.extras = extras()
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                PlayerSurface(player: player, gravity: fill ? .resizeAspectFill : .resizeAspect, pip: pip)
                if state.external {
                    VStack(spacing: 8) {
                        Image(systemName: "airplayvideo").font(.largeTitle)
                        Text(L("Playing on another screen")).font(.subheadline.weight(.semibold))
                    }
                    .foregroundColor(.white.opacity(0.8))
                    .allowsHitTesting(false)
                }
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(SpatialTapGesture().onEnded { value in tapped(value.location, width: geo.size.width) })
                    .simultaneousGesture(MagnificationGesture().onEnded { scale in
                        guard abs(scale - 1) > 0.1 else { return }
                        withAnimation(.easeInOut(duration: 0.2)) { fill = scale > 1 }
                    })
                if let flash {
                    flashView(flash, size: geo.size)
                }
                controls
                    .opacity(shown ? 1 : 0)
                    .allowsHitTesting(shown)
                    .accessibilityHidden(!shown)
                if !shown && state.buffering {
                    ProgressView()
                        .tint(.white)
                        .controlSize(.large)
                        .allowsHitTesting(false)
                }
            }
        }
        .clipped()
        .onAppear {
            state.attach(player)
            PiPKeeper.shared.closePiP(except: player)
            scheduleHide()
        }
        .onDisappear {
            hideTask?.cancel()
            flashTask?.cancel()
            state.detach()
        }
        .onChange(of: state.playing) { playing in
            if playing {
                scheduleHide()
            } else {
                hideTask?.cancel()
                withAnimation(.easeOut(duration: 0.2)) { shown = true }
            }
        }
    }

    // MARK: Commandes

    private var controls: some View {
        ZStack {
            Color.black.opacity(0.35)
                .allowsHitTesting(false)
            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 0)
                bottomBar
            }
            centerButtons
        }
        .tint(.white)
    }

    private var topBar: some View {
        HStack(spacing: 2) {
            if fullscreen {
                if let onBack {
                    iconButton("chevron.left", label: L("Back"), action: onBack)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.subheadline.weight(.bold))
                        .lineLimit(1)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.75))
                            .lineLimit(1)
                    }
                }
                .foregroundColor(.white)
                .allowsHitTesting(false)
            }
            Spacer(minLength: 8)
            if fullscreen {
                extras
            }
            RoutePicker()
                .frame(width: 40, height: 40)
            iconButton(pip.active ? "pip.exit" : "pip.enter", label: L("Picture in picture")) {
                pip.toggle()
            }
            .disabled(!pip.possible && !pip.active)
            settingsMenu
        }
        .padding(.horizontal, 6)
        .padding(.top, 2)
    }

    private var centerButtons: some View {
        HStack(spacing: fullscreen ? 64 : 40) {
            if state.seekable {
                roundButton("gobackward.10", label: L("Back 10 seconds"), size: 22, diameter: 52) {
                    state.skip(-10)
                }
            }
            roundButton(playSymbol, label: state.playing ? L("Pause") : L("Play"), size: 30, diameter: 68, busy: state.buffering) {
                state.togglePlay()
            }
            if state.seekable {
                roundButton("goforward.10", label: L("Forward 10 seconds"), size: 22, diameter: 52) {
                    state.skip(10)
                }
            }
        }
    }

    private var playSymbol: String {
        if state.finished { return "arrow.counterclockwise" }
        return state.playing ? "pause.fill" : "play.fill"
    }

    private var bottomBar: some View {
        HStack(spacing: 6) {
            PlayerTimeline(
                state: state,
                clock: state.clock,
                live: live,
                rewound: rewound,
                onBackToLive: onBackToLive,
                hold: { hold() },
                poke: { poke() }
            )
            if let onFullscreen, Rotation.available {
                iconButton(
                    fullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                    label: fullscreen ? L("Exit full screen") : L("Full screen"),
                    action: onFullscreen
                )
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .padding(.bottom, 2)
    }

    private var settingsMenu: some View {
        Menu {
            Menu {
                Picker(L("Quality"), selection: Binding(get: { settings.maxQuality }, set: { state.setQuality($0) })) {
                    ForEach(PlayerOptions.qualities, id: \.self) { height in
                        Text(qualityName(height)).tag(height)
                    }
                }
            } label: {
                Label(L("Quality"), systemImage: "slider.horizontal.3")
            }
            if state.seekable {
                Menu {
                    Picker(L("Speed"), selection: Binding(get: { state.speed }, set: { state.setSpeed($0) })) {
                        ForEach(PlayerOptions.speeds, id: \.self) { speed in
                            Text(PlayerOptions.speedName(speed)).tag(speed)
                        }
                    }
                } label: {
                    Label(L("Speed"), systemImage: "speedometer")
                }
            }
            if !state.captions.isEmpty {
                Menu {
                    Picker(L("Subtitles"), selection: Binding(get: { state.caption }, set: { state.selectCaption($0) })) {
                        Text(L("No subtitles")).tag(AVMediaSelectionOption?.none)
                        ForEach(state.captions, id: \.self) { option in
                            Text(option.displayName(with: settings.locale)).tag(Optional(option))
                        }
                    }
                } label: {
                    Label(L("Subtitles"), systemImage: "captions.bubble")
                }
            }
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { fill.toggle() }
                poke()
            } label: {
                Label(fill ? L("Show the whole video") : L("Fill the screen"), systemImage: "aspectratio")
            }
        } label: {
            PlayerIcon(symbol: "gearshape.fill")
        }
        .accessibilityLabel(L("Player settings"))
    }

    private func qualityName(_ height: Int) -> String {
        guard height == 0 else { return "\(height)p" }
        return state.height > 0 ? "\(L("Auto")) (\(state.height)p)" : L("Auto")
    }

    private func iconButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button {
            action()
            poke()
        } label: {
            PlayerIcon(symbol: symbol)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func roundButton(
        _ symbol: String,
        label: String,
        size: CGFloat,
        diameter: CGFloat,
        busy: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            action()
            poke()
        } label: {
            ZStack {
                Circle().fill(Color.black.opacity(0.4))
                if busy {
                    ProgressView().tint(.white)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: size, weight: .bold))
                        .foregroundColor(.white)
                }
            }
            .frame(width: diameter, height: diameter)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func flashView(_ flash: SkipFlash, size: CGSize) -> some View {
        HStack {
            if flash.right { Spacer(minLength: 0) }
            VStack(spacing: 6) {
                Image(systemName: flash.right ? "goforward" : "gobackward")
                    .font(.system(size: 24, weight: .bold))
                Text(verbatim: (flash.right ? "+" : "−") + "\(flash.seconds) s")
                    .font(.caption.weight(.bold))
            }
            .foregroundColor(.white)
            .frame(width: size.width * 0.32, height: size.height)
            .background(Color.white.opacity(0.12))
            if !flash.right { Spacer(minLength: 0) }
        }
        .allowsHitTesting(false)
        .transition(.opacity)
    }

    // MARK: Gestes

    private func tapped(_ point: CGPoint, width: CGFloat) {
        let now = Date()
        let right = point.x > width / 2
        if state.seekable, let last = streak, last.right == right, now.timeIntervalSince(last.date) < 0.4 {
            if last.count == 1 {
                // Le premier toucher allait avec le second : commandes remises comme avant.
                withAnimation(.easeOut(duration: 0.15)) { shown.toggle() }
            }
            let count = last.count + 1
            streak = TapStreak(date: now, right: right, count: count)
            state.skip(right ? 10 : -10)
            showFlash(right: right, seconds: (count - 1) * 10)
            if shown { scheduleHide() }
            return
        }
        streak = TapStreak(date: now, right: right, count: 1)
        withAnimation(.easeOut(duration: 0.2)) { shown.toggle() }
        if shown { scheduleHide() } else { hideTask?.cancel() }
    }

    private func showFlash(right: Bool, seconds: Int) {
        withAnimation(.easeOut(duration: 0.15)) { flash = SkipFlash(right: right, seconds: seconds) }
        flashTask?.cancel()
        flashTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { flash = nil }
        }
    }

    /// Commandes montrées, puis masquées après 4 s de lecture.
    private func poke() {
        if !shown { withAnimation(.easeOut(duration: 0.2)) { shown = true } }
        scheduleHide()
    }

    /// Commandes gardées (barre de progression tenue).
    private func hold() {
        hideTask?.cancel()
    }

    private func scheduleHide() {
        hideTask?.cancel()
        guard state.playing, !UIAccessibility.isVoiceOverRunning else { return }
        hideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled, state.playing else { return }
            withAnimation(.easeOut(duration: 0.3)) { shown = false }
        }
    }
}

// MARK: - Barre du bas

/// Badge du direct, temps, barre de progression.
private struct PlayerTimeline: View {
    let state: PlayerState
    @ObservedObject var clock: PlayerClock
    let live: Bool
    let rewound: Bool
    let onBackToLive: (() -> Void)?
    let hold: () -> Void
    let poke: () -> Void

    private var atLive: Bool { !rewound && clock.behind < 12 }

    var body: some View {
        HStack(spacing: 10) {
            if live {
                liveBadge
            }
            if let range = clock.range {
                let position = clock.scrub ?? clock.time
                // Direct à fenêtre glissante : seul le retard compte.
                if !clock.endless || rewound {
                    Text(Fmt.clock(Int(max(0, position - range.lowerBound))))
                }
                Scrubber(clock: clock, range: range, onDrag: hold) { target in
                    state.seek(to: target)
                    poke()
                }
                Text(clock.endless
                     ? "−" + Fmt.clock(Int(max(0, range.upperBound - position)))
                     : Fmt.clock(Int(range.upperBound - range.lowerBound)))
            } else {
                Spacer(minLength: 0)
            }
        }
        .font(.caption.weight(.semibold).monospacedDigit())
        .foregroundColor(.white)
        .frame(minHeight: 40)
    }

    private var liveBadge: some View {
        Button {
            if rewound {
                onBackToLive?()
            } else if !atLive {
                state.goLive()
            }
            poke()
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(atLive ? Color.white : Theme.live)
                    .frame(width: 6, height: 6)
                Text(L("LIVE"))
                    .font(.caption2.weight(.heavy))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(atLive ? Theme.live : Color.white.opacity(0.22), in: Capsule())
            .foregroundColor(.white)
            .frame(minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(atLive ? L("LIVE") : L("Back to live"))
    }
}

/// Barre de progression : la toucher ou la faire glisser déplace la vidéo.
private struct Scrubber: View {
    @ObservedObject var clock: PlayerClock
    let range: ClosedRange<Double>
    let onDrag: () -> Void
    let onSeek: (Double) -> Void

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            let span = max(range.upperBound - range.lowerBound, 1)
            let position = clock.scrub ?? clock.time
            let played = CGFloat(min(max((position - range.lowerBound) / span, 0), 1))
            let buffered = CGFloat(min(max((clock.loaded - range.lowerBound) / span, 0), 1))
            let dragging = clock.scrub != nil
            let knob: CGFloat = dragging ? 16 : 11
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.25))
                Capsule().fill(Color.white.opacity(0.45)).frame(width: width * buffered)
                Capsule().fill(Theme.accent).frame(width: width * played)
            }
            .frame(height: dragging ? 6 : 4)
            .overlay(alignment: .leading) {
                Circle()
                    .fill(Theme.accent)
                    .frame(width: knob, height: knob)
                    .offset(x: width * played - knob / 2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        onDrag()
                        clock.scrub = target(value.location.x, width: width, span: span)
                    }
                    .onEnded { value in
                        let seconds = target(value.location.x, width: width, span: span)
                        clock.scrub = nil
                        onSeek(seconds)
                    }
            )
        }
        .frame(height: 36)
        .accessibilityElement()
        .accessibilityLabel(L("Position"))
        .accessibilityValue(Fmt.clock(Int(max(0, clock.time - range.lowerBound))))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onSeek(clock.time + 10)
            case .decrement: onSeek(clock.time - 10)
            @unknown default: break
            }
        }
    }

    private func target(_ x: CGFloat, width: CGFloat, span: Double) -> Double {
        range.lowerBound + span * Double(min(max(x / width, 0), 1))
    }
}
