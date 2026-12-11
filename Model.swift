import AppKit
import SwiftUI

struct Room: Codable, Identifiable, Equatable {
    let code: String
    var name: String
    var id: String { code }
}

struct NoteTarget: Equatable {
    let song: Song
    let code: String?
}

@MainActor
final class Bucket: ObservableObject {
    /// The shared buckets this Mac belongs to. With none, songs stay on this Mac.
    @Published private(set) var rooms: [Room] = []
    @Published private(set) var current: String?
    @Published private(set) var contents: [String: [Song]] = [:]
    @Published private(set) var unreachable: Set<String> = []
    /// For each bucket, when the newest song you've looked at was added.
    @Published private var seen = UserDefaults.standard.dictionary(forKey: "seen") as? [String: Double] ?? [:]
    @Published var status = ""
    /// The song just added, while the note field is offered.
    @Published var noting: NoteTarget?
    @Published var pinned = false
    var openSettings: () -> Void = {}
    @Published var dropTargeted = false
    /// Which bucket a dragged song is hovering over.
    @Published var dropIndex: Int?
    @Published var now = Date()
    @Published var name = UserDefaults.standard.string(forKey: "name") ?? NSFullUserName() {
        didSet { UserDefaults.standard.set(name, forKey: "name") }
    }
    @Published var player = Service(rawValue: UserDefaults.standard.string(forKey: "player") ?? "").flatMap { $0.isPlayer ? $0 : nil } ?? .spotify {
        didSet { UserDefaults.standard.set(player.rawValue, forKey: "player") }
    }
    /// Counts songs you have added, to trigger the celebration.
    @Published private(set) var added = 0
    @Published var panelVisible = false {
        didSet {
            if panelVisible && !oldValue { opens += 1; slide = 0 }
            if panelVisible { markSeen() }
        }
    }
    /// Replays the entrance each time the panel opens.
    @Published private(set) var opens = 0
    /// Which side songs arrive from after switching: -1 left, 1 right, 0 below.
    @Published private(set) var slide: CGFloat = 0
    private let folder: URL
    private let remote: Remote?
    private static let local = "local"

    @Published private(set) var update: Update.Release?
    @Published private(set) var updating = false

    /// Looks for a newer release. With `announce`, also says when there isn't one.
    func checkForUpdate(announce: Bool = false) async -> String {
        do {
            update = try await Update.available()
            return update.map { "Version \($0.version) is ready." } ?? (announce ? "You're up to date." : "")
        } catch {
            return announce ? error.localizedDescription : ""
        }
    }

    func installUpdate() {
        guard let update, !updating else { return }
        let app = Bundle.main.bundleURL
        guard Update.canReplace(app) else {
            status = "Move Song Bucket to Applications to update it. Opening the download page."
            NSWorkspace.shared.open(Update.releasesPage)
            return
        }
        updating = true
        Task {
            do {
                try await Update.install(update, over: app, bundleID: Bundle.main.bundleIdentifier ?? "")
                try Update.relaunch(app)
                NSApp.terminate(nil)
            } catch {
                updating = false
                status = error.localizedDescription
            }
        }
    }

    var canShare: Bool { remote != nil }
    var isShared: Bool { current != nil }
    var songs: [Song] { contents[current ?? Self.local] ?? [] }
    var room: Room? { rooms.first { $0.code == current } }
    var offline: Bool { current.map(unreachable.contains) ?? false }

    init() {
        let env = ProcessInfo.processInfo.environment
        if let path = env["SONGBUCKET_DIR"] {
            folder = URL(fileURLWithPath: path)
        } else {
            folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("SongBucket")
        }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let configFile = env["SONGBUCKET_SHARING"].map { URL(fileURLWithPath: $0) }
            ?? Bundle.main.url(forResource: "sharing", withExtension: "json")
        remote = SharingConfig.load(from: configFile).map(Remote.init)
        if remote != nil { loadRooms() }
        load(Self.local)
        rooms.forEach { load($0.code) }
        refresh()
    }

    private func loadRooms() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: "rooms"), let saved = try? JSONDecoder().decode([Room].self, from: data) {
            rooms = saved.filter { Remote.normalise($0.code) == $0.code }   // codes become file names
        } else if let old = defaults.string(forKey: "code"), Remote.normalise(old) == old {
            // Carry over the single bucket from earlier versions.
            rooms = [Room(code: old, name: defaults.string(forKey: "bucketName") ?? "Bucket")]
            saveRooms()
            defaults.removeObject(forKey: "code")
            defaults.removeObject(forKey: "bucketName")
        }
        let last = defaults.string(forKey: "current")
        current = rooms.contains { $0.code == last } ? last : rooms.first?.code
    }

    private func saveRooms() {
        UserDefaults.standard.set(try? JSONEncoder().encode(rooms), forKey: "rooms")
    }

    private func file(_ key: String) -> URL {
        folder.appendingPathComponent(key == Self.local ? "bucket.json" : "shared-\(key).json")
    }

    private func load(_ key: String) {
        guard let data = try? Data(contentsOf: file(key)) else { return }
        if let saved = try? JSONDecoder().songs(from: data) {
            contents[key] = saved.filter { !$0.isExpired() }
        } else {
            // Keep an unreadable file for inspection instead of overwriting it.
            try? FileManager.default.moveItem(at: file(key), to: file(key).appendingPathExtension("broken"))
        }
    }

    private func store(_ songs: [Song], in key: String) {
        contents[key] = songs
        do { try JSONEncoder().encode(songs).write(to: file(key), options: .atomic) }
        catch { status = "Couldn't save: \(error.localizedDescription)" }
    }

    func prune() {
        now = Date()
        for (key, songs) in contents {
            let live = songs.filter { !$0.isExpired(at: now) }
            if live.count != songs.count { store(live, in: key) }
        }
    }

    /// Fetches what everyone has added, for every bucket. The app calls this every few seconds.
    func refresh() {
        prune()
        for room in rooms { refresh(room.code) }
    }

    private func refresh(_ code: String) {
        guard let remote else { return }
        Task {
            do {
                let latest = try await remote.songs(in: code)
                let title = try await remote.name(of: code)
                // The bucket may have been left while we were waiting.
                guard let i = rooms.firstIndex(where: { $0.code == code }) else { return }
                if rooms[i].name != title { rooms[i].name = title; saveRooms() }
                now = Date()
                unreachable.remove(code)
                if latest != contents[code] { store(latest, in: code) }
                if seen[code] == nil { setSeen(code) }   // nothing is "new" when you first arrive
                if panelVisible, code == current { markSeen() }
            } catch {
                if rooms.contains(where: { $0.code == code }) { unreachable.insert(code) }
            }
        }
    }

    func hasNew(_ code: String) -> Bool {
        guard let last = seen[code] else { return false }
        return (contents[code] ?? []).contains { $0.addedAt.timeIntervalSince1970 > last && $0.addedBy != name }
    }

    private func setSeen(_ code: String) {
        let newest = (contents[code] ?? []).map(\.addedAt.timeIntervalSince1970).max() ?? 0
        guard seen[code] == nil || newest > seen[code]! else { return }
        seen[code] = newest
        UserDefaults.standard.set(seen, forKey: "seen")
    }

    private func markSeen() {
        if let current, contents[current] != nil { setSeen(current) }
    }

    func select(_ code: String?) {
        guard code != current else { return }
        let before = rooms.firstIndex { $0.code == current } ?? 0
        let after = rooms.firstIndex { $0.code == code } ?? 0
        slide = after >= before ? 1 : -1
        current = code
        UserDefaults.standard.set(code, forKey: "current")
        status = ""
        if panelVisible { markSeen() }
    }

    private func enter(_ room: Room) {
        if !rooms.contains(where: { $0.code == room.code }) {
            rooms.append(room)
            saveRooms()
        }
        select(room.code)
        refresh(room.code)
    }

    func startBucket(named name: String) async throws {
        guard let remote else { return }
        let code = try await remote.createBucket(named: name)
        enter(Room(code: code, name: try await remote.name(of: code)))
    }

    func join(_ typed: String) async throws {
        guard let remote else { return }
        guard let code = Remote.normalise(typed) else {
            throw LookupError(errorDescription: "That doesn't look like an invite code.")
        }
        enter(Room(code: code, name: try await remote.name(of: code)))   // fails if no such bucket
    }

    func rename(_ code: String, to new: String) {
        let new = String(new.trimmingCharacters(in: .whitespaces).prefix(30))
        guard let remote, !new.isEmpty, rooms.first(where: { $0.code == code })?.name != new else { return }
        Task {
            do {
                try await remote.rename(code, to: new)
                if let i = rooms.firstIndex(where: { $0.code == code }) { rooms[i].name = new; saveRooms() }
            } catch {
                status = error.localizedDescription
            }
        }
    }

    /// Only forgets the bucket on this Mac; everyone else keeps it.
    func leave(_ code: String) {
        rooms.removeAll { $0.code == code }
        saveRooms()
        contents[code] = nil
        unreachable.remove(code)
        seen[code] = nil
        UserDefaults.standard.set(seen, forKey: "seen")
        try? FileManager.default.removeItem(at: file(code))
        if current == code { select(rooms.first?.code) }
    }

    /// Adds to the given bucket, or the one being looked at.
    func add(_ text: String, to code: String? = nil) {
        guard let link = SongLink.parse(text) else {
            status = "That isn't a song link I know. Try Spotify, Apple Music, YouTube, Deezer, Tidal, SoundCloud, Mixcloud or NTS."
            return
        }
        let target = code ?? current
        let place = rooms.first { $0.code == target }?.name
        status = "Adding…"
        Task {
            do {
                let song = try await Lookup.song(for: link, addedBy: name)
                if let remote, let target {
                    try await remote.add(song, to: target)
                    guard rooms.contains(where: { $0.code == target }) else { return }
                }
                now = Date()
                let key = target ?? Self.local
                // Adding again restarts the 7 days.
                store([song] + (contents[key] ?? []).filter { $0.id != song.id }, in: key)
                added += 1
                if panelVisible { noting = NoteTarget(song: song, code: target) }
                status = place.map { "Added \(song.title) to \($0)" } ?? "Added \(song.title)"
            } catch {
                status = error.localizedDescription
            }
        }
    }

    /// Attaches a short note to the song that was just added.
    func attachNote(_ raw: String) {
        guard let target = noting else { return }
        noting = nil
        let text = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Song.noteLimit))
        guard !text.isEmpty else { return }
        var song = target.song
        song.note = text
        Task {
            do {
                if let remote, let code = target.code { try await remote.add(song, to: code) }
                let key = target.code ?? Self.local
                store((contents[key] ?? []).map { $0.id == song.id ? song : $0 }, in: key)
            } catch {
                status = error.localizedDescription
            }
        }
    }

    /// Adds whatever Spotify or Apple Music is playing right now.
    func addNowPlaying() {
        status = "Checking what's playing…"
        Task {
            switch NowPlaying.current() {
            case .nothing:
                status = "Nothing is playing in Spotify or Apple Music."
            case .notAllowed(let app):
                status = "Allow Song Bucket to control \(app) under Privacy & Security → Automation."
            case .found(.spotify(let link)):
                add(link)
            case .found(.appleMusic(let title, let artist, let seconds)):
                guard let link = await Lookup.appleLink(title: title, artist: artist, seconds: seconds) else {
                    status = "Couldn't find \(title) on Apple Music to share."
                    return
                }
                add("https://music.apple.com/\(link.country ?? Lookup.homeCountry)/song/x/\(link.id)")
            }
        }
    }

    func paste() { add(NSPasteboard.general.string(forType: .string) ?? "") }

    func remove(_ song: Song) {
        let target = current
        Task {
            do {
                if let remote, let target { try await remote.remove(song, from: target) }
                let key = target ?? Self.local
                store((contents[key] ?? []).filter { $0.id != song.id }, in: key)
            } catch {
                status = error.localizedDescription
            }
        }
    }

    func play(_ song: Song) {
        let player = player
        status = "Opening \(song.title)…"
        Task {
            let how = await Lookup.playback(for: song, in: player)
            if player == .spotify, song.service == .spotify, !how.isSearch, startSpotify(song.trackID) {
                status = "Playing in Spotify"
                return
            }
            // An app link comes first; if that app isn't installed the web page is next.
            guard how.urls.contains(where: { NSWorkspace.shared.open($0) }) else {
                status = "Couldn't open that."
                return
            }
            if !song.service.isPlayer {
                status = "Opened on \(song.service.label) in your browser"
            } else if how.isSearch {
                status = "No direct match, so searching \(player.playerLabel)."
            } else if player == .spotify {
                status = "Opened in Spotify. To autoplay, allow Song Bucket under Privacy & Security → Automation."
            } else {
                status = "Opened in \(player.playerLabel)"
            }
        }
    }

    /// Opening a link only shows the song; AppleScript is what makes Spotify start it.
    private func startSpotify(_ id: String) -> Bool {
        // The id is interpolated into a script, so re-validate it even though it came from our own file.
        guard SongLink.parse("spotify:track:\(id)") != nil else { return false }
        var error: NSDictionary?
        NSAppleScript(source: "tell application \"Spotify\" to play track \"spotify:track:\(id)\"")?
            .executeAndReturnError(&error)
        return error == nil
    }
}
