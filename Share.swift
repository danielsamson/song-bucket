import Foundation

struct SharingConfig: Decodable {
    let url: String
    let key: String

    static func load(from file: URL?) -> SharingConfig? {
        guard let file, let data = try? Data(contentsOf: file),
              let c = try? JSONDecoder().decode(SharingConfig.self, from: data),
              URL(string: c.url)?.host != nil, !c.key.isEmpty else { return nil }
        return c
    }
}

/// Talks to the four database functions in setup.sql.
struct Remote {
    let config: SharingConfig

    private func call(_ function: String, _ args: [String: Any]) async throws -> Data {
        guard let base = URL(string: config.url) else { throw LookupError(errorDescription: "Bad sharing address.") }
        var request = URLRequest(url: base.appendingPathComponent("rest/v1/rpc/\(function)"))
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(config.key, forHTTPHeaderField: "apikey")
        // Only the older JWT-style keys also go in the Authorization header.
        if config.key.hasPrefix("eyJ") { request.setValue("Bearer \(config.key)", forHTTPHeaderField: "Authorization") }
        request.httpBody = try JSONSerialization.data(withJSONObject: args)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let status = (response as? HTTPURLResponse)?.statusCode, (200..<300).contains(status) else {
            let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            throw LookupError(errorDescription: body?["message"] as? String ?? "The shared bucket didn't respond.")
        }
        return data
    }

    func createBucket(named name: String = "") async throws -> String {
        try JSONDecoder().decode(String.self, from: try await call("create_bucket", ["p_name": name]))
    }

    func name(of code: String) async throws -> String {
        try JSONDecoder().decode(String.self, from: try await call("bucket_name", ["p_code": code]))
    }

    func rename(_ code: String, to name: String) async throws {
        _ = try await call("rename_bucket", ["p_code": code, "p_name": name])
    }

    func songs(in code: String) async throws -> [Song] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        // Other people wrote this data, so drop anything that isn't a well-formed song.
        return try decoder.songs(from: try await call("list_songs_v2", ["p_code": code]))
    }

    func add(_ song: Song, to code: String) async throws {
        var args: [String: Any] = ["p_code": code, "p_service": song.service.rawValue, "p_track_id": song.trackID,
                                   "p_title": String(song.title.prefix(300)), "p_artist": String(song.artist.prefix(300)),
                                   "p_added_by": String(song.addedBy.prefix(60))]
        if let v = song.country { args["p_country"] = v }
        if let v = song.seconds { args["p_seconds"] = v }
        if let v = song.artwork { args["p_artwork"] = v }
        if let v = song.note { args["p_note"] = String(v.prefix(Song.noteLimit)) }
        _ = try await call("add_song_v2", args)
    }

    /// Sets your reaction to a song; an empty emoji takes it back.
    func react(to song: Song, in code: String, device: String, name: String, emoji: String) async throws {
        _ = try await call("react", ["p_code": code, "p_service": song.service.rawValue, "p_track_id": song.trackID,
                                     "p_device": device, "p_name": String(name.prefix(60)), "p_emoji": emoji])
    }

    /// Says what you're listening to, for the friends in this bucket.
    func setListening(code: String, device: String, name: String, service: Service, trackID: String?,
                      title: String, artist: String, artwork: String?) async throws {
        var args: [String: Any] = ["p_code": code, "p_device": device, "p_name": String(name.prefix(60)),
                                   "p_service": service.rawValue, "p_title": String(title.prefix(300)),
                                   "p_artist": String(artist.prefix(300))]
        if let trackID { args["p_track_id"] = trackID }
        if let artwork { args["p_artwork"] = artwork }
        _ = try await call("set_listening", args)
    }

    func stopListening(code: String, device: String) async throws {
        _ = try await call("stop_listening", ["p_code": code, "p_device": device])
    }

    func listening(in code: String) async throws -> [Listener] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try decoder.listeners(from: try await call("list_listening", ["p_code": code]))
    }

    /// The newest released version, which the release script writes down.
    func latestVersion() async throws -> String? {
        try JSONDecoder().decode(String?.self, from: try await call("latest_version", [:]))
    }

    func remove(_ song: Song, from code: String) async throws {
        _ = try await call("remove_song", ["p_code": code, "p_service": song.service.rawValue, "p_track_id": song.trackID])
    }

    /// Finds the code in whatever was pasted: the code alone or the whole invite message.
    /// Buckets made before the word codes have 16 hex characters instead.
    static func normalise(_ typed: String) -> String? {
        let text = typed.lowercased()
        if let r = text.range(of: "[a-z]+(-[a-z]+){3}-[0-9]{4}(?![0-9])", options: .regularExpression) {
            return String(text[r])
        }
        let c = text.filter { !$0.isWhitespace && $0 != "-" }
        return c.count == 16 && c.allSatisfy(\.isHexDigit) ? c : nil
    }

    static func display(_ code: String) -> String {
        if code.contains("-") { return code }
        return stride(from: 0, to: code.count, by: 4)
            .map { String(code.dropFirst($0).prefix(4)) }
            .joined(separator: "-")
    }

    static func invite(to name: String, code: String) -> String {
        "Come drop songs in “\(name)” 🪣🎶 They vanish after 7 days.\nYour Song Bucket code: \(display(code))"
    }
}
