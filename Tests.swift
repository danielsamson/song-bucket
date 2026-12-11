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

        let match = await Lookup.playURL(for: s, in: .appleMusic)
        check(!match.isSearch && match.url.absoluteString.contains("i=880856564"), "spotify to apple match (live)")
        let search = await Lookup.playURL(for: a, in: .spotify)
        check(search.isSearch && search.url.scheme == "spotify", "apple to spotify search")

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
              "covers only from Apple and Spotify")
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
