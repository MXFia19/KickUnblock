import ImageIO
import SwiftUI
import UIKit

/// Emote d'un autre service (7TV) : image et rapport largeur / hauteur.
struct ThirdPartyEmote: Hashable {
    let url: URL
    let ratio: Double
}

/// Emotes 7TV : celles de tout le monde et celles de la chaîne (liée à son
/// compte Kick), par nom. Gardées pendant que l'app est ouverte.
actor SevenTVStore {
    static let shared = SevenTVStore()

    private var global: [String: ThirdPartyEmote]?
    private var channels: [Int: [String: ThirdPartyEmote]] = [:]

    private struct EmoteSet: Decodable {
        let emotes: [Emote]?
    }

    private struct UserConnection: Decodable {
        let emoteSet: EmoteSet?
    }

    private struct Emote: Decodable {
        let name: String
        let data: EmoteData?
    }

    private struct EmoteData: Decodable {
        let host: Host?
    }

    private struct Host: Decodable {
        let url: String
        let files: [File]?
    }

    private struct File: Decodable {
        let name: String
        let width: Int?
        let height: Int?
    }

    /// Emotes globales et de la chaîne (celles de la chaîne l'emportent).
    func emotes(kickUserId: Int?) async -> [String: ThirdPartyEmote] {
        var map = await loadGlobal()
        if let kickUserId {
            map.merge(await loadChannel(kickUserId)) { _, channel in channel }
        }
        return map
    }

    private func loadGlobal() async -> [String: ThirdPartyEmote] {
        if let global { return global }
        guard let url = URL(string: "https://7tv.io/v3/emote-sets/global"),
              let set: EmoteSet = try? await KickAPI.fetch(url) else { return [:] }
        let map = Self.index(set)
        global = map
        return map
    }

    private func loadChannel(_ userId: Int) async -> [String: ThirdPartyEmote] {
        if let known = channels[userId] { return known }
        guard let url = URL(string: "https://7tv.io/v3/users/kick/\(userId)") else { return [:] }
        // 404 : la chaîne n'a pas d'emotes 7TV (gardé comme liste vide).
        let connection: UserConnection? = try? await KickAPI.fetch(url)
        let map = connection?.emoteSet.map(Self.index) ?? [:]
        channels[userId] = map
        return map
    }

    private static func index(_ set: EmoteSet) -> [String: ThirdPartyEmote] {
        var map: [String: ThirdPartyEmote] = [:]
        for emote in set.emotes ?? [] {
            guard let host = emote.data?.host else { continue }
            let files = host.files ?? []
            guard let file = files.first(where: { $0.name == "2x.webp" }) ?? files.first(where: { $0.name.hasSuffix(".webp") }) else { continue }
            let base = host.url.hasPrefix("//") ? "https:" + host.url : host.url
            guard let url = URL(string: "\(base)/\(file.name)") else { continue }
            var ratio = 1.0
            if let w = file.width, let h = file.height, w > 0, h > 0 { ratio = min(4, Double(w) / Double(h)) }
            map[emote.name] = ThirdPartyEmote(url: url, ratio: ratio)
        }
        return map
    }
}

/// Images d'emotes décodées (animées si possible), gardées en mémoire.
enum EmoteCache {
    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.totalCostLimit = 40 * 1024 * 1024
        return c
    }()

    static func key(_ url: URL, _ animated: Bool) -> String { "\(animated ? "a" : "s")|\(url.absoluteString)" }

    static func cached(_ key: String) -> UIImage? { cache.object(forKey: key as NSString) }

    static func store(_ image: UIImage, _ key: String) {
        let frames = max(1, image.images?.count ?? 1)
        let cost = Int(image.size.width * image.scale * image.size.height * image.scale) * 4 * frames
        cache.setObject(image, forKey: key as NSString, cost: cost)
    }

    /// Image d'une emote : premières images seulement si `animated` est faux.
    /// Taille réduite (le chat les affiche petites).
    static func decode(_ data: Data, animated: Bool, maxPixel: Int = 84) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return UIImage(data: data) }
        let options: [String: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways as String: true,
            kCGImageSourceCreateThumbnailWithTransform as String: true,
            kCGImageSourceThumbnailMaxPixelSize as String: maxPixel,
        ]
        let count = CGImageSourceGetCount(source)
        if !animated || count <= 1 {
            guard let first = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                return UIImage(data: data)
            }
            return UIImage(cgImage: first, scale: 3, orientation: .up)
        }
        // 60 images au plus : on en saute si l'emote en a davantage.
        let step = max(1, Int((Double(count) / 60).rounded(.up)))
        var frames: [UIImage] = []
        var total = 0.0
        var index = 0
        while index < count {
            var duration = 0.0
            for i in index..<min(index + step, count) { duration += frameDuration(source, i) }
            if let frame = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) {
                frames.append(UIImage(cgImage: frame, scale: 3, orientation: .up))
                total += duration
            }
            index += step
        }
        if frames.count <= 1 { return frames.first }
        return UIImage.animatedImage(with: frames, duration: total > 0 ? total : Double(frames.count) * 0.1)
    }

    private static func frameDuration(_ source: CGImageSource, _ index: Int) -> Double {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [String: Any] else { return 0.1 }
        let kinds: [(String, String, String)] = [
            (kCGImagePropertyGIFDictionary as String, kCGImagePropertyGIFUnclampedDelayTime as String, kCGImagePropertyGIFDelayTime as String),
            (kCGImagePropertyWebPDictionary as String, kCGImagePropertyWebPUnclampedDelayTime as String, kCGImagePropertyWebPDelayTime as String),
            (kCGImagePropertyPNGDictionary as String, kCGImagePropertyAPNGUnclampedDelayTime as String, kCGImagePropertyAPNGDelayTime as String),
        ]
        for (dictionary, unclamped, clamped) in kinds {
            guard let values = props[dictionary] as? [String: Any] else { continue }
            let value = (values[unclamped] as? Double) ?? (values[clamped] as? Double) ?? 0.1
            return value < 0.02 ? 0.1 : value
        }
        return 0.1
    }
}

/// Téléchargements d'emotes en cours : une seule fois par image.
actor EmoteLoader {
    static let shared = EmoteLoader()
    private var running: [String: Task<UIImage?, Never>] = [:]

    func image(_ url: URL, animated: Bool) async -> UIImage? {
        let key = EmoteCache.key(url, animated)
        if let hit = EmoteCache.cached(key) { return hit }
        if let task = running[key] { return await task.value }
        let task = Task.detached(priority: .utility) { () -> UIImage? in
            guard let (data, response) = try? await URLSession.shared.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let image = EmoteCache.decode(data, animated: animated) else { return nil }
            EmoteCache.store(image, key)
            return image
        }
        running[key] = task
        let image = await task.value
        running[key] = nil
        return image
    }
}

/// Emote du chat (Kick ou 7TV), animée quand l'image l'est et que les
/// réglages le permettent (jamais en mode économie d'énergie).
struct EmoteImage: UIViewRepresentable {
    let url: URL

    private var animated: Bool {
        Settings.shared.animatedEmotes && !ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.contentMode = .scaleAspectFit
        view.clipsToBounds = true
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .vertical)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return view
    }

    func updateUIView(_ view: UIImageView, context: Context) {
        let isAnimated = self.animated
        let address = self.url
        let key = EmoteCache.key(address, isAnimated)
        let coordinator = context.coordinator
        guard coordinator.key != key else { return }
        coordinator.key = key
        if let hit = EmoteCache.cached(key) {
            view.image = hit
            return
        }
        view.image = nil
        Task { @MainActor in
            let image = await EmoteLoader.shared.image(address, animated: isAnimated)
            if coordinator.key == key { view.image = image }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var key = ""
    }
}
