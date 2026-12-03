import SwiftUI
import UIKit
import BeeKingdomCore

/// The card set, loaded once from cards.json. The build copies cards.json and the paintings
/// from bees/ into the app (see the "Copy cards and paintings from bees/" build phase).
@MainActor @Observable
final class GameData {
    let cards: CardSet

    init() {
        guard let url = Bundle.main.url(forResource: "cards", withExtension: "json"),
              let cards = try? CardSet.load(from: url) else {
            fatalError("cards.json is missing from the app bundle: check the copy build phase")
        }
        self.cards = cards
    }
}

/// Paintings from the bundle's art/ folder, kept in memory after the first use.
@MainActor
enum Paintings {
    private static let cache = NSCache<NSString, UIImage>()

    /// `path` is relative to bees/, as stored in cards.json, e.g. "art/meadows/02-lavender-rows.jpg".
    static func image(_ path: String) -> UIImage? {
        if let hit = cache.object(forKey: path as NSString) { return hit }
        guard let base = Bundle.main.resourceURL,
              let image = UIImage(contentsOfFile: base.appendingPathComponent(path).path) else { return nil }
        cache.setObject(image, forKey: path as NSString)
        return image
    }
}
