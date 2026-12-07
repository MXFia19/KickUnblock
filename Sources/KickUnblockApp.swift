import AVFoundation
import SwiftUI
import UserNotifications

@main
struct KickUnblockApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Son des vidéos même en mode silencieux, en arrière-plan et en PiP.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        UNUserNotificationCenter.current().delegate = NotificationRouter.shared
        LiveAlerts.register()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(.dark)
        }
        .onChange(of: scenePhase) { phase in
            if phase == .background { LiveAlerts.schedule() }
        }
    }
}

/// Sens de l'écran permis : le plein écran du lecteur maison impose le paysage.
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        Rotation.mask
    }
}

/// Notification touchée : ouvre le direct annoncé. Affichée aussi quand
/// l'app est ouverte.
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationRouter()

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if let slug = response.notification.request.content.userInfo["slug"] as? String {
            DispatchQueue.main.async { AppRouter.shared.openLive(slug) }
        }
        completionHandler()
    }
}

enum AppTab: String, CaseIterable, Identifiable {
    case home, browse, following, library, settings
    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return L("Home")
        case .browse: return L("Browse")
        case .following: return L("Following")
        case .library: return L("Library")
        case .settings: return L("Settings")
        }
    }
}

struct RootView: View {
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var multi = MultiView.shared
    @ObservedObject private var router = AppRouter.shared
    @ObservedObject private var account = Account.shared
    @ObservedObject private var follows = Follows.shared
    @State private var tab = Settings.shared.startTab
    @State private var homePath = NavigationPath()
    @State private var showMulti = false

    var body: some View {
        TabView(selection: $tab) {
            HomeView(path: $homePath)
                .tabItem { Label(AppTab.home.title, systemImage: "house.fill") }
                .tag(AppTab.home)
            BrowseView()
                .tabItem { Label(AppTab.browse.title, systemImage: "square.grid.2x2.fill") }
                .tag(AppTab.browse)
            FollowsView()
                .tabItem { Label(AppTab.following.title, systemImage: "heart.fill") }
                .tag(AppTab.following)
            LibraryView()
                .tabItem { Label(AppTab.library.title, systemImage: "bookmark.fill") }
                .tag(AppTab.library)
            SettingsView()
                .tabItem { Label(AppTab.settings.title, systemImage: "gearshape.fill") }
                .tag(AppTab.settings)
        }
        // Langue, accent ou fond changés : tous les écrans sont refaits (l'onglet reste).
        .id(settings.lookId)
        .tint(Theme.accent)
        .overlay(alignment: .bottomTrailing) {
            if !multi.slugs.isEmpty {
                Button {
                    showMulti = true
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "rectangle.grid.2x2.fill")
                        Text("\(L("Multi-view")) · \(multi.slugs.count)")
                    }
                    .font(.subheadline.weight(.bold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .background(Theme.accent, in: Capsule())
                    .foregroundColor(Theme.onAccent)
                    .shadow(color: .black.opacity(0.45), radius: 10, y: 4)
                }
                .padding(.trailing, 16)
                .padding(.bottom, 64)
            }
        }
        .fullScreenCover(isPresented: $showMulti) {
            MultiViewScreen()
        }
        .onReceive(router.$pendingLive) { slug in
            guard let slug else { return }
            router.pendingLive = nil
            tab = .home
            homePath.append(Route.live(slug))
        }
        // Compte Kick : session vérifiée, Kicks et chaînes suivies relus.
        .task { await account.refresh() }
        .alert(L("Kick account"), isPresented: alertShown) {
            Button(L("OK"), role: .cancel) {}
        } message: {
            Text(follows.error ?? account.notice ?? "")
        }
    }

    /// Échec d'une action sur Kick, ou session expirée.
    private var alertShown: Binding<Bool> {
        Binding(
            get: { follows.error != nil || account.notice != nil },
            set: { shown in
                // Seul le message montré est effacé ; l'autre s'affiche ensuite.
                guard !shown else { return }
                if follows.error != nil {
                    follows.error = nil
                } else {
                    account.notice = nil
                }
            }
        )
    }
}

/// Écrans ouverts depuis une liste (chaque onglet a sa pile de navigation).
enum Route: Hashable {
    case channel(String)            // pseudo de la chaîne
    case live(String)               // pseudo de la chaîne en direct
    case vod(KVod, ChannelRef)
    case clip(KClip)
    case category(KCategory)
    case allLives
    case search
    case savedClips
    case blockList
    case events
    case event(KEvent)
    case leaderboard
    case drops
}

struct RouteView: View {
    let route: Route

    var body: some View {
        switch route {
        case .channel(let slug): ChannelView(slug: slug)
        case .live(let slug): WatchView(source: .live(slug))
        case .vod(let vod, let ref): WatchView(source: .vod(vod, ref))
        case .clip(let clip): WatchView(source: .clip(clip))
        case .category(let category): CategoryLivesView(category: category)
        case .allLives: AllLivesView()
        case .search: SearchView()
        case .savedClips: SavedClipsView()
        case .blockList: BlockListView()
        case .events: EventsView()
        case .event(let event): EventView(event: event)
        case .leaderboard: LeaderboardView()
        case .drops: DropsView()
        }
    }
}

extension View {
    func kickRoutes() -> some View {
        navigationDestination(for: Route.self) { RouteView(route: $0) }
    }
}

/// Menu d'une chaîne (appui long sur un direct) : suivre, multi-live, partager.
@MainActor @ViewBuilder
func channelMenu(_ slug: String) -> some View {
    let followed = Follows.shared.isFollowed(slug)
    Button {
        Follows.shared.toggle(slug)
    } label: {
        Label(followed ? L("Unfollow") : L("Follow"), systemImage: followed ? "heart.slash" : "heart")
    }
    let inMulti = MultiView.shared.contains(slug)
    Button {
        MultiView.shared.toggle(slug)
    } label: {
        Label(inMulti ? L("Remove from multi-view") : L("Add to multi-view"), systemImage: "rectangle.grid.2x2")
    }
    .disabled(!inMulti && MultiView.shared.slugs.count >= MultiView.limit)
    if let url = URL(string: "https://kick.com/\(slug)") {
        ShareLink(item: url) {
            Label(L("Share"), systemImage: "square.and.arrow.up")
        }
        Link(destination: url) {
            Label(L("Open on kick.com"), systemImage: "safari")
        }
    }
}
