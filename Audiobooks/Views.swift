import SwiftUI

struct SignInView: View {
    let store: Store
    @State private var server: String
    @State private var user: String
    @State private var password = ""
    @State private var busy = false
    @State private var found: Result<String, any Error>?     // the server's name, or why the address won't do
    @State private var error: String?

    init(store: Store) {
        self.store = store
        _server = State(initialValue: store.library.server)
        _user = State(initialValue: store.library.userName)
    }

    var body: some View {
        let url = Jellyfin.normalise(server)
        Form {
            VStack(spacing: 10) {
                AppMark()
                Text("Audiobooks").font(.largeTitle.bold())
                Text("Your Jellyfin audiobooks, offline.").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity).padding(.top, 40).listRowBackground(Color.clear)
            Section {
                TextField("Server address", text: $server, prompt: Text("192.168.1.10:8096"))
                    .keyboardType(.URL).textContentType(.URL)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
            } footer: {
                switch found {
                case .success(let name)?: Label(name, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                case .failure(let e)?: Text(e.localizedDescription).foregroundStyle(.red)
                case nil: Text("Your Jellyfin server and its port. http:// is added if you leave it out.")
                }
            }
            Section {
                TextField("Username", text: $user).textContentType(.username)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("Password", text: $password).textContentType(.password)
                    .submitLabel(.go).onSubmit(signIn)
            }
            Group {
                Button(action: signIn) {
                    Text(busy ? "Signing in…" : "Sign in").font(.headline).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .disabled(!ready)
                if let error = error ?? store.error { Text(error).foregroundStyle(.red) }
            }
            .listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0)).listRowSeparator(.hidden)
        }
        // Names the server once typing pauses, so you know you've reached the right one before the password.
        .task(id: url) {
            found = nil
            guard let url, let c = store.client(url) else { return }
            try? await Task.sleep(for: .seconds(0.6))
            guard !Task.isCancelled else { return }
            do { found = .success(try await c.info().name) } catch { if !Task.isCancelled { found = .failure(error) } }
        }
    }

    private var ready: Bool { !busy && Jellyfin.normalise(server) != nil && !user.isEmpty }      // Jellyfin allows an empty password

    private func signIn() {
        guard ready, let url = Jellyfin.normalise(server) else { return }
        busy = true
        error = nil
        Task {
            // The keyboard's suggestions add a space after the name.
            do { try await store.signIn(server: url, user: user.trimmingCharacters(in: .whitespaces), password: password) }
            catch { self.error = error.localizedDescription }
            busy = false
        }
    }
}

struct LibraryView: View {
    enum Shelf: String, CaseIterable { case all = "All", downloaded = "Downloaded", finished = "Finished", authors = "Authors" }

    let store: Store
    @State private var shelf = Shelf.all
    @State private var search = ""
    @State private var genre: String?
    @State private var author: String?
    @State private var showPlayer = false
    @Environment(\.scenePhase) private var phase

    var body: some View {
        let books = store.library.books.filter {
            (shelf != .downloaded || $0.downloadState == .downloaded) && (shelf != .finished || $0.finishedAt != nil)
                && (genre == nil || $0.genres?.contains(genre!) == true) && (author == nil || $0.author == author)
                && (search.isEmpty || $0.title.localizedStandardContains(search) || $0.author.localizedStandardContains(search))
        }
        NavigationStack {
            List {
                Section {
                    Picker("Show", selection: $shelf) {
                        ForEach(Shelf.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    if genre != nil || author != nil {
                        HStack {
                            if let genre { chip(genre) { self.genre = nil } }
                            if let author { chip(Author.title(author)) { self.author = nil } }
                        }
                    }
                    if store.offline {
                        Label("Offline. This is the list from your last visit.", systemImage: "wifi.slash")
                            .font(.subheadline).foregroundStyle(.orange)
                    }
                    if let e = store.error { Text(e).font(.subheadline).foregroundStyle(.red) }
                }
                .listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
                .listRowSeparator(.hidden)
                if shelf == .authors {
                    ForEach(Author.group(books)) { a in
                        NavigationLink { AuthorView(store: store, author: a.name) { showPlayer = true } } label: { AuthorRow(author: a) }
                    }
                } else {
                    ForEach(books) { b in BookItem(store: store, book: b) { showPlayer = true } }
                }
            }
            .overlay {
                if books.isEmpty {
                    if !search.isEmpty { ContentUnavailableView.search(text: search) }
                    else if genre != nil || author != nil {
                        ContentUnavailableView {
                            Label("No matching books", systemImage: "line.3.horizontal.decrease.circle")
                        } actions: {
                            Button("Clear filters", action: clearFilters)
                        }
                    }
                    else if store.refreshing { ProgressView() }
                    else if shelf == .downloaded { ContentUnavailableView("Nothing downloaded yet", systemImage: "arrow.down.circle") }
                    else if shelf == .finished {
                        ContentUnavailableView("Nothing finished yet", systemImage: "checkmark.circle",
                                               description: Text("Books you listen to the end show here."))
                    }
                    else if store.offline { ContentUnavailableView("Can't reach the server", systemImage: "wifi.slash", description: Text("Pull down to try again.")) }
                    else {
                        ContentUnavailableView("No audiobooks", systemImage: "books.vertical",
                                               description: Text("Add a Books library in Jellyfin, then pull down to refresh."))
                    }
                }
            }
            .listSectionSpacing(.compact)
            .searchable(text: $search, prompt: "Title or author")
            .refreshable { await store.refresh() }
            .task { await store.refresh() }
            .onChange(of: phase) { if phase == .active { Task { await store.refresh() } } }      // back from another app
            .navigationTitle("Library")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { filterMenu }
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink { SettingsView(store: store) } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Settings")
                }
            }
        }
        .safeAreaInset(edge: .bottom) { MiniPlayer(player: store.player) { showPlayer = true } }    // on Settings too
        .sheet(isPresented: $showPlayer) { PlayerView(player: store.player) }
    }

    /// Genre and author, each a submenu; the choices are what the library has.
    private var filterMenu: some View {
        let genres = Set(store.library.books.flatMap { $0.genres ?? [] }).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        let on = genre != nil || author != nil
        return Menu {
            if !genres.isEmpty {
                Picker("Genre", selection: $genre) {
                    Text("All genres").tag(String?.none)
                    ForEach(genres, id: \.self) { Text($0).tag(Optional($0)) }
                }
                .pickerStyle(.menu)
            }
            Picker("Author", selection: $author) {
                Text("All authors").tag(String?.none)
                ForEach(Author.group(store.library.books)) { Text(Author.title($0.name)).tag(Optional($0.name)) }
            }
            .pickerStyle(.menu)
            if on { Button("Clear filters", systemImage: "xmark", action: clearFilters) }
        } label: {
            Image(systemName: on ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
        }
        .accessibilityLabel("Filter").accessibilityValue(on ? "On" : "Off")
    }

    private func clearFilters() { (genre, author) = (nil, nil) }

    /// A filter that's on; tap to take it off.
    private func chip(_ name: String, remove: @escaping () -> Void) -> some View {
        Button(action: remove) {
            HStack(spacing: 5) { Text(name).lineLimit(1); Image(systemName: "xmark").font(.caption2.bold()) }
        }
        .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.small)
        .accessibilityLabel("Remove filter, \(name)")
    }
}

/// An author in the Authors list: name, and how many books.
struct AuthorRow: View {
    let author: Author

    var body: some View {
        let downloaded = author.books.count { $0.downloadState == .downloaded }
        VStack(alignment: .leading, spacing: 3) {
            Text(Author.title(author.name)).font(.headline)
            Text("\(author.books.count) \(author.books.count == 1 ? "book" : "books")" + (downloaded > 0 ? " · \(downloaded) downloaded" : ""))
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

/// One author's books: the downloaded ones, ready to play, then the rest.
struct AuthorView: View {
    let store: Store
    let author: String
    let openPlayer: () -> Void

    var body: some View {
        let books = store.library.books.filter { $0.author == author }
        let downloaded = books.filter { $0.downloadState == .downloaded }, rest = books.filter { $0.downloadState != .downloaded }
        List {
            if !downloaded.isEmpty {
                Section("Downloaded") { ForEach(downloaded) { BookItem(store: store, book: $0, openPlayer: openPlayer) } }
            }
            if !rest.isEmpty {
                Section("Not downloaded") { ForEach(rest) { BookItem(store: store, book: $0, openPlayer: openPlayer) } }
            }
        }
        .navigationTitle(Author.title(author))
    }
}

/// A book's row with what it does: tap to play, or to download after asking; swipe to delete or cancel.
struct BookItem: View {
    let store: Store
    let book: Book
    let openPlayer: () -> Void
    @State private var asking = false           // "Download (312 MB)?"

    var body: some View {
        BookRow(book: book, cover: store.cover(book), progress: store.progress[book.id]) { store.download(book.id) }
            .contentShape(.rect)
            .onTapGesture {
                if book.downloadState == .downloaded { store.player.open(book.id); openPlayer() }
                else if [.none, .failed].contains(book.downloadState) { asking = true }
            }
            .opacity(store.offline && book.downloadState != .downloaded ? 0.4 : 1)
            .swipeActions {
                if book.downloadState != .none {
                    Button { store.remove(book.id) } label: {     // not .destructive: the row stays, only the file goes
                        book.downloadState == .downloaded ? Label("Delete", systemImage: "trash") : Label("Cancel", systemImage: "xmark")
                    }
                    .tint(.red)
                }
            }
            .confirmationDialog(book.sizeBytes > 0 ? "Download (\(size(book.sizeBytes)))?" : "Download?", isPresented: $asking,
                                titleVisibility: .visible) {
                Button("Download") { store.download(book.id) }
            }
    }
}

/// A book in the library: cover, title, author and length, and on the right where its download stands.
struct BookRow: View {
    let book: Book
    let cover: URL?
    let progress: Double?
    let download: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let listened = book.finishedAt == nil && book.positionSeconds > 0 && book.durationSeconds > 0
        let big = typeSize.isAccessibilitySize       // the biggest text sizes: stack, so titles get the full width
        let layout = big ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Cover(url: cover).overlay(alignment: .bottom) {
                if listened { Bar(progress: book.positionSeconds / book.durationSeconds, color: .white).padding(6) }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(book.title).font(.headline).lineLimit(big ? nil : 2)
                Text([book.author.isEmpty ? nil : book.author, detail].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(big ? nil : 2)
                if book.downloadState == .failed, let e = book.downloadError {
                    Text(e).font(.caption).foregroundStyle(.red)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            if !big { Spacer(minLength: 0) }
            control.buttonStyle(.borderless)
        }
        .padding(.vertical, 2)
    }

    /// "Finished", "2 hr, 10 min left" once started, or the length.
    private var detail: String? {
        if book.finishedAt != nil { return "Finished" }
        guard book.durationSeconds > 0 else { return nil }
        if book.positionSeconds > 0 { return duration(max(book.durationSeconds - book.positionSeconds, 60)) + " left" }
        return duration(book.durationSeconds)
    }

    @ViewBuilder private var control: some View {
        switch book.downloadState {
        case .none:
            Button(action: download) {
                VStack(spacing: 2) {
                    Image(systemName: "arrow.down.circle").font(.title2)
                    if book.sizeBytes > 0 { Text(size(book.sizeBytes)).font(.caption2).monospacedDigit() }
                }
            }
            .accessibilityLabel("Download" + (book.sizeBytes > 0 ? ", \(size(book.sizeBytes))" : ""))
        case .queued:
            Text("Waiting").font(.caption.weight(.medium)).foregroundStyle(.secondary)
        case .downloading:
            let p = progress ?? 0
            ZStack {
                Ring(progress: p, color: .indigo, width: 4)
                Text("\(Int(p * 100))%").font(.caption2.bold()).monospacedDigit()
            }
            .frame(width: 42, height: 42)
            .accessibilityElement().accessibilityLabel("Downloading, \(Int(p * 100)) percent")
        case .downloaded:
            Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(.green).accessibilityLabel("Downloaded")
        case .failed:
            Button("Retry", action: download).font(.subheadline.weight(.semibold))
        }
    }
}

struct SettingsView: View {
    let store: Store
    @State private var confirmSignOut = false
    @State private var confirmDeleteAll = false
    @AppStorage("wifiOnly") private var wifiOnly = true
    @AppStorage("skipBack") private var back = 15
    @AppStorage("skipForward") private var forward = 30
    @AppStorage("speed") private var speed = 1.0

    var body: some View {
        let l = store.library
        Form {
            Section("Server") {
                LabeledContent { Text(l.serverName) } label: { Label("Server", systemImage: "server.rack") }
                LabeledContent { Text(l.server).lineLimit(1).truncationMode(.middle) } label: { Label("Address", systemImage: "network") }
                LabeledContent { Text(l.userName) } label: { Label("Signed in as", systemImage: "person.crop.circle.fill") }
                Button("Sign out", role: .destructive) { confirmSignOut = true }
                    .confirmationDialog("Sign out of \(l.serverName)?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                        Button("Sign out", role: .destructive) { Task { await store.signOut() } }
                    } message: {
                        Text("Downloaded books stay on this iPhone.")
                    }
            }
            Section("Playback") {
                Picker(selection: $back) {
                    ForEach([10, 15, 30], id: \.self) { Text("\($0) s") }
                } label: { Label("Skip back", systemImage: "gobackward") }
                Picker(selection: $forward) {
                    ForEach([15, 30, 45, 60], id: \.self) { Text("\($0) s") }
                } label: { Label("Skip forward", systemImage: "goforward") }
                Picker(selection: $speed) {
                    ForEach(Player.speeds, id: \.self) { Text("\($0.formatted())×") }
                } label: { Label("Playback speed", systemImage: "gauge.with.dots.needle.67percent") }
            }
            Section {
                Toggle(isOn: $wifiOnly) { Label("Download on Wi-Fi only", systemImage: "wifi") }
                    .onChange(of: wifiOnly) { Task { await store.restartDownloads() } }
                let used = store.storageUsed
                LabeledContent { Text(used == 0 ? "None" : size(used)).monospacedDigit() } label: { Label("Storage used", systemImage: "internaldrive") }
                Button("Delete all downloads", role: .destructive) { confirmDeleteAll = true }
                    .disabled(used == 0 && l.books.allSatisfy { $0.downloadState == .none })
                    .confirmationDialog("Delete every downloaded book?", isPresented: $confirmDeleteAll, titleVisibility: .visible) {
                        Button("Delete all", role: .destructive) { store.removeAll() }
                    } message: {
                        Text("Frees \(size(used)). Listening positions stay, and books can be downloaded again.")
                    }
            } header: {
                Text("Downloads")
            } footer: {
                Text("Downloads carry on with the app closed or the phone locked. With Wi-Fi only on, they wait for Wi-Fi.")
            }
            Section("About") {
                LabeledContent("App version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
                LabeledContent("Jellyfin version", value: l.serverVersion)
            }
        }
        .navigationTitle("Settings")
    }
}
