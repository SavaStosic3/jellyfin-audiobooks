"""A stand-in Jellyfin server on this Mac, with made-up books and a test user, for trying the app without the real one.

  python3 scripts/mock_jellyfin.py          (from Audiobooks/; serves http://127.0.0.1:8096 until stopped)

Sign in with server 127.0.0.1:8096, username tester, password test-password-1. The simulator shares the Mac's network.
Downloads are real speech made with macOS `say`, sent slowly (about 15 s each) so progress and the queue show, and
they resume from a Range header. The Long Walk Home has four chapters (needs ffmpeg). Untold Stories and
Winter Harbour refuse to download, as Jellyfin does without download permission.
"""
import email.utils, json, os, re, shutil, struct, subprocess, sys, tempfile, threading, time, zlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

USER, PASSWORD, TOKEN, USER_ID = "tester", "test-password-1", "mock-token", "u1"  # test values only
BOOKS = [  # one with AlbumArtist, one with only Artists, one with neither and no Path
    {"Id": "b1", "Name": "The Long Walk Home", "AlbumArtist": "Ada Lane", "Genres": ["Adventure", "Fiction"], "RunTimeTicks": 12 * 3600 * 10**7 + 5 * 60 * 10**7,
     "MediaSources": [{"Size": 312_000_000, "Path": "/books/Ada Lane/The Hill Road/01 - The Long Walk Home/The Long Walk Home.m4b", "Container": "m4b"}]},
    {"Id": "b2", "Name": "Rivers of Glass", "Artists": ["Ben Ortiz"], "Genres": ["Fiction"], "RunTimeTicks": 45 * 60 * 10**7,
     "MediaSources": [{"Size": 41_000_000, "Path": "/books/Rivers of Glass.mp3", "Container": "mp3"}]},
    {"Id": "b3", "Name": "Untold Stories", "AlbumArtist": "", "RunTimeTicks": 3 * 3600 * 10**7,
     "MediaSources": [{"Size": 98_000_000, "Container": "mov,mp4,m4a"}]},
    {"Id": "b4", "Name": "Winter Harbour", "AlbumArtist": "Ada Lane", "RunTimeTicks": 8 * 3600 * 10**7,
     "MediaSources": [{"Size": 236_000_000, "Path": "/books/Ada Lane/The Hill Road/02 - Winter Harbour/Winter Harbour.m4b", "Container": "m4b"}]},
    {"Id": "../library", "Name": "Not a book"},  # the app must drop it: ids become file names
]
COLOURS = {"b1": (230, 120, 40), "b2": (40, 140, 200)}  # b3 has no cover
FILES = {"b1": "The Long Walk Home.m4b", "b2": "Rivers of Glass.m4a"}  # b2's list entry says mp3: the file name wins
CHAPTERS = {"b1": ["The Road", "The River", "The Hill", "Home"]}


MAKING = threading.Lock()  # one at a time: a download waits for its audio rather than making it twice


def audio(book_id):
    with MAKING:
        return make_audio(book_id)


def make_audio(book_id):
    """A few minutes of speech for the book, made once and kept in the temp folder."""
    path = os.path.join(tempfile.gettempdir(), f"mock-jellyfin-{book_id}.m4a")
    if not os.path.exists(path):
        name = next(b["Name"] for b in BOOKS if b["Id"] == book_id)
        titles = CHAPTERS.get(book_id) if shutil.which("ffmpeg") else None
        if not titles:
            text = f"{name}. " + " ".join(f"This is sentence {i} of the test book {name}." for i in range(1, 41))
            subprocess.run(["say", "-o", path, "--data-format=aac", text], check=True)
            return path
        # One spoken part per chapter, joined into one file with chapter marks, as an .m4b has.
        listing, meta, start = [], [";FFMETADATA1"], 0
        for n, title in enumerate(titles, 1):
            part = f"{path}.{n}.aiff"
            words = f"Chapter {n}. {title}. " + " ".join(f"This is sentence {i} of chapter {n}." for i in range(1, 9))
            subprocess.run(["say", "-o", part, words], check=True)
            ms = int(float(subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", part],
                                          capture_output=True, text=True, check=True).stdout) * 1000)
            meta += ["[CHAPTER]", "TIMEBASE=1/1000", f"START={start}", f"END={start + ms}", f"title={title}"]
            listing.append(f"file '{part}'")
            start += ms
        with open(path + ".txt", "w") as f: f.write("\n".join(listing))
        with open(path + ".meta", "w") as f: f.write("\n".join(meta))
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "concat", "-safe", "0", "-i", path + ".txt", "-i", path + ".meta",
                        "-map_metadata", "1", "-map_chapters", "1", "-c:a", "aac", "-b:a", "64k", "-f", "ipod", path], check=True)
        for n in range(1, len(titles) + 1): os.remove(f"{path}.{n}.aiff")
        os.remove(path + ".txt"); os.remove(path + ".meta")
    return path


def png(rgb, size=64):
    """A solid square PNG, enough to see a cover load."""
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    rows = b"".join(b"\0" + bytes(rgb) * size for _ in range(size))
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b""))


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"  # keep-alive, as Jellyfin's own server does

    def reply(self, code, body=b"", kind="application/json"):
        body = json.dumps(body).encode() if isinstance(body, (dict, list)) else body
        self.send_response(code)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def auth(self):
        """The header every request must carry; returns its fields, or None if it's malformed."""
        h = self.headers.get("Authorization", "")
        fields = dict(re.findall(r'(\w+)="([^"]*)"', h))
        ok = h.startswith("MediaBrowser ") and all(fields.get(k) for k in ("Client", "Device", "DeviceId", "Version"))
        return fields if ok else None

    def do_GET(self):
        path = self.path.split("?")[0]
        if path == "/System/Info/Public":
            return self.reply(200, {"ServerName": "Test Server", "Version": "12.4.0", "ProductName": "Jellyfin Server"})
        if m := re.fullmatch(r"/Items/(\w+)/Images/Primary", path):
            return self.reply(200, png(COLOURS[m[1]]), "image/png") if m[1] in COLOURS else self.reply(404)
        fields = self.auth()
        if fields is None:
            return self.reply(400, b"bad Authorization header", "text/plain")
        if fields.get("Token") != TOKEN:
            return self.reply(401)
        if path == f"/Users/{USER_ID}/Items":
            return self.reply(200, {"Items": BOOKS, "TotalRecordCount": len(BOOKS)})
        if m := re.fullmatch(r"/Items/(\w+)/Download", path):
            return self.download(m[1]) if m[1] in FILES else self.reply(403)
        self.reply(404)

    def download(self, book_id):
        path = audio(book_id)
        data = open(path, "rb").read()
        start = int(m[1]) if (m := re.fullmatch(r"bytes=(\d+)-", self.headers.get("Range", ""))) else 0
        self.send_response(206 if start else 200)
        self.send_header("Content-Type", "audio/mp4")
        self.send_header("Content-Length", str(len(data) - start))
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("ETag", f'"{book_id}-{len(data)}"')
        self.send_header("Last-Modified", email.utils.formatdate(os.path.getmtime(path), usegmt=True))
        self.send_header("Content-Disposition", f'attachment; filename="{FILES[book_id]}"')
        if start:
            self.send_header("Content-Range", f"bytes {start}-{len(data) - 1}/{len(data)}")
        self.end_headers()
        step = max(len(data) // 150, 1)
        for i in range(start, len(data), step):
            self.wfile.write(data[i:i + step])
            time.sleep(0.1)

    def do_POST(self):
        fields = self.auth()
        if fields is None:
            return self.reply(400, b"bad Authorization header", "text/plain")
        if self.path == "/Users/AuthenticateByName":
            body = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))) or b"{}")
            if "Token" in fields or (body.get("Username"), body.get("Pw")) != (USER, PASSWORD):
                return self.reply(401)
            return self.reply(200, {"AccessToken": TOKEN, "User": {"Id": USER_ID, "Name": USER}})
        if self.path == "/Sessions/Logout":
            return self.reply(204)
        self.reply(404)


if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8096
    # Made while the server already answers: `say` can take minutes on a Mac in the cloud, and the checks need no audio.
    threading.Thread(target=lambda: [audio(b) for b in FILES], daemon=True).start()
    print(f"Mock Jellyfin on http://127.0.0.1:{port}", flush=True)
    ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever()
