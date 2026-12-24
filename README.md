<div align="center">

<img src="docs/icon.png" width="112" alt="Earstead app icon: headphones inside a progress ring">

# Earstead

**Your Jellyfin audiobooks on your iPhone, offline.**

![iOS 17+](https://img.shields.io/badge/iOS-17%2B-5B4BDB) ![SwiftUI](https://img.shields.io/badge/SwiftUI-no%20dependencies-5B4BDB) [![MIT license](https://img.shields.io/badge/license-MIT-5B4BDB)](LICENSE)

<img src="docs/library.png" width="130" alt="The library, with the books in progress on top"> <img src="docs/widgets.png" width="130" alt="The large and small widgets on the Home Screen, with books to pick up and a play button for each"> <img src="docs/lock-screen.png" width="130" alt="The Lock Screen widgets, with the time left in the book and a play button"> <img src="docs/player.png" width="130" alt="The player, with cover, chapter, scrubber and skip buttons"> <img src="docs/authors.png" width="130" alt="The Authors tab"> <img src="docs/chapters.png" width="130" alt="The chapter list, in dark mode">

</div>

Earstead is an open source iPhone audiobook player for [Jellyfin](https://jellyfin.org). Sign in to your own server,
download books at home, and listen anywhere. The app talks to your server and nothing else: no other account, no ads,
no tracking.

**For the lazy:** [get it on the App Store](https://apps.apple.com/app/id6850503508). Free for 7 days, then $0.99 once,
which is cheaper than an afternoon with Xcode signing. **For everyone else:** it's free, and the build steps are
[below](#get-started).

## Features

- **Offline first.** Books download in the background, one at a time, on Wi-Fi only unless you change that.
- **Keeps your place.** Every book opens where you left it, and the latest ones wait under Continue listening.
- **Easy to find things.** Search, browse by author, filter by genre, author or series, and see what's downloaded or finished.
- **Series in order.** Book 1, 2, 3, read from your folders.
- **Made for listening.** Chapters, a speed for each book, your choice of skip lengths, and lock screen controls.
- **Widgets.** Your book on the Home Screen or Lock Screen, in six sizes: its cover, how much is left, and a play button.
- **Sleep timer.** Set minutes, or stop at the end of the chapter. The sound fades out.
- **Looks the way you like.** Six themes, each light and dark: Page, Linen, Tide, Plum, Lamplight and Reading Room. Or iOS's own look with one of seven highlight colors. Large text and VoiceOver work too.

<div align="center">

<img src="docs/themes.png" width="800" alt="The library in the six themes: Page, Linen and Tide in light, then Plum, Lamplight and Reading Room in dark">

</div>

## Get started

You need a Mac with Xcode 26 or later, an iPhone on iOS 17 or later, and a Jellyfin server with a Books library.

1. **Allow downloads in Jellyfin.** In Dashboard → Users → your user, turn on **Allow media downloading**.
2. **Set up signing.** Make a file named `Local.xcconfig` beside `Config.xcconfig`. Git ignores it.

   ```
   PRODUCT_BUNDLE_IDENTIFIER = com.yourname.audiobooks
   DEVELOPMENT_TEAM = ABCDE12345
   ```

   Your team ID is under Membership details at [developer.apple.com/account](https://developer.apple.com/account).
   A free Apple account works too, but the app then has to be reinstalled every 7 days.
3. **Run it.** Open `Audiobooks.xcodeproj`, pick your iPhone and press Run.
4. **Sign in** with your server's address, such as `192.168.1.10:8096`, and your Jellyfin username and password.

> [!NOTE]
> Away from home, use an `https://` address. iOS only allows plain `http://` on your local network.

## Questions

### Can you play Jellyfin audiobooks on an iPhone?

Yes. Earstead signs in to your Jellyfin server, lists the audiobooks in your Books libraries, and downloads the ones you
pick. They keep playing when the iPhone is locked.

### Does it work offline?

Yes. Every book you've downloaded plays without a connection. Earstead doesn't stream, so a book has to be downloaded first.

### Which audiobook files does it play?

One file per book, such as M4B, M4A or MP3. Chapters come from the marks inside the file, as most M4B books have.

### How should audiobooks be organized in Jellyfin?

Put them in a library of the type Books, with a folder for each book. Add a series folder to get books in order:

```
Audiobooks/
  Author/
    Book/Book.m4b
    Series/
      01 - First Book/First Book.m4b
      02 - Second Book/Second Book.m4b
```

### Does it sync your place with Jellyfin?

No. Your place stays on the iPhone.

## Good to know

- A book stored as a folder of files shows however Jellyfin lists it. One file per book works best.
- Hold a book in the library to mark it finished or start it over.
- Series come from folders laid out as `Author/Series/Book`, since Jellyfin doesn't send them for audiobooks. A number at
  the start of the book's name, as in `02 - Title`, sets the order. Without such folders, books by the same author that
  share an album tag count as a series.
- It keeps one server and one user at a time.
- The project was called Audiobooks before version 1.1, and the code still uses that name.

See also [help and support](docs/support.md), the [privacy policy](docs/privacy.md) and the [terms of use](docs/terms.md).

## Development

To try the app in the simulator without a server or any signing, start the stand-in, which serves made-up books:

```bash
python3 scripts/mock_jellyfin.py
```

Sign in to `127.0.0.1:8096` with the test account at the top of the script. It needs macOS, and `ffmpeg` for chapters.

To run the checks on the Mac, against the same stand-in:

```bash
swiftc -o "$TMPDIR/audiobooks-check" Audiobooks/Jellyfin.swift Audiobooks/Glance.swift Audiobooks/Themes.swift scripts/check/main.swift && "$TMPDIR/audiobooks-check"
```

To draw the app icon again after changing `AppMark` in `Style.swift`:

```bash
swiftc -o "$TMPDIR/audiobooks-icon" Audiobooks/Style.swift scripts/icon/main.swift && "$TMPDIR/audiobooks-icon"
```

| File | What's in it |
|---|---|
| `Jellyfin.swift` | The server's API, and the `Book`, `Author`, `Series` and `Chapter` types |
| `Store.swift` | The app's state: `library.json`, and the access token in Keychain |
| `Downloads.swift` | Background downloads and the files on disk |
| `Player.swift` | Playback, lock screen controls and the sleep timer |
| `Views.swift`, `PlayerView.swift`, `Style.swift` | The screens |
| `Themes.swift`, `Look.swift` | The themes' colors and fonts, and how the screens get them |
| `Widgets/Widgets.swift`, `Glance.swift` | The widgets, and what the app tells them |
| `Unlock.swift`, `Welcome.swift` | The App Store version's welcome page, 7-day trial and one-time unlock. A copy you run from Xcode has nothing to buy |

Bug reports and pull requests are welcome. GitHub runs the checks and a build on each pull request. Report security problems
privately, with **Report a vulnerability** under the Security tab.

## License

[MIT](LICENSE). This is an unofficial app, not affiliated with the Jellyfin project. The books in the screenshots are made up.
