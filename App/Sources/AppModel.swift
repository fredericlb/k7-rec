// The app's state holder; it only talks to the seams, `live()` is the one place that builds the real ones.
import Observation
import RehearsalAudio
import RehearsalStore
import SwiftUI

@Observable @MainActor
final class AppModel {
    let library: SongLibrary
    let recorder: TakeRecording
    let player: TakePlaying
    let scorePlayer: ScorePlaying
    /// The piano the training exercises sound notes through, and what they keep (docs/training.md).
    let tones: TonePlaying
    let training: TrainingProgress
    /// The MIDI keyboards the exercises listen to.
    let midi: MIDIKeys
    let moments: MomentKeeping
    let prefs: SongPrefs
    let stems: StemMaking
    let lyrics: LyricsFetching
    let server: ServerAccount
    let metronome = MetronomeControl()
    var recording = false
    /// The song the running take belongs to, nil for a take of its own; its page scrolls with the take.
    private(set) var takeSongID: String?
    /// Whether the take panel (controls, highlights, metronome) is shown over the current screen.
    var recorderOpen = false
    /// The song whose page is open in the Songs tab.
    var shownSong: Song?
    /// Whether the Songs tab is the one in front; the other tabs keep their pages alive behind it.
    var songsInFront = true
    /// The song a take started now belongs to: the open song's, while the Songs tab is in front.
    var songForTake: Song? { songsInFront ? shownSong : nil }
    /// The level of what is heard or recorded now, linear; nil when nothing plays or records (the backdrop drifts).
    var soundLevel: Double? {
        if recording { return recorder.paused ? 0 : recorder.level }
        return player.isPlaying ? player.level : nil
    }
    /// The take just stopped, for the Takes tab to open; the tab clears it once shown.
    var stoppedTake: String?
    /// A song another app just handed over (the share sheet, Open in) or one just made, for the Songs tab to open; cleared once shown.
    var sharedSong: String?
    /// Set when a shared file just became a production, for the tabs to bring Productions forward; cleared once shown.
    var sharedProduction = false
    private(set) var lyricsBusy = false
    /// True while the instrumental is being mixed from the stems.
    private(set) var mixing = false
    /// Whether an import looks its songs up on LRCLIB; the UI tests turn it off.
    var looksUpLyrics = true
    var notice: String?
    /// The audio file the user added by hand or another app shared; Productions lists it by name.
    var productions = ProductionLibrary()
    /// True while the published productions are being sent to the file server.
    private(set) var productionsSyncing = false
    /// An audio file another app just shared, until the user says whether it is a song or a production.
    var pendingShare: URL?
    @ObservationIgnored private let deactivate: () -> Void
    @ObservationIgnored var sync: SyncDriver?
    /// The push to the user's Android phone; it refuses to send until the library is open (docs/push.md).
    var androidPush = AndroidPush()
    /// The server a phone drives a recording through; nil until the live model makes it (docs/remote.md).
    var remote: RemoteServer?

    init(
        library: SongLibrary? = nil,
        recorder: TakeRecording? = nil,
        player: TakePlaying? = nil,
        scorePlayer: ScorePlaying? = nil,
        tones: TonePlaying? = nil,
        training: TrainingProgress? = nil,
        midi: MIDIKeys? = nil,
        moments: MomentKeeping? = nil,
        prefs: SongPrefs? = nil,
        stems: StemMaking? = nil,
        lyrics: LyricsFetching? = nil,
        server: ServerAccount? = nil,
        deactivate: @escaping () -> Void = { AudioSessionConfig.deactivate() }
    ) {
        self.deactivate = deactivate
        self.prefs = prefs ?? SongPrefs()
        self.library = library ?? FakeSongLibrary()
        self.recorder = recorder ?? FakeTakeRecorder()
        self.player = player ?? FakeTakePlayer()
        self.scorePlayer = scorePlayer ?? FakeScorePlayer()
        self.tones = tones ?? FakeTonePlayer()
        self.midi = midi ?? FakeMIDIKeys()
        self.training = training ?? TrainingProgress(defaults: UserDefaults(suiteName: "training-\(UUID().uuidString)") ?? .standard)
        self.moments = moments ?? FakeMomentKeeper()
        self.stems = stems ?? FakeStemMaker()
        self.lyrics = lyrics ?? FakeLyricsFetcher()
        self.server = server ?? ServerAccount()
        self.player.onIdle = { [weak self] in self?.listeningTo = nil; self?.restSession() }
        metronome.onStop = { [weak self] in self?.restSession() }
        self.scorePlayer.onIdle = { [weak self] in self?.restSession() }
    }

    /// Gives the audio session back once nothing records, plays or clicks, so other apps' music resumes.
    func restSession() {
        if !recording, !player.isPlaying, !scorePlayer.isPlaying, !metronome.running { deactivate() }
    }

    /// The real seams over the app's files; a store that cannot open falls back to memory, with a notice.
    static func live(paths: AppPaths = .live()) -> AppModel {
        paths.adoptLocalFiles(from: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0])
        try? paths.create()
        var failure: String?
        let store: Store
        var opened = true
        do { store = try Store(url: paths.database) } catch {
            failure = "The library could not be opened: \(error.localizedDescription)"
            store = try! Store()
            opened = false
        }
        let prefs = SongPrefs()
        let model = AppModel(
            library: StoreSongLibrary(store: store, songsFolder: paths.songs),
            recorder: StoreTakeRecorder(store: store, takesFolder: paths.takes, headsetInput: { prefs.headsetInput }),
            player: PackagePlayer(), scorePlayer: MIDIScorePlayer(), tones: SamplerTones(), training: TrainingProgress(), midi: CoreMIDIKeys(), moments: StoreMoments(store: store),
            prefs: prefs, stems: LiveStemMaker(songs: paths.songs, models: paths.models), lyrics: LRCLibClient(), server: ServerAccount(files: ServerFiles(), secrets: KeychainStore()))
        model.notice = failure
        model.productions = ProductionLibrary(folder: paths.productions)
        model.looksUpLyrics = !DebugLaunch.noLyricsLookup
        // A library that fell back to memory is never mirrored: its emptiness would read as deletions.
        if opened {
            let driver = SyncDriver(store: store, paths: paths)
            model.sync = driver
            model.androidPush = AndroidPush(secrets: KeychainStore(), root: paths.songs.deletingLastPathComponent(), records: { try await driver.snapshot() })
            (model.recorder as? StoreTakeRecorder)?.onDeleted = { driver.deleted(takeID: $0) }
        }
        model.remote = RemoteServer(model: model)
        return model
    }

    func startTake(song: Song? = nil) async {
        guard !recording else { return }
        let title = song?.title ?? "Take " + Date().formatted(date: .abbreviated, time: .shortened)
        recording = await recorder.start(songID: song?.id ?? "", title: title)
        takeSongID = recording ? song?.id : nil
        if !recording { notice = "The recording could not start: " + (recorder.failure ?? "the microphone did not answer.") }
    }

    /// Ends the take and, once it is saved, closes the panel and opens the take's page.
    @discardableResult
    func stopTake() async -> String? {
        stopListening()
        let saved = await recorder.stop()
        recording = false
        takeSongID = nil
        notice = recorder.failure ?? notice
        restSession()
        if let saved {
            recorderOpen = false
            stoppedTake = saved
        }
        return saved
    }

    func resumeTake() async {
        stopListening()
        await recorder.resume()
        notice = recorder.failure ?? notice
        if !recorder.isRecording { recording = false; takeSongID = nil; restSession() }
    }

    /// The player's id for what the running take recorded; it grows, so it is loaded afresh each time.
    private static let liveID = "live-take"

    /// The highlight now heard, nil when none.
    private(set) var listeningTo: Int?

    /// Hears a highlight of the running take in a loop: the take rests first, so the speaker is never recorded; a second tap stops it.
    func listen(to highlight: Highlight) {
        if listeningTo == highlight.id, player.isPlaying { player.toggle(); return }
        guard let heard = recorder.listen(to: highlight) else { notice = "That highlight cannot be played yet."; return }
        player.unload()
        load(Self.liveID, url: heard.url)
        player.setGain(heard.gain)
        player.setRange(heard.span, loops: true)
        player.seek(to: heard.span.lowerBound)
        listeningTo = highlight.id
        if !player.isPlaying { player.toggle() }
    }

    private func stopListening() {
        guard listeningTo != nil else { return }
        player.unload()
        listeningTo = nil
    }

    /// At launch: raw takes a crash left become saved takes.
    func recoverTakes() async {
        let n = await recorder.recoverLeftovers()
        if n > 0 { notice = n == 1 ? "A take from the last session was recovered." : "\(n) takes from the last session were recovered." }
        if recorder.unrecovered > 0 { notice = "\(recorder.unrecovered) unfinished takes could not be recovered; they stay in the Takes folder." }
    }

    func importURLs(_ urls: [URL]) async {
        await library.refresh()
        let known = Set(library.songs.map(\.id))
        if let failure = await library.importURLs(urls) { notice = failure }
        await fetchLyricsForNewSongs(besides: known)
    }

    /// An audio file another app shared with K7 REC: held until the user chooses a song or a production (docs/app.md).
    func openShared(_ url: URL) async {
        if let link = K7Link(url) { return await open(link) }
        guard url.isFileURL else { return await takeInbox() }
        pendingShare = url
    }

    /// A widget's tap: a take starts and its panel shows (a running one is only shown), or a song opens.
    private func open(_ link: K7Link) async {
        switch link {
        case .record:
            if !recording { await startTake() }
            recorderOpen = recording
        case .song(let id):
            await library.refresh()
            recorderOpen = false
            sharedSong = id
        }
    }

    /// The next file the share extension left in the App Group inbox, asked about like any shared file; one at a time.
    func takeInbox() async {
        guard pendingShare == nil, let next = ShareInbox.waiting().first else { return }
        pendingShare = next
    }

    /// Sends every version of a published production the server does not hold yet, oldest first; it stops at the first
    /// failure (said when `announce`, kept quiet when it is a retry) and the next try goes on from there.
    func syncProductions(announce: Bool = false) async {
        guard server.connected, !productionsSyncing else { return }
        productionsSyncing = true
        defer { productionsSyncing = false }
        for production in productions.productions where production.published {
            for version in production.pending {
                let name = productions.remoteName(of: version, in: production)
                do {
                    try await server.uploadProduction(version.audioURL, as: name)
                    productions.markUploaded(version.number, of: production, as: name)
                } catch {
                    if announce { notice = "\(production.name) could not be sent to the server: \(error.localizedDescription)" }
                    return
                }
            }
        }
    }

    /// Publishes a production, which sends its versions to the server now, or stops keeping it there.
    func setPublished(_ published: Bool, for production: Production) async {
        if let failure = productions.setPublished(published, for: production) { notice = failure; return }
        if published { await syncProductions(announce: true) }
    }

    /// The next version of a production; a published one is sent to the server at once.
    func addProductionVersion(_ url: URL, to production: Production) async {
        if let failure = productions.addVersion(url, to: production) { notice = failure; return }
        await syncProductions(announce: true)
    }

    enum ShareChoice { case song, production, version(of: Production) }

    /// Keeps the shared file as a song (imported, then opened), as a production (copied, named for the file) or as the
    /// next version of one; the choice is made on `url`, which the dialog held, since `pendingShare` is cleared by then.
    func keepShared(_ url: URL, as choice: ShareChoice) async {
        pendingShare = nil
        switch choice {
        case .production:
            if let failure = productions.add([url]) { notice = failure } else { sharedProduction = true }
        case .version(let production):
            if let failure = productions.addVersion(url, to: production) { notice = failure } else { sharedProduction = true; Task { await syncProductions(announce: true) } }
        case .song:
            await library.refresh()
            let known = Set(library.songs.map(\.id))
            await importURLs([url])
            sharedSong = library.songs.first { !known.contains($0.id) }?.id
        }
        Self.dropInboxCopy(url)
    }

    /// The user turned a shared file down; iOS's Inbox copy goes.
    func dropShared(_ url: URL) {
        pendingShare = nil
        Self.dropInboxCopy(url)
    }

    /// A song the user makes without audio: no playing, and its lyrics are not looked up (docs/app.md); it opens.
    func createSong(title: String, artist: String) async {
        let (t, a) = (title.trimmingCharacters(in: .whitespacesAndNewlines), artist.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !t.isEmpty else { notice = "Enter a title."; return }
        switch await library.createSong(title: t, artist: a) {
        case .success(let id): sharedSong = id
        case .failure(let e): notice = e.message
        }
    }

    /// Marks the song a favourite, or not; the Songs list shows favourites first.
    func toggleFavorite(_ song: Song) async {
        if let failure = await library.setFavorite(!song.favorite, for: song) { notice = failure }
    }

    /// Puts the capo on a fret, 0 to 12; 0 takes it off.
    func setCapo(_ fret: Int, of song: Song) async {
        if let failure = await library.setCapo(fret, for: song) { notice = failure }
    }

    /// iOS copies a file it cannot open in place into Documents/Inbox; once imported, that copy goes.
    static func dropInboxCopy(_ url: URL, documents: URL? = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first) {
        if ShareInbox.isInbox(url) { return ShareInbox.remove(url) }
        guard let documents else { return }
        let inbox = documents.appendingPathComponent("Inbox", isDirectory: true).standardizedFileURL.path + "/"
        if url.standardizedFileURL.path.hasPrefix(inbox) { try? FileManager.default.removeItem(at: url) }
    }

    /// Downloads the picked files of the user's server and imports them as any picked audio; false when a download failed.
    func importFromServer(_ paths: [String]) async -> Bool {
        do {
            let got = try await server.fetch(paths)
            defer { try? FileManager.default.removeItem(at: got.folder) }
            await importURLs(got.urls)
            return true
        } catch {
            notice = error.localizedDescription
            return false
        }
    }

    /// Writes a song the user misses into MISSING-SONGS.md on the file server, and says what came of it.
    func reportMissingSong(artist: String, title: String) async {
        let (a, t) = (artist.trimmingCharacters(in: .whitespacesAndNewlines), title.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !a.isEmpty, !t.isEmpty else { notice = "Enter an artist and a title."; return }
        do {
            try await server.addMissingSong(artist: a, title: t)
            notice = "\(ServerAccount.tidy(a)) - \(ServerAccount.tidy(t)) was added to MISSING-SONGS.md."
        } catch { notice = error.localizedDescription }
    }

    /// Looks up the lyrics of the user's song on LRCLIB, from the song menu; says what came of it.
    func downloadLyrics(for song: Song) async {
        guard !lyricsBusy else { return }
        lyricsBusy = true
        defer { lyricsBusy = false }
        notice = await fetchLyrics(for: song) ?? "Lyrics downloaded for \(song.title)."
    }

    /// After an import: each song that arrived without lyrics is looked up; failures are told once, with the way to retry.
    private func fetchLyricsForNewSongs(besides known: Set<String>) async {
        guard looksUpLyrics else { return }
        await library.refresh()
        let fresh = library.songs.filter { !known.contains($0.id) && !$0.hasLyrics }
        var failed: [String] = []
        for song in fresh where await fetchLyrics(for: song) != nil { failed.append(song.title) }
        guard !failed.isEmpty else { return }
        let why = failed.count == 1 ? "No lyrics were downloaded for \(failed[0])." : "No lyrics were downloaded for \(failed.count) songs."
        notice = [notice, why + " Try again from the song's menu."].compactMap { $0 }.joined(separator: "\n")
    }

    /// Nil when the lyrics were saved, else why not. A song with lyrics only gets timing; its words are never replaced.
    private func fetchLyrics(for song: Song) async -> String? {
        let current = library.songs.first { $0.id == song.id } ?? song
        let found: FoundLyrics?
        do { found = try await lyrics.find(title: current.title, artist: current.artist, audio: current.audioURL) } catch {
            return "LRCLIB could not be reached."
        }
        guard let found else { return "LRCLIB has no lyrics for \(current.title)." }
        if current.hasLyrics {
            guard let synced = found.synced, case .success(let r) = SongText.timedLyrics(current.lyrics, lrc: synced) else {
                return "LRCLIB has no timing that fits the lyrics of \(current.title)."
            }
            return await library.saveLyrics(r.text, for: current)
        }
        var text = found.plain
        if let synced = found.synced, case .success(let r) = SongText.timedLyrics(found.plain, lrc: synced) { text = r.text }
        return await library.saveLyrics(text, for: current)
    }

    /// Whether the song plays its instrumental: the reader chose it and the file is there.
    func playsInstrumental(_ song: Song) -> Bool { prefs.isInstrumental(song.id) && stems.instrumentalURL(for: song) != nil }

    /// The id the player knows the song's sound by; each version has its own, so the two never share a loaded file.
    func playID(of song: Song) -> String { "song:" + song.id + (playsInstrumental(song) ? ":instrumental" : "") }

    /// The file the play button plays: the instrumental or the song's own audio.
    func playURL(of song: Song) -> URL? { playsInstrumental(song) ? stems.instrumentalURL(for: song) : song.audioURL }

    /// Switches between the full song and its instrumental, mixing the instrumental once; the playing position carries over.
    func switchVersion(of song: Song) async {
        guard !mixing else { return }
        let was = playID(of: song)
        let (loaded, position, playing) = (player.loadedID == was, player.position, player.isPlaying)
        if playsInstrumental(song) { prefs.setInstrumental(false, for: song.id) } else {
            if stems.instrumentalURL(for: song) == nil {
                mixing = true
                let failure = await stems.makeInstrumental(for: song)
                mixing = false
                if let failure { notice = failure; return }
            }
            prefs.setInstrumental(true, for: song.id)
        }
        guard loaded, let url = playURL(of: song) else { return }
        load(playID(of: song), url: url)
        player.setRange(nil, loops: false)
        player.seek(to: position)
        if playing { player.toggle() }
    }

    /// Plays or pauses `id`, loading `url` first when another file is loaded.
    func togglePlay(id: String, url: URL) {
        load(id, url: url)
        player.setRange(nil, loops: false)
        player.toggle()
    }

    /// Plays `span` of `id`, looped or once; a second tap on the span that plays pauses it.
    func playSpan(id: String, url: URL, span: ClosedRange<TimeInterval>, loops: Bool) {
        load(id, url: url)
        if player.isPlaying, player.range == span { player.toggle(); return }
        player.setRange(span, loops: loops)
        player.seek(to: span.lowerBound)
        if !player.isPlaying { player.toggle() }
    }

    func seek(id: String, url: URL, to seconds: TimeInterval) {
        load(id, url: url)
        player.setRange(nil, loops: false)
        player.seek(to: seconds)
    }

    /// Sets a song's transposition; the song, if loaded, is heard at the new pitch at once.
    func setTranspose(_ semitones: Int, of songID: String) {
        prefs.setTranspose(semitones, of: songID)
        if let id = player.loadedID, Self.songID(inPlayID: id) == songID { player.setPitch(prefs.transpose(of: songID)) }
    }

    /// Loads `id`, a song at its transposition (same tempo), anything else as recorded.
    private func load(_ id: String, url: URL) {
        player.load(id: id, url: url)
        player.setPitch(Self.songID(inPlayID: id).map(prefs.transpose(of:)) ?? 0)
    }

    /// The song a play id stands for, nil for a take.
    static func songID(inPlayID id: String) -> String? {
        guard id.hasPrefix("song:") else { return nil }
        let rest = id.dropFirst("song:".count)
        return String(rest.hasSuffix(":instrumental") ? rest.dropLast(":instrumental".count) : rest)
    }
}
