import SwiftUI

// MARK: - Écrire dans le chat

/// Barre d'envoi (compte Kick connecté) : réponse en cours, erreur, points
/// de chaîne et champ de texte.
struct ChatInputBar: View {
    @ObservedObject var model: ChatModel
    @State private var text = ""
    @State private var showRewards = false
    @FocusState private var focused: Bool

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let reply = model.replyTo {
                HStack(spacing: 8) {
                    Label {
                        Text(L("Replying to %@", reply.user)).lineLimit(1)
                    } icon: {
                        Image(systemName: "arrowshape.turn.up.left.fill")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Button {
                        model.replyTo = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .accessibilityLabel(L("Cancel reply"))
                }
            }
            if let error = model.actionError {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.orange)
                    Text(error).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button {
                        model.actionError = nil
                    } label: {
                        Image(systemName: "xmark").foregroundStyle(.secondary)
                    }
                    .accessibilityLabel(L("Close"))
                }
                .font(.caption)
            }
            HStack(spacing: 8) {
                if model.slug != nil {
                    Button {
                        showRewards = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "sparkles")
                            Text(model.points.map { Fmt.count($0) } ?? "–")
                                .font(.caption.weight(.bold).monospacedDigit())
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 9)
                        .background(Theme.card, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("Channel points"))
                }
                TextField(L("Send a message"), text: $text)
                    .focused($focused)
                    .submitLabel(.send)
                    .onSubmit(send)
                    .textInputAutocapitalization(.sentences)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Theme.card, in: Capsule())
                Button(action: send) {
                    if model.sending {
                        ProgressView().frame(width: 30, height: 30)
                    } else {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 30))
                            .foregroundColor(trimmed.isEmpty ? .secondary : Theme.accent)
                    }
                }
                .disabled(trimmed.isEmpty || model.sending)
                .accessibilityLabel(L("Send"))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Theme.surface)
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.stroke).frame(height: 1)
        }
        .onChange(of: text) { value in
            // Kick limite un message à 500 caractères.
            if value.count > 500 { text = String(value.prefix(500)) }
        }
        .onChange(of: model.replyTo?.id) { id in
            if id != nil { focused = true }
        }
        .sheet(isPresented: $showRewards) {
            RewardsSheet(model: model)
        }
    }

    private func send() {
        let message = trimmed
        guard !message.isEmpty else { return }
        Task {
            if await model.send(message) {
                text = ""
                focused = true
            }
        }
    }
}

// MARK: - Message épinglé

struct PinnedBanner: View {
    let pinned: KPinned
    let fontSize: Double
    @State private var expanded = false

    var body: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() }
        } label: {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "pin.fill")
                    .font(.caption)
                    .foregroundColor(Theme.accent)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 3) {
                    (Text((pinned.message.sender?.username ?? "?") + ": ")
                        .bold()
                        .foregroundColor(NameColor.color(pinned.message.sender?.identity?.color))
                        + Text(ChatToken.plain(pinned.message.content ?? "")))
                        .font(.system(size: max(11, fontSize - 1)))
                        .lineLimit(expanded ? nil : 2)
                        .multilineTextAlignment(.leading)
                    if expanded, let by = pinned.pinnedBy {
                        Text(L("Pinned by %@", by))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("Pinned message"))
    }
}

// MARK: - Sondage

struct PollCard: View {
    @ObservedObject var model: ChatModel
    let poll: KPoll
    let canVote: Bool

    var body: some View {
        TimelineView(.periodic(from: Date(), by: 1)) { context in
            let left = max(0, Int(poll.ends.timeIntervalSince(context.date).rounded(.up)))
            let open = left > 0
            let total = poll.totalVotes
            let showResults = poll.hasVoted || !open || !canVote
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "chart.bar.fill").foregroundColor(Theme.accent)
                    Text(poll.title.isEmpty ? L("Poll") : poll.title)
                        .font(.subheadline.weight(.bold))
                        .lineLimit(2)
                    Spacer(minLength: 0)
                    Text(open ? Fmt.clock(left) : L("Results"))
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                    Button {
                        model.dismissPoll()
                    } label: {
                        Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("Hide the poll"))
                }
                ForEach(poll.options) { option in
                    let share = total > 0 ? Double(max(0, option.votes)) / Double(total) : 0
                    let chosen = poll.votedOptionId == option.id && poll.hasVoted
                    Button {
                        Task { await model.vote(option.id) }
                    } label: {
                        ZStack(alignment: .leading) {
                            if showResults {
                                GeometryReader { geo in
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(chosen ? Theme.accent.opacity(0.4) : Color.white.opacity(0.12))
                                        .frame(width: geo.size.width * share)
                                }
                            }
                            HStack(spacing: 6) {
                                Text(option.label).lineLimit(1)
                                if chosen { Image(systemName: "checkmark").font(.caption.weight(.bold)) }
                                Spacer(minLength: 4)
                                if showResults {
                                    Text("\(Int((share * 100).rounded())) %")
                                        .font(.caption.weight(.bold).monospacedDigit())
                                }
                            }
                            .font(.subheadline)
                            .padding(.horizontal, 10)
                        }
                        .frame(height: 34)
                        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!open || !canVote || poll.hasVoted)
                }
                if open && !canVote {
                    Text(L("Sign in to Kick in Settings to vote."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if total > 0 {
                    Text(L("%@ votes", Fmt.count(total)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(10)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
}

// MARK: - Points de chaîne

/// Solde du compte sur la chaîne, et ses récompenses à acheter avec.
struct RewardsSheet: View {
    @ObservedObject var model: ChatModel
    @Environment(\.dismiss) private var dismiss
    @State private var rewards: [KReward] = []
    @State private var loading = true
    @State private var error: String?
    @State private var selected: KReward?
    @State private var message = ""
    @State private var redeeming = false
    @State private var done: String?

    private var confirming: Binding<Bool> {
        Binding(get: { selected != nil }, set: { if !$0 { selected = nil } })
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Label(L("Your points"), systemImage: "sparkles")
                        Spacer()
                        Text(model.points.map { Fmt.count($0) } ?? "–")
                            .font(.body.weight(.bold).monospacedDigit())
                    }
                    if let done {
                        Label(done, systemImage: "checkmark.circle.fill")
                            .foregroundColor(Theme.accent)
                    }
                } footer: {
                    Text(L("Kick gives points for watching and chatting on its own site and app; watching in KickUnblock may not earn any."))
                }
                .listRowBackground(Theme.card)
                Section(L("Rewards")) {
                    if loading && rewards.isEmpty {
                        ProgressView().frame(maxWidth: .infinity)
                    } else if let error, rewards.isEmpty {
                        Text(error).foregroundStyle(.secondary)
                    } else if rewards.isEmpty {
                        Text(L("This channel has no rewards.")).foregroundStyle(.secondary)
                    }
                    ForEach(rewards) { reward in
                        Button {
                            message = ""
                            selected = reward
                        } label: {
                            RewardRow(reward: reward, affordable: (model.points ?? 0) >= reward.cost)
                        }
                        .buttonStyle(.plain)
                        .disabled(reward.isPaused || redeeming)
                    }
                }
                .listRowBackground(Theme.card)
            }
            .scrollContentBackground(.hidden)
            .pageBackground()
            .navigationTitle(L("Channel points"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Close")) { dismiss() }
                }
            }
            .refreshable { await load() }
            .task { await load() }
            .alert(selected?.title ?? "", isPresented: confirming, presenting: selected) { reward in
                if reward.isUserInputRequired {
                    TextField(L("Your message"), text: $message)
                }
                Button(L("Redeem for %@", Fmt.count(reward.cost))) {
                    Task { await redeem(reward) }
                }
                Button(L("Cancel"), role: .cancel) {}
            } message: { reward in
                Text(reward.prompt ?? reward.description ?? L("Spend %@ points on this reward?", Fmt.count(reward.cost)))
            }
        }
        .preferredColorScheme(.dark)
    }

    private func load() async {
        guard let slug = model.slug else { return }
        loading = true
        defer { loading = false }
        await model.loadPoints()
        do {
            rewards = try await KickAPI.rewards(slug).sorted { $0.cost < $1.cost }
            error = nil
        } catch {
            self.error = KickAPI.message(error)
        }
    }

    private func redeem(_ reward: KReward) async {
        guard let slug = model.slug else { return }
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        if reward.isUserInputRequired && text.isEmpty {
            error = L("This reward needs a message.")
            done = nil
            return
        }
        redeeming = true
        defer { redeeming = false }
        do {
            try await KickAPI.redeem(slug, reward: reward.id, message: String(text.prefix(500)))
            done = L("Redeemed: %@", reward.title)
            error = nil
            await model.loadPoints()
        } catch {
            done = nil
            self.error = KickAPI.message(error)
        }
    }
}

struct RewardRow: View {
    let reward: KReward
    let affordable: Bool

    private var color: Color {
        guard var hex = reward.backgroundColor, !hex.isEmpty else { return Theme.accent }
        if hex.hasPrefix("#") { hex.removeFirst() }
        guard hex.count == 6, let value = UInt32(hex, radix: 16) else { return Theme.accent }
        return Color(
            red: Double((value >> 16) & 0xff) / 255,
            green: Double((value >> 8) & 0xff) / 255,
            blue: Double(value & 0xff) / 255
        )
    }

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(color)
                .frame(width: 34, height: 34)
                .overlay(Image(systemName: "gift.fill").font(.caption).foregroundColor(.white))
            VStack(alignment: .leading, spacing: 2) {
                Text(reward.title).font(.body.weight(.semibold)).lineLimit(2)
                if reward.isPaused {
                    Text(L("Paused")).font(.caption).foregroundStyle(.secondary)
                } else if let text = reward.description, !text.isEmpty {
                    Text(text).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 4)
            HStack(spacing: 3) {
                Image(systemName: "sparkles").font(.caption)
                Text(Fmt.count(reward.cost)).font(.subheadline.weight(.bold).monospacedDigit())
            }
            .foregroundColor(affordable ? Theme.accent : .secondary)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .opacity(reward.isPaused ? 0.5 : 1)
    }
}
