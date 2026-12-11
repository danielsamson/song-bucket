<img src="docs/icon.png" width="128" alt="">

# Song Bucket

A little Mac menu bar app for sharing songs with friends. Drag a track in from
Spotify, or paste a link from Spotify, Apple Music, YouTube, Deezer, Tidal,
SoundCloud, Mixcloud or NTS, and everyone in the bucket sees it. After seven days it floats away. Not a playlist.

## Install

1. Download **Song-Bucket.dmg** from the [latest release](https://github.com/danielsamson/song-bucket/releases/latest).
2. Open it and drag **Song Bucket** into Applications.
3. Open it. macOS will say it can't verify the app, because it isn't notarised
   by Apple. Click **Done**, then go to System Settings > Privacy & Security and
   click **Open Anyway**.

Needs macOS 14 or newer, Apple silicon or Intel. The app updates itself from
these releases: when there is a new one, click **Update** in the panel.

## Using it

- Start a bucket from the gear and send friends the invite, or join with theirs.
- Drag a song from Spotify onto the panel or the menu bar icon, or copy a song
  link and press Cmd+V.
- Click a cover to play it in Spotify, Apple Music, YouTube Music, Deezer or Tidal,
  whichever you pick. Songs are matched across services, or searched for when there
  is no exact match. SoundCloud, Mixcloud and NTS mixes open on their own pages.
- Be in as many buckets as you like.

Anyone with a bucket's invite code can see, add and remove its songs. Only links,
titles, cover art and the names people choose are stored, never audio.

## Build it yourself

Needs the Xcode Command Line Tools.

```sh
sh build.sh && open "Song Bucket.app"
sh test.sh      # some tests call the live music services
```

Without a `sharing.json` the app keeps songs on your own Mac. To share:

1. Create a [Supabase](https://supabase.com) project.
2. Run `setup.sql` in its SQL Editor.
3. Copy `sharing.example.json` to `sharing.json` and fill in the project URL and
   **publishable** key. Never use the secret key: this file ships inside the app.

The database functions limit new buckets to 20 a day and 500 in total. Change
those in `setup.sql` if you need more.

### Releasing

Commit your changes, then:

```sh
sh release.sh              # fixes        0.2.0 -> 0.2.1
sh release.sh minor        # new features 0.2.0 -> 0.3.0
sh release.sh --dry-run    # preview, publishes nothing
```

That tests, builds and signs the app, updates `VERSION` and
[CHANGELOG.md](CHANGELOG.md), tags the commit and publishes the GitHub release.
The notes are your commit subjects since the last tag, so write them for users.

Releases are signed with a key kept outside the repository
(`~/.config/songbucket/update-key`), and the app only installs updates that match
the public key in `Update.swift`. If you fork, make your own key with
`swift sign.swift keygen <file>`, and change `publicKey` and `repo` in
`Update.swift`.

## License

[MIT](LICENSE). Not affiliated with Spotify, Apple, Google, Deezer, Tidal, SoundCloud, Mixcloud, NTS or Supabase. Service names and logos belong to their owners and are shown only to say where a song is from; the glyphs come from [Simple Icons](https://simpleicons.org) (CC0), and the NTS logo from [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:NTS_Radio_logo.svg) (public domain).
