import SwiftUI
import UIKit
import GameKit

// TarGames shared code, the Swift twin of shared/core.js and shared/base.css: colors, saved data,
// dates and times, the family player and the leaderboard server. Sudoku and Trail use these;
// Bee Kingdom keeps its own paper look (Theme.swift).

// MARK: - Colors (shared/base.css, light and dark)

enum TGTheme {
    static let bg = Color(light: 0xeef1f4, dark: 0x121821)
    static let paper = Color(light: 0xffffff, dark: 0x1a222d)
    static let ink = Color(light: 0x1d2733, dark: 0xe3e8ee)
    static let muted = Color(light: 0x66727f, dark: 0x93a0ae)
    static let line = Color(light: 0xc9d1da, dark: 0x2f3a48)
    static let lineStrong = Color(light: 0x2a3644, dark: 0x8a99ab)
    static let accent = Color(light: 0x2f5bd3, dark: 0x7ea0ff)
    static let accentSoft = Color(light: 0xdbe4fb, dark: 0x25355c)
    static let peer = Color(light: 0xeef2f8, dark: 0x1f2937)
    static let same = Color(light: 0xc6d4f6, dark: 0x2f4270)
    static let given = Color(light: 0x1d2733, dark: 0xe3e8ee)
    static let entry = Color(light: 0x2f5bd3, dark: 0x8fb0ff)
    static let note = Color(light: 0x55616e, dark: 0xa3afbc)
    static let bad = Color(light: 0xc8333a, dark: 0xff7a80)
    static let badSoft = Color(light: 0xfbe1e2, dark: 0x3d2026)
    static let good = Color(light: 0x1f8a5b, dark: 0x4fc690)
    static let goodSoft = Color(light: 0xd5f0e2, dark: 0x1c3a2d)
    static let gold = Color(light: 0xc98a12, dark: 0xf0b94a)
    static let goldSoft = Color(light: 0xfbefd2, dark: 0x3b301a)
    static let onAccent = Color(light: 0xffffff, dark: 0x0f1622)
    static let helped = Color(light: 0xe0701b, dark: 0xf59a4a)
    static let onBadge = Color(light: 0xffffff, dark: 0x1a1208)
}

/// The web games use Bricolage Grotesque for headings and Lexend for text. Here the system font
/// stands in for both, so text follows the reader's text size.
enum TGFont {
    /// Headings and big numbers (the web's --display).
    static func display(_ style: Font.TextStyle = .title2) -> Font { .system(style, design: .default).weight(.bold) }
    /// A heading at a fixed size that still scales with the reader's text size.
    static func display(size: CGFloat, relativeTo style: Font.TextStyle = .title2) -> Font {
        .system(size: UIFontMetrics(forTextStyle: style.uiStyle).scaledValue(for: size), weight: .bold)
    }
    static func body(_ style: Font.TextStyle = .body, weight: Font.Weight = .regular) -> Font { .system(style).weight(weight) }
}

private extension Font.TextStyle {
    var uiStyle: UIFont.TextStyle {
        switch self {
        case .largeTitle: .largeTitle
        case .title: .title1
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .callout: .callout
        case .footnote: .footnote
        case .caption: .caption1
        case .caption2: .caption2
        default: .body
        }
    }
}

// MARK: - Saved data

/// Saved data, as JSON under the same key names the web games use in localStorage
/// ("sudoku-…", "trail-…", "tg-player"). Each game keeps to its own prefix.
enum TGStore {
    private static var defaults: UserDefaults { .standard }

    static func get<T: Decodable>(_ key: String, as type: T.Type = T.self) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    static func set<T: Encodable>(_ key: String, _ value: T) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: key)
    }

    static func remove(_ key: String) { defaults.removeObject(forKey: key) }
}

// MARK: - Dates and times

enum TGDay {
    /// The day as YYYY-MM-DD in the phone's own time zone: the name of that day's Daily.
    static func today(_ date: Date = Date()) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func date(_ day: String) -> Date? {
        let p = day.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return Calendar(identifier: .gregorian).date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12))
    }

    static func shift(_ day: String, by n: Int) -> String {
        guard let d = date(day), let moved = Calendar(identifier: .gregorian).date(byAdding: .day, value: n, to: d) else { return day }
        return today(moved)
    }
    static func before(_ day: String) -> String { shift(day, by: -1) }
    static func after(_ day: String) -> String { shift(day, by: 1) }

    /// Seconds as m:ss.
    static func clock(_ seconds: Int) -> String { "\(seconds / 60):" + String(format: "%02d", seconds % 60) }

    /// "Today", or a short date like "Wed, Dec 3".
    static func nice(_ day: String) -> String {
        if day == today() { return "Today" }
        guard let d = date(day) else { return day }
        return d.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }
}

// MARK: - The player (shared by every game)

struct TGPlayer: Codable, Equatable, Sendable {
    var name: String
    var id: String
    var family: String

    private static let key = "tg-player"

    static var current: TGPlayer? { TGStore.get(key) }

    /// Sets the player's name, keeping their id and family if they already had one.
    @discardableResult
    static func set(name: String) -> TGPlayer {
        let old = current
        let p = TGPlayer(name: name, id: old?.id ?? newID(), family: old?.family ?? "tarcau")
        TGStore.set(key, p)
        return p
    }

    static func rename(_ name: String) {
        guard var p = current else { return }
        p.name = name
        TGStore.set(key, p)
    }

    static var family: String { current?.family ?? "tarcau" }

    /// The player, or when there isn't one yet, a new one named after the Game Center player
    /// (signed in when the app opens), so scores reach the leaderboard without typing a name.
    @MainActor @discardableResult
    static func fromGameCenter() -> TGPlayer? {
        if let p = current { return p }
        let gc = GKLocalPlayer.local
        guard gc.isAuthenticated else { return nil }
        let name = String(gc.displayName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(20))
        return name.isEmpty ? nil : set(name: name)
    }

    /// The server folds a name the family already has into that player's id: use it from now on.
    static func adopt(id: String) {
        guard var p = current, !id.isEmpty, p.id != id else { return }
        p.id = id
        TGStore.set(key, p)
    }

    /// Eight random letters and digits, then the time in base 36 (the server reads the time back
    /// from the last eight characters to tell which of two ids is older).
    private static func newID() -> String {
        let digits = Array("0123456789abcdefghijklmnopqrstuvwxyz")
        let random = String((0..<8).map { _ in digits.randomElement()! })
        return random + String(Int(Date().timeIntervalSince1970 * 1000), radix: 36)
    }

    private static func idAge(_ id: String) -> Double {
        Int(id.suffix(8), radix: 36).map(Double.init) ?? .infinity
    }

    /// After GET /players: take the name the leaderboard has for this player,
    /// and if someone with this name was here first (this is a new phone), become them.
    /// Returns true when the name changed.
    @discardableResult
    static func sync(with players: [TGLeaderboard.Player]) -> Bool {
        guard let me = current else { return false }
        let name = players.first { $0.id == me.id }?.name ?? me.name
        let fold: (String) -> String = { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        let same = players.filter { fold($0.name) == fold(name) }
            .min { a, b in idAge(a.id) != idAge(b.id) ? idAge(a.id) < idAge(b.id) : a.id < b.id }
        if let same, idAge(same.id) < idAge(me.id) { adopt(id: same.id) }
        let want = same?.name ?? name
        if want != me.name { rename(want); return true }
        return false
    }
}

// MARK: - Family leaderboard server (Cloudflare Worker, see worker/leaderboard.js)

enum TGLeaderboard {
    static let base = "https://sudoku-leaderboard.a1-stucco-invoicer.workers.dev"

    struct Player: Decodable, Sendable, Identifiable {
        var id: String
        var name: String
        var dailies: Int?
        var levels: Int?
    }
    struct Players: Decodable, Sendable { var players: [Player] }

    struct Failure: LocalizedError { var message: String; var errorDescription: String? { message } }
    private struct ServerError: Decodable { var error: String? }
    private struct ScoreReply: Decodable { var id: String? }

    /// GET a leaderboard page, such as "/daily" with ["date": "2026-12-03"]. Every request names its game.
    static func get<T: Decodable & Sendable>(_ type: T.Type = T.self, game: String, path: String, params: [String: String] = [:]) async throws -> T {
        var parts = URLComponents(string: base + path)!
        parts.queryItems = ([("family", TGPlayer.family), ("game", game)] + params.sorted { $0.key < $1.key })
            .map { URLQueryItem(name: $0.0, value: $0.1) }
        var request = URLRequest(url: parts.url!)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        return try decode(T.self, from: try await URLSession.shared.data(for: request))
    }

    /// POST to the leaderboard, such as "/score". `body` is the JSON fields; family and game are added.
    /// Posting a score also takes on the player id the server sends back.
    @discardableResult
    static func post(game: String, path: String, body: [String: any Sendable]) async throws -> Data {
        var fields: [String: Any] = ["family": TGPlayer.family, "game": game]
        for (k, v) in body { fields[k] = v }
        var request = URLRequest(url: URL(string: base + path)!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = try JSONSerialization.data(withJSONObject: fields)
        let reply = try await URLSession.shared.data(for: request)
        let data = try decode(Data.self, from: reply)
        if path == "/score", let id = (try? JSONDecoder().decode(ScoreReply.self, from: data))?.id { TGPlayer.adopt(id: id) }
        return data
    }

    /// Everyone in the family, across every game; also brings this player's name and id up to date.
    static func players() async throws -> [Player] {
        let list = try await get(Players.self, game: "sudoku", path: "/players").players
        TGPlayer.sync(with: list)
        return list
    }

    private static func decode<T: Decodable>(_ type: T.Type, from reply: (Data, URLResponse)) throws -> T {
        let (data, response) = reply
        guard (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? false else {
            throw Failure(message: (try? JSONDecoder().decode(ServerError.self, from: data))?.error ?? "Request failed")
        }
        if let data = data as? T { return data }
        return try JSONDecoder().decode(T.self, from: data)
    }
}

// MARK: - Which game is open

/// The games in the app. The hub remembers the one that's open (as "tg-game", like the web menu),
/// so opening TarGames goes straight back into it until the player goes home.
enum TGGame: String, CaseIterable, Identifiable {
    case sudoku, trail, smash, glass, webs, flutterby, bees

    var id: String { rawValue }

    var name: String {
        switch self {
        case .sudoku: "Sudoku"
        case .trail: "Trail"
        case .webs: "Webs"
        case .smash: "Brick Smash"
        case .glass: "Glass Points"
        case .flutterby: "Flutterby"
        case .bees: "Bee Kingdom"
        }
    }

    var tile: String {
        switch self {
        case .sudoku: "TileSudoku"
        case .trail: TrailSkin.current.tile   // follows the theme chosen in Settings
        case .webs: "TileWebs"
        case .smash: "TileSmash"
        case .glass: "TileGlass"
        case .flutterby: "TileFlutterby"
        case .bees: "TileBees"
        }
    }

    /// Where the game saves today's Daily, for the "done" dot on its tile.
    var dailyKey: String? {
        switch self {
        case .sudoku: "sudoku-g-daily"
        case .trail: "trail-g-daily"
        case .smash: "smash-g-daily"
        case .webs, .glass, .flutterby, .bees: nil
        }
    }

    /// The saved Daily is today's and it's finished. Each game saves its Daily as JSON with at
    /// least `daily` (the date) and `done`.
    var dailyDone: Bool {
        struct Saved: Decodable { var daily: String?; var done: Bool? }
        guard let dailyKey, let saved: Saved = TGStore.get(dailyKey) else { return false }
        return saved.daily == TGDay.today() && saved.done == true
    }
}

private struct TGHomeKey: EnvironmentKey {
    static let defaultValue: @MainActor @Sendable () -> Void = {}
}

extension EnvironmentValues {
    /// Leaves the game for the TarGames home screen. Each game shows a way back that calls this.
    var tgHome: @MainActor @Sendable () -> Void {
        get { self[TGHomeKey.self] }
        set { self[TGHomeKey.self] = newValue }
    }
}
