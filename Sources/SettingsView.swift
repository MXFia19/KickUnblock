import SwiftUI
import UserNotifications

/// Libellé d'un réglage : icône sur un carré de couleur, puis le texte.
struct SettingLabel: View {
    let title: String
    let symbol: String
    var color: Color = Theme.accent

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(color == Theme.accent ? Theme.onAccent : .white)
                .frame(width: 28, height: 28)
                .background(color, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            Text(title)
        }
    }
}

struct SettingsView: View {
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var history = History.shared
    @ObservedObject private var searches = SearchHistory.shared
    @ObservedObject private var account = Account.shared
    @ObservedObject private var follows = Follows.shared
    @State private var showLogin = false
    @State private var confirmSignOut = false
    @State private var webPage: WebPage?

    private var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        return "\(v) (\(b))"
    }

    /// Notifications : autorisation demandée en les activant.
    private var alerts: Binding<Bool> {
        Binding(
            get: { settings.liveAlerts },
            set: { on in
                guard on else {
                    settings.liveAlerts = false
                    return
                }
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
                    DispatchQueue.main.async {
                        settings.liveAlerts = granted
                        if granted {
                            LiveAlerts.schedule()
                            // Les directs déjà en cours ne sont pas annoncés.
                            Task { await LiveAlerts.check(notify: false) }
                        }
                    }
                }
            }
        )
    }

    private var filterCount: Int { settings.blockedUsers.count + settings.blockedWords.count }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ScreenHeader(title: L("Settings"))
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 2, bottom: 4, trailing: 2))

                accountSection
                appearance
                playback
                chat
                Section {
                    Toggle(isOn: $settings.hideMature) {
                        SettingLabel(title: L("Hide 18+ streams"), symbol: "eye.slash.fill", color: .red)
                    }
                    Toggle(isOn: $settings.translateTitles) {
                        SettingLabel(title: L("Translate stream titles"), symbol: "character.bubble.fill", color: .blue)
                    }
                } header: {
                    Text(L("Browse"))
                } footer: {
                    Text(L("Kick translates the titles of lives into the app language."))
                }
                .listRowBackground(Theme.card)
                Section {
                    Toggle(isOn: alerts) {
                        SettingLabel(title: L("Notify me when followed channels go live"), symbol: "bell.badge.fill", color: .orange)
                    }
                } header: {
                    Text(L("Notifications"))
                } footer: {
                    Text(L("Checked in the background when iOS allows it (about every 15 minutes or more). Tap a notification to open the live."))
                }
                .listRowBackground(Theme.card)
                Section(L("History")) {
                    Button(role: .destructive) {
                        history.clear()
                        VodProgress.clear()
                        ContinueWatching.shared.clear()
                    } label: {
                        SettingLabel(title: L("Clear watch history"), symbol: "clock.arrow.circlepath", color: .gray)
                    }
                    Button(role: .destructive) {
                        searches.clear()
                    } label: {
                        SettingLabel(title: L("Clear recent searches"), symbol: "magnifyingglass", color: .gray)
                    }
                    .disabled(searches.terms.isEmpty)
                }
                .listRowBackground(Theme.card)
                Section(L("About")) {
                    HStack {
                        SettingLabel(title: L("Version"), symbol: "info.circle.fill", color: .gray)
                        Spacer()
                        Text(version).foregroundStyle(.secondary)
                    }
                    if let url = URL(string: "https://github.com/MXFia19/KickUnblock") {
                        Link(destination: url) {
                            SettingLabel(title: L("Source code"), symbol: "chevron.left.forwardslash.chevron.right", color: .gray)
                                .foregroundColor(.primary)
                        }
                    }
                }
                .listRowBackground(Theme.card)
            }
            .scrollContentBackground(.hidden)
            .pageBackground()
            .toolbar(.hidden, for: .navigationBar)
            .kickRoutes()
            .sheet(item: $webPage) { page in
                WebSheet(page: page)
            }
            .confirmationDialog(L("Sign out of Kick?"), isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button(L("Sign out"), role: .destructive) { account.signOut() }
                Button(L("Cancel"), role: .cancel) {}
            } message: {
                Text(L("The channels you followed on this iPhone before signing in come back."))
            }
        }
        .themedTabBar()
        .sheet(isPresented: $showLogin) {
            LoginView()
        }
    }

    // MARK: Sections

    /// Compte Kick : connexion sur kick.com dans l'app, ou compte connecté.
    private var accountSection: some View {
        Section {
            if account.signedIn {
                HStack(spacing: 12) {
                    Avatar(url: account.user?.avatar, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(account.name).font(.headline)
                        if let kicks = account.kicks {
                            Text(L("%@ Kicks", Fmt.count(kicks)))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if follows.syncing || follows.importing { ProgressView() }
                }
                if let slug = account.user?.slug, !slug.isEmpty {
                    NavigationLink(value: Route.channel(slug)) {
                        SettingLabel(title: L("My channel"), symbol: "person.fill")
                    }
                }
                NavigationLink(value: Route.drops) {
                    SettingLabel(title: L("Drops"), symbol: "shippingbox.fill", color: .purple)
                }
                let local = follows.localOnly
                if !local.isEmpty {
                    Button {
                        Task { await follows.importLocal() }
                    } label: {
                        SettingLabel(
                            title: L("Follow on Kick the %d channels followed on this iPhone", local.count),
                            symbol: "square.and.arrow.down.fill",
                            color: .pink
                        )
                        .foregroundColor(.primary)
                    }
                    .disabled(follows.importing)
                }
                Button {
                    webPage = WebPage.kick("transactions/subscriptions")
                } label: {
                    SettingLabel(title: L("My subscriptions"), symbol: "star.fill", color: .yellow)
                        .foregroundColor(.primary)
                }
                Button {
                    webPage = WebPage.kick("settings/profile")
                } label: {
                    SettingLabel(title: L("Kick account settings"), symbol: "person.crop.circle", color: .gray)
                        .foregroundColor(.primary)
                }
                Button(role: .destructive) {
                    confirmSignOut = true
                } label: {
                    SettingLabel(title: L("Sign out"), symbol: "rectangle.portrait.and.arrow.right", color: .red)
                }
            } else {
                Button {
                    showLogin = true
                } label: {
                    SettingLabel(title: L("Sign in to Kick"), symbol: "person.crop.circle.badge.plus")
                        .foregroundColor(.primary)
                }
            }
        } header: {
            Text(L("Kick account"))
        } footer: {
            Text(account.signedIn
                ? L("Follows, chat, polls, channel points and drops use your Kick account. The session is kept in the iOS keychain of this iPhone.")
                : L("Optional. Sign in on kick.com inside the app to chat, follow channels with your account, vote in polls, use channel points and claim drops. The app never sees your password."))
        }
        .listRowBackground(Theme.card)
    }

    private var appearance: some View {
        Section(L("Appearance")) {
            VStack(alignment: .leading, spacing: 12) {
                SettingLabel(title: L("Accent color"), symbol: "paintpalette.fill")
                HStack(spacing: 0) {
                    ForEach(AccentChoice.allCases) { choice in
                        Button {
                            settings.accent = choice
                        } label: {
                            Circle()
                                .fill(choice.color)
                                .frame(width: 30, height: 30)
                                .overlay {
                                    if settings.accent == choice {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 13, weight: .heavy))
                                            .foregroundColor(choice.onColor)
                                    }
                                }
                                .padding(3)
                                .overlay(Circle().stroke(settings.accent == choice ? choice.color : Color.clear, lineWidth: 2))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(choice.title)
                    }
                }
            }
            .padding(.vertical, 4)
            Picker(selection: $settings.background) {
                ForEach(BackgroundChoice.allCases) { choice in
                    Text(choice.title).tag(choice)
                }
            } label: {
                SettingLabel(title: L("Background"), symbol: "circle.lefthalf.filled", color: .indigo)
            }
            Picker(selection: $settings.language) {
                Text(L("System")).tag(AppLanguage.system)
                Text("English").tag(AppLanguage.en)
                Text("Français").tag(AppLanguage.fr)
            } label: {
                SettingLabel(title: L("App language"), symbol: "globe", color: .blue)
            }
            Picker(selection: $settings.startTab) {
                ForEach(AppTab.allCases.filter { $0 != .settings }) { tab in
                    Text(tab.title).tag(tab)
                }
            } label: {
                SettingLabel(title: L("Open the app on"), symbol: "house.fill", color: .teal)
            }
        }
        .listRowBackground(Theme.card)
    }

    private var playback: some View {
        Section {
            Picker(selection: $settings.maxQuality) {
                Text(L("Auto")).tag(0)
                Text("1080p").tag(1080)
                Text("720p").tag(720)
                Text("480p").tag(480)
                Text("360p").tag(360)
                Text("160p").tag(160)
            } label: {
                SettingLabel(title: L("Maximum quality"), symbol: "tv.fill", color: .purple)
            }
            Toggle(isOn: $settings.resumeVods) {
                SettingLabel(title: L("Resume VODs where I left off"), symbol: "play.circle.fill", color: .green)
            }
            Toggle(isOn: $settings.autoPiP) {
                SettingLabel(title: L("Picture in picture when leaving the app"), symbol: "pip.fill", color: .blue)
            }
            Toggle(isOn: $settings.autoCaptions) {
                SettingLabel(title: L("Subtitles in the app language"), symbol: "captions.bubble.fill", color: .teal)
            }
            Toggle(isOn: $settings.customPlayer) {
                SettingLabel(title: L("KickUnblock player"), symbol: "play.rectangle.fill", color: .pink)
            }
        } header: {
            Text(L("Playback"))
        } footer: {
            Text(L("Turns on Kick's automatic subtitles when the stream has them in the app language.") + "\n\n" + L("KickUnblock player: double tap the left or right of the video to go back or forward 10 seconds, pinch to fill the screen. Turn it off to use the iOS player."))
        }
        .listRowBackground(Theme.card)
    }

    private var chat: some View {
        Section {
            Toggle(isOn: $settings.chatVisible) {
                SettingLabel(title: L("Show chat"), symbol: "bubble.left.fill")
            }
            Toggle(isOn: $settings.chatReplay) {
                SettingLabel(title: L("Chat replay on VODs"), symbol: "bubble.left.and.text.bubble.right.fill", color: .blue)
            }
            Picker(selection: $settings.landscapeChat) {
                ForEach(LandscapeChat.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            } label: {
                SettingLabel(title: L("Chat in landscape"), symbol: "rectangle.landscape.rotate", color: .indigo)
            }
            Stepper(value: $settings.chatFontSize, in: 11...22, step: 1) {
                SettingLabel(title: "\(L("Text size")) · \(Int(settings.chatFontSize))", symbol: "textformat.size", color: .gray)
            }
            Toggle(isOn: $settings.chatTimestamps) {
                SettingLabel(title: L("Timestamps"), symbol: "clock.fill", color: .gray)
            }
            Toggle(isOn: $settings.sevenTV) {
                SettingLabel(title: L("7TV emotes"), symbol: "face.smiling.inverse", color: .cyan)
            }
            Toggle(isOn: $settings.animatedEmotes) {
                SettingLabel(title: L("Animated emotes"), symbol: "sparkles", color: .pink)
            }
            Toggle(isOn: $settings.subAlerts) {
                SettingLabel(title: L("Subs, gifts and hosts"), symbol: "gift.fill", color: .orange)
            }
            Toggle(isOn: $settings.hideCommands) {
                SettingLabel(title: L("Hide bot commands (!…)"), symbol: "terminal.fill", color: .gray)
            }
            Toggle(isOn: $settings.hideRepeats) {
                SettingLabel(title: L("Hide repeated messages"), symbol: "repeat", color: .gray)
            }
            NavigationLink(value: Route.blockList) {
                HStack {
                    SettingLabel(title: L("Hidden users and words"), symbol: "hand.raised.fill", color: .red)
                    Spacer()
                    if filterCount > 0 {
                        Text("\(filterCount)").foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text(L("Chat"))
        } footer: {
            Text(L("Animated emotes stay still in Low Power Mode."))
        }
        .listRowBackground(Theme.card)
    }
}

/// Pseudos et mots masqués dans le chat.
struct BlockListView: View {
    @ObservedObject private var settings = Settings.shared
    @State private var user = ""
    @State private var word = ""

    var body: some View {
        Form {
            Section {
                HStack {
                    TextField(L("Username"), text: $user)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit(addUser)
                    Button(L("Add"), action: addUser)
                        .buttonStyle(.borderless)
                        .disabled(user.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                ForEach(settings.blockedUsers, id: \.self) { name in
                    Text("@\(name)")
                }
                .onDelete { settings.blockedUsers.remove(atOffsets: $0) }
            } header: {
                Text(L("Hidden users"))
            } footer: {
                Text(L("Their messages are hidden in every chat. Swipe to remove."))
            }
            .listRowBackground(Theme.card)
            Section {
                HStack {
                    TextField(L("Word or phrase"), text: $word)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit(addWord)
                    Button(L("Add"), action: addWord)
                        .buttonStyle(.borderless)
                        .disabled(word.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                ForEach(settings.blockedWords, id: \.self) { item in
                    Text(item)
                }
                .onDelete { settings.blockedWords.remove(atOffsets: $0) }
            } header: {
                Text(L("Hidden words"))
            } footer: {
                Text(L("Messages containing these words are hidden. Swipe to remove."))
            }
            .listRowBackground(Theme.card)
        }
        .scrollContentBackground(.hidden)
        .pageBackground()
        .navigationTitle(L("Hidden users and words"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func addUser() {
        settings.block(user: user)
        user = ""
    }

    private func addWord() {
        settings.block(word: word)
        word = ""
    }
}
