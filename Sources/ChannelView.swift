import SwiftUI

/// Réseau social de la page « À propos ».
struct SocialLink: Identifiable {
    let id: String
    let label: String
    let symbol: String
    let value: String?
}

/// Tri des clips d'une chaîne (paramètres `sort` et `time` de Kick).
enum ClipSort: Int, CaseIterable, Identifiable {
    case allTime, month, week, today, recent

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .allTime: return L("Top · all time")
        case .month: return L("Top · this month")
        case .week: return L("Top · this week")
        case .today: return L("Top · today")
        case .recent: return L("Most recent")
        }
    }

    var sort: String { self == .recent ? "date" : "view" }

    var time: String {
        switch self {
        case .allTime, .recent: return "all"
        case .month: return "month"
        case .week: return "week"
        case .today: return "day"
        }
    }
}

/// Onglets d'une chaîne.
enum ChannelTab: Int, CaseIterable, Identifiable {
    case vods, clips, about
    var id: Int { rawValue }

    var title: String {
        switch self {
        case .vods: return L("VODs")
        case .clips: return L("Clips")
        case .about: return L("About")
        }
    }
}

@MainActor
final class ChannelModel: ObservableObject {
    @Published private(set) var channel: KChannel?
    @Published private(set) var vods: [KVod] = []
    @Published private(set) var clips: [KClip] = []
    @Published private(set) var error: String?
    @Published private(set) var loadingVods = false
    @Published private(set) var loadingClips = false
    @Published var clipSort = ClipSort.allTime
    private var clipsCursor: String?
    let slug: String

    init(slug: String) {
        self.slug = slug
    }

    func load() async {
        do {
            channel = try await KickAPI.channel(slug)
            error = nil
        } catch {
            self.error = KickAPI.message(error)
            return
        }
        loadingVods = true
        vods = (try? await KickAPI.vods(slug)) ?? []
        loadingVods = false
        await reloadClips()
    }

    func reloadClips() async {
        clipsCursor = nil
        loadingClips = true
        defer { loadingClips = false }
        if let page = try? await KickAPI.clips(slug, sort: clipSort.sort, time: clipSort.time, cursor: nil) {
            clips = page.clips
            clipsCursor = page.nextCursor
        } else {
            clips = []
        }
    }

    func moreClips() async {
        guard let cursor = clipsCursor, !loadingClips else { return }
        loadingClips = true
        defer { loadingClips = false }
        guard let page = try? await KickAPI.clips(slug, sort: clipSort.sort, time: clipSort.time, cursor: cursor) else { return }
        let known = Set(clips.map(\.id))
        clips += page.clips.filter { !known.contains($0.id) }
        clipsCursor = page.nextCursor
    }
}

struct ChannelView: View {
    let slug: String
    @StateObject private var model: ChannelModel
    @ObservedObject private var follows = Follows.shared
    @ObservedObject private var multi = MultiView.shared
    @ObservedObject private var savedClips = SavedClips.shared
    @State private var tab = ChannelTab.vods
    private let clipColumns = [GridItem(.adaptive(minimum: 160), spacing: 12)]

    init(slug: String) {
        self.slug = slug
        _model = StateObject(wrappedValue: ChannelModel(slug: slug))
    }

    var body: some View {
        ScrollView {
            if let channel = model.channel {
                VStack(alignment: .leading, spacing: 0) {
                    banner(channel)
                    VStack(alignment: .leading, spacing: 18) {
                        HStack(alignment: .bottom) {
                            Avatar(url: channel.user?.avatar, size: 84, live: channel.isLive)
                                .background(Circle().fill(Theme.background).padding(-4))
                            Spacer()
                            actions(channel)
                        }
                        .padding(.top, -44)
                        identity(channel)
                        if channel.isLive, let live = channel.livestream {
                            liveCard(channel, live)
                        }
                        HStack(spacing: 8) {
                            ForEach(ChannelTab.allCases) { item in
                                Chip(title: item.title, selected: tab == item) { tab = item }
                            }
                        }
                        switch tab {
                        case .vods: vodsList(channel)
                        case .clips: clipsList
                        case .about: about(channel)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 90)
                }
            } else if let error = model.error {
                ErrorView(message: error) { Task { await model.load() } }
                    .padding(.top, 40)
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
            }
        }
        .pageBackground()
        .navigationTitle(model.channel?.name ?? slug)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    channelMenu(slug)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .task {
            if model.channel == nil { await model.load() }
        }
        .refreshable { await model.load() }
        .onChange(of: model.clipSort) { _ in
            Task { await model.reloadClips() }
        }
    }

    // MARK: En-tête

    private func banner(_ channel: KChannel) -> some View {
        ZStack {
            LinearGradient(
                colors: [Theme.accent.opacity(0.45), Theme.accent.opacity(0.08)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if let url = channel.banner {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        Color.clear
                    }
                }
            }
        }
        .frame(height: 150)
        .frame(maxWidth: .infinity)
        .clipped()
        .overlay {
            LinearGradient(colors: [.clear, Theme.background], startPoint: .center, endPoint: .bottom)
        }
    }

    private func actions(_ channel: KChannel) -> some View {
        HStack(spacing: 8) {
            if channel.isLive {
                let inMulti = multi.contains(channel.slug)
                Button {
                    multi.toggle(channel.slug)
                } label: {
                    CircleIcon(systemImage: "rectangle.grid.2x2", tint: inMulti ? Theme.accent : .primary)
                }
                .buttonStyle(.plain)
                .disabled(!inMulti && multi.slugs.count >= MultiView.limit)
                .accessibilityLabel(inMulti ? L("Remove from multi-view") : L("Add to multi-view"))
            }
            if let url = URL(string: "https://kick.com/\(channel.slug)") {
                ShareLink(item: url) {
                    CircleIcon(systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("Share"))
            }
            let followed = follows.isFollowed(channel.slug)
            Button {
                follows.toggle(channel.slug)
            } label: {
                Label(followed ? L("Followed") : L("Follow"), systemImage: followed ? "heart.fill" : "heart")
            }
            .buttonStyle(PillButtonStyle(filled: !followed))
        }
    }

    private func identity(_ channel: KChannel) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(channel.name)
                    .font(Theme.display(26))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if channel.isVerified {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.title3)
                        .foregroundColor(Theme.accent)
                        .accessibilityLabel(L("Verified"))
                }
            }
            Text(Fmt.joined([
                channel.followersCount.map { L("%@ followers", Fmt.count($0.value)) },
                channel.isLive ? L("Live now") : L("Offline"),
            ]))
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
    }

    private func liveCard(_ channel: KChannel, _ live: KLiveStream) -> some View {
        NavigationLink(value: Route.live(channel.slug)) {
            VStack(alignment: .leading, spacing: 10) {
                Thumb(url: channel.liveThumbnail)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay {
                        Image(systemName: "play.circle.fill")
                            .font(.system(size: 52))
                            .foregroundColor(.white.opacity(0.92))
                            .shadow(color: .black.opacity(0.4), radius: 8)
                    }
                    .overlay(alignment: .topLeading) {
                        HStack(spacing: 6) {
                            LiveBadge()
                            if let viewers = live.viewerCount {
                                OverlayTag(text: Fmt.count(viewers), systemImage: "eye.fill")
                            }
                        }
                        .padding(8)
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if let uptime = Fmt.uptime(live.started) {
                            OverlayTag(text: uptime).padding(8)
                        }
                    }
                Text(live.sessionTitle ?? "")
                    .font(Theme.cardTitle)
                    .lineLimit(2)
                if let category = live.category?.name {
                    Text(category)
                        .font(.caption.weight(.semibold))
                        .foregroundColor(Theme.accent)
                }
            }
            .card(padding: 10)
        }
        .buttonStyle(.plain)
    }

    // MARK: VODs

    @ViewBuilder
    private func vodsList(_ channel: KChannel) -> some View {
        if model.loadingVods {
            ProgressView().frame(maxWidth: .infinity).padding()
        } else if model.vods.isEmpty {
            EmptyState(systemImage: "film.stack", title: L("No VODs."))
        }
        ForEach(model.vods) { vod in
            NavigationLink(value: Route.vod(vod, channel.ref)) {
                VodRow(vod: vod)
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Clips

    @ViewBuilder
    private var clipsList: some View {
        Menu {
            Picker(L("Sort"), selection: $model.clipSort) {
                ForEach(ClipSort.allCases) { sort in
                    Text(sort.title).tag(sort)
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.up.arrow.down")
                Text(model.clipSort.title)
                Image(systemName: "chevron.down").font(.caption2.weight(.bold))
            }
            .font(.subheadline.weight(.semibold))
            .foregroundColor(.primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Theme.card, in: Capsule())
            .overlay(Capsule().stroke(Theme.stroke, lineWidth: 1))
        }
        if model.clips.isEmpty && !model.loadingClips {
            EmptyState(systemImage: "scissors", title: L("No clips."))
        }
        LazyVGrid(columns: clipColumns, alignment: .leading, spacing: 18) {
            ForEach(model.clips) { clip in
                NavigationLink(value: Route.clip(clip)) {
                    ClipCard(clip: clip)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    let saved = savedClips.contains(clip)
                    Button {
                        savedClips.toggle(clip)
                    } label: {
                        Label(saved ? L("Remove from saved clips") : L("Save clip"), systemImage: saved ? "bookmark.slash" : "bookmark")
                    }
                }
                .onAppear {
                    if clip.id == model.clips.last?.id { Task { await model.moreClips() } }
                }
            }
        }
        if model.loadingClips {
            ProgressView().frame(maxWidth: .infinity).padding()
        }
    }

    // MARK: À propos

    @ViewBuilder
    private func about(_ channel: KChannel) -> some View {
        let bio = channel.user?.bio?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        Text(bio.isEmpty ? L("No description.") : bio)
            .font(.subheadline)
            .foregroundColor(bio.isEmpty ? .secondary : .primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        let socials = [
            SocialLink(id: "twitter", label: "X", symbol: "at", value: channel.user?.twitter),
            SocialLink(id: "instagram", label: "Instagram", symbol: "camera", value: channel.user?.instagram),
            SocialLink(id: "youtube", label: "YouTube", symbol: "play.rectangle.fill", value: channel.user?.youtube),
            SocialLink(id: "tiktok", label: "TikTok", symbol: "music.note", value: channel.user?.tiktok),
            SocialLink(id: "discord", label: "Discord", symbol: "bubble.left.and.bubble.right.fill", value: channel.user?.discord),
            SocialLink(id: "facebook", label: "Facebook", symbol: "person.2.fill", value: channel.user?.facebook),
        ].filter { Social.url($0.id, $0.value) != nil }
        if !socials.isEmpty {
            VStack(spacing: 0) {
                ForEach(socials) { item in
                    if let url = Social.url(item.id, item.value) {
                        Link(destination: url) {
                            HStack(spacing: 12) {
                                Image(systemName: item.symbol)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(Theme.accent)
                                    .frame(width: 30, height: 30)
                                    .background(Theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                Text(item.label)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(.primary)
                                Spacer()
                                Text(item.value ?? "")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Image(systemName: "arrow.up.right")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 8)
                        }
                        if item.id != socials.last?.id { Divider().opacity(0.4) }
                    }
                }
            }
            .card(padding: 12)
        }
        let recent = channel.recentCategories?.items ?? []
        if !recent.isEmpty {
            SectionHeader(L("Recent categories"), systemImage: "gamecontroller.fill")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(recent) { category in
                        NavigationLink(value: Route.category(category)) {
                            CategoryPoster(category: category).frame(width: 104)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}
