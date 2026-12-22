# Earstead Support

**Found a bug, or have a question?** [Open an issue](https://github.com/SavaStosic3/jellyfin-audiobooks/issues/new/choose).
Please leave out your server's address and your password. For a security problem, use
[Report a vulnerability](https://github.com/SavaStosic3/jellyfin-audiobooks/security/advisories/new), which is private.

## Common questions

**What do I need?** A Jellyfin server with a Books library that has audiobooks in it, and an iPhone on iOS 17 or later.
Earstead comes with no books.

**How does the free trial work?** Everything is open for 7 days. Then one payment unlocks the app for life. There's no
subscription, and nothing is charged unless you choose to unlock.

**My trial ended. Are my books gone?** No. Your downloads and your place in each book are still on your iPhone, and come back
when you unlock the app.

**I already paid, but the app is locked.** Tap Restore purchase, with the same Apple Account you bought it with. For a refund,
go to [reportaproblem.apple.com](https://reportaproblem.apple.com).

**It can't find my server.** Check that your iPhone is on the same network, and add the port, as in `192.168.1.10:8096`. In
iPhone Settings → Apps → Earstead, Local Network must be on.

**It doesn't work away from home.** iOS allows plain `http://` only on your local network. Away from home, your server needs
an `https://` address.

**A book won't download.** In Jellyfin, go to Dashboard → Users → your user, and turn on **Allow media downloading**. If you're
not on Wi-Fi, turn off **Download on Wi-Fi only** in Earstead's settings.

**Can I stream a book?** No. Earstead plays downloaded books, so they work anywhere.

**How do I add a widget?** Hold an empty spot on your Home Screen, tap Edit → Add Widget and search for Earstead. For the Lock
Screen, hold it, tap Customize → Lock Screen, then tap the space under the clock.

**My series aren't grouped.** Lay the folders out as `Author/Series/Book`, with a number at the start of each book's name, as in
`02 - Title`.

**There are no chapters.** Chapters come from inside the file, as most `.m4b` books have. MP3 files often have none.

**Does my place sync with Jellyfin?** No, it stays on your iPhone.

[Privacy policy](privacy.md) · [Terms of use](terms.md) · [Source code](https://github.com/SavaStosic3/jellyfin-audiobooks)
