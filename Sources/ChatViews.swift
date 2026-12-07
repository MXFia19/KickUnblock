import SwiftUI
import UIKit

/// Chat d'un direct ou d'une VOD. `overlay` : posé sur la vidéo (paysage),
/// sans en-tête ni menus.
struct ChatView: View {
    @ObservedObject var model: ChatModel
    var overlay = false
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var account = Account.shared
    @State private var atBottom = true
    @State private var showLogin = false

    /// Chat d'un direct où l'on peut écrire (pas une relecture).
    private var writable: Bool { model.chatroomId != nil && model.status != .replay && model.status != .idle }
    private var canWrite: Bool { writable && account.signedIn }

    var body: some View {
        VStack(spacing: 0) {
            if !overlay {
                header
                Divider().opacity(0.5)
                extras
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: overlay ? 3 : 6) {
                        if model.lines.isEmpty && !overlay {
                            Text(model.error ?? placeholder)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(.top, 6)
                        }
                        ForEach(model.lines) { line in
                            ChatRow(
                                line: line,
                                timestamps: settings.chatTimestamps && !overlay,
                                fontSize: overlay ? max(11, settings.chatFontSize - 2) : settings.chatFontSize,
                                shadow: overlay
                            )
                            .id(line.id)
                            .contextMenu { menu(line) }
                        }
                        Color.clear
                            .frame(height: 1)
                            .id("bottom")
                            .onAppear {
                                atBottom = true
                                model.following = true
                            }
                            .onDisappear {
                                atBottom = false
                                model.following = false
                            }
                    }
                    .padding(.horizontal, overlay ? 8 : 12)
                    .padding(.vertical, 8)
                }
                .scrollIndicators(.hidden)
                .onChange(of: model.lines.last?.id) { _ in
                    guard atBottom else { return }
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
                .overlay(alignment: .bottom) {
                    if !atBottom && !overlay && !model.lines.isEmpty {
                        Button {
                            withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
                        } label: {
                            Label(L("Latest messages"), systemImage: "arrow.down")
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(Theme.accent, in: Capsule())
                                .foregroundColor(Theme.onAccent)
                                .shadow(color: .black.opacity(0.4), radius: 8, y: 2)
                        }
                        .padding(.bottom, 10)
                    }
                }
            }
            if !overlay && canWrite {
                ChatInputBar(model: model)
            }
        }
        .sheet(isPresented: $showLogin) {
            LoginView()
        }
    }

    /// Message épinglé et sondage, au-dessus des messages.
    @ViewBuilder
    private var extras: some View {
        let pinned = model.pinned.flatMap { item -> KPinned? in (item.finish ?? .distantFuture) > Date() ? item : nil }
        if pinned != nil || model.poll != nil {
            VStack(spacing: 8) {
                if let pinned {
                    PinnedBanner(pinned: pinned, fontSize: settings.chatFontSize)
                }
                if let poll = model.poll {
                    PollCard(model: model, poll: poll, canVote: account.signedIn)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
    }

    private var placeholder: String {
        switch model.status {
        case .replay: return L("Chat replay follows the video.")
        default: return L("Waiting for messages…")
        }
    }

    private var header: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(statusColor)
                .frame(width: 7, height: 7)
            Text(statusText)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer()
            if writable && !account.signedIn {
                Button {
                    showLogin = true
                } label: {
                    Label(L("Sign in to chat"), systemImage: "person.crop.circle.badge.plus")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(Theme.accent)
                }
                .buttonStyle(.plain)
            }
            if !settings.blockedUsers.isEmpty || !settings.blockedWords.isEmpty {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(L("Filters on"))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
    }

    private var statusText: String {
        switch model.status {
        case .realtime: return L("Live chat")
        case .polling: return L("Refreshed every 3 s")
        case .replay: return L("Chat replay")
        case .connecting, .idle: return L("Connecting…")
        }
    }

    private var statusColor: Color {
        switch model.status {
        case .realtime: return Theme.accent
        case .polling: return .orange
        case .replay: return .blue
        case .connecting, .idle: return .gray
        }
    }

    @ViewBuilder
    private func menu(_ line: ChatLine) -> some View {
        if !overlay && !line.system {
            if canWrite {
                Button {
                    model.replyTo = line
                } label: {
                    Label(L("Reply"), systemImage: "arrowshape.turn.up.left")
                }
            }
            Button {
                UIPasteboard.general.string = ChatToken.plain(line.text)
            } label: {
                Label(L("Copy message"), systemImage: "doc.on.doc")
            }
            Button(role: .destructive) {
                settings.block(user: line.user)
                model.applyFilters()
            } label: {
                Label(L("Hide messages from %@", line.user), systemImage: "hand.raised")
            }
        }
    }
}

/// Couleur de pseudo lisible sur fond sombre (les couleurs trop foncées sont éclaircies).
enum NameColor {
    static func color(_ hex: String?) -> Color {
        guard var s = hex?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return Theme.accent }
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return Theme.accent }
        var r = Double((v >> 16) & 0xff) / 255
        var g = Double((v >> 8) & 0xff) / 255
        var b = Double(v & 0xff) / 255
        let luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b
        if luminance < 0.35 {
            let mix = 0.5
            r += (1 - r) * mix
            g += (1 - g) * mix
            b += (1 - b) * mix
        }
        return Color(red: r, green: g, blue: b)
    }
}

/// Badge de chat de Kick → symbole.
struct BadgeIcon: View {
    let type: String
    var size: Double = 13

    private var style: (symbol: String, color: Color)? {
        switch type {
        case "broadcaster": return ("video.fill", Theme.live)
        case "moderator": return ("shield.fill", Color(red: 0.2, green: 0.85, blue: 0.4))
        case "vip": return ("crown.fill", .pink)
        case "og": return ("flame.fill", .orange)
        case "founder": return ("medal.fill", .yellow)
        case "verified": return ("checkmark.seal.fill", .cyan)
        case "staff": return ("wrench.and.screwdriver.fill", .purple)
        case "subscriber": return ("star.fill", .yellow)
        case "sub_gifter": return ("gift.fill", .pink)
        default: return nil
        }
    }

    var body: some View {
        if let style {
            Image(systemName: style.symbol)
                .font(.system(size: size))
                .foregroundColor(style.color)
        }
    }
}

struct ChatRow: View {
    let line: ChatLine
    let timestamps: Bool
    let fontSize: Double
    var shadow = false

    var body: some View {
        if line.system {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "sparkles")
                    .foregroundColor(Theme.accent)
                Text(line.text)
                    .font(.system(size: fontSize - 1, weight: .semibold))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
        } else {
            VStack(alignment: .leading, spacing: 2) {
                if let reply = line.reply {
                    Label {
                        Text("@\(reply.username): \(ChatToken.plain(reply.content))")
                            .lineLimit(1)
                    } icon: {
                        Image(systemName: "arrowshape.turn.up.left.fill")
                    }
                    .font(.system(size: max(10, fontSize - 3)))
                    .foregroundStyle(.secondary)
                }
                FlowLayout(spacing: 4) {
                    if timestamps {
                        Text(Fmt.time(line.date))
                            .font(.system(size: max(10, fontSize - 3)).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    ForEach(Array(line.badges.enumerated()), id: \.offset) { _, badge in
                        BadgeIcon(type: badge, size: fontSize - 2)
                    }
                    Text(line.user + ":")
                        .font(.system(size: fontSize, weight: .bold))
                        .foregroundColor(NameColor.color(line.color))
                    ForEach(Array(line.tokens.enumerated()), id: \.offset) { _, token in
                        switch token {
                        case .text(let word):
                            Text(word).font(.system(size: fontSize))
                        case .emote(let url, let name, let ratio):
                            EmoteImage(url: url)
                                .frame(width: (fontSize + 10) * ratio, height: fontSize + 10)
                                .accessibilityLabel(name)
                        }
                    }
                }
            }
            .shadow(color: shadow ? .black.opacity(0.9) : .clear, radius: 2, x: 0, y: 1)
        }
    }
}
