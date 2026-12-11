import AppKit

/// Asks Spotify or Apple Music what is playing. Only apps that are already open are asked,
/// so this never launches one.
enum NowPlaying {
    enum Found: Equatable {
        case spotify(link: String)
        case appleMusic(title: String, artist: String, seconds: Int?)
    }

    enum Outcome: Equatable {
        case found(Found)
        case nothing
        case notAllowed(String)   // the app that macOS wouldn't let us ask
    }

    private static let apps: [(name: String, bundle: String)] = [("Spotify", "com.spotify.client"), ("Music", "com.apple.Music")]

    private static let spotifyScript = """
    tell application "Spotify"
        set s to player state as text
        return s & linefeed & (spotify url of current track)
    end tell
    """

    private static let musicScript = """
    tell application "Music"
        set s to player state as text
        set t to current track
        return s & linefeed & (name of t) & linefeed & (artist of t) & linefeed & (duration of t as integer)
    end tell
    """

    /// The reply is the player state, then the track's details, one per line.
    static func parse(_ app: String, _ reply: String) -> (playing: Bool, found: Found)? {
        let lines = reply.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let state = lines.first else { return nil }
        let playing = state == "playing"
        if app == "Spotify", lines.count >= 2, lines[1].hasPrefix("spotify:track:") {
            return (playing, .spotify(link: lines[1]))
        }
        if app == "Music", lines.count >= 3, !lines[1].isEmpty {
            return (playing, .appleMusic(title: lines[1], artist: lines[2], seconds: lines.count > 3 ? Int(lines[3]) : nil))
        }
        return nil
    }

    private static func ask(_ source: String) -> (reply: String?, notAllowed: Bool) {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error { return (nil, (error[NSAppleScript.errorNumber] as? Int) == -1743) }
        return (result?.stringValue, false)
    }

    /// What Spotify reports right now, or nil if it isn't open or won't say.
    @MainActor static func spotifyReply() -> String? {
        guard NSWorkspace.shared.runningApplications.contains(where: { $0.bundleIdentifier == "com.spotify.client" }) else { return nil }
        return ask(spotifyScript).reply
    }

    /// Did Spotify actually start the song? It can refuse without telling us, for a song that was removed,
    /// isn't available in your country or is a local file. A new track playing counts, because Spotify
    /// sometimes swaps in another copy of the same song, and so does an ad.
    static func spotifyStarted(_ id: String, before: String?, now reply: String?) -> Bool {
        guard let reply else { return false }
        let lines = reply.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard lines.first == "playing", lines.count >= 2 else { return false }
        if lines[1] == "spotify:track:\(id)" || lines[1].hasPrefix("spotify:ad:") { return true }
        let was = before?.components(separatedBy: "\n").dropFirst().first?.trimmingCharacters(in: .whitespacesAndNewlines)
        return lines[1] != was
    }

    /// Prefers whichever is playing; if both are paused, takes the first that has a track.
    /// AppleScript has to run on the main thread.
    @MainActor static func current() -> Outcome {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        var paused: Found?
        var refused: String?
        for app in apps where running.contains(app.bundle) {
            let answer = ask(app.name == "Spotify" ? spotifyScript : musicScript)
            if answer.notAllowed { refused = app.name; continue }
            guard let reply = answer.reply, let track = parse(app.name, reply) else { continue }
            if track.playing { return .found(track.found) }
            paused = paused ?? track.found
        }
        if let paused { return .found(paused) }
        if let refused { return .notAllowed(refused) }
        return .nothing
    }
}
