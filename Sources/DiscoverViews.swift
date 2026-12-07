import SwiftUI

// MARK: - Événements

@MainActor
final class EventsModel: ObservableObject {
    @Published private(set) var events: [KEvent] = []
    @Published private(set) var error: String?
    @Published private(set) var loading = false

    func load() async {
        loading = true
        defer { loading = false }
        do {
            events = try await KickAPI.events()
            error = nil
        } catch {
            self.error = KickAPI.message(error)
        }
    }
}

/// Carte d'un événement : image, titre, catégorie et date.
struct EventCard: View {
    let event: KEvent

    private var detail: String? {
        if event.isLive {
            return event.numLivestreams.map { L("%d live channels", $0) }
        }
        if event.isUpcoming {
            return event.started.map { L("Starts %@", Fmt.dateTime($0)) }
        }
        return Fmt.relative(event.ends ?? event.started)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Thumb(url: event.image)
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay(alignment: .topLeading) {
                    HStack(spacing: 6) {
                        if event.isLive { LiveBadge() }
                        if let views = event.viewCount, views > 0 {
                            OverlayTag(text: Fmt.count(views), systemImage: "eye.fill")
                        }
                    }
                    .padding(8)
                }
            Text(event.title ?? "")
                .font(Theme.cardTitle)
                .lineLimit(2)
            Text(Fmt.joined([event.category?.name, detail]))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .contentShape(Rectangle())
    }
}

/// Événements de Kick : en cours, à venir, terminés.
struct EventsView: View {
    @StateObject private var model = EventsModel()
    private let columns = [GridItem(.adaptive(minimum: 300), spacing: 16)]

    private var live: [KEvent] {
        model.events.filter(\.isLive).sorted { ($0.viewCount ?? 0) > ($1.viewCount ?? 0) }
    }

    private var upcoming: [KEvent] {
        model.events.filter(\.isUpcoming).sorted { ($0.started ?? .distantFuture) < ($1.started ?? .distantFuture) }
    }

    private var past: [KEvent] {
        let list = model.events.filter { !$0.isLive && !$0.isUpcoming }
        return Array(list.sorted { ($0.ends ?? $0.started ?? .distantPast) > ($1.ends ?? $1.started ?? .distantPast) }.prefix(12))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if let error = model.error, model.events.isEmpty {
                    ErrorView(message: error) { Task { await model.load() } }
                } else if model.loading && model.events.isEmpty {
                    SkeletonCard()
                    SkeletonCard()
                } else if model.events.isEmpty {
                    EmptyState(systemImage: "trophy", title: L("No events right now."))
                }
                section(L("Live now"), systemImage: "dot.radiowaves.left.and.right", events: live)
                section(L("Upcoming"), systemImage: "calendar", events: upcoming)
                section(L("Recently ended"), systemImage: "clock.fill", events: past)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 90)
        }
        .refreshable { await model.load() }
        .pageBackground()
        .navigationTitle(L("Events"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if model.events.isEmpty { await model.load() }
        }
    }

    @ViewBuilder
    private func section(_ title: String, systemImage: String, events: [KEvent]) -> some View {
        if !events.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(title, systemImage: systemImage)
                LazyVGrid(columns: columns, alignment: .leading, spacing: 22) {
                    ForEach(events) { event in
                        NavigationLink(value: Route.event(event)) {
                            EventCard(event: event)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

/// Chaîne en direct d'un événement.
struct EventStreamCard: View {
    let stream: KEventStream

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Thumb(url: stream.livestream?.thumbnail?.best)
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay(alignment: .topLeading) {
                    HStack(spacing: 6) {
                        LiveBadge()
                        if let viewers = stream.livestream?.viewCount {
                            OverlayTag(text: Fmt.count(viewers), systemImage: "eye.fill")
                        }
                        if stream.livestream?.isMature == true { OverlayTag(text: "18+") }
                    }
                    .padding(8)
                }
            HStack(alignment: .top, spacing: 10) {
                Avatar(url: stream.avatar, size: 38)
                VStack(alignment: .leading, spacing: 3) {
                    Text(stream.livestream?.title ?? "")
                        .font(Theme.cardTitle)
                        .lineLimit(2)
                    Text(stream.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(Theme.accent)
                        .lineLimit(1)
                    if let language = stream.livestream?.language {
                        Text(LiveLanguages.name(language))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .contentShape(Rectangle())
    }
}

/// Un événement : présentation, organisateur et chaînes en direct.
struct EventView: View {
    let event: KEvent
    @ObservedObject private var settings = Settings.shared
    @State private var streams: [KEventStream] = []
    @State private var loading = true
    @State private var error: String?
    private let columns = [GridItem(.adaptive(minimum: 300), spacing: 16)]

    private var shown: [KEventStream] {
        streams
            .filter { !(settings.hideMature && $0.livestream?.isMature == true) }
            .sorted { ($0.livestream?.viewCount ?? 0) > ($1.livestream?.viewCount ?? 0) }
    }

    private var dates: String {
        let start = Fmt.dateTime(event.started)
        let end = Fmt.dateTime(event.ends)
        if start.isEmpty { return end }
        return end.isEmpty ? start : "\(start) – \(end)"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Thumb(url: event.banner, radius: 16)
                    .aspectRatio(16 / 9, contentMode: .fit)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        if event.isLive { LiveBadge() }
                        if let category = event.category {
                            NavigationLink(value: Route.category(category)) {
                                InfoPill(text: category.name, systemImage: "gamecontroller.fill")
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Text(event.title ?? "")
                        .font(Theme.display(26))
                    if !dates.isEmpty {
                        Text(dates)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                if let slug = event.organiserSlug {
                    NavigationLink(value: Route.channel(slug)) {
                        ChannelRow(
                            name: event.organiserName ?? slug,
                            avatar: event.organiserAvatar,
                            verified: event.organiser?.channel?.verified ?? false,
                            subtitle: L("Organiser")
                        )
                        .card(padding: 10)
                    }
                    .buttonStyle(.plain)
                }
                if let text = event.description?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                    Text(text)
                        .font(.subheadline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card()
                }
                SectionHeader(L("Live channels"), systemImage: "dot.radiowaves.left.and.right")
                if loading && streams.isEmpty {
                    ProgressView().frame(maxWidth: .infinity).padding()
                } else if let error, streams.isEmpty {
                    ErrorView(message: error) { Task { await load() } }
                } else if shown.isEmpty {
                    EmptyState(
                        systemImage: "tv",
                        title: event.isUpcoming ? L("The event has not started yet.") : L("No channel is live in this event right now.")
                    )
                }
                LazyVGrid(columns: columns, alignment: .leading, spacing: 22) {
                    ForEach(shown) { stream in
                        LiveLink(slug: stream.channel.slug) {
                            EventStreamCard(stream: stream)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 90)
        }
        .refreshable { await load() }
        .pageBackground()
        .navigationTitle(event.title ?? L("Event"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if streams.isEmpty { await load() }
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            streams = try await KickAPI.eventStreams(event.id)
            error = nil
        } catch {
            self.error = KickAPI.message(error)
        }
    }
}

// MARK: - Classement des subs offerts

/// Ligne du classement : rang, chaîne, nombre de subs offerts.
struct LeaderboardRow: View {
    let entry: KLeaderboardEntry

    private var rankColor: Color {
        switch entry.rank ?? 0 {
        case 1: return Color(red: 1, green: 0.78, blue: 0.2)
        case 2: return Color(white: 0.78)
        case 3: return Color(red: 0.85, green: 0.52, blue: 0.28)
        default: return .secondary
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(entry.rank.map { "\($0)" } ?? "–")
                .font(.system(size: 17, weight: .heavy, design: .rounded).monospacedDigit())
                .foregroundColor(rankColor)
                .frame(width: 32)
            Avatar(url: entry.avatar, size: 44, live: entry.isLive == true)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                Text(L("%@ gifted subs", Fmt.count(entry.count)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if entry.isLive == true { LiveBadge() }
            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}

/// Chaînes qui ont reçu le plus de subs offerts (heure, jour, semaine, mois).
struct LeaderboardView: View {
    @State private var period = LeaderboardPeriod.daily
    @State private var entries: [KLeaderboardEntry] = []
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker(L("Period"), selection: $period) {
                    ForEach(LeaderboardPeriod.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                Text(L("Channels that received the most gifted subs, updated live by Kick."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let error, entries.isEmpty {
                    ErrorView(message: error) { Task { await load() } }
                } else if loading && entries.isEmpty {
                    ProgressView().frame(maxWidth: .infinity).padding()
                } else if entries.isEmpty {
                    EmptyState(systemImage: "gift", title: L("No gifted subs for this period."))
                }
                VStack(spacing: 0) {
                    ForEach(entries) { entry in
                        NavigationLink(value: Route.channel(entry.slug)) {
                            LeaderboardRow(entry: entry)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { channelMenu(entry.slug) }
                        if entry.id != entries.last?.id { Divider().opacity(0.4) }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 90)
        }
        .refreshable { await load() }
        .pageBackground()
        .navigationTitle(L("Top gifted subs"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: period) { await load() }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            let list = try await KickAPI.leaderboard(period)
            guard !Task.isCancelled else { return }
            entries = list
            error = nil
        } catch {
            guard !Task.isCancelled else { return }
            entries = []
            self.error = KickAPI.message(error)
        }
    }
}
