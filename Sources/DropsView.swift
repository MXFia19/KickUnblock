import SwiftUI

/// Campagnes de drops de Kick ; connecté : avancement et récupération.
@MainActor
final class DropsModel: ObservableObject {
    @Published private(set) var campaigns: [KDropCampaign] = []
    /// Avancement du compte, par récompense.
    @Published private(set) var progress: [String: KDropProgress] = [:]
    @Published private(set) var loading = false
    @Published private(set) var loaded = false
    @Published private(set) var error: String?
    @Published var actionError: String?
    @Published private(set) var claiming: Set<String> = []

    var shown: [KDropCampaign] {
        let active = campaigns.filter { $0.isActive || (!$0.isOver && !$0.isUpcoming) }
        let upcoming = campaigns.filter { $0.isUpcoming && !active.contains($0) }
        return active.sorted { ($0.ends ?? .distantFuture) < ($1.ends ?? .distantFuture) }
            + upcoming.sorted { ($0.starts ?? .distantFuture) < ($1.starts ?? .distantFuture) }
    }

    func load() async {
        loading = true
        defer {
            loading = false
            loaded = true
        }
        do {
            campaigns = try await KickAPI.dropCampaigns()
            error = nil
        } catch {
            self.error = KickAPI.message(error)
        }
        guard SessionToken.current != nil else {
            progress = [:]
            return
        }
        if let list = try? await KickAPI.dropsProgress() {
            progress = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        }
    }

    func claim(_ reward: KDropReward, in campaign: KDropCampaign) async {
        guard !claiming.contains(reward.id) else { return }
        claiming.insert(reward.id)
        defer { claiming.remove(reward.id) }
        do {
            try await KickAPI.claimDrop(reward: reward.id, campaign: campaign.id)
            actionError = nil
            await load()
        } catch {
            actionError = KickAPI.message(error)
        }
    }
}

struct DropsView: View {
    @StateObject private var model = DropsModel()
    @ObservedObject private var account = Account.shared
    @State private var showLogin = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(L("Rewards for games, earned by watching channels of the category on Kick. Link your game account on the organiser's site, then claim each reward here once it is complete."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Label(L("Kick counts watch time on its own site and app; watching in KickUnblock may not count."), systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if !account.signedIn {
                    Button {
                        showLogin = true
                    } label: {
                        Label(L("Sign in to Kick to see your progress"), systemImage: "person.crop.circle.badge.plus")
                    }
                    .buttonStyle(PillButtonStyle())
                }
                if let error = model.actionError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundColor(.orange)
                }
                if let error = model.error, model.campaigns.isEmpty {
                    ErrorView(message: error) { Task { await model.load() } }
                } else if !model.loaded {
                    SkeletonCard()
                } else if model.shown.isEmpty {
                    EmptyState(systemImage: "shippingbox", title: L("No drops campaign right now."))
                }
                ForEach(model.shown) { campaign in
                    DropCampaignCard(campaign: campaign, model: model, signedIn: account.signedIn)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 90)
        }
        .refreshable { await model.load() }
        .pageBackground()
        .navigationTitle(L("Drops"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: account.signedIn) { await model.load() }
        .sheet(isPresented: $showLogin) { LoginView() }
    }
}

struct DropCampaignCard: View {
    let campaign: KDropCampaign
    @ObservedObject var model: DropsModel
    let signedIn: Bool

    private var dates: String {
        if campaign.isUpcoming, let start = campaign.starts { return L("Starts %@", Fmt.dateTime(start)) }
        if let end = campaign.ends { return L("Ends %@", Fmt.dateTime(end)) }
        return ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Thumb(url: KImage.firstURL(campaign.category?.imageUrl) ?? KImage.firstURL(campaign.organization?.logoUrl), radius: 10)
                    .frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 3) {
                    Text(campaign.name)
                        .font(.headline)
                        .lineLimit(2)
                    Text(Fmt.joined([campaign.category?.name, campaign.organization?.name]))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if !dates.isEmpty {
                        Text(dates)
                            .font(.caption)
                            .foregroundColor(campaign.isUpcoming ? .secondary : Theme.accent)
                    }
                }
                Spacer(minLength: 0)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(campaign.rewards) { reward in
                        DropRewardTile(
                            reward: reward,
                            progress: model.progress[reward.id],
                            signedIn: signedIn,
                            claiming: model.claiming.contains(reward.id),
                            claimable: campaign.isActive || !campaign.isOver
                        ) {
                            Task { await model.claim(reward, in: campaign) }
                        }
                    }
                }
            }
            if let url = campaign.connectURL {
                Link(destination: url) {
                    Label(L("Link your game account"), systemImage: "link")
                }
                .buttonStyle(PillButtonStyle(filled: false))
            }
        }
        .card()
    }
}

struct DropRewardTile: View {
    let reward: KDropReward
    let progress: KDropProgress?
    let signedIn: Bool
    let claiming: Bool
    let claimable: Bool
    let claim: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Thumb(url: reward.image, radius: 10)
                .frame(width: 112, height: 112)
                .overlay(alignment: .topTrailing) {
                    if progress?.claimed == true {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title3)
                            .foregroundColor(Theme.accent)
                            .background(Circle().fill(.black.opacity(0.6)))
                            .padding(6)
                    }
                }
            Text(reward.name)
                .font(.caption.weight(.semibold))
                .lineLimit(2)
                .frame(width: 112, alignment: .leading)
            if let minutes = reward.requiredUnits, minutes > 0 {
                Text(L("%@ of watching", duration(minutes)))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            if signedIn {
                let value = progress?.progress ?? 0
                if progress?.claimed == true {
                    Text(L("Claimed"))
                        .font(.caption2.weight(.bold))
                        .foregroundColor(Theme.accent)
                } else if value >= 1 && claimable {
                    Button(action: claim) {
                        if claiming {
                            ProgressView()
                        } else {
                            Text(L("Claim"))
                        }
                    }
                    .buttonStyle(PillButtonStyle())
                    .disabled(claiming)
                } else {
                    ProgressView(value: value)
                        .tint(Theme.accent)
                        .frame(width: 112)
                    Text("\(Int((value * 100).rounded())) %")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: 112, alignment: .leading)
    }

    private func duration(_ minutes: Int) -> String {
        minutes >= 60 && minutes % 60 == 0 ? L("%d h", minutes / 60) : L("%d min", minutes)
    }
}
