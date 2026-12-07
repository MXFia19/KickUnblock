import Foundation
import Security

/// Jeton de session Kick dans le trousseau d'iOS : jamais dans les réglages
/// de l'app, jamais affiché ni écrit dans un journal.
enum Keychain {
    private static let service = "com.mxfia19.KickUnblock.session"
    private static let account = "kick"

    private static var base: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    static func read() -> String? {
        var query = base
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Lisible après le premier déverrouillage (alertes de direct en arrière-plan),
    /// jamais copié sur un autre appareil.
    static func save(_ value: String) -> Bool {
        delete()
        var query = base
        query[kSecValueData as String] = Data(value.utf8)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    static func delete() {
        SecItemDelete(base as CFDictionary)
    }
}

/// Jeton en mémoire, lu par les requêtes depuis n'importe quel fil.
enum SessionToken {
    private static let lock = NSLock()
    private static var value: String? = Keychain.read()

    static var current: String? {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    static func set(_ token: String?) {
        lock.lock()
        defer { lock.unlock() }
        value = token
    }
}

/// Compte Kick de l'utilisateur. La connexion se fait sur kick.com, dans
/// l'app (LoginView) : l'app ne voit jamais le mot de passe, seulement le
/// cookie de session que le site crée, gardé dans le trousseau.
@MainActor
final class Account: ObservableObject {
    static let shared = Account()

    @Published private(set) var signedIn: Bool
    @Published private(set) var user: KMe?
    @Published private(set) var kicks: Int?
    /// Message à montrer une fois (session expirée).
    @Published var notice: String?
    private var lastCheck: Date?
    /// Empreinte (en mémoire) de la session quittée : son cookie est ignoré
    /// s'il reste un moment dans la vue web.
    private var revoked: Int?

    init() {
        signedIn = SessionToken.current != nil
    }

    var name: String { user?.username ?? L("Kick account") }

    /// Jeton trouvé dans la page de connexion : vérifié auprès de Kick, puis gardé.
    func signIn(token: String) async throws {
        let me = try await KickAPI.me(token: token)
        guard me.isValid else { throw KickError.unauthorized }
        guard Keychain.save(token) else { throw KickError.server(L("The session could not be saved in the iOS keychain.")) }
        SessionToken.set(token)
        user = me
        signedIn = true
        notice = nil
        revoked = nil
        // La page de connexion se ferme tout de suite ; le reste suit.
        Task {
            await Follows.shared.signedIn()
            self.kicks = try? await KickAPI.kicksBalance()
        }
    }

    func isRevoked(_ token: String) -> Bool {
        revoked == token.hashValue
    }

    /// Au lancement : compte, solde de Kicks et chaînes suivies relus.
    func refresh() async {
        guard let token = SessionToken.current else { return }
        lastCheck = Date()
        do {
            user = try await KickAPI.me(token: token)
        } catch KickError.unauthorized {
            expire()
            return
        } catch {
            // Hors ligne ou Kick indisponible : la session est gardée.
            return
        }
        kicks = try? await KickAPI.kicksBalance()
        await Follows.shared.syncFromKick()
    }

    /// Une requête a reçu un 401 : la session est revérifiée (une fois par minute au plus).
    func sessionRejected() {
        guard signedIn, (lastCheck.map { Date().timeIntervalSince($0) > 60 } ?? true) else { return }
        lastCheck = Date()
        Task {
            guard let token = SessionToken.current else { return }
            do {
                _ = try await KickAPI.me(token: token)
            } catch KickError.unauthorized {
                expire()
            } catch {}
        }
    }

    /// Déconnexion : jeton effacé, cookies de kick.com dans l'app effacés,
    /// chaînes suivies de l'iPhone remises.
    func signOut() {
        revoked = SessionToken.current?.hashValue
        Keychain.delete()
        SessionToken.set(nil)
        user = nil
        kicks = nil
        signedIn = false
        Follows.shared.signedOut()
        KickWebData.clear()
    }

    private func expire() {
        signOut()
        notice = L("Your Kick session has expired. Sign in again in Settings.")
    }
}
