import Foundation

let lifetime: TimeInterval = 7 * 24 * 60 * 60

enum Service: String, Codable, CaseIterable {
    case spotify, appleMusic, youtube, deezer, tidal, soundcloud, mixcloud, nts

    var label: String {
        switch self {
        case .spotify: "Spotify"
        case .appleMusic: "Apple Music"
        case .youtube: "YouTube"
        case .deezer: "Deezer"
        case .tidal: "Tidal"
        case .soundcloud: "SoundCloud"
        case .mixcloud: "Mixcloud"
        case .nts: "NTS"
        }
    }

    /// The name shown when choosing where to play.
    var playerLabel: String { self == .youtube ? "YouTube Music" : label }

    /// Services with a catalogue you can play songs from. SoundCloud, Mixcloud and NTS
    /// hold one-off tracks and mixes, so those always open on their own pages.
    var isPlayer: Bool {
        switch self {
        case .soundcloud, .mixcloud, .nts: false
        default: true
        }
    }

    var hostsMixes: Bool { self == .mixcloud || self == .nts }

    static var players: [Service] { allCases.filter(\.isPlayer) }
}

struct SongLink: Equatable {
    let service: Service
    let id: String
    let country: String?

    private static let slug = "[A-Za-z0-9_.%-]{1,150}"

    /// The shape an id must have. The database enforces the same rules.
    static func isValid(_ id: String, for service: Service) -> Bool {
        let pattern: String
        switch service {
        case .spotify: pattern = "^[A-Za-z0-9]{1,40}$"
        case .appleMusic, .tidal, .deezer: pattern = "^[0-9]{1,20}$"
        case .youtube: pattern = "^[A-Za-z0-9_-]{11}$"
        case .soundcloud, .mixcloud: pattern = "^\(slug)/\(slug)$"
        case .nts: pattern = "^\(slug)/\(slug)$"
        }
        return id.range(of: pattern, options: .regularExpression) != nil
    }

    private static func make(_ service: Service, _ id: String?, country: String? = nil) -> SongLink? {
        guard let id, isValid(id, for: service) else { return nil }
        return SongLink(service: service, id: id, country: country)
    }

    private static let soundcloudReserved: Set<String> = [
        "discover", "search", "you", "stations", "upload", "pages", "charts", "tags", "popular", "settings",
        "messages", "notifications", "stream", "feed", "terms-of-use", "jobs", "mobile", "people", "creators"]
    private static let profileTabs: Set<String> = [
        "sets", "likes", "reposts", "albums", "tracks", "followers", "following", "popular-tracks", "comments",
        "uploads", "favorites", "listens", "playlists", "stream", "shows", "history"]

    /// Accepts single-song (or single-mix) links only; albums, playlists and artists return nil.
    static func parse(_ text: String) -> SongLink? {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("spotify:track:") { return make(.spotify, String(s.dropFirst("spotify:track:".count))) }
        guard let c = URLComponents(string: s), c.scheme == "https", var host = c.host?.lowercased() else { return nil }
        if host.hasPrefix("www.") { host = String(host.dropFirst(4)) }
        let parts = c.path.split(separator: "/").map(String.init)
        let query = { (name: String) in c.queryItems?.first { $0.name == name }?.value }

        switch host {
        case "open.spotify.com":
            guard parts.count >= 2, parts[parts.count - 2] == "track" else { return nil }
            return make(.spotify, parts.last)
        case "music.apple.com":
            guard parts.count >= 3 else { return nil }
            let id: String?
            if parts[1] == "album" { id = query("i") } else if parts[1] == "song" { id = parts.last } else { id = nil }
            return make(.appleMusic, id, country: parts[0])
        case "youtube.com", "m.youtube.com", "music.youtube.com":
            if parts.first == "watch" { return make(.youtube, query("v")) }
            if parts.count == 2, parts[0] == "shorts" { return make(.youtube, parts[1]) }
            return nil
        case "youtu.be":
            return parts.count == 1 ? make(.youtube, parts[0]) : nil
        case "deezer.com":
            guard let i = parts.firstIndex(of: "track"), i <= 1, parts.count == i + 2 else { return nil }
            return make(.deezer, parts[i + 1])
        case "tidal.com", "listen.tidal.com":
            guard parts.count >= 2, parts.count <= 3, parts[parts.count - 2] == "track" else { return nil }
            return make(.tidal, parts.last)
        case "soundcloud.com", "m.soundcloud.com":
            guard parts.count == 2, !soundcloudReserved.contains(parts[0].lowercased()),
                  !profileTabs.contains(parts[1].lowercased()) else { return nil }
            return make(.soundcloud, parts.joined(separator: "/"))
        case "mixcloud.com":
            guard parts.count == 2, !soundcloudReserved.contains(parts[0].lowercased()),
                  !profileTabs.contains(parts[1].lowercased()) else { return nil }
            return make(.mixcloud, parts.joined(separator: "/"))
        case "nts.live":
            guard parts.count == 4, parts[0] == "shows", parts[2] == "episodes" else { return nil }
            return make(.nts, "\(parts[1])/\(parts[3])")
        default:
            return nil
        }
    }
}

/// Someone's reaction to a song. One per person per song.
struct Reaction: Codable, Equatable {
    let emoji: String
    let name: String
    let device: String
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
    /// Why it was shared, a few words.
    var note: String? = nil
    var reactions: [Reaction]? = nil

    static let reactionEmoji = ["❤️", "🔥", "🙌", "😂", "🎧"]

    static let noteLimit = 80

    /// These fields end up in URLs and an AppleScript, so check their shape.
    var isSafe: Bool {
        let validCountry = country.map { $0.count == 2 && $0.allSatisfy { $0.isASCII && $0.isLowercase } } ?? true
        let validNote = note.map { $0.count <= Song.noteLimit } ?? true
        let validReactions = (reactions ?? []).count <= 60 && (reactions ?? []).allSatisfy {
            Song.reactionEmoji.contains($0.emoji) && (1...60).contains($0.name.count)
                && $0.device.range(of: "^[A-Za-z0-9-]{8,64}$", options: .regularExpression) != nil
        }
        return SongLink.isValid(trackID, for: service) && validCountry && validNote && validReactions && (artwork.map(Song.isCoverURL) ?? true)
    }

    /// Covers load only from the services' own image servers.
    static let coverHosts = ["mzstatic.com", "scdn.co", "spotifycdn.com", "ytimg.com", "dzcdn.net", "tidal.com",
                             "sndcdn.com", "mixcloud.com", "ntslive.co.uk"]
    static func isCoverURL(_ text: String) -> Bool {
        guard let url = URL(string: text), url.scheme == "https", let host = url.host?.lowercased() else { return false }
        return coverHosts.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// The song's own page, which works in any browser.
    var webURL: URL? {
        switch service {
        case .spotify: URL(string: "https://open.spotify.com/track/\(trackID)")
        case .appleMusic: URL(string: "https://music.apple.com/\(country ?? Lookup.homeCountry)/song/\(trackID)")
        case .youtube: URL(string: "https://www.youtube.com/watch?v=\(trackID)")
        case .deezer: URL(string: "https://www.deezer.com/track/\(trackID)")
        case .tidal: URL(string: "https://tidal.com/browse/track/\(trackID)")
        case .soundcloud: URL(string: "https://soundcloud.com/\(trackID)")
        case .mixcloud: URL(string: "https://www.mixcloud.com/\(trackID)/")
        case .nts:
            URL(string: "https://www.nts.live/shows/\(trackID.replacingOccurrences(of: "/", with: "/episodes/"))")
        }
    }

    /// "Mix" for anything on a mix service or longer than twenty minutes.
    var isMix: Bool { service.hostsMixes || (seconds ?? 0) >= 20 * 60 }

    /// Reactions grouped by emoji, most popular first, with whether `device` made one of them.
    func reactionSummary(for device: String) -> [(emoji: String, count: Int, mine: Bool)] {
        let all = reactions ?? []
        return Song.reactionEmoji.compactMap { e in
            let hits = all.filter { $0.emoji == e }
            return hits.isEmpty ? nil : (e, hits.count, hits.contains { $0.device == device })
        }.sorted { $0.count > $1.count }
    }

    func isExpired(at now: Date = Date()) -> Bool { now.timeIntervalSince(addedAt) >= lifetime }

    func timeLeft(at now: Date = Date()) -> String {
        let left = max(0, min(lifetime, lifetime - now.timeIntervalSince(addedAt)))
        if left > 86_400 { return "\(Int((left / 86_400).rounded(.up)))d left" }
        if left >= 3_600 { return "\(Int(left / 3_600))h left" }
        return "\(max(1, Int(left / 60)))m left"
    }
}

/// Decodes a list but skips entries it doesn't understand, such as a service from a newer version.
struct Lossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

extension JSONDecoder {
    func songs(from data: Data) throws -> [Song] {
        try decode([Lossy<Song>].self, from: data).compactMap(\.value).filter(\.isSafe)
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

/// A song found on another service, for matching.
struct Candidate {
    let id: String
    let title: String
    let artist: String
    let seconds: Int?
}

/// Where to send the click: tried in order, so an app link can fall back to a web page.
struct Playback {
    var urls: [URL]
    var isSearch = false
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

    private static func json(_ url: URL) async throws -> [String: Any] {
        guard let object = try JSONSerialization.jsonObject(with: try await fetch(url)) as? [String: Any] else {
            throw LookupError(errorDescription: "Couldn't read that song.")
        }
        return object
    }

    private static func url(_ base: String, _ query: [String: String]) -> URL {
        var c = URLComponents(string: base)!
        c.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        return c.url!
    }

    private static func apple(_ path: String, _ query: [String: String]) async throws -> [AppleTrack] {
        try JSONDecoder().decode(AppleResults.self, from: try await fetch(url("https://itunes.apple.com/\(path)", query))).results
    }

    static func song(for link: SongLink, addedBy: String) async throws -> Song {
        func make(_ title: String, _ artist: String, seconds: Int? = nil, artwork: String? = nil, country: String? = nil) -> Song {
            Song(service: link.service, trackID: link.id, country: country, title: title, artist: artist,
                 seconds: seconds, artwork: artwork, addedBy: addedBy, addedAt: Date())
        }
        let unreadable = LookupError(errorDescription: "Couldn't read that \(link.service.label) link.")

        switch link.service {
        case .appleMusic:
            let country = link.country ?? homeCountry
            guard let t = try await apple("lookup", ["id": link.id, "country": country]).first else {
                throw LookupError(errorDescription: "Apple Music doesn't know that song.")
            }
            return make(t.trackName, t.artistName, seconds: t.trackTimeMillis.map { $0 / 1000 },
                        artwork: t.artworkUrl100, country: country)
        case .spotify:
            let html = String(decoding: try await fetch(URL(string: "https://open.spotify.com/track/\(link.id)")!), as: UTF8.self)
            guard let title = meta("og:title", in: html), let artist = meta("music:musician_description", in: html) else {
                throw unreadable
            }
            return make(title, artist, seconds: meta("music:duration", in: html).flatMap(Int.init),
                        artwork: meta("og:image", in: html))
        case .deezer:
            let d = try await json(URL(string: "https://api.deezer.com/track/\(link.id)")!)
            let album = d["album"] as? [String: Any]
            guard d["error"] == nil, let title = d["title"] as? String,
                  let artist = (d["artist"] as? [String: Any])?["name"] as? String else {
                throw LookupError(errorDescription: "Deezer doesn't know that song.")
            }
            return make(title, artist, seconds: d["duration"] as? Int,
                        artwork: (album?["cover_big"] ?? album?["cover_xl"]) as? String)
        case .youtube:
            let d = try await json(url("https://www.youtube.com/oembed", ["format": "json", "url": "https://www.youtube.com/watch?v=\(link.id)"]))
            guard let title = d["title"] as? String else { throw unreadable }
            var channel = d["author_name"] as? String ?? "YouTube"
            if channel.hasSuffix(" - Topic") { channel = String(channel.dropLast(" - Topic".count)) }
            return make(title, channel, artwork: (d["thumbnail_url"] as? String)?.replacingOccurrences(of: "/hqdefault.jpg", with: "/mqdefault.jpg"))
        case .tidal:
            let html = String(decoding: try await fetch(URL(string: "https://tidal.com/browse/track/\(link.id)")!), as: UTF8.self)
            // Tidal's page title reads "Artist - Title".
            guard let whole = meta("og:title", in: html), !whole.hasPrefix("Not Found"),
                  let split = whole.range(of: " - ") else {
                throw LookupError(errorDescription: "Tidal doesn't know that song.")
            }
            return make(String(whole[split.upperBound...]), String(whole[..<split.lowerBound]),
                        artwork: meta("og:image", in: html))
        case .soundcloud:
            let d = try await json(url("https://soundcloud.com/oembed", ["format": "json", "url": "https://soundcloud.com/\(link.id)"]))
            guard var title = d["title"] as? String else { throw unreadable }
            let artist = d["author_name"] as? String ?? "SoundCloud"
            if title.hasSuffix(" by \(artist)") { title = String(title.dropLast(" by \(artist)".count)) }
            return make(title, artist, artwork: d["thumbnail_url"] as? String)
        case .mixcloud:
            let d = try await json(URL(string: "https://api.mixcloud.com/\(link.id)/")!)
            let pictures = d["pictures"] as? [String: Any]
            guard let title = d["name"] as? String else { throw unreadable }
            return make(title, (d["user"] as? [String: Any])?["name"] as? String ?? "Mixcloud",
                        seconds: d["audio_length"] as? Int,
                        artwork: (pictures?["extra_large"] ?? pictures?["large"]) as? String)
        case .nts:
            let parts = link.id.split(separator: "/")
            let d = try await json(URL(string: "https://www.nts.live/api/v2/shows/\(parts[0])/episodes/\(parts[1])")!)
            guard let title = d["name"] as? String else { throw unreadable }
            let media = d["media"] as? [String: Any]
            var detail = ["NTS Radio"]
            if let place = d["location_short"] as? String, !place.isEmpty { detail.append(place) }
            return make(title, detail.joined(separator: " · "),
                        artwork: (media?["picture_medium_large"] ?? media?["picture_large"]) as? String)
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
    static func bestMatch(for song: Song, in found: [Candidate]) -> Candidate? {
        found.first { t in
            let a = normal(t.artist), b = normal(song.artist.components(separatedBy: ",")[0])
            guard normal(t.title) == normal(song.title), a.contains(b) || b.contains(a) else { return false }
            guard let want = song.seconds, let got = t.seconds else { return true }
            return abs(got - want) <= 3
        }
    }

    /// What to search for on another service. Many YouTube titles already read "Artist - Song",
    /// so the artist is only added when the title doesn't contain it.
    static func searchTerm(for song: Song) -> String {
        guard song.service == .youtube else { return "\(song.artist) \(song.title)" }
        let title = song.title.replacingOccurrences(of: "\\s*[\\(\\[][^\\)\\]]*[\\)\\]]", with: "", options: .regularExpression)
        let artist = song.artist.trimmingCharacters(in: .whitespaces)
        if artist.isEmpty || normal(title).contains(normal(artist)) { return title }
        return "\(artist) \(title)"
    }

    private static func appleCandidates(_ term: String) async -> [(Candidate, String)] {
        let found = (try? await apple("search", ["term": term, "country": homeCountry, "entity": "song", "limit": "15"])) ?? []
        return found.map { (Candidate(id: String($0.trackId), title: $0.trackName, artist: $0.artistName,
                                      seconds: $0.trackTimeMillis.map { $0 / 1000 }), $0.trackViewUrl) }
    }

    private static func deezerCandidates(for song: Song) async -> [Candidate] {
        let query = "artist:\"\(song.artist.components(separatedBy: ",")[0])\" track:\"\(song.title)\""
        guard let d = try? await json(url("https://api.deezer.com/search", ["q": query])),
              let data = d["data"] as? [[String: Any]] else { return [] }
        return data.compactMap { t in
            guard let id = t["id"] as? Int, let title = t["title"] as? String,
                  let artist = (t["artist"] as? [String: Any])?["name"] as? String else { return nil }
            return Candidate(id: String(id), title: title, artist: artist, seconds: t["duration"] as? Int)
        }
    }

    /// Finds the Apple Music song for a title and artist, as reported by the Music app.
    static func appleLink(title: String, artist: String, seconds: Int?) async -> SongLink? {
        let probe = Song(service: .appleMusic, trackID: "0", country: nil, title: title, artist: artist, seconds: seconds,
                         artwork: nil, addedBy: "", addedAt: Date())
        let found = await appleCandidates("\(artist) \(title)")
        guard let hit = bestMatch(for: probe, in: found.map(\.0)) else { return nil }
        return SongLink(service: .appleMusic, id: hit.id, country: homeCountry)
    }

    /// How to open this song in the chosen player, falling back to a search when it can't be matched.
    static func playback(for song: Song, in player: Service) async -> Playback {
        func urls(_ strings: String...) -> [URL] { strings.compactMap { URL(string: $0) } }
        guard song.service.isPlayer else { return Playback(urls: [song.webURL].compactMap { $0 }) }
        let id = song.trackID

        if song.service == player {
            switch player {
            case .spotify: return Playback(urls: urls("spotify:track:\(id)"))
            case .appleMusic:
                return Playback(urls: urls("music://music.apple.com/\(song.country ?? homeCountry)/song/\(id)"))
            case .youtube: return Playback(urls: urls("https://music.youtube.com/watch?v=\(id)"))
            case .deezer: return Playback(urls: urls("deezer://www.deezer.com/track/\(id)", "https://www.deezer.com/track/\(id)"))
            case .tidal: return Playback(urls: urls("tidal://track/\(id)", "https://listen.tidal.com/track/\(id)"))
            default: return Playback(urls: [song.webURL].compactMap { $0 })
            }
        }

        let term = searchTerm(for: song)
        let escaped = term.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        switch player {
        case .appleMusic:
            let found = await appleCandidates(term)
            if let hit = bestMatch(for: song, in: found.map(\.0)),
               let link = found.first(where: { $0.0.id == hit.id })?.1 {
                return Playback(urls: urls(link.replacingOccurrences(of: "https://", with: "music://")))
            }
            return Playback(urls: urls("music://music.apple.com/\(homeCountry)/search?term=\(escaped)"), isSearch: true)
        case .deezer:
            if let hit = bestMatch(for: song, in: await deezerCandidates(for: song)) {
                return Playback(urls: urls("deezer://www.deezer.com/track/\(hit.id)", "https://www.deezer.com/track/\(hit.id)"))
            }
            return Playback(urls: urls("https://www.deezer.com/search/\(escaped)"), isSearch: true)
        case .spotify: return Playback(urls: urls("spotify:search:\(escaped)"), isSearch: true)
        case .youtube: return Playback(urls: urls("https://music.youtube.com/search?q=\(escaped)"), isSearch: true)
        case .tidal: return Playback(urls: urls("https://listen.tidal.com/search?q=\(escaped)"), isSearch: true)
        default: return Playback(urls: [song.webURL].compactMap { $0 })
        }
    }
}
