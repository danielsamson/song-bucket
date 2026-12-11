<img src="docs/icon.png" width="128" alt="">

# Song Bucket

A little Mac menu bar app for sharing songs with friends. Drag a track in from
Spotify, or paste a Spotify or Apple Music link, and everyone in the bucket sees
it. After seven days it floats away. Not a playlist.

## Install

1. Download **Song-Bucket.zip** from the [latest release](https://github.com/danielsamson/song-bucket/releases/latest).
2. Unzip it and drag **Song Bucket** into Applications.
3. Open it. macOS will say it can't verify the app, because it isn't notarised
   by Apple. Click **Done**, then go to System Settings > Privacy & Security and
   click **Open Anyway**.

Needs macOS 14 or newer, Apple silicon or Intel. The app updates itself from
these releases: when there is a new one, click **Update** in the panel.

## Using it

- Start a bucket from the gear and send friends the invite, or join with theirs.
- Drag a song from Spotify onto the panel or the menu bar icon, or copy a song
  link and press Cmd+V.
- Click a cover to play it in Spotify or Apple Music.
- Be in as many buckets as you like.

Anyone with a bucket's invite code can see, add and remove its songs. Only links,
titles, cover art and the names people choose are stored, never audio.

## Build it yourself

Needs the Xcode Command Line Tools.

```sh
sh build.sh && open "Song Bucket.app"
sh test.sh      # some tests call the live Apple and Spotify pages
```

Without a `sharing.json` the app keeps songs on your own Mac. To share:

1. Create a [Supabase](https://supabase.com) project.
2. Run `setup.sql` in its SQL Editor.
3. Copy `sharing.example.json` to `sharing.json` and fill in the project URL and
   **publishable** key. Never use the secret key: this file ships inside the app.

The database functions limit new buckets to 20 a day and 500 in total. Change
those in `setup.sql` if you need more.

### Releasing

Change `VERSION`, commit, then run `sh release.sh`. Releases are signed with a
key kept outside the repository (`~/.config/songbucket/update-key`), and the app
only installs updates that match the public key in `Update.swift`. If you fork,
make your own key with `swift sign.swift keygen <file>`, and change `publicKey`
and `repo` in `Update.swift`.

## License

[MIT](LICENSE). Not affiliated with Spotify, Apple or Supabase.
