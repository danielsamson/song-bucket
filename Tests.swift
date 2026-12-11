import Foundation

var failures = 0
func check(_ ok: Bool, _ name: String) {
    print(ok ? "ok   \(name)" : "FAIL \(name)")
    if !ok { failures += 1 }
}

@main
enum Tests {
    static func main() async throws {
        let sp = "https://open.spotify.com/track/6DLIA4CxJsCYISx81qob0H"
        let am = "https://music.apple.com/gb/album/never-gonna-leave-you/880856405?i=880856564"
        check(SongLink.parse(sp)?.id == "6DLIA4CxJsCYISx81qob0H", "spotify link")
        check(SongLink.parse(sp + "?si=abc")?.id == "6DLIA4CxJsCYISx81qob0H", "spotify share link")
        check(SongLink.parse(am)?.id == "880856564", "apple link")
        check(SongLink.parse("https://music.apple.com/gb/song/x/880856564")?.id == "880856564", "apple song link")
        check(SongLink.parse("https://music.apple.com/gb/album/x/880856405") == nil, "apple album rejected")
        check(SongLink.parse("https://open.spotify.com/playlist/abc") == nil, "spotify playlist rejected")
        check(SongLink.parse("https://evil.example/track/abc") == nil, "other site rejected")
        check(Lookup.decodeEntities("Rock &amp; Roll &#x27;n") == "Rock & Roll 'n", "html entities")

        let a = try await Lookup.song(for: SongLink.parse(am)!, addedBy: "t")
        let s = try await Lookup.song(for: SongLink.parse(sp)!, addedBy: "t")
        check(a.title == "Never Gonna Leave You" && a.artist == "Evans Pyramid" && a.artwork != nil, "apple lookup (live)")
        check(s.title == a.title && s.artist == a.artist && s.seconds == 405 && s.artwork != nil, "spotify lookup (live)")

        let match = await Lookup.playback(for: s, in: .appleMusic)
        check(!match.isSearch && match.urls[0].absoluteString.contains("i=880856564"), "spotify to apple match (live)")
        let search = await Lookup.playback(for: a, in: .spotify)
        check(search.isSearch && search.urls[0].scheme == "spotify", "apple to spotify search")

        // The new services: links, then live lookups.
        let links: [(String, Service, String)] = [
            ("https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=5", .youtube, "dQw4w9WgXcQ"),
            ("https://youtu.be/dQw4w9WgXcQ?si=x", .youtube, "dQw4w9WgXcQ"),
            ("https://music.youtube.com/watch?v=dQw4w9WgXcQ&list=RDAMVM", .youtube, "dQw4w9WgXcQ"),
            ("https://www.deezer.com/en/track/3135555", .deezer, "3135555"),
            ("https://tidal.com/browse/track/1550548", .tidal, "1550548"),
            ("https://listen.tidal.com/track/1550548", .tidal, "1550548"),
            ("https://soundcloud.com/forss/flickermood", .soundcloud, "forss/flickermood"),
            ("https://www.mixcloud.com/discodasco/disco-dasco-la-rocca-2015-01-03-p4-dj-sammir/", .mixcloud,
             "discodasco/disco-dasco-la-rocca-2015-01-03-p4-dj-sammir"),
            ("https://www.nts.live/shows/floating-points/episodes/floating-points-21st-september-2026", .nts,
             "floating-points/floating-points-21st-september-2026"),
        ]
        for (url, service, id) in links {
            let link = SongLink.parse(url)
            check(link?.service == service && link?.id == id, "parse \(service.label): \(id)")
        }
        for url in ["https://www.youtube.com/playlist?list=PL1", "https://www.youtube.com/@someone", "https://www.deezer.com/en/album/1",
                    "https://tidal.com/browse/album/1", "https://soundcloud.com/forss", "https://soundcloud.com/forss/sets/x",
                    "https://soundcloud.com/discover/sets", "https://www.mixcloud.com/discodasco/", "https://www.nts.live/shows/floating-points",
                    "https://youtube.com.evil.example/watch?v=dQw4w9WgXcQ", "https://www.youtube.com/watch?v=short"] {
            check(SongLink.parse(url) == nil, "rejected: \(url)")
        }

        var found: [Song] = []
        for (url, service, _) in links where ["dQw4w9WgXcQ", "3135555", "1550548", "flickermood", "disco-dasco", "floating-points-21st"]
            .contains(where: url.contains) {
            let song = try await Lookup.song(for: SongLink.parse(url)!, addedBy: "t")
            found.append(song)
            check(!song.title.isEmpty && !song.artist.isEmpty && song.isSafe && song.artwork != nil, "lookup (live): \(service.label) - \(song.title)")
        }
        check(found.first { $0.service == .tidal }?.artist == "Daft Punk" && found.first { $0.service == .tidal }?.title == "Digital Love", "tidal title split")
        check(found.first { $0.service == .soundcloud }?.title == "Flickermood", "soundcloud title tidy")
        check(found.first { $0.service == .mixcloud }.map { $0.isMix } == true && found.first { $0.service == .nts }.map { $0.isMix } == true, "mixes flagged")

        let dz = found.first { $0.service == .deezer }!
        let dzToApple = await Lookup.playback(for: dz, in: .appleMusic)
        check(dz.title == "Digital Love" && !dzToApple.isSearch, "deezer to apple match (live)")
        let appleToDeezer = await Lookup.playback(for: found.first { $0.service == .tidal }!, in: .deezer)
        check(!appleToDeezer.isSearch && appleToDeezer.urls[0].absoluteString.hasPrefix("deezer://www.deezer.com/track/"), "apple to deezer match (live)")
        let notOnDeezer = await Lookup.playback(for: a, in: .deezer)
        check(notOnDeezer.isSearch && notOnDeezer.urls[0].host == "www.deezer.com", "no deezer match falls back to search")
        let toTidal = await Lookup.playback(for: a, in: .tidal)
        check(toTidal.isSearch && toTidal.urls[0].host == "listen.tidal.com", "tidal falls back to search")
        let mixOpen = await Lookup.playback(for: found.first { $0.service == .mixcloud }!, in: .spotify)
        check(!mixOpen.isSearch && mixOpen.urls[0].host == "www.mixcloud.com", "mixes open on their own page")
        check(Service.players.count == 5 && !Service.players.contains(.mixcloud), "mix services are not players")

        func yt(_ title: String, _ artist: String) -> Song {
            Song(service: .youtube, trackID: "dQw4w9WgXcQ", country: nil, title: title, artist: artist, seconds: nil, artwork: nil, addedBy: "t", addedAt: Date())
        }
        check(Lookup.searchTerm(for: yt("Fasso", "Eboni Band")) == "Eboni Band Fasso", "youtube music track keeps its artist")
        check(Lookup.searchTerm(for: yt("Rick Astley - Never Gonna Give You Up (Official Video) (4K Remaster)", "Rick Astley")) == "Rick Astley - Never Gonna Give You Up", "youtube video title not doubled")

        var noted = yt("Fasso", "Eboni Band")
        check(noted.isSafe, "no note is fine")
        noted.note = "for the drive on Friday"
        check(noted.isSafe, "short note is fine")
        noted.note = String(repeating: "x", count: Song.noteLimit + 1)
        check(!noted.isSafe, "over-long note rejected")
        let withNote = #"[{"service":"spotify","trackID":"6DLIA4CxJsCYISx81qob0H","title":"A","artist":"B","addedBy":"c","addedAt":1700000000,"note":"play loud"}]"#
        let dec2 = JSONDecoder(); dec2.dateDecodingStrategy = .secondsSince1970
        check((try? dec2.songs(from: Data(withNote.utf8)).first?.note) == "play loud", "note comes through from the bucket")

        // What the players report.
        check(NowPlaying.parse("Spotify", "playing\nspotify:track:6DLIA4CxJsCYISx81qob0H\n")?.playing == true, "spotify now playing")
        check(NowPlaying.parse("Spotify", "paused\nspotify:track:6DLIA4CxJsCYISx81qob0H")?.playing == false, "spotify paused")
        check(NowPlaying.parse("Spotify", "playing\nspotify:ad:abc") == nil, "spotify ads are not songs")
        check(NowPlaying.parse("Spotify", "playing\nspotify:local:a:b") == nil, "local files are not shareable")
        check(NowPlaying.parse("Music", "playing\nNever Gonna Leave You\nEvans Pyramid\n405")?.found
              == .appleMusic(title: "Never Gonna Leave You", artist: "Evans Pyramid", seconds: 405), "music now playing")
        check(NowPlaying.parse("Music", "stopped\n") == nil, "nothing loaded")
        let link = await Lookup.appleLink(title: "Never Gonna Leave You", artist: "Evans Pyramid", seconds: 405)
        check(link?.id == "880856564", "music track matched on Apple Music (live)")
        check(await Lookup.appleLink(title: "zzqx not a real song", artist: "nobody qq", seconds: 100) == nil, "unmatched track gives nothing")

        // An older bucket entry must not break loading, and a newer service must not either.
        let mixed = #"[{"service":"spotify","trackID":"6DLIA4CxJsCYISx81qob0H","title":"A","artist":"B","addedBy":"c","addedAt":1700000000},{"service":"futureService","trackID":"x","title":"A","artist":"B","addedBy":"c","addedAt":1700000000}]"#
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .secondsSince1970
        check((try? decoder.songs(from: Data(mixed.utf8)).count) == 1, "unknown services are skipped, not fatal")

        var old = a
        old.addedAt = Date().addingTimeInterval(-lifetime - 1)
        check(old.isExpired() && !a.isExpired(), "expiry")
        check(a.timeLeft(at: a.addedAt.addingTimeInterval(86_400)) == "6d left", "time left")
        check(a.timeLeft(at: a.addedAt.addingTimeInterval(-50)) == "7d left", "stale clock never shows 8 days")

        check(a.isSafe && s.isSafe, "real songs pass the safety check")
        var bad = s
        bad.artwork = "file:///etc/passwd"
        check(!bad.isSafe, "non-https artwork rejected")
        bad.artwork = "https://tracker.example/pixel.png"
        check(!bad.isSafe && Song.isCoverURL("https://i.scdn.co/image/x") && !Song.isCoverURL("https://evilscdn.co/x"),
              "covers only from the services' own servers")
        check(Remote.normalise(" AB12-cd34-ef56-7890 ") == "ab12cd34ef567890", "invite code cleanup")
        check(Remote.normalise("nope") == nil, "short code rejected")
        let words = "sleepy-mango-disco-otter-0421"
        check(Remote.normalise(" Sleepy-Mango-Disco-Otter-0421\n") == words, "word code")
        check(Remote.normalise(Remote.invite(to: "Friday-night in 2026", code: words)) == words, "code found in invite message")
        check(Remote.normalise("sleepy-mango-disco-otter-04219") == nil, "over-long number rejected")

        // Against the stand-in server in the scratch folder, when one is running.
        if let url = ProcessInfo.processInfo.environment["FAKE_URL"] {
            let remote = Remote(config: SharingConfig(url: url, key: "test-key"))
            let code = try await remote.createBucket()
            try await remote.add(a, to: code)
            try await remote.add(s, to: code)
            let got = try await remote.songs(in: code)
            check(got.count == 2 && got.contains { $0.title == a.title && $0.country == "gb" }, "add and list")
            try await remote.remove(a, from: code)
            let left = try await remote.songs(in: code)
            check(left.count == 1 && left[0].service == .spotify, "remove")
            do { _ = try await remote.songs(in: "0000000000000000"); check(false, "unknown code") }
            catch { check(error.localizedDescription == "No bucket has that invite code.", "unknown code message") }
        }

        if let path = CommandLine.arguments.dropFirst().first {
            old.title = "Expired song"
            var fresh = s
            fresh.addedAt = Date().addingTimeInterval(-2 * 86_400)
            var expired = old
            expired.country = "us"
            let sample = [a, fresh] + [Song(service: .spotify, trackID: "zzz", title: expired.title, artist: "x",
                                           addedBy: "t", addedAt: expired.addedAt)]
            try JSONEncoder().encode(sample).write(to: URL(fileURLWithPath: path))
        }
        exit(failures == 0 ? 0 : 1)
    }
}
