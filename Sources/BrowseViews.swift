import SwiftUI

// MARK: - Directs (accueil, tous les directs, catégorie)

@MainActor
final class LivesModel: ObservableObject {
    @Published private(set) var lives: [KLive] = []
    @Published private(set) var error: String?
    @Published private(set) var loading = false
    let category: KCategory?
    /// Langues demandées à Kick (vide : toutes).
    private(set) var languages: [String]
    private(set) var sort = LiveSort.mostViewers
    private var after: String?
    private var more = true
    /// web.kick.com n'a pas répondu : ancienne liste de kick.com.
    private var legacy = false
    /// Change à chaque rechargement : une réponse arrivée trop tard est ignorée.
    private var generation = 0

    init(category: KCategory?, languages: [String] = Settings.shared.liveLanguages) {
        self.category = category
        self.languages = languages
    }

    func reload() async {
        generation += 1
        after = nil
        more = true
        legacy = false
        loading = false
        error = nil
        lives = []
        await loadMore()
    }

    /// Nouvelles langues ou nouveau tri, puis la liste est rechargée.
    func update(languages: [String]? = nil, sort: LiveSort? = nil) async {
        if let languages { self.languages = languages }
        if let sort { self.sort = sort }
        await reload()
    }

    func loadMore() async {
        guard !loading, more else { return }
        let gen = generation
        loading = true
        defer { if gen == generation { loading = false } }
        do {
            let page = try await fetch(after: after, legacy: legacy)
            guard gen == generation else { return }
            let known = Set(lives.map(\.id))
            lives += page.lives.filter { !known.contains($0.id) }
            after = page.next
            more = page.next != nil
            legacy = page.legacy
            error = nil
        } catch {
            guard gen == generation else { return }
            self.error = KickAPI.message(error)
        }
    }

    /// Une page : web.kick.com (titres traduits, langues filtrées par Kick) ;
    /// s'il ne répond pas dès la première page, l'ancienne liste de kick.com.
    private func fetch(after: String?, legacy: Bool) async throws -> (lives: [KLive], next: String?, legacy: Bool) {
        if !legacy {
            do {
                let page = try await KickAPI.lives(languages: languages, categoryId: category?.id, sort: sort, after: after)
                return (page.lives, page.lives.isEmpty ? nil : page.next, false)
            } catch {
                if after != nil || Task.isCancelled { throw error }
            }
        }
        let number = Int(after ?? "") ?? 1
        let page = try await KickAPI.lives(page: number, category: category?.slug)
        let found = languages.isEmpty ? page.data : page.data.filter { languages.contains($0.language ?? "") }
        let more = page.nextPageUrl != nil && !page.data.isEmpty
        return (found, more ? String(number + 1) : nil, true)
    }
}

/// Grille de directs, avec la suite chargée au bas de la liste.
struct LivesGrid: View {
    let lives: [KLive]
    @ObservedObject var model: LivesModel
    private let columns = [GridItem(.adaptive(minimum: 300), spacing: 16)]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 22) {
            ForEach(lives) { live in
                LiveLink(slug: live.slug) {
                    LiveCard(live: live)
                }
                .onAppear {
                    if live.id == lives.last?.id { Task { await model.loadMore() } }
                }
            }
        }
        if let error = model.error, model.lives.isEmpty {
            ErrorView(message: error) { Task { await model.reload() } }
        } else if model.loading && model.lives.isEmpty {
            VStack(spacing: 22) {
                SkeletonCard()
                SkeletonCard()
            }
        } else if model.loading {
            ProgressView().frame(maxWidth: .infinity).padding()
        } else if lives.isEmpty {
            EmptyState(systemImage: "tv", title: L("No live streams right now."))
        }
    }
}

/// Langues des directs : toutes, les plus courantes, et les autres dans un menu.
struct LanguageFilterBar: View {
    @ObservedObject private var settings = Settings.shared

    /// Langues choisies hors des plus courantes, puis les plus courantes.
    private var chips: [String] {
        let popular = LiveLanguages.popular
        return settings.liveLanguages.filter { !popular.contains($0) } + popular
    }

    private var others: [String] {
        let shown = Set(chips)
        return LiveLanguages.all
            .filter { !shown.contains($0) }
            .sorted { LiveLanguages.name($0).localizedCaseInsensitiveCompare(LiveLanguages.name($1)) == .orderedAscending }
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Chip(title: L("All languages"), selected: settings.liveLanguages.isEmpty) {
                    settings.liveLanguages = []
                }
                ForEach(chips, id: \.self) { code in
                    Chip(title: LiveLanguages.name(code), selected: settings.liveLanguages.contains(code)) {
                        settings.toggleLiveLanguage(code)
                    }
                }
                Menu {
                    ForEach(others, id: \.self) { code in
                        Button(LiveLanguages.name(code)) { settings.toggleLiveLanguage(code) }
                    }
                } label: {
                    MenuPill(title: L("Other"), systemImage: "globe")
                }
            }
        }
    }
}

/// Tri des directs.
struct LiveSortMenu: View {
    @Binding var selection: LiveSort

    var body: some View {
        Menu {
            Picker(L("Sort"), selection: $selection) {
                ForEach(LiveSort.allCases) { sort in
                    Text(sort.title).tag(sort)
                }
            }
        } label: {
            MenuPill(title: selection.title, systemImage: "arrow.up.arrow.down")
        }
    }
}

/// Tous les directs, triés et filtrés par langue.
struct AllLivesView: View {
    @StateObject private var model = LivesModel(category: nil)
    @ObservedObject private var settings = Settings.shared
    @State private var sort = LiveSort.mostViewers

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                LiveSortMenu(selection: $sort)
                LanguageFilterBar()
                LivesGrid(lives: model.lives.filter { !(settings.hideMature && $0.isMature == true) }, model: model)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 90)
        }
        .refreshable { await model.reload() }
        .pageBackground()
        .navigationTitle(L("All live channels"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if model.lives.isEmpty { await model.reload() }
        }
        .onChange(of: sort) { value in
            Task { await model.update(sort: value) }
        }
        .onChange(of: settings.liveLanguages) { value in
            Task { await model.update(languages: value) }
        }
    }
}

/// Onglets d'une catégorie.
enum CategoryTab: Int, CaseIterable, Identifiable {
    case lives, clips
    var id: Int { rawValue }

    var title: String {
        switch self {
        case .lives: return L("Live channels")
        case .clips: return L("Clips")
        }
    }
}

/// Directs et clips d'une catégorie.
struct CategoryLivesView: View {
    let category: KCategory
    @StateObject private var model: LivesModel
    @StateObject private var clips: ClipsModel
    @ObservedObject private var settings = Settings.shared
    @State private var tab = CategoryTab.lives
    @State private var sort = LiveSort.mostViewers
    @State private var details: KCategory?

    init(category: KCategory) {
        self.category = category
        _model = StateObject(wrappedValue: LivesModel(category: category))
        _clips = StateObject(wrappedValue: ClipsModel(source: .category(category.slug)))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                HStack(spacing: 8) {
                    ForEach(CategoryTab.allCases) { item in
                        Chip(title: item.title, selected: tab == item) { tab = item }
                    }
                }
                switch tab {
                case .lives:
                    LiveSortMenu(selection: $sort)
                    LanguageFilterBar()
                    LivesGrid(lives: model.lives.filter { !(settings.hideMature && $0.isMature == true) }, model: model)
                case .clips:
                    ClipsGrid(model: clips)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 90)
        }
        .refreshable {
            switch tab {
            case .lives: await model.reload()
            case .clips: await clips.reload()
            }
        }
        .pageBackground()
        .navigationTitle(category.name)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if model.lives.isEmpty { await model.reload() }
            if details == nil { details = try? await KickAPI.category(category.slug) }
        }
        .onChange(of: sort) { value in
            Task { await model.update(sort: value) }
        }
        .onChange(of: settings.liveLanguages) { value in
            Task { await model.update(languages: value) }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            Thumb(url: category.banner?.best ?? details?.banner?.best, radius: 12)
                .aspectRatio(3 / 4, contentMode: .fit)
                .frame(width: 96)
            VStack(alignment: .leading, spacing: 8) {
                Text(category.name)
                    .font(Theme.display(24))
                    .lineLimit(2)
                let viewers = details?.viewers ?? category.viewers
                let followers = details?.followersCount
                if viewers != nil || followers != nil {
                    HStack(spacing: 5) {
                        if viewers != nil {
                            Circle().fill(Theme.live).frame(width: 7, height: 7)
                        }
                        Text(Fmt.joined([
                            viewers.map { L("%@ watching", Fmt.count($0)) },
                            followers.map { L("%@ followers", Fmt.count($0)) },
                        ]))
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                }
                let tags = ([category.category?.name] + (category.tags ?? []).map { Optional($0) }).compactMap { $0 }
                if !tags.isEmpty {
                    FlowLayout(spacing: 6, lineSpacing: 6) {
                        ForEach(Array(tags.prefix(5).enumerated()), id: \.offset) { _, tag in
                            InfoPill(text: tag)
                        }
                    }
                }
                if let text = details?.description?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                    Text(text)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(4)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Catégories

@MainActor
final class CategoriesModel: ObservableObject {
    @Published private(set) var categories: [KCategory] = []
    @Published private(set) var error: String?
    @Published private(set) var loading = false
    private var page = 1
    private var more = true

    func reload() async {
        page = 1
        more = true
        categories = []
        await loadMore()
    }

    func loadMore() async {
        guard !loading, more else { return }
        loading = true
        defer { loading = false }
        do {
            let result = try await KickAPI.categories(page: page)
            let known = Set(categories.map(\.id))
            categories += result.data.filter { !known.contains($0.id) }
            more = result.nextPageUrl != nil && !result.data.isEmpty
            page += 1
            error = nil
        } catch {
            self.error = KickAPI.message(error)
        }
    }
}

/// Champ de recherche arrondi (filtre des catégories).
struct SearchField: View {
    @Binding var text: String
    let prompt: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField(prompt, text: $text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .accessibilityLabel(L("Clear"))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.stroke, lineWidth: 1))
    }
}

/// Onglets de Parcourir.
enum BrowseTab: Int, CaseIterable, Identifiable {
    case categories, clips, channels
    var id: Int { rawValue }

    var title: String {
        switch self {
        case .categories: return L("Categories")
        case .clips: return L("Clips")
        case .channels: return L("Channels")
        }
    }
}

/// Ligne d'un raccourci de Parcourir (tous les directs, événements…).
struct DiscoverRow: View {
    let title: String
    let subtitle: String
    let systemImage: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(Theme.accent)
                .frame(width: 38, height: 38)
                .background(Theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

struct BrowseView: View {
    @StateObject private var model = CategoriesModel()
    @StateObject private var clips = ClipsModel(source: .all, sort: .today)
    @State private var tab = BrowseTab.categories
    @State private var filter = ""
    @State private var totals: KLiveTotals?
    @State private var topChannels: [KTopChannel] = []
    @State private var topError: String?
    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 12)]

    private var shown: [KCategory] {
        let text = filter.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? model.categories : model.categories.filter { $0.name.localizedCaseInsensitiveContains(text) }
    }

    private var subtitle: String? {
        guard let totals, let streamers = totals.totalStreamers, let viewers = totals.totalViewers else { return nil }
        return L("%@ channels live · %@ viewers", Fmt.count(streamers), Fmt.count(viewers))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ScreenHeader(title: L("Browse"), subtitle: subtitle) {
                        NavigationLink(value: Route.search) {
                            CircleIcon(systemImage: "magnifyingglass")
                        }
                        .accessibilityLabel(L("Search"))
                    }
                    shortcuts
                    HStack(spacing: 8) {
                        ForEach(BrowseTab.allCases) { item in
                            Chip(title: item.title, selected: tab == item) { tab = item }
                        }
                    }
                    switch tab {
                    case .categories: categoriesTab
                    case .clips: ClipsGrid(model: clips)
                    case .channels: channelsTab
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 90)
            }
            .scrollDismissesKeyboard(.immediately)
            .refreshable {
                totals = try? await KickAPI.liveTotals()
                switch tab {
                case .categories: await model.reload()
                case .clips: await clips.reload()
                case .channels: await loadTopChannels()
                }
            }
            .pageBackground()
            .toolbar(.hidden, for: .navigationBar)
            .kickRoutes()
        }
        .themedTabBar()
        .task {
            if model.categories.isEmpty { await model.reload() }
            if totals == nil { totals = try? await KickAPI.liveTotals() }
        }
        .onChange(of: tab) { value in
            if value == .channels && topChannels.isEmpty {
                Task { await loadTopChannels() }
            }
        }
    }

    private var shortcuts: some View {
        VStack(spacing: 0) {
            NavigationLink(value: Route.allLives) {
                DiscoverRow(
                    title: L("All live channels"),
                    subtitle: L("The most watched lives right now"),
                    systemImage: "dot.radiowaves.left.and.right"
                )
            }
            .buttonStyle(.plain)
            Divider().opacity(0.4)
            NavigationLink(value: Route.events) {
                DiscoverRow(
                    title: L("Events"),
                    subtitle: L("Tournaments and shows across several channels"),
                    systemImage: "trophy.fill"
                )
            }
            .buttonStyle(.plain)
            Divider().opacity(0.4)
            NavigationLink(value: Route.leaderboard) {
                DiscoverRow(
                    title: L("Top gifted subs"),
                    subtitle: L("Channels that received the most gifted subs"),
                    systemImage: "gift.fill"
                )
            }
            .buttonStyle(.plain)
            Divider().opacity(0.4)
            NavigationLink(value: Route.drops) {
                DiscoverRow(
                    title: L("Drops"),
                    subtitle: L("Game rewards for watching streams"),
                    systemImage: "shippingbox.fill"
                )
            }
            .buttonStyle(.plain)
        }
        .card(padding: 10)
    }

    @ViewBuilder
    private var categoriesTab: some View {
        SearchField(text: $filter, prompt: L("Filter categories"))
        if let error = model.error, model.categories.isEmpty {
            ErrorView(message: error) { Task { await model.reload() } }
        }
        LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
            ForEach(shown) { category in
                NavigationLink(value: Route.category(category)) {
                    CategoryPoster(category: category)
                }
                .buttonStyle(.plain)
                .onAppear {
                    if category.id == model.categories.last?.id { Task { await model.loadMore() } }
                }
            }
        }
        if model.loading {
            ProgressView().frame(maxWidth: .infinity).padding()
        } else if !filter.isEmpty && shown.isEmpty {
            EmptyState(systemImage: "square.grid.2x2", title: L("No results."))
        }
    }

    /// Chaînes les plus suivies de Kick.
    @ViewBuilder
    private var channelsTab: some View {
        if let topError, topChannels.isEmpty {
            ErrorView(message: topError) { Task { await loadTopChannels() } }
        } else if topChannels.isEmpty {
            ProgressView().frame(maxWidth: .infinity).padding()
        }
        VStack(spacing: 0) {
            ForEach(Array(topChannels.enumerated()), id: \.element.id) { index, channel in
                NavigationLink(value: Route.channel(channel.slug)) {
                    HStack(spacing: 10) {
                        Text("\(index + 1)")
                            .font(.subheadline.weight(.heavy).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 26)
                        ChannelRow(
                            name: channel.name,
                            avatar: channel.avatar,
                            verified: channel.isVerified == true,
                            subtitle: channel.followersCount.map { L("%@ followers", Fmt.count($0)) },
                            live: channel.isLive == true
                        )
                    }
                }
                .buttonStyle(.plain)
                .contextMenu { channelMenu(channel.slug) }
                Divider().opacity(0.4)
            }
        }
    }

    private func loadTopChannels() async {
        do {
            topChannels = try await KickAPI.topChannels()
            topError = nil
        } catch {
            topError = KickAPI.message(error)
        }
    }
}

// MARK: - Recherche

struct SearchView: View {
    @ObservedObject private var recent = SearchHistory.shared
    @State private var query = ""
    @State private var channels: [KSearchChannel] = []
    @State private var categories: [KCategory] = []
    @State private var error: String?
    @State private var loading = false
    @State private var searched = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if query.trimmingCharacters(in: .whitespaces).count < 2 {
                    recentSearches
                } else if let error {
                    ErrorView(message: error) { Task { await search() } }
                } else if searched && !loading && channels.isEmpty && categories.isEmpty {
                    EmptyState(systemImage: "magnifyingglass", title: L("No results."))
                }
                if !channels.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        SectionHeader(L("Channels"), systemImage: "person.2.fill")
                        ForEach(channels) { channel in
                            NavigationLink(value: Route.channel(channel.slug)) {
                                ChannelRow(
                                    name: channel.name,
                                    avatar: channel.user?.avatar,
                                    verified: channel.verified?.value ?? false,
                                    subtitle: channel.followersCount.map { L("%@ followers", Fmt.count($0.value)) },
                                    live: channel.isLive == true
                                )
                            }
                            .buttonStyle(.plain)
                            .simultaneousGesture(TapGesture().onEnded { recent.add(query) })
                            .contextMenu { channelMenu(channel.slug) }
                            Divider().opacity(0.4)
                        }
                    }
                }
                if !categories.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(L("Categories"), systemImage: "square.grid.2x2.fill")
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(alignment: .top, spacing: 12) {
                                ForEach(categories) { category in
                                    NavigationLink(value: Route.category(category)) {
                                        CategoryPoster(category: category).frame(width: 110)
                                    }
                                    .buttonStyle(.plain)
                                    .simultaneousGesture(TapGesture().onEnded { recent.add(query) })
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 90)
        }
        .scrollDismissesKeyboard(.immediately)
        .overlay {
            if loading && channels.isEmpty && categories.isEmpty { ProgressView() }
        }
        .pageBackground()
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: L("Search channels and categories"))
        .onSubmit(of: .search) { recent.add(query) }
        .navigationTitle(L("Search"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: query) { await search() }
    }

    @ViewBuilder
    private var recentSearches: some View {
        if recent.terms.isEmpty {
            EmptyState(
                systemImage: "magnifyingglass",
                title: L("Find a channel or a category"),
                message: L("Type at least 2 letters.")
            )
        } else {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(L("Recent searches")).font(Theme.section)
                    Spacer()
                    Button(L("Clear")) { recent.clear() }
                        .font(.subheadline.weight(.semibold))
                }
                FlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(recent.terms, id: \.self) { term in
                        Chip(title: term, systemImage: "clock.arrow.circlepath", selected: false) { query = term }
                    }
                }
            }
        }
    }

    private func search() async {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard text.count >= 2 else {
            channels = []
            categories = []
            error = nil
            searched = false
            return
        }
        // Attente : une recherche par pause de frappe, pas une par lettre.
        try? await Task.sleep(nanoseconds: 400_000_000)
        guard !Task.isCancelled else { return }
        loading = true
        defer { loading = false }
        do {
            let result = try await KickAPI.search(text)
            guard !Task.isCancelled else { return }
            channels = result.channels
            categories = result.categories
            error = nil
            searched = true
        } catch {
            if !Task.isCancelled { self.error = KickAPI.message(error) }
        }
    }
}
