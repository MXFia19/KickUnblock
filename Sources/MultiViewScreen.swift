import AVKit
import SwiftUI

/// Une tuile du multi-live : son direct, en 720p au plus, son coupé sauf
/// pour la tuile choisie.
@MainActor
final class TileModel: ObservableObject {
    @Published private(set) var player: AVPlayer?
    @Published private(set) var name = ""
    @Published private(set) var avatar: URL?
    @Published private(set) var viewers: Int?
    @Published private(set) var error: String?

    func start(_ slug: String, audible: Bool) async {
        guard player == nil else { return }
        do {
            let c = try await KickAPI.channel(slug)
            name = c.name
            avatar = c.user?.avatar
            viewers = c.livestream?.viewerCount
            guard c.isLive, let text = c.playbackUrl, let url = URL(string: text) else {
                error = L("Offline")
                return
            }
            let p = makePlayer(url, maxHeight: 720)
            p.isMuted = !audible
            player = p
            p.play()
        } catch {
            self.error = KickAPI.message(error)
        }
    }

    func setAudible(_ on: Bool) {
        player?.isMuted = !on
    }

    func stop() {
        player?.pause()
        player = nil
    }
}

struct MultiTile: View {
    let slug: String
    let audible: Bool
    let onSelect: () -> Void
    let onRemove: () -> Void
    @StateObject private var model = TileModel()

    var body: some View {
        ZStack {
            Color.black
            if let player = model.player {
                VideoPlayerView(player: player, controls: false)
                    .allowsHitTesting(false)
            } else if let error = model.error {
                VStack(spacing: 8) {
                    Image(systemName: "moon.zzz.fill").font(.title3)
                    Text(error).font(.caption)
                }
                .foregroundStyle(.secondary)
            } else {
                ProgressView().tint(.white)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .overlay(alignment: .topLeading) {
            HStack(spacing: 6) {
                Avatar(url: model.avatar, size: 20)
                Text(model.name.isEmpty ? slug : model.name).lineLimit(1)
                if let viewers = model.viewers, model.player != nil {
                    Text("· \(Fmt.count(viewers))").foregroundColor(.white.opacity(0.75))
                }
            }
            .font(.caption.weight(.bold))
            .padding(.leading, 3)
            .padding(.trailing, 9)
            .padding(.vertical, 3)
            .background(.black.opacity(0.6), in: Capsule())
            .foregroundColor(.white)
            .padding(8)
        }
        .overlay(alignment: .bottomLeading) {
            Image(systemName: audible ? "speaker.wave.2.fill" : "speaker.slash.fill")
                .font(.caption.weight(.bold))
                .foregroundColor(audible ? Theme.onAccent : .white)
                .frame(width: 28, height: 28)
                .background(audible ? Theme.accent : Color.black.opacity(0.6), in: Circle())
                .padding(8)
        }
        .overlay(alignment: .topTrailing) {
            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.heavy))
                    .foregroundColor(.white)
                    .frame(width: 28, height: 28)
                    .background(.black.opacity(0.6), in: Circle())
            }
            .padding(8)
            .accessibilityLabel(L("Remove from multi-view"))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(audible ? Theme.accent : Color.white.opacity(0.08), lineWidth: audible ? 2.5 : 1)
        }
        .task { await model.start(slug, audible: audible) }
        .onChange(of: audible) { on in model.setAudible(on) }
        .onDisappear { model.stop() }
    }
}

/// Jusqu'à 4 directs à la fois ; toucher un direct pour l'entendre.
struct MultiViewScreen: View {
    @ObservedObject private var multi = MultiView.shared
    @Environment(\.dismiss) private var dismiss
    @State private var audio: String?

    var body: some View {
        GeometryReader { geo in
            let slugs = multi.slugs
            let landscape = geo.size.width > geo.size.height
            let columns = slugs.count <= 1 ? 1 : (slugs.count == 2 && !landscape ? 1 : 2)
            let rows = stride(from: 0, to: slugs.count, by: columns).map { Array(slugs[$0..<min($0 + columns, slugs.count)]) }
            VStack(spacing: 6) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 6) {
                        ForEach(row, id: \.self) { slug in
                            MultiTile(
                                slug: slug,
                                audible: audio == slug,
                                onSelect: { audio = slug },
                                onRemove: {
                                    multi.toggle(slug)
                                    if audio == slug { audio = multi.slugs.first }
                                }
                            )
                        }
                    }
                }
            }
            .padding(6)
        }
        .background(Color.black.ignoresSafeArea())
        .safeAreaInset(edge: .top) {
            HStack(spacing: 10) {
                AppMark(size: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(L("Multi-view")) · \(multi.slugs.count)/\(MultiView.limit)")
                        .font(.subheadline.weight(.bold))
                    Text(L("Tap a stream to hear it."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    multi.clear()
                } label: {
                    CircleIcon(systemImage: "trash")
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("Clear"))
                Button {
                    dismiss()
                } label: {
                    CircleIcon(systemImage: "xmark")
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("Close"))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
        .preferredColorScheme(.dark)
        .onAppear {
            if audio == nil { audio = multi.slugs.first }
        }
        .onChange(of: multi.slugs) { slugs in
            if slugs.isEmpty { dismiss() }
        }
    }
}
