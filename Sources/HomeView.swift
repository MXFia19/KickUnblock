import SwiftUI

/// Catégories les plus regardées (rangée de l'accueil).
@MainActor
final class TopCategoriesModel: ObservableObject {
    @Published private(set) var categories: [KCategory] = []

    func load() async {
        if let page = try? await KickAPI.categories(page: 1, limit: 12) {
            categories = page.data
        }
    }
}

struct HomeView: View {
    @Binding var path: NavigationPath
    @StateObject private var model = LivesModel(category: nil)
    @StateObject private var top = TopCategoriesModel()
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var followsModel = FollowsModel.shared
    @ObservedObject private var follows = Follows.shared
    @ObservedObject private var history = History.shared
    @ObservedObject private var continueWatching = ContinueWatching.shared

    /// Directs sans les 18+ si demandé.
    private var allowed: [KLive] {
        model.lives.filter { !(settings.hideMature && $0.isMature == true) }
    }

    /// Les 5 directs les plus regardés, en grand.
    private var featured: [KLive] { Array(allowed.prefix(5)) }

    /// Le reste, filtré par langue.
    private var rest: [KLive] {
        let featuredIds = Set(featured.map(\.id))
        return allowed.filter { live in
            !featuredIds.contains(live.id) && (settings.homeLanguage == nil || live.language == settings.homeLanguage)
        }
    }

    private var languages: [String] {
        Array(Set(model.lives.compactMap(\.language))).sorted()
    }

    private var liveFollows: [KChannel] {
        followsModel.channels.filter { $0.isLive && follows.isFollowed($0.slug) }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    header
                    if !featured.isEmpty {
                        FeaturedCarousel(lives: featured)
                    } else if model.loading {
                        SkeletonCard()
                    }
                    if !liveFollows.isEmpty { followedRow }
                    if let resume = continueWatching.items.first { resumeCard(resume) }
                    if !top.categories.isEmpty { categoriesRow }
                    if !history.channels.isEmpty { recentRow }
                    VStack(alignment: .leading, spacing: 14) {
                        SectionHeader(L("Live now"), systemImage: "dot.radiowaves.left.and.right", destination: .allLives)
                        if languages.count > 1 { languageChips }
                        LivesGrid(lives: rest, model: model)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 90)
            }
            .refreshable {
                await model.reload()
                await top.load()
                await followsModel.load(follows.slugs)
            }
            .pageBackground()
            .toolbar(.hidden, for: .navigationBar)
            .kickRoutes()
        }
        .themedTabBar()
        .task {
            if model.lives.isEmpty { await model.reload() }
            if top.categories.isEmpty { await top.load() }
            if followsModel.channels.isEmpty && !follows.slugs.isEmpty { await followsModel.load(follows.slugs) }
        }
    }

    private var header: some View {
        HStack {
            Wordmark()
            Spacer()
            NavigationLink(value: Route.search) {
                CircleIcon(systemImage: "magnifyingglass")
            }
            .accessibilityLabel(L("Search"))
        }
        .padding(.top, 6)
    }

    private var followedRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(L("Followed channels live"), systemImage: "heart.fill")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(liveFollows, id: \.slug) { channel in
                        LiveLink(slug: channel.slug) {
                            LiveTile(
                                slug: channel.slug,
                                name: channel.name,
                                title: channel.livestream?.sessionTitle,
                                avatar: channel.user?.avatar,
                                thumbnail: channel.liveThumbnail,
                                viewers: channel.livestream?.viewerCount,
                                category: channel.livestream?.category?.name
                            )
                        }
                    }
                }
            }
        }
    }

    private func resumeCard(_ item: WatchedVod) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(L("Continue watching"), systemImage: "play.circle.fill")
            NavigationLink(value: Route.vod(item.vod, item.channel)) {
                VodRow(vod: item.vod, channelName: item.channel.name)
                    .card(padding: 10)
            }
            .buttonStyle(.plain)
        }
    }

    private var categoriesRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(L("Top categories"), systemImage: "flame.fill")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(top.categories) { category in
                        NavigationLink(value: Route.category(category)) {
                            CategoryPoster(category: category).frame(width: 108)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var recentRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(L("Recently watched"), systemImage: "clock.fill")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(history.channels, id: \.slug) { ref in
                        NavigationLink(value: Route.channel(ref.slug)) {
                            ChannelBubble(name: ref.name, avatar: ref.avatarURL)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { channelMenu(ref.slug) }
                    }
                }
            }
        }
    }

    private var languageChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Chip(title: L("All"), selected: settings.homeLanguage == nil) { settings.homeLanguage = nil }
                ForEach(languages, id: \.self) { name in
                    Chip(title: name, selected: settings.homeLanguage == name) { settings.homeLanguage = name }
                }
            }
        }
    }
}

/// Directs à la une : cartes qui défilent seules toutes les 6 s.
struct FeaturedCarousel: View {
    let lives: [KLive]
    @State private var index = 0

    var body: some View {
        VStack(spacing: 10) {
            TabView(selection: $index) {
                ForEach(Array(lives.enumerated()), id: \.element.id) { i, live in
                    LiveLink(slug: live.slug) {
                        FeaturedCard(live: live)
                    }
                    .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(maxWidth: .infinity)
            .aspectRatio(16 / 9, contentMode: .fit)
            HStack(spacing: 6) {
                ForEach(0..<lives.count, id: \.self) { i in
                    Capsule()
                        .fill(i == index ? Theme.accent : Color.white.opacity(0.25))
                        .frame(width: i == index ? 18 : 7, height: 7)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: index)
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                guard !Task.isCancelled, !lives.isEmpty else { continue }
                withAnimation(.easeInOut) { index = (index + 1) % lives.count }
            }
        }
    }
}
