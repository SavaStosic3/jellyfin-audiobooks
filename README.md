# Audiobooks

An iPhone audiobook player for your own [Jellyfin](https://jellyfin.org) server. Sign in, download books, and
listen offline. It is written in SwiftUI with no third-party packages, and it talks to your server and nothing
else: no accounts, no tracking.

This is an unofficial app and isn't affiliated with the Jellyfin project.

## What it does

- Lists every audiobook on the server, with search, and Downloaded and Finished filters.
- Downloads in the background, one book at a time, on Wi-Fi only unless you change that.
- Plays with the screen locked, with controls on the lock screen and in Control Center.
- Remembers your place in every book, and goes back a few seconds after a long pause.
- Chapters, a sleep timer (minutes or end of chapter), playback speed and skip lengths.

## What you need

- An iPhone on iOS 17 or later, and a Mac with Xcode 26 or later.
- A Jellyfin server with a Books library. The Jellyfin user needs **Allow media downloading**
  (Dashboard → Users).

## Build and run

1. Open `Audiobooks.xcodeproj` and run it in the simulator. That needs no setup.
2. To put it on your iPhone, make a file named `Local.xcconfig` beside `Config.xcconfig`, which git ignores:

   ```
   PRODUCT_BUNDLE_IDENTIFIER = com.yourname.audiobooks
   DEVELOPMENT_TEAM = ABCDE12345
   ```

   The team ID is under Membership details at [developer.apple.com/account](https://developer.apple.com/account).
   A free Apple account works too, but the app then has to be reinstalled every 7 days.
3. Sign in with your server's address, such as `192.168.1.10:8096`, and your Jellyfin username and password.
   Away from home, use an `https://` address: iOS only allows `http://` on the local network.

## Limits

- It plays downloaded books only; there is no streaming.
- One file per book. A book stored as a folder of files shows as Jellyfin lists it.
- Chapters come from the marks inside the file, as `.m4b` books have.
- Your place isn't sent back to Jellyfin, so other apps won't see it.
- One server and one user at a time.

## Code

| File | What's in it |
|---|---|
| `Jellyfin.swift` | The server's API, and the `Book` and `Chapter` types |
| `Store.swift` | The app's state: `library.json`, and the access token in Keychain |
| `Downloads.swift` | Background downloads and the files on disk |
| `Player.swift` | Playback, lock screen controls, sleep timer |
| `Views.swift`, `PlayerView.swift`, `Style.swift` | The screens |

## Tests

- To try the app without a server, run `python3 scripts/mock_jellyfin.py`. It serves made-up books on
  `127.0.0.1:8096`; the test sign-in is at the top of the script. It needs macOS, and `ffmpeg` for chapters.
- To check the Jellyfin code against that stand-in, on the Mac:

  ```bash
  swiftc -o "$TMPDIR/audiobooks-check" Audiobooks/Jellyfin.swift scripts/check/main.swift && "$TMPDIR/audiobooks-check"
  ```

- To draw the app icon again after changing `AppMark` in `Style.swift`:

  ```bash
  swiftc -o "$TMPDIR/audiobooks-icon" Audiobooks/Style.swift scripts/icon/main.swift && "$TMPDIR/audiobooks-icon"
  ```

## License

[MIT](LICENSE)
