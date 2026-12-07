import SwiftUI

/// Chaînes suivies relues sur Kick (accueil et onglet Suivis).
@MainActor
final class FollowsModel: ObservableObject {
    static let shared = FollowsModel()
    @Published private(set) var channels: [KChannel] = []
    @Published private(set) var loading = false

    /// Chaînes suivies, relues 6 par 6 ; celles en direct d'abord (les plus
    /// regardées en premier).
    func load(_ slugs: [String]) async {
        loading = true
        defer { loading = false }
        var found: [KChannel] = []
        let list = Array(slugs.prefix(100))
        for start in stride(from: 0, to: list.count, by: 6) {
            let chunk = list[start..<min(start + 6, list.count)]
            await withTaskGroup(of: KChannel?.self) { group in
                for slug in chunk {
                    group.addTask { try? await KickAPI.channel(slug) }
                }
                for await channel in group {
                    if let channel { found.append(channel) }
                }
            }
        }
        channels = found.sorted { a, b in
            if a.isLive != b.isLive { return a.isLive }
            if a.isLive {
                return (a.livestream?.viewerCount ?? 0) > (b.livestream?.viewerCount ?? 0)
            }
            return a.name.lowercased() < b.name.lowercased()
        }
    }
}

/// Carte d'une chaîne suivie en direct.
struct ChannelLiveCard: View {
    let channel: KChannel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Thumb(url: channel.liveThumbnail)
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay(alignment: .topLeading) {
                    HStack(spacing: 6) {
                        LiveBadge()
                        if let viewers = channel.livestream?.viewerCount {
                            OverlayTag(text: Fmt.count(viewers), systemImage: "eye.fill")
                        }
                    }
                    .padding(8)
                }
                .overlay(alignment: .bottomTrailing) {
                    if let uptime = Fmt.uptime(channel.livestream?.started) {
                        OverlayTag(text: uptime).padding(8)
                    }
                }
            HStack(alignment: .top, spacing: 10) {
                Avatar(url: channel.user?.avatar, size: 38)
                VStack(alignment: .leading, spacing: 3) {
                    Text(channel.livestream?.sessionTitle ?? "")
                        .font(Theme.cardTitle)
                        .lineLimit(2)
                    Text(channel.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(Theme.accent)
                        .lineLimit(1)
                    Text(Fmt.joined([channel.livestream?.category?.name, channel.livestream?.language]))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        }
        .contentShape(Rectangle())
    }
}

struct FollowsView: View {
    @ObservedObject private var model = FollowsModel.shared
    @ObservedObject private var follows = Follows.shared
    private let columns = [GridItem(.adaptive(minimum: 300), spacing: 16)]

    private var followed: [KChannel] { model.channels.filter { follows.isFollowed($0.slug) } }
    private var live: [KChannel] { followed.filter { $0.isLive } }
    private var offline: [KChannel] { followed.filter { !$0.isLive } }

    private var subtitle: String? {
        guard !follows.slugs.isEmpty else { return nil }
        return L("%d live · %d followed", live.count, follows.slugs.count)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    ScreenHeader(title: L("Following"), subtitle: subtitle) {
                        if model.loading && !model.channels.isEmpty {
                            ProgressView()
                        }
                        NavigationLink(value: Route.search) {
                            CircleIcon(systemImage: "plus")
                        }
                        .accessibilityLabel(L("Find a channel"))
                    }
                    if follows.slugs.isEmpty {
                        EmptyState(
                            systemImage: "heart",
                            title: L("No followed channels yet."),
                            message: L("Tap Follow on a channel page to see it here.")
                        )
                    } else if model.loading && model.channels.isEmpty {
                        SkeletonCard()
                        SkeletonCard()
                    } else {
                        if live.isEmpty {
                            EmptyState(systemImage: "moon.zzz", title: L("None of your channels are live."))
                        } else {
                            VStack(alignment: .leading, spacing: 14) {
                                SectionHeader(L("Live now"), systemImage: "dot.radiowaves.left.and.right")
                                LazyVGrid(columns: columns, alignment: .leading, spacing: 22) {
                                    ForEach(live, id: \.slug) { channel in
                                        LiveLink(slug: channel.slug) {
                                            ChannelLiveCard(channel: channel)
                                        }
                                    }
                                }
                            }
                        }
                        if !offline.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                SectionHeader(L("Offline"), systemImage: "moon.zzz.fill")
                                ForEach(offline, id: \.slug) { channel in
                                    NavigationLink(value: Route.channel(channel.slug)) {
                                        ChannelRow(
                                            name: channel.name,
                                            avatar: channel.user?.avatar,
                                            verified: channel.isVerified,
                                            subtitle: channel.followersCount.map { L("%@ followers", Fmt.count($0.value)) }
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .contextMenu { channelMenu(channel.slug) }
                                    Divider().opacity(0.4)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 90)
            }
            .refreshable {
                // Connecté : la liste du compte Kick est relue d'abord.
                await follows.syncFromKick()
                await model.load(follows.slugs)
            }
            .pageBackground()
            .toolbar(.hidden, for: .navigationBar)
            .kickRoutes()
            .task(id: follows.slugs) { await model.load(follows.slugs) }
        }
        .themedTabBar()
    }
}
