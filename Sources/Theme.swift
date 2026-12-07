import SwiftUI

/// Couleurs et polices de l'interface (accent et fond choisis dans les réglages).
enum Theme {
    static var accent: Color { Settings.shared.accent.color }
    static var onAccent: Color { Settings.shared.accent.onColor }
    static let live = Color(red: 0.95, green: 0.18, blue: 0.24)

    private static var black: Bool { Settings.shared.background == .black }
    static var background: Color { black ? .black : Color(red: 0.055, green: 0.06, blue: 0.068) }
    static var surface: Color { black ? Color(white: 0.055) : Color(red: 0.085, green: 0.092, blue: 0.105) }
    static var card: Color { black ? Color(white: 0.085) : Color(red: 0.115, green: 0.124, blue: 0.14) }
    static var stroke: Color { Color.white.opacity(black ? 0.09 : 0.06) }

    static let radius: CGFloat = 16

    static func display(_ size: CGFloat) -> Font { .system(size: size, weight: .heavy, design: .rounded) }
    static let section = Font.system(size: 20, weight: .bold, design: .rounded)
    static let cardTitle = Font.system(size: 15, weight: .semibold)
}

// MARK: - Fonds et cartes

extension View {
    /// Fond de page.
    func pageBackground() -> some View {
        background(Theme.background.ignoresSafeArea())
    }

    /// Carte arrondie sur le fond.
    func card(padding: CGFloat = 14, radius: CGFloat = Theme.radius) -> some View {
        self
            .padding(padding)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Theme.stroke, lineWidth: 1))
    }

    /// Barre d'onglets aux couleurs du thème.
    func themedTabBar() -> some View {
        self
            .toolbarBackground(Theme.surface, for: .tabBar)
            .toolbarBackground(.visible, for: .tabBar)
    }
}

/// Logo de l'app (comme son icône) : bouton lecture sur un carré à l'accent.
struct AppMark: View {
    var size: CGFloat = 30

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            .fill(LinearGradient(colors: [Theme.accent, Theme.accent.opacity(0.7)], startPoint: .top, endPoint: .bottom))
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: "play.fill")
                    .font(.system(size: size * 0.45, weight: .black))
                    .foregroundColor(.white)
                    .offset(x: size * 0.03)
            }
    }
}

/// « KickUnblock », avec le logo.
struct Wordmark: View {
    var body: some View {
        HStack(spacing: 9) {
            AppMark(size: 30)
            (Text("Kick").foregroundColor(Theme.accent) + Text("Unblock").foregroundColor(.white))
                .font(.system(size: 22, weight: .heavy, design: .rounded))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("KickUnblock")
    }
}

/// En-tête des écrans principaux : grand titre et boutons ronds.
struct ScreenHeader<Trailing: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Theme.display(32))
                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            HStack(spacing: 10) { trailing() }
        }
        .padding(.top, 6)
    }
}

extension ScreenHeader where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = { EmptyView() }
    }
}

/// Bouton rond (recherche, multi-live…).
struct CircleIcon: View {
    let systemImage: String
    var tint: Color = .primary
    var badge: Int = 0

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 16, weight: .semibold))
            .foregroundColor(tint)
            .frame(width: 40, height: 40)
            .background(Theme.card, in: Circle())
            .overlay(Circle().stroke(Theme.stroke, lineWidth: 1))
            .overlay(alignment: .topTrailing) {
                if badge > 0 {
                    Text("\(badge)")
                        .font(.caption2.weight(.bold))
                        .foregroundColor(Theme.onAccent)
                        .frame(minWidth: 17, minHeight: 17)
                        .background(Theme.accent, in: Circle())
                        .offset(x: 3, y: -3)
                }
            }
    }
}

/// Titre d'une rangée, avec un lien « Tout voir » facultatif.
struct SectionHeader: View {
    let title: String
    var systemImage: String?
    var destination: Route?

    init(_ title: String, systemImage: String? = nil, destination: Route? = nil) {
        self.title = title
        self.systemImage = systemImage
        self.destination = destination
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(Theme.accent)
            }
            Text(title).font(Theme.section)
            Spacer()
            if let destination {
                NavigationLink(value: destination) {
                    HStack(spacing: 3) {
                        Text(L("See all"))
                        Image(systemName: "chevron.right").font(.caption.weight(.bold))
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(Theme.accent)
                }
            }
        }
    }
}

/// Pastille à choisir (langues, tris).
struct Chip: View {
    let title: String
    var systemImage: String?
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title)
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(selected ? Theme.accent : Theme.card, in: Capsule())
            .overlay(Capsule().stroke(selected ? Color.clear : Theme.stroke, lineWidth: 1))
            .foregroundColor(selected ? Theme.onAccent : .primary)
        }
        .buttonStyle(.plain)
    }
}

/// Bouton d'un menu, en pastille (tris, autres langues).
struct MenuPill: View {
    let title: String
    var systemImage: String?

    var body: some View {
        HStack(spacing: 6) {
            if let systemImage { Image(systemName: systemImage) }
            Text(title)
            Image(systemName: "chevron.down").font(.caption2.weight(.bold))
        }
        .font(.subheadline.weight(.semibold))
        .foregroundColor(.primary)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Theme.card, in: Capsule())
        .overlay(Capsule().stroke(Theme.stroke, lineWidth: 1))
    }
}

/// Petite étiquette d'information (catégorie, langue, spectateurs).
struct InfoPill: View {
    let text: String
    var systemImage: String?

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage) }
            Text(text).lineLimit(1)
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Theme.card, in: Capsule())
        .overlay(Capsule().stroke(Theme.stroke, lineWidth: 1))
    }
}

/// Bouton principal (Suivre…).
struct PillButtonStyle: ButtonStyle {
    var filled = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.bold))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(filled ? Theme.accent : Theme.card, in: Capsule())
            .overlay(Capsule().stroke(filled ? Color.clear : Theme.stroke, lineWidth: 1))
            .foregroundColor(filled ? Theme.onAccent : .primary)
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

// MARK: - Images

struct Thumb: View {
    let url: URL?
    var radius: CGFloat = 12

    var body: some View {
        Rectangle()
            .fill(Theme.card)
            .overlay {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        Image(systemName: "play.rectangle")
                            .font(.title2)
                            .foregroundColor(.white.opacity(0.12))
                    }
                }
            }
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

struct Avatar: View {
    let url: URL?
    var size: CGFloat = 36
    var live = false

    var body: some View {
        AsyncImage(url: url) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                Circle()
                    .fill(Theme.card)
                    .overlay {
                        Image(systemName: "person.fill")
                            .font(.system(size: size * 0.4))
                            .foregroundColor(.white.opacity(0.2))
                    }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .padding(live ? 2.5 : 0)
        .overlay {
            if live { Circle().stroke(Theme.live, lineWidth: 2.5) }
        }
    }
}

// MARK: - Étiquettes

struct LiveBadge: View {
    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(.white).frame(width: 5, height: 5)
            Text(L("LIVE"))
        }
        .font(.caption2.weight(.heavy))
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(Theme.live, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .foregroundColor(.white)
    }
}

/// Étiquette sombre posée sur une image (spectateurs, durée).
struct OverlayTag: View {
    let text: String
    var systemImage: String?

    var body: some View {
        HStack(spacing: 3) {
            if let systemImage { Image(systemName: systemImage) }
            Text(text)
        }
        .font(.caption2.weight(.bold).monospacedDigit())
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .foregroundColor(.white)
    }
}

/// Barre d'avancement d'une VOD commencée, au bas d'une miniature.
struct ProgressStrip: View {
    let fraction: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle().fill(.black.opacity(0.5))
                Rectangle().fill(Theme.accent).frame(width: geo.size.width * max(0, min(1, fraction)))
            }
        }
        .frame(height: 4)
    }
}

// MARK: - États

struct ErrorView: View {
    let message: String
    var retry: (() -> Void)?

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 30, weight: .semibold))
                .foregroundColor(Theme.accent)
            Text(message)
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            if let retry {
                Button(L("Retry"), action: retry)
                    .buttonStyle(PillButtonStyle())
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
        .padding(.horizontal, 20)
    }
}

struct EmptyState: View {
    let systemImage: String
    let title: String
    var message: String?

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 34, weight: .semibold))
                .foregroundColor(Theme.accent)
                .frame(width: 72, height: 72)
                .background(Theme.accent.opacity(0.12), in: Circle())
            Text(title)
                .font(.headline)
                .multilineTextAlignment(.center)
            if let message {
                Text(message)
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
        .padding(.horizontal, 24)
    }
}

/// Carte vide pendant le chargement.
struct SkeletonCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Theme.card)
                .aspectRatio(16 / 9, contentMode: .fit)
            HStack(spacing: 10) {
                Circle().fill(Theme.card).frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 6) {
                    RoundedRectangle(cornerRadius: 4).fill(Theme.card).frame(height: 12)
                    RoundedRectangle(cornerRadius: 4).fill(Theme.card).frame(width: 120, height: 10)
                }
            }
        }
    }
}
