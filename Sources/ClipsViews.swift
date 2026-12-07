import SwiftUI

/// Clips de tout Kick ou d'une catégorie, triés, chargés par pages.
@MainActor
final class ClipsModel: ObservableObject {
    enum Source: Hashable {
        case all
        case category(String)
    }

    @Published private(set) var clips: [KClip] = []
    @Published private(set) var loading = false
    @Published private(set) var loaded = false
    @Published private(set) var error: String?
    @Published var sort: ClipSort
    private var cursor: String?
    /// Change à chaque rechargement : une réponse arrivée trop tard est ignorée.
    private var generation = 0
    let source: Source

    init(source: Source, sort: ClipSort = .week) {
        self.source = source
        self.sort = sort
    }

    func reload() async {
        generation += 1
        cursor = nil
        loading = false
        loaded = false
        error = nil
        clips = []
        await load(after: nil)
    }

    func loadMore() async {
        guard let cursor else { return }
        await load(after: cursor)
    }

    private func load(after: String?) async {
        guard !loading else { return }
        let gen = generation
        loading = true
        defer { if gen == generation { loading = false } }
        do {
            let page = try await fetch(after)
            guard gen == generation else { return }
            let known = Set(clips.map(\.id))
            clips += page.clips.filter { !known.contains($0.id) }
            let next = page.nextCursor ?? ""
            cursor = page.clips.isEmpty || next.isEmpty ? nil : next
            error = nil
        } catch {
            guard gen == generation else { return }
            self.error = KickAPI.message(error)
        }
        loaded = true
    }

    private func fetch(_ cursor: String?) async throws -> KClipsPage {
        switch source {
        case .all:
            return try await KickAPI.topClips(sort: sort.sort, time: sort.time, cursor: cursor)
        case .category(let slug):
            return try await KickAPI.categoryClips(slug, sort: sort.sort, time: sort.time, cursor: cursor)
        }
    }
}

/// Tri des clips.
struct ClipSortMenu: View {
    @Binding var selection: ClipSort

    var body: some View {
        Menu {
            Picker(L("Sort"), selection: $selection) {
                ForEach(ClipSort.allCases) { sort in
                    Text(sort.title).tag(sort)
                }
            }
        } label: {
            MenuPill(title: selection.title, systemImage: "arrow.up.arrow.down")
        }
    }
}

/// Menu d'un clip (appui long) : l'enregistrer ou le retirer.
@MainActor @ViewBuilder
func clipMenu(_ clip: KClip) -> some View {
    let saved = SavedClips.shared.contains(clip)
    Button {
        SavedClips.shared.toggle(clip)
    } label: {
        Label(saved ? L("Remove from saved clips") : L("Save clip"), systemImage: saved ? "bookmark.slash" : "bookmark")
    }
}

/// Grille de clips triables, avec la suite chargée au bas de la grille.
struct ClipsGrid: View {
    @ObservedObject var model: ClipsModel
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var saved = SavedClips.shared
    private let columns = [GridItem(.adaptive(minimum: 160), spacing: 12)]

    private var shown: [KClip] {
        model.clips.filter { !(settings.hideMature && $0.isMature == true) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ClipSortMenu(selection: $model.sort)
            if let error = model.error, model.clips.isEmpty {
                ErrorView(message: error) { Task { await model.reload() } }
            } else if model.loaded && !model.loading && shown.isEmpty {
                EmptyState(systemImage: "scissors", title: L("No clips."))
            }
            LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
                ForEach(shown) { clip in
                    NavigationLink(value: Route.clip(clip)) {
                        ClipCard(clip: clip, showChannel: true)
                    }
                    .buttonStyle(.plain)
                    .contextMenu { clipMenu(clip) }
                    .onAppear {
                        if clip.id == shown.last?.id { Task { await model.loadMore() } }
                    }
                }
            }
            if model.loading {
                ProgressView().frame(maxWidth: .infinity).padding()
            }
        }
        .task {
            if !model.loaded { await model.reload() }
        }
        .onChange(of: model.sort) { _ in
            Task { await model.reload() }
        }
    }
}
