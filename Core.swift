import Foundation

let lifetime: TimeInterval = 7 * 24 * 60 * 60

enum Service: String, Codable, CaseIterable {
    case spotify, appleMusic
    var label: String { self == .spotify ? "Spotify" : "Apple Music" }
}

struct SongLink: Equatable {
    let service: Service
    let id: String
    let country: String?

    /// Accepts single-track links only; albums, playlists and artists return nil.
    static func parse(_ text: String) -> SongLink? {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("spotify:track:") {
            return spotify(String(s.dropFirst("spotify:track:".count)))
        }
        guard let c = URLComponents(string: s), c.scheme == "https", let host = c.host else { return nil }
        let parts = c.path.split(separator: "/").map(String.init)
        if host == "open.spotify.com" {
            guard parts.count >= 2, parts[parts.count - 2] == "track" else { return nil }
            return spotify(parts[parts.count - 1])
        }
        if host == "music.apple.com", parts.count >= 3 {
            let id: String?
            if parts[1] == "album" { id = c.queryItems?.first { $0.name == "i" }?.value }
            else if parts[1] == "song" { id = parts.last }
            else { id = nil }
            guard let id, !id.isEmpty, id.allSatisfy(\.isNumber) else { return nil }
            return SongLink(service: .appleMusic, id: id, country: parts[0])
        }
        return nil
    }

    private static func spotify(_ id: String) -> SongLink? {
        guard !id.isEmpty, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
        return SongLink(service: .spotify, id: id, country: nil)
    }
}

struct Song: Codable, Identifiable, Equatable {
    var id: String { "\(service.rawValue):\(trackID)" }
    let service: Service
    let trackID: String
    var country: String?
    var title: String
    var artist: String
    var seconds: Int?
    var artwork: String?
    var addedBy: String
    var addedAt: Date

    /// These fields end up in URLs and an AppleScript, so check their shape.
    var isSafe: Bool {
        let validID = service == .spotify
            ? SongLink.parse("spotify:track:\(trackID)") != nil
            : !trackID.isEmpty && trackID.allSatisfy { $0.isASCII && $0.isNumber }
        let validCountry = country.map { $0.count == 2 && $0.allSatisfy { $0.isASCII && $0.isLowercase } } ?? true
        return validID && validCountry && (artwork.map(Song.isCoverURL) ?? true)
    }

    /// Covers load only from Apple's and Spotify's image servers.
    static func isCoverURL(_ text: String) -> Bool {
        guard let url = URL(string: text), url.scheme == "https", let host = url.host?.lowercased() else { return false }
        return ["mzstatic.com", "scdn.co", "spotifycdn.com"].contains { host == $0 || host.hasSuffix("." + $0) }
    }

    func isExpired(at now: Date = Date()) -> Bool { now.timeIntervalSince(addedAt) >= lifetime }

    func timeLeft(at now: Date = Date()) -> String {
        let left = max(0, min(lifetime, lifetime - now.timeIntervalSince(addedAt)))
        if left > 86_400 { return "\(Int((left / 86_400).rounded(.up)))d left" }
        if left >= 3_600 { return "\(Int(left / 3_600))h left" }
        return "\(max(1, Int(left / 60)))m left"
    }
}

struct AppleTrack: Decodable {
    let trackId: Int
    let trackName: String
    let artistName: String
    let trackTimeMillis: Int?
    let artworkUrl100: String?
    let trackViewUrl: String
}
private struct AppleResults: Decodable { let results: [AppleTrack] }

struct LookupError: LocalizedError {
    let errorDescription: String?
}

enum Lookup {
    static var homeCountry: String { Locale.current.region?.identifier.lowercased() ?? "gb" }

    static func fetch(_ url: URL) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw LookupError(errorDescription: "Couldn't look that song up. Try again.")
        }
        return data
    }

    private static func apple(_ path: String, _ query: [String: String]) async throws -> [AppleTrack] {
        var c = URLComponents(string: "https://itunes.apple.com/\(path)")!
        c.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        return try JSONDecoder().decode(AppleResults.self, from: try await fetch(c.url!)).results
    }

    static func song(for link: SongLink, addedBy: String) async throws -> Song {
        switch link.service {
        case .appleMusic:
            let country = link.country ?? homeCountry
            guard let t = try await apple("lookup", ["id": link.id, "country": country]).first else {
                throw LookupError(errorDescription: "Apple Music doesn't know that song.")
            }
            return Song(service: .appleMusic, trackID: link.id, country: country, title: t.trackName,
                        artist: t.artistName, seconds: t.trackTimeMillis.map { $0 / 1000 },
                        artwork: t.artworkUrl100, addedBy: addedBy, addedAt: Date())
        case .spotify:
            let url = URL(string: "https://open.spotify.com/track/\(link.id)")!
            let html = String(decoding: try await fetch(url), as: UTF8.self)
            guard let title = meta("og:title", in: html),
                  let artist = meta("music:musician_description", in: html) else {
                throw LookupError(errorDescription: "Couldn't read that Spotify song.")
            }
            return Song(service: .spotify, trackID: link.id, country: nil, title: title, artist: artist,
                        seconds: meta("music:duration", in: html).flatMap(Int.init),
                        artwork: meta("og:image", in: html), addedBy: addedBy, addedAt: Date())
        }
    }

    static func meta(_ name: String, in html: String) -> String? {
        let n = NSRegularExpression.escapedPattern(for: name)
        let re = try! NSRegularExpression(pattern: "<meta (?:property|name)=\"\(n)\" content=\"([^\"]*)\"")
        guard let m = re.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let r = Range(m.range(at: 1), in: html) else { return nil }
        return decodeEntities(String(html[r]))
    }

    static func decodeEntities(_ s: String) -> String {
        var out = s
        for (k, v) in [("&quot;", "\""), ("&#x27;", "'"), ("&#39;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&amp;", "&")] {
            out = out.replacingOccurrences(of: k, with: v)
        }
        return out
    }

    private static func normal(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .filter { $0.isLetter || $0.isNumber }
    }

    /// Strict on purpose: same title, overlapping artist and length within 3s, otherwise no match.
    static func bestMatch(for song: Song, in tracks: [AppleTrack]) -> AppleTrack? {
        tracks.first { t in
            let a = normal(t.artistName), b = normal(song.artist.components(separatedBy: ",")[0])
            guard normal(t.trackName) == normal(song.title), a.contains(b) || b.contains(a) else { return false }
            guard let want = song.seconds, let got = t.trackTimeMillis else { return true }
            return abs(got / 1000 - want) <= 3
        }
    }

    /// The URL that opens this song in the chosen player, and whether it is only a search.
    static func playURL(for song: Song, in player: Service) async -> (url: URL, isSearch: Bool) {
        let term = "\(song.artist) \(song.title)"
        let escaped = term.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
        switch (player, song.service) {
        case (.spotify, .spotify):
            return (URL(string: "spotify:track:\(song.trackID)")!, false)
        case (.spotify, .appleMusic):
            return (URL(string: "spotify:search:\(escaped)")!, true)
        case (.appleMusic, .appleMusic):
            let c = song.country ?? homeCountry
            return (URL(string: "music://music.apple.com/\(c)/song/\(song.trackID)")!, false)
        case (.appleMusic, .spotify):
            let found = try? await apple("search", ["term": term, "country": homeCountry, "entity": "song", "limit": "15"])
            if let t = bestMatch(for: song, in: found ?? []),
               let url = URL(string: t.trackViewUrl.replacingOccurrences(of: "https://", with: "music://")) {
                return (url, false)
            }
            return (URL(string: "music://music.apple.com/\(homeCountry)/search?term=\(escaped)")!, true)
        }
    }
}
