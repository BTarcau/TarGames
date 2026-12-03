import Foundation
import Testing
@testable import BeeKingdomCore

/// The real card file, bees/cards.json, found from this source file's location.
let cardsURL = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("bees/cards.json")

@Test func cardFileLoads() throws {
    let cards = try CardSet.load(from: cardsURL)
    #expect(cards.meadows.count == 40)
    #expect(cards.missions.count == 12)
    #expect(cards.dice.count == 6)
    #expect(cards.hives.count == 5)
    #expect(cards.levels.count == 6)
    #expect(cards.awards.count == 15)
    #expect(cards.target == 21)
}

@Test func meadowsAreNumberedOneToForty() throws {
    let cards = try CardSet.load(from: cardsURL)
    #expect(cards.meadows.map(\.num) == Array(1...40))
    #expect(cards.meadows.filter { $0.res == .nectar }.count == 20)
}

@Test func everyMeadowHasItsPainting() throws {
    let cards = try CardSet.load(from: cardsURL)
    let bees = cardsURL.deletingLastPathComponent()
    for m in cards.meadows {
        #expect(FileManager.default.fileExists(atPath: bees.appendingPathComponent(m.painting).path), "\(m.name)")
        #expect(!m.latin.isEmpty, "\(m.name)")
    }
}
