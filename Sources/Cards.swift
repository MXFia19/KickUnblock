import SwiftUI

// MARK: - Directs

/// Carte d'un direct (grilles) : miniature, puis chaîne, titre, catégorie.
struct LiveCard: View {
    let live: KLive
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Thumb(url: live.thumbnail?.best)
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay(alignment: .topLeading) {
                    HStack(spacing: 6) {
                        LiveBadge()
                        OverlayTag(text: Fmt.count(live.viewerCount), systemImage: "eye.fill")
                        if live.isMature == true { OverlayTag(text: "18+") }
                    }
                    .padding(8)
                }
                .overlay(alignment: .bottomTrailing) {
                    if let uptime = Fmt.uptime(live.started) {
                        OverlayTag(text: uptime).padding(8)
                    }
                }
            HStack(alignment: .top, spacing: 10) {
                Avatar(url: live.avatar, size: 38)
                VStack(alignment: .leading, spacing: 3) {
                    Text(live.title(translated: settings.translateTitles))
                        .font(Theme.cardTitle)
                        .lineLimit(2)
                    Text(live.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(Theme.accent)
                        .lineLimit(1)
                    Text(Fmt.joined([live.category?.name, live.language]))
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

/// Grande carte de la une (accueil) : image pleine, texte posé dessus.
struct FeaturedCard: View {
    let live: KLive
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        Thumb(url: live.thumbnail?.best, radius: 20)
            .overlay {
                LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .overlay(alignment: .topLeading) {
                HStack(spacing: 6) {
                    LiveBadge()
                    OverlayTag(text: Fmt.count(live.viewerCount), systemImage: "eye.fill")
                }
                .padding(12)
            }
            .overlay(alignment: .bottomLeading) {
                HStack(spacing: 10) {
                    Avatar(url: live.avatar, size: 42, live: true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(live.name)
                            .font(.headline)
                        Text(live.title(translated: settings.translateTitles))
                            .font(.subheadline)
                            .lineLimit(1)
                            .foregroundColor(.white.opacity(0.85))
                        if let category = live.category?.name {
                            Text(category)
                                .font(.caption.weight(.semibold))
                                .foregroundColor(Theme.accent)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
            }
            .foregroundColor(.white)
            .contentShape(Rectangle())
    }
}

/// Carte étroite d'une rangée horizontale (chaînes suivies en direct).
struct LiveTile: View {
    let slug: String
    let name: String
    let title: String?
    let avatar: URL?
    let thumbnail: URL?
    let viewers: Int?
    let category: String?
    var width: CGFloat = 250

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Thumb(url: thumbnail)
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay(alignment: .topLeading) {
                    HStack(spacing: 6) {
                        LiveBadge()
                        if let viewers { OverlayTag(text: Fmt.count(viewers), systemImage: "eye.fill") }
                    }
                    .padding(7)
                }
            HStack(spacing: 8) {
                Avatar(url: avatar, size: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name)
                        .font(.subheadline.weight(.bold))
                        .lineLimit(1)
                    Text(Fmt.joined([category, title]))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .frame(width: width)
        .contentShape(Rectangle())
    }
}

/// Direct cliquable : ouvre le lecteur ; appui long : menu de la chaîne.
struct LiveLink<Content: View>: View {
    let slug: String
    @ViewBuilder let label: () -> Content

    var body: some View {
        NavigationLink(value: Route.live(slug)) {
            label()
        }
        .buttonStyle(.plain)
        .contextMenu { channelMenu(slug) }
    }
}

// MARK: - Chaînes et catégories

/// Chaîne ronde d'une rangée (vues récemment).
struct ChannelBubble: View {
    let name: String
    let avatar: URL?
    var live = false

    var body: some View {
        VStack(spacing: 7) {
            Avatar(url: avatar, size: 62, live: live)
            Text(name)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .frame(width: 74)
        }
    }
}

/// Affiche d'une catégorie.
struct CategoryPoster: View {
    let category: KCategory

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Thumb(url: category.banner?.best, radius: 12)
                .aspectRatio(3 / 4, contentMode: .fit)
                .overlay(alignment: .topLeading) {
                    if let icon = category.category?.icon, !icon.isEmpty {
                        Text(icon)
                            .font(.caption)
                            .padding(5)
                            .background(.black.opacity(0.55), in: Circle())
                            .padding(6)
                    }
                }
            Text(category.name)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
            if let viewers = category.viewers {
                HStack(spacing: 4) {
                    Circle().fill(Theme.live).frame(width: 6, height: 6)
                    Text(L("%@ watching", Fmt.count(viewers)))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
    }
}

/// Ligne d'une chaîne (recherche, suivis hors ligne).
struct ChannelRow: View {
    let name: String
    let avatar: URL?
    var verified = false
    var subtitle: String?
    var live = false

    var body: some View {
        HStack(spacing: 12) {
            Avatar(url: avatar, size: 46, live: live)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(name).font(.body.weight(.semibold))
                    if verified {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.caption)
                            .foregroundColor(Theme.accent)
                    }
                }
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if live { LiveBadge() }
            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}

// MARK: - VODs et clips

/// VOD en ligne : miniature (durée, avancement), titre, date, vues.
struct VodRow: View {
    let vod: KVod
    var channelName: String?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Thumb(url: vod.thumbnail?.best, radius: 10)
                .aspectRatio(16 / 9, contentMode: .fit)
                .frame(width: 156)
                .overlay(alignment: .bottomTrailing) {
                    if vod.seconds > 0 {
                        OverlayTag(text: Fmt.clock(Int(vod.seconds))).padding(5)
                    }
                }
                .overlay(alignment: .bottom) {
                    if let fraction = VodProgress.fraction(vod) {
                        ProgressStrip(fraction: fraction)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            VStack(alignment: .leading, spacing: 4) {
                Text(vod.sessionTitle ?? "VOD")
                    .font(Theme.cardTitle)
                    .lineLimit(2)
                if let channelName {
                    Text(channelName)
                        .font(.caption.weight(.semibold))
                        .foregroundColor(Theme.accent)
                }
                Text(Fmt.joined([Fmt.relative(vod.started), vod.video?.views.map { L("%@ views", Fmt.count($0)) }]))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let category = vod.category?.name {
                    Text(category)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

/// Carte d'un clip (grilles).
struct ClipCard: View {
    let clip: KClip
    var showChannel = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Thumb(url: clip.thumbnail, radius: 12)
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay(alignment: .bottomTrailing) {
                    if let seconds = clip.duration, seconds > 0 {
                        OverlayTag(text: Fmt.clock(seconds)).padding(6)
                    }
                }
                .overlay(alignment: .topLeading) {
                    if let views = clip.views {
                        OverlayTag(text: Fmt.count(views), systemImage: "play.fill").padding(6)
                    }
                }
            Text(clip.title ?? L("Clip"))
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
            Text(Fmt.joined([showChannel ? clip.channel?.username : nil, Fmt.relative(clip.created)]))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .contentShape(Rectangle())
    }
}
