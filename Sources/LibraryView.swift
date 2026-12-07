import SwiftUI

/// Bibliothèque : VODs à reprendre, clips enregistrés, chaînes vues, multi-live.
struct LibraryView: View {
    @ObservedObject private var continueWatching = ContinueWatching.shared
    @ObservedObject private var savedClips = SavedClips.shared
    @ObservedObject private var history = History.shared
    @ObservedObject private var multi = MultiView.shared
    @State private var showMulti = false

    private var empty: Bool {
        continueWatching.items.isEmpty && savedClips.clips.isEmpty && history.channels.isEmpty
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    ScreenHeader(title: L("Library"))
                    if empty {
                        EmptyState(
                            systemImage: "books.vertical",
                            title: L("Your library is empty."),
                            message: L("VODs you start, clips you save and channels you watch show up here.")
                        )
                    }
                    if !continueWatching.items.isEmpty { continueSection }
                    if !savedClips.clips.isEmpty { clipsSection }
                    if !history.channels.isEmpty { recentSection }
                    multiCard
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 90)
            }
            .pageBackground()
            .toolbar(.hidden, for: .navigationBar)
            .kickRoutes()
        }
        .themedTabBar()
        .fullScreenCover(isPresented: $showMulti) {
            MultiViewScreen()
        }
    }

    private func clearButton(_ action: @escaping () -> Void) -> some View {
        Button(L("Clear"), action: action)
            .font(.subheadline.weight(.semibold))
            .foregroundColor(Theme.accent)
    }

    private var continueSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(L("Continue watching"), systemImage: "play.circle.fill")
                clearButton { continueWatching.clear() }
            }
            ForEach(continueWatching.items) { item in
                NavigationLink(value: Route.vod(item.vod, item.channel)) {
                    VodRow(vod: item.vod, channelName: item.channel.name)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button(role: .destructive) {
                        continueWatching.remove(item.id)
                    } label: {
                        Label(L("Remove"), systemImage: "trash")
                    }
                }
            }
        }
    }

    private var clipsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(L("Saved clips"), systemImage: "bookmark.fill", destination: .savedClips)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(savedClips.clips.prefix(10)) { clip in
                        NavigationLink(value: Route.clip(clip)) {
                            ClipCard(clip: clip, showChannel: true).frame(width: 220)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button(role: .destructive) {
                                savedClips.toggle(clip)
                            } label: {
                                Label(L("Remove from saved clips"), systemImage: "bookmark.slash")
                            }
                        }
                    }
                }
            }
        }
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(L("Recently watched"), systemImage: "clock.fill")
                clearButton { history.clear() }
            }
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

    private var multiCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "rectangle.grid.2x2.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(Theme.accent)
                    .frame(width: 40, height: 40)
                    .background(Theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("Multi-view")).font(.headline)
                    Text(L("Up to 4 lives at once. Add them with a long press on a live."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            if !multi.slugs.isEmpty {
                Button {
                    showMulti = true
                } label: {
                    Label(L("Open (%d)", multi.slugs.count), systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PillButtonStyle())
            }
        }
        .card()
    }
}

/// Tous les clips enregistrés.
struct SavedClipsView: View {
    @ObservedObject private var saved = SavedClips.shared
    private let columns = [GridItem(.adaptive(minimum: 160), spacing: 12)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if saved.clips.isEmpty {
                    EmptyState(
                        systemImage: "bookmark",
                        title: L("No saved clips."),
                        message: L("Tap the bookmark on a clip to keep it here.")
                    )
                }
                LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
                    ForEach(saved.clips) { clip in
                        NavigationLink(value: Route.clip(clip)) {
                            ClipCard(clip: clip, showChannel: true)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button(role: .destructive) {
                                saved.toggle(clip)
                            } label: {
                                Label(L("Remove from saved clips"), systemImage: "bookmark.slash")
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 90)
        }
        .pageBackground()
        .navigationTitle(L("Saved clips"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
