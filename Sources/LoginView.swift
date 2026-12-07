import SwiftUI
import WebKit

/// Données du site de Kick ouvert dans l'app (connexion, pages kick.com).
enum KickWebData {
    /// Déconnexion : cookies et données de kick.com effacés de l'app.
    static func clear() {
        let store = WKWebsiteDataStore.default()
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        store.fetchDataRecords(ofTypes: types) { records in
            let kick = records.filter { $0.displayName.lowercased().contains("kick") }
            store.removeData(ofTypes: types, for: kick) {}
        }
    }

    /// Cookie « session_token » de kick.com (encodé dans l'adresse), s'il existe.
    static func sessionToken(in cookies: [HTTPCookie]) -> String? {
        let cookie = cookies.first { cookie in
            let domain = cookie.domain.lowercased()
            return cookie.name == "session_token" && (domain == "kick.com" || domain.hasSuffix(".kick.com"))
        }
        guard let raw = cookie?.value else { return nil }
        let value = (raw.removingPercentEncoding ?? raw).trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}

/// Page de kick.com dans l'app, avec les cookies gardés par iOS pour l'app.
/// `onCookies` : appelé à chaque changement des cookies (connexion).
struct KickWebView: UIViewRepresentable {
    let url: URL
    var onCookies: (([HTTPCookie]) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(onCookies: onCookies)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        let view = WKWebView(frame: .zero, configuration: config)
        view.allowsBackForwardNavigationGestures = true
        view.isOpaque = false
        view.backgroundColor = .black
        if onCookies != nil {
            let store = view.configuration.websiteDataStore.httpCookieStore
            context.coordinator.store = store
            store.add(context.coordinator)
            context.coordinator.read(store)
        }
        view.load(URLRequest(url: url))
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        coordinator.store?.remove(coordinator)
    }

    final class Coordinator: NSObject, WKHTTPCookieStoreObserver {
        let onCookies: (([HTTPCookie]) -> Void)?
        weak var store: WKHTTPCookieStore?

        init(onCookies: (([HTTPCookie]) -> Void)?) {
            self.onCookies = onCookies
        }

        func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
            read(cookieStore)
        }

        func read(_ cookieStore: WKHTTPCookieStore) {
            cookieStore.getAllCookies { [weak self] cookies in
                self?.onCookies?(cookies)
            }
        }
    }
}

/// Connexion : le vrai site de Kick s'ouvre dans l'app et l'utilisateur s'y
/// connecte lui-même. L'app ne voit pas le mot de passe : elle attend le
/// cookie de session créé par kick.com, le vérifie auprès de Kick, puis le
/// garde dans le trousseau.
struct LoginView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var checking = false
    @State private var lastTried: String?
    /// Cookie arrivé pendant une vérification : vérifié juste après.
    @State private var waiting: String?
    @State private var error: String?

    private static let start = URL(string: "https://kick.com/") ?? URL(fileURLWithPath: "/")

    var body: some View {
        NavigationStack {
            KickWebView(url: LoginView.start) { cookies in
                found(cookies)
            }
            .ignoresSafeArea(edges: .bottom)
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    if checking {
                        Label(L("Checking your session…"), systemImage: "hourglass")
                            .font(.footnote.weight(.semibold))
                    } else if let error {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote.weight(.semibold))
                            .foregroundColor(.orange)
                    } else {
                        Text(L("Sign in with the Log In button of kick.com. Your password stays on kick.com; the app only keeps the session, in the iOS keychain."))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Text(L("Google and Apple sign-in may not work here: use your email or username and password."))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Theme.surface)
            }
            .navigationTitle(L("Sign in to Kick"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Cancel")) { dismiss() }
                }
            }
        }
    }

    /// Nouveau cookie de session : vérifié une fois. Le cookie d'un visiteur
    /// (pas encore connecté) est refusé par Kick : on attend la connexion.
    private func found(_ cookies: [HTTPCookie]) {
        guard let token = KickWebData.sessionToken(in: cookies), token != lastTried else { return }
        if checking {
            waiting = token
            return
        }
        check(token)
    }

    private func check(_ token: String) {
        lastTried = token
        checking = true
        Task { @MainActor in
            var done = false
            // Session quittée à l'instant : son cookie n'est peut-être pas encore effacé.
            if !Account.shared.isRevoked(token) {
                do {
                    try await Account.shared.signIn(token: token)
                    done = true
                } catch KickError.unauthorized {
                    self.error = nil
                } catch {
                    self.error = KickAPI.message(error)
                }
            }
            checking = false
            if done {
                dismiss()
            } else if let next = waiting, next != lastTried {
                waiting = nil
                check(next)
            }
        }
    }
}

/// Page de kick.com ouverte dans l'app (abonnement, cadeaux, compte), avec
/// la session de la connexion.
struct WebPage: Identifiable {
    let url: URL
    var id: String { url.absoluteString }

    static func kick(_ path: String) -> WebPage? {
        URL(string: "https://kick.com/" + path).map { WebPage(url: $0) }
    }
}

struct WebSheet: View {
    let page: WebPage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            KickWebView(url: page.url)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(page.url.host ?? "kick.com")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L("Close")) { dismiss() }
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Link(destination: page.url) {
                            Image(systemName: "safari")
                        }
                        .accessibilityLabel(L("Open in Safari"))
                    }
                }
        }
        .preferredColorScheme(.dark)
    }
}
