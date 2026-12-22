# Earstead Privacy Policy

Last updated: December 22, 2026

**Earstead doesn't collect any data.** The developer receives nothing from the app: no account, no analytics, no ads, no
tracking. The app talks to the Jellyfin server you sign in to, and to Apple for the free trial and the purchase. Nobody else.

## What stays on your iPhone

- Your server's address and name, your Jellyfin username, and a random ID made for this copy of the app.
- Your book list, downloaded books and covers, your place in each book, and your settings.
- The access key your server gives the app when you sign in, kept in the iPhone's Keychain.

Your password isn't saved. It is sent to your server once, when you sign in.

If you back up your iPhone, that backup may include these details, but not the downloaded books. Backups are between you
and Apple.

## What goes to your server

To sign in, list your books and download them, the app sends your server your username, the access key, the random ID, the
device's name (usually just "iPhone") and the app's version. Your server may record these, and your IP address, as it does
for any Jellyfin app. If someone else runs the server, ask them how they handle it.

Your place in a book isn't sent to the server.

An `https://` address protects this connection. A plain `http://` address, which works only on your local network, does not.

## Apple

Apple handles the App Store, payments and TestFlight under [its own privacy policy](https://www.apple.com/legal/privacy/).
The App Store version asks Apple whether you've started the free trial or bought the app. Apple's answer stays on your
iPhone, and the developer never sees who you are or how you paid.
If you've chosen to share app analytics with developers, Apple may show the developer crash reports and usage totals. They
don't include your books or your server's details. If you send feedback through TestFlight, the developer sees what you send.

## Deleting your data

- **Settings → Sign out** ends the session on your server and removes the access key from the iPhone.
- **Settings → Delete all downloads** removes the books.
- Deleting the app removes everything else. Sign out first, because iOS can keep Keychain items after an app is deleted.

## Children

The app doesn't collect data from anyone, children included.

## Changes and questions

Changes will appear on this page with a new date. Questions are welcome on the
[support page](https://github.com/SavaStosic3/jellyfin-audiobooks/blob/main/docs/support.md).
