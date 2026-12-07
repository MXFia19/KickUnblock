import SwiftUI

// MARK: - Directs (accueil, tous les directs, catégorie)

@MainActor
final class LivesModel: ObservableObject {
    @Published private(set) var lives: [KLive] = []
    @Published private(set) var error: String?
    @Published private(set) var loading = false
    private var page = 1
    private var more = true
    let category: String?

    init(category: String?) {
        self.category = category
    }

    func reload() async {
        page = 1
        more = true
        lives = []
        await loadMore()
    }

    func loadMore() async {
        guard !loading, more else { return }
        loading = true
        defer { loading = false }
        do {
            let result = try await KickAPI.lives(page: page, category: category)
            let known = Set(lives.map(\.id))
            lives += result.data.filter { !known.contains($0.id) }
            more = result.nextPageUrl != nil && !result.data.isEmpty
            page += 1
            error = nil
        } catch {
            self.error = KickAPI.message(error)
        }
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
                    if live.id == model.lives.last?.id { Task { await model.loadMore() } }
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

/// Tous les directs, les plus regardés d'abord.
struct AllLivesView: View {
    @StateObject private var model = LivesModel(category: nil)
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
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
    }
}

/// Directs d'une catégorie.
struct CategoryLivesView: View {
    let category: KCategory
    @StateObject private var model: LivesModel
    @ObservedObject private var settings = Settings.shared

    init(category: KCategory) {
        self.category = category
        _model = StateObject(wrappedValue: LivesModel(category: category.slug))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                LivesGrid(lives: model.lives.filter { !(settings.hideMature && $0.isMature == true) }, model: model)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 90)
        }
        .refreshable { await model.reload() }
        .pageBackground()
        .navigationTitle(category.name)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if model.lives.isEmpty { await model.reload() }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            Thumb(url: category.banner?.best, radius: 12)
                .aspectRatio(3 / 4, contentMode: .fit)
                .frame(width: 96)
            VStack(alignment: .leading, spacing: 8) {
                Text(category.name)
                    .font(Theme.display(24))
                    .lineLimit(2)
                if let viewers = category.viewers {
                    HStack(spacing: 5) {
                        Circle().fill(Theme.live).frame(width: 7, height: 7)
                        Text(L("%@ watching", Fmt.count(viewers)))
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

struct BrowseView: View {
    @StateObject private var model = CategoriesModel()
    @State private var filter = ""
    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 12)]

    private var shown: [KCategory] {
        let text = filter.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? model.categories : model.categories.filter { $0.name.localizedCaseInsensitiveContains(text) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ScreenHeader(title: L("Browse")) {
                        NavigationLink(value: Route.search) {
                            CircleIcon(systemImage: "magnifyingglass")
                        }
                        .accessibilityLabel(L("Search"))
                    }
                    NavigationLink(value: Route.allLives) {
                        HStack(spacing: 12) {
                            Image(systemName: "dot.radiowaves.left.and.right")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundColor(Theme.accent)
                                .frame(width: 38, height: 38)
                                .background(Theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L("All live channels")).font(.headline)
                                Text(L("The most watched lives right now")).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.secondary)
                        }
                        .card(padding: 12)
                    }
                    .buttonStyle(.plain)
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
                .padding(.horizontal, 16)
                .padding(.bottom, 90)
            }
            .scrollDismissesKeyboard(.immediately)
            .refreshable { await model.reload() }
            .pageBackground()
            .toolbar(.hidden, for: .navigationBar)
            .kickRoutes()
        }
        .themedTabBar()
        .task {
            if model.categories.isEmpty { await model.reload() }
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
