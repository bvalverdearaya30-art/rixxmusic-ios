import Foundation
import AVFoundation
import MediaPlayer
import SwiftUI
import Combine
import ObjectiveC

func cm(_ seconds: Double) -> CMTime { CMTime(seconds: max(0, seconds), preferredTimescale: 1000) }

private final class OriginalAudioAccess: NSObject {
    let url: URL
    init?(_ bookmark: Data) {
        var stale = false
        guard let resolved = try? URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale),
              resolved.startAccessingSecurityScopedResource() else { return nil }
        url = resolved
        super.init()
    }
    deinit { url.stopAccessingSecurityScopedResource() }
}
private var singKey: UInt8 = 0
private var originalAudioAccessKey: UInt8 = 0

final class PlaybackClock: ObservableObject {
    @Published var progress: Double = 0
    @Published var duration: Double = 0
}

final class AudioEngine: NSObject, ObservableObject {
    static let shared = AudioEngine()

    @Published private(set) var sing = Sing()
    private func selectSing(_ item: AVPlayerItem?) {
        sing.cancel()
        sing = item.flatMap { objc_getAssociatedObject($0, &singKey) as? Sing } ?? Sing()
    }
    @Published var currentSong: Song?
    @Published var isPlaying = false
    let clock = PlaybackClock()
    var progress: Double { get { clock.progress } set { if clock.progress != newValue { clock.progress = newValue } } }
    var duration: Double { get { clock.duration } set { if clock.duration != newValue { clock.duration = newValue } } }
    @Published var queue: [Song] = []
    @Published var currentIndex = 0
    @Published var shuffle = false
    @Published var repeatMode: RepeatMode = .off
    // System media volume is controlled by MPVolumeView. Deck gain is for fades only.
    private let volume: Float = 1
    @Published var contextName = ""
    @Published var showFullPlayer = false

    private var deckA = AVPlayer()
    private var deckB = AVPlayer()
    private var active = 0
    private var timeObserver: Any?
    // Hold the requested position while AVPlayer completes an asynchronous seek.
    private var pendingSeekID: UUID?
    private var observerPlayer: AVPlayer?
    private var fadingPlayer: AVPlayer?
    private var fadeStart: Double = 0
    private var fadeLength: Double = 0
    private var preparedID: String?
    private var endObservers: [NSObjectProtocol] = []
    private var configured = false
    private var lastNowPlayingSecond = -1
    private var nowPlayingArtworkID: String?
    private var nowPlayingArtwork: MPMediaItemArtwork?
    private var favoriteObservation: AnyCancellable?
    private var interruptionObserver: NSObjectProtocol?
    private var pausedByInterruption = false
    private var manuallyPaused = false
    private var orderedQueue: [Song] = []
    private var activePlaylistID: String?
    private var isFavoritesQueue = false
    private var observedFavoriteIDs = Set<String>()
    // A song unstarred while playing stays as the current queue entry only until playback advances.
    private var deferredFavoriteRemovalID: String?
    private var didRestorePlayback = false
    private var lastCheckpoint = Date.distantPast
    private struct PlaybackSnapshot: Codable {
        let songID: String
        let position: Double
        let queueIDs: [String]
        let orderedIDs: [String]
        let index: Int
        let context: String
        let playlistID: String?
        let shuffle: Bool
        // Optional for compatibility with snapshots saved by older builds.
        let isFavoritesQueue: Bool?
        let deferredFavoriteRemovalID: String?
    }
    private var snapshotURL: URL { store.musicDirectory.deletingLastPathComponent().appendingPathComponent("playback-state.json") }

    func savePlayback() {
        guard let song = currentSong else { return }
        let time = currentPlayer.currentTime().seconds
        let snapshot = PlaybackSnapshot(songID: song.id, position: time.isFinite ? max(0, time) : progress, queueIDs: queue.map(\.id), orderedIDs: orderedQueue.map(\.id), index: currentIndex, context: contextName, playlistID: activePlaylistID, shuffle: shuffle, isFavoritesQueue: isFavoritesQueue, deferredFavoriteRemovalID: deferredFavoriteRemovalID)
        if let data = try? JSONEncoder().encode(snapshot) { try? data.write(to: snapshotURL, options: .atomic) }
        lastCheckpoint = Date()
    }

    func restorePlaybackOnce() {
        guard !didRestorePlayback else { return }
        didRestorePlayback = true
        guard currentSong == nil, let data = try? Data(contentsOf: snapshotURL), let snapshot = try? JSONDecoder().decode(PlaybackSnapshot.self, from: data), let song = store.song(withID: snapshot.songID) else { return }
        guard let item = makeItem(for: song, fadeIn: 0, fadeOut: fadeOutDuration(for: song)) else { return }
        setup()
        queue = snapshot.queueIDs.compactMap { store.song(withID: $0) }
        if !queue.contains(where: { $0.id == song.id }) { queue.insert(song, at: 0) }
        orderedQueue = snapshot.orderedIDs.compactMap { store.song(withID: $0) }
        if orderedQueue.isEmpty { orderedQueue = queue }
        currentIndex = queue.indices.contains(snapshot.index) && queue[snapshot.index].id == song.id ? snapshot.index : (queue.firstIndex(where: { $0.id == song.id }) ?? 0)
        contextName = snapshot.context
        activePlaylistID = snapshot.playlistID
        isFavoritesQueue = snapshot.isFavoritesQueue ?? false
        observedFavoriteIDs = Set(store.library.favoriteIDs)
        deferredFavoriteRemovalID = isFavoritesQueue && snapshot.deferredFavoriteRemovalID == song.id && !observedFavoriteIDs.contains(song.id) ? song.id : nil
        shuffle = snapshot.shuffle
        currentPlayer.replaceCurrentItem(with: item)
        selectSing(item)
        currentSong = song
        duration = song.duration
        progress = max(0, min(snapshot.position, song.duration > 0 ? song.duration : snapshot.position))
        currentPlayer.seek(to: cm(progress), toleranceBefore: .zero, toleranceAfter: .zero)
        currentPlayer.pause()
        isPlaying = false
        manuallyPaused = true
        observeTime(on: currentPlayer)
        updateNowPlaying(elapsed: progress)
        prepareNext()
    }

    private var store: LibraryStore { LibraryStore.shared }
    private var settings: AppSettings { store.settings }
    private var currentPlayer: AVPlayer { active == 0 ? deckA : deckB }
    private var inactivePlayer: AVPlayer { active == 0 ? deckB : deckA }

    func setup() {
        guard !configured else { return }
        configured = true
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.allowBluetoothHFP, .allowBluetoothA2DP])
        try? session.setActive(true)
        deckA.volume = volume
        deckB.volume = volume
        configureRemoteCommands()
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] note in
            self?.handleAudioInterruption(note)
        }
        favoriteObservation = store.$library
            .map(\.favoriteIDs)
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.syncFavoriteCommand()
                self?.syncFavoritesIntoQueue()
            }
        observeEnd(on: deckA)
        observeEnd(on: deckB)
    }

    // MARK: - transporte

    func play(song: Song, context: [Song], name: String = "", playlistID: String? = nil, isFavorites: Bool = false) {
        setup()
        var list = context.isEmpty ? [song] : context
        if !list.contains(where: { $0.id == song.id }) { list.insert(song, at: 0) }
        orderedQueue = list
        activePlaylistID = playlistID
        isFavoritesQueue = isFavorites
        deferredFavoriteRemovalID = nil
        observedFavoriteIDs = Set(store.library.favoriteIDs)
        preparedID = nil
        queue = shuffle ? PlaybackQueueOrder.shuffled(list, startingAt: song) : list
        currentIndex = queue.firstIndex(where: { $0.id == song.id }) ?? 0
        contextName = name
        start(song: song, crossfade: false)
    }

    func playShuffled(context: [Song], name: String = "", playlistID: String? = nil, isFavorites: Bool = false) {
        guard let first = PlaybackQueueOrder.randomStartingSong(context) else { return }
        shuffle = true
        store.updateSettings { $0.shuffle = true }
        play(song: first, context: context, name: name, playlistID: playlistID, isFavorites: isFavorites)
    }

    func toggle() {
        guard currentSong != nil else { return }
        playPause()
    }

    func playPause() {
        if currentSong == nil { return }
        if isPlaying { pause() } else { play() }
    }

    func play() {
        guard currentSong != nil else { return }
        setup()
        manuallyPaused = false
        pausedByInterruption = false
        try? AVAudioSession.sharedInstance().setActive(true)
        currentPlayer.play()
        fadingPlayer?.play()
        isPlaying = true
        updateNowPlaying()
    }

    func pause() {
        manuallyPaused = true
        pausedByInterruption = false
        pauseForSystem()
    }

    private func pauseForSystem() {
        currentPlayer.pause()
        fadingPlayer?.pause()
        isPlaying = false
        updateNowPlaying()
        savePlayback()
    }

    func stop() {
        pendingSeekID = nil
        finishFade()
        if let token = timeObserver { observerPlayer?.removeTimeObserver(token); timeObserver = nil; observerPlayer = nil }
        deckA.pause()
        deckB.pause()
        isPlaying = false
        selectSing(nil)
        currentSong = nil
        try? FileManager.default.removeItem(at: snapshotURL)
        orderedQueue = []
        activePlaylistID = nil
        isFavoritesQueue = false
        deferredFavoriteRemovalID = nil
        observedFavoriteIDs.removeAll()
        progress = 0
        duration = 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        syncFavoriteCommand()
    }

    func next(auto: Bool = false) {
        guard !queue.isEmpty else { return }
        let removingCurrent = deferredFavoriteRemovalID != nil && deferredFavoriteRemovalID == currentSong?.id
        if repeatMode == .one && !removingCurrent {
            if auto {
                finishFade()
                seek(to: 0)
                play()
            } else {
                restartRepeatOneWithoutCrossfade()
            }
            return
        }
        var next = currentIndex + 1
        if next >= queue.count {
            if repeatMode == .all { next = 0 }
            else if auto {
                if removingCurrent { finishRemovedFavoriteSession(); return }
                pause()
                progress = 0
                currentPlayer.seek(to: .zero)
                return
            } else { next = 0 }
        }
        if removingCurrent && queue[next].id == deferredFavoriteRemovalID {
            finishRemovedFavoriteSession()
            return
        }
        currentIndex = next
        // Manual skip and natural-end fallback never overlap tracks. Only the
        // periodic end-of-track observer starts a crossfade before the end.
        start(song: queue[next], crossfade: false)
    }

    func previous() {
        guard !queue.isEmpty else { return }
        if repeatMode == .one {
            if progress > 3 { seek(to: 0) }
            else { restartRepeatOneWithoutCrossfade() }
            return
        }
        if progress > 3 {
            seek(to: 0)
            return
        }
        var index = currentIndex - 1
        if index < 0 { index = repeatMode == .all ? queue.count - 1 : 0 }
        currentIndex = index
        start(song: queue[index], crossfade: false)
    }

    private func restartRepeatOneWithoutCrossfade() {
        guard let song = repeatOneSong() else { return }
        finishFade()
        start(song: song, crossfade: false)
    }

    func seek(to seconds: Double) {
        guard seconds.isFinite, duration.isFinite, currentSong != nil else { return }
        finishFade()
        let target = max(0, min(seconds, duration))
        let deck = currentPlayer
        guard let item = deck.currentItem else { return }
        let requestID = UUID()
        pendingSeekID = requestID
        // Publish before the slider releases its local drag value, so it never
        // briefly falls back to the old clock position.
        progress = target
        updateNowPlaying(elapsed: target)
        deck.seek(to: cm(target), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self, weak deck, weak item] finished in
            DispatchQueue.main.async {
                guard let self, let deck, let item,
                      self.pendingSeekID == requestID,
                      deck === self.currentPlayer, item === deck.currentItem else { return }
                let actual = deck.currentTime().seconds
                self.pendingSeekID = nil
                if actual.isFinite && (!finished || abs(actual - target) >= 0.20) {
                    self.progress = max(0, min(actual, self.duration))
                }
                self.updateNowPlaying(elapsed: self.progress)
                self.savePlayback()
            }
        }
    }

    func playNext(song: Song) {
        if queue.isEmpty { play(song: song, context: [song]); return }
        queue.insert(song, at: min(currentIndex + 1, queue.count))
        if shuffle {
            let index = orderedQueue.firstIndex(where: { $0.id == currentSong?.id }) ?? max(0, orderedQueue.count - 1)
            orderedQueue.insert(song, at: min(index + 1, orderedQueue.count))
        } else { orderedQueue = queue }
        refreshPreparedNext()
    }

    func removeFromQueue(id: String) {
        guard let index = queue.indices.first(where: { $0 > currentIndex && queue[$0].id == id }) else { return }
        removeUpcoming(at: index)
    }

    func removeUpcoming(at index: Int) {
        guard queue.indices.contains(index), index > currentIndex else { return }
        let removed = queue.remove(at: index)
        if shuffle {
            if let originalIndex = orderedQueue.lastIndex(where: { $0.id == removed.id }) {
                orderedQueue.remove(at: originalIndex)
            }
        } else { orderedQueue = queue }
        refreshPreparedNext()
    }

    func moveUpcoming(from offsets: IndexSet, to destination: Int) {
        let first = currentIndex + 1
        guard first < queue.count, offsets.allSatisfy({ $0 >= 0 && $0 < queue.count - first }),
              destination >= 0, destination <= queue.count - first else { return }
        var tail = Array(queue.dropFirst(first))
        tail.move(fromOffsets: offsets, toOffset: destination)
        queue = Array(queue.prefix(first)) + tail
        if !shuffle { orderedQueue = queue }
        refreshPreparedNext()
    }

    func selectQueueIndex(_ index: Int) {
        guard queue.indices.contains(index), index != currentIndex else { return }
        currentIndex = index
        start(song: queue[index], crossfade: false)
    }

    func clearUpcoming() {
        if currentIndex + 1 < queue.count {
            queue.removeSubrange((currentIndex + 1)..<queue.count)
            if shuffle {
                var counts: [String: Int] = [:]
                for song in queue { counts[song.id, default: 0] += 1 }
                orderedQueue = orderedQueue.filter { song in
                    guard counts[song.id, default: 0] > 0 else { return false }
                    counts[song.id, default: 0] -= 1
                    return true
                }
            } else { orderedQueue = queue }
            refreshPreparedNext()
        }
    }

    func setShuffle(_ enabled: Bool) {
        guard shuffle != enabled else { return }
        shuffle = enabled
        guard let song = currentSong, !queue.isEmpty else { return }
        if enabled {
            // Preserve the exact visible order, then randomize without restarting audio.
            orderedQueue = queue
            queue = PlaybackQueueOrder.shuffled(orderedQueue, startingAt: song)
            currentIndex = 0
        } else {
            restoreOrderedQueue(keeping: song)
        }
        refreshPreparedNext()
    }

    private func restoreOrderedQueue(keeping song: Song) {
        guard !orderedQueue.isEmpty else { return }
        queue = orderedQueue
        currentIndex = queue.firstIndex(where: { $0.id == song.id }) ?? 0
    }

    // Called when the user changes the sort or manual order of the active playlist.
    // Retain queue-only additions and removals, and leave the playing song untouched.
    func syncPlaylistOrder(id: String, songs: [Song]) {
        guard activePlaylistID == id, let song = currentSong else { return }
        orderedQueue = PlaybackQueueOrder.reordered(orderedQueue, following: songs)
        if !shuffle {
            restoreOrderedQueue(keeping: song)
            refreshPreparedNext()
        }
    }

    // Sync only membership changes in the active Favorites session, preserving manual queue edits.
    private func syncFavoritesIntoQueue() {
        let ids = store.library.favoriteIDs
        let currentIDs = Set(ids)
        let addedIDs = currentIDs.subtracting(observedFavoriteIDs)
        let removedIDs = observedFavoriteIDs.subtracting(currentIDs)
        observedFavoriteIDs = currentIDs
        guard isFavoritesQueue, let playing = currentSong, !addedIDs.isEmpty || !removedIDs.isEmpty else { return }
        let previousDeferredID = deferredFavoriteRemovalID
        if removedIDs.contains(playing.id) { deferredFavoriteRemovalID = playing.id }
        if addedIDs.contains(playing.id) { deferredFavoriteRemovalID = nil }

        // Preserve the exact current occurrence; delete removed favorites elsewhere,
        // including history so repeat-all cannot bring them back.
        let playingIndex = queue.indices.contains(currentIndex) && queue[currentIndex].id == playing.id
            ? currentIndex : (queue.firstIndex(where: { $0.id == playing.id }) ?? currentIndex)
        var nextIndex = playingIndex
        var nextQueue: [Song] = []
        nextQueue.reserveCapacity(queue.count)
        for (index, song) in queue.enumerated() {
            if removedIDs.contains(song.id) && index != playingIndex {
                if index < playingIndex { nextIndex -= 1 }
            } else {
                nextQueue.append(song)
            }
        }
        var nextOrdered = orderedQueue.filter { !removedIDs.contains($0.id) || $0.id == playing.id }
        var queuedIDs = Set(nextQueue.map(\.id))
        var orderedIDs = Set(nextOrdered.map(\.id))
        for id in ids where addedIDs.contains(id) {
            guard let song = store.song(withID: id) else { continue }
            if queuedIDs.insert(id).inserted {
                if shuffle {
                    let firstUpcoming = min(nextQueue.count, max(0, nextIndex + 1))
                    let index = Int.random(in: firstUpcoming...nextQueue.count)
                    nextQueue.insert(song, at: index)
                } else {
                    nextQueue.append(song)
                }
            }
            if orderedIDs.insert(id).inserted { nextOrdered.append(song) }
        }
        let queueChanged = nextQueue.map(\.id) != queue.map(\.id)
        let orderChanged = nextOrdered.map(\.id) != orderedQueue.map(\.id)
        guard queueChanged || orderChanged || previousDeferredID != deferredFavoriteRemovalID else { return }
        orderedQueue = nextOrdered
        if queueChanged {
            queue = nextQueue
            currentIndex = max(0, nextIndex)
        }
        refreshPreparedNext()
        savePlayback()
    }

    private func finishRemovedFavoriteSession() {
        if let id = deferredFavoriteRemovalID { queue.removeAll { $0.id == id } }
        // There is no next eligible song in the selected repeat mode.
        stop()
        queue = []
        currentIndex = 0
    }

    private func completeDeferredFavoriteRemoval(advancingTo song: Song) {
        guard let id = deferredFavoriteRemovalID, id != song.id else { return }
        let targetIndex = currentIndex
        let removedBeforeTarget = queue.prefix(max(0, min(targetIndex, queue.count))).filter { $0.id == id }.count
        queue.removeAll { $0.id == id }
        orderedQueue.removeAll { $0.id == id }
        currentIndex = max(0, targetIndex - removedBeforeTarget)
        deferredFavoriteRemovalID = nil
    }

    private func refreshPreparedNext() {
        // Never interrupt a fade already in progress. The outgoing deck is still busy.
        guard fadingPlayer == nil else { return }
        let nextID = repeatOneSong()?.id ?? nextAutomaticIndex().map { queue[$0].id }
        guard preparedID != nextID else { return }
        inactivePlayer.cancelPendingPrerolls()
        inactivePlayer.replaceCurrentItem(with: nil)
        preparedID = nil
        prepareNext()
    }

    // MARK: - motor de crossfade

    private func nextAutomaticIndex() -> Int? {
        let removingCurrent = deferredFavoriteRemovalID != nil && deferredFavoriteRemovalID == currentSong?.id
        guard !queue.isEmpty, repeatMode != .one || removingCurrent else { return nil }
        if currentIndex + 1 < queue.count { return currentIndex + 1 }
        if repeatMode == .all, !removingCurrent || queue.count > 1 { return 0 }
        return nil
    }

    private func repeatOneSong() -> Song? {
        guard repeatMode == .one, let song = currentSong, deferredFavoriteRemovalID != song.id else { return nil }
        return song
    }

    private func finishFade() {
        fadingPlayer?.pause()
        fadingPlayer?.replaceCurrentItem(with: nil)
        fadingPlayer = nil
        fadeLength = 0
        currentPlayer.volume = volume
        preparedID = nil
    }

    private func prepareNext() {
        guard fadingPlayer == nil else { return }
        if let song = repeatOneSong() {
            guard settings.crossfadeEnabled, min(max(0, settings.crossfadeSeconds), 30) > 0.15 else { return }
            guard preparedID != song.id || inactivePlayer.currentItem == nil else { return }
            inactivePlayer.replaceCurrentItem(with: makeItem(for: song, fadeIn: 0, fadeOut: fadeOutDuration(for: song)))
            preparedID = song.id
            if inactivePlayer.status == .readyToPlay { inactivePlayer.preroll(atRate: 1) { _ in } }
            return
        }
        guard let index = nextAutomaticIndex() else { return }
        let song = queue[index]
        guard preparedID != song.id else { return }
        inactivePlayer.replaceCurrentItem(with: makeItem(for: song, fadeIn: 0, fadeOut: fadeOutDuration(for: song)))
        preparedID = song.id
        if inactivePlayer.status == .readyToPlay { inactivePlayer.preroll(atRate: 1) { _ in } }
    }

    private func start(song: Song, crossfade: Bool) {
        if fadingPlayer != nil { finishFade() }
        let outgoing = currentPlayer, incoming = inactivePlayer
        let remaining = duration - outgoing.currentTime().seconds
        let requested = crossfade && settings.crossfadeEnabled ? min(max(0, settings.crossfadeSeconds), 30) : 0
        let fade = min(requested, min(max(0, remaining.isFinite ? remaining : 0), song.duration > 0 ? song.duration / 2 : requested))
        let canFade = fade > 0.15 && outgoing.currentItem != nil && isPlaying
        guard let item = (preparedID == song.id && (canFade || !settings.fadeInEnabled) ? incoming.currentItem : makeItem(for: song, fadeIn: canFade ? 0 : fadeInDuration(for: song), fadeOut: fadeOutDuration(for: song))) else { return }
        pendingSeekID = nil
        if incoming.currentItem !== item { incoming.replaceCurrentItem(with: item) }
        incoming.cancelPendingPrerolls()
        preparedID = nil
        if canFade {
            fadingPlayer = outgoing
            fadeStart = outgoing.currentTime().seconds
            fadeLength = fade
            incoming.volume = 0
        } else {
            outgoing.pause()
            outgoing.replaceCurrentItem(with: nil)
            incoming.volume = volume
        }
        active = active == 0 ? 1 : 0
        completeDeferredFavoriteRemoval(advancingTo: song)
        selectSing(item)
        currentSong = song
        lastNowPlayingSecond = -1
        nowPlayingArtworkID = nil
        duration = song.duration
        progress = 0
        isPlaying = true
        incoming.play()
        observeTime(on: incoming)
        updateNowPlaying()
        if !canFade { prepareNext() }
        savePlayback()
    }

    private func makeItem(for song: Song, fadeIn: Double, fadeOut: Double, fadeOutStart: Double? = nil) -> AVPlayerItem? {
        let local = song.fileURL(store.musicDirectory)
        let access = FileManager.default.fileExists(atPath: local.path) ? nil : song.sourceBookmarkData.flatMap { OriginalAudioAccess($0) }
        let url = access?.url ?? local
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let asset = AVAsset(url: url)
        let item = AVPlayerItem(asset: asset)
        if let access {
            objc_setAssociatedObject(item, &originalAudioAccessKey, access, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
        guard let track = asset.tracks(withMediaType: .audio).first else { return item }
        let mix = AVMutableAudioMix()
        let params = AVMutableAudioMixInputParameters(track: track)
        let session = Sing(item)
        params.audioTapProcessor = Equalizer.shared.makeTap(sing: session)
        if params.audioTapProcessor != nil {
            objc_setAssociatedObject(item, &singKey, session, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
        if fadeIn > 0 {
            params.setVolumeRamp(fromStartVolume: 0, toEndVolume: 1,
                                timeRange: CMTimeRange(start: .zero, duration: cm(fadeIn)))
        }
        if fadeOut > 0 {
            let total = asset.duration.seconds.isFinite ? asset.duration.seconds : song.duration
            let start = max(0, fadeOutStart ?? (total - fadeOut))
            params.setVolumeRamp(fromStartVolume: 1, toEndVolume: 0,
                                timeRange: CMTimeRange(start: cm(start), duration: cm(fadeOut)))
        }
        mix.inputParameters = [params]
        item.audioMix = mix
        return item
    }

    private func fadeInDuration(for song: Song) -> Double {
        settings.fadeInEnabled ? min(max(0, settings.fadeInSeconds), song.duration / 2) : 0
    }

    private func fadeOutDuration(for song: Song) -> Double {
        settings.fadeOutEnabled ? min(max(0, settings.fadeOutSeconds), song.duration / 2) : 0
    }

    private func observeTime(on player: AVPlayer) {
        if let old = timeObserver { observerPlayer?.removeTimeObserver(old) }
        observerPlayer = player
        timeObserver = player.addPeriodicTimeObserver(forInterval: cm(0.05), queue: .main) { [weak self, weak player] time in
            guard let self = self, let player = player, player === self.currentPlayer, self.currentSong != nil else { return }
            // Periodic callbacks queued before a seek can carry an obsolete time.
            // Keep the target stable until the latest seek finishes, then read
            // the current deck rather than a potentially stale callback value.
            guard self.pendingSeekID == nil else { return }
            let actual = player.currentTime().seconds
            let elapsed = actual.isFinite ? max(0, actual) : self.progress
            self.sing.poll(playing: player.timeControlStatus == .playing)
            if abs(self.progress - elapsed) >= 0.20 { self.progress = elapsed }
            let total = player.currentItem?.duration.seconds ?? self.duration
            if total.isFinite && total > 0 { self.duration = total }
            if let outgoing = self.fadingPlayer {
                let fraction = max(0, min(1, (outgoing.currentTime().seconds - self.fadeStart) / self.fadeLength))
                if fraction.isFinite {
                    outgoing.volume = self.volume * Float(1 - fraction)
                    player.volume = self.volume * Float(fraction)
                    if fraction >= 0.999 { self.finishFade(); self.prepareNext() }
                }
            } else if self.isPlaying {
                self.prepareNext()
                let fade = min(max(0, self.settings.crossfadeSeconds), 30)
                let remaining = self.duration - elapsed
                if self.settings.crossfadeEnabled, fade > 0, elapsed > 0.1, remaining > 0, remaining <= fade {
                    if let song = self.repeatOneSong(), self.preparedID == song.id, self.inactivePlayer.currentItem?.status == .readyToPlay {
                        self.start(song: song, crossfade: true)
                        return
                    }
                    if let index = self.nextAutomaticIndex(), self.preparedID == self.queue[index].id, self.inactivePlayer.currentItem?.status == .readyToPlay {
                        self.currentIndex = index
                        self.start(song: self.queue[index], crossfade: true)
                        return
                    }
                }
            }
            if self.isPlaying && Date().timeIntervalSince(self.lastCheckpoint) >= 0.5 { self.savePlayback() }
            let second = Int(elapsed)
            if second != self.lastNowPlayingSecond {
                self.lastNowPlayingSecond = second
                self.updateNowPlaying(elapsed: elapsed)
            }
        }
    }

    private func observeEnd(on player: AVPlayer) {
        let observer = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self, weak player] note in
            guard let self = self, let player = player, note.object as? AVPlayerItem === player.currentItem else { return }
            if player === self.fadingPlayer { self.finishFade(); self.prepareNext(); return }
            guard player === self.currentPlayer, self.isPlaying else { return }
            self.next(auto: true)
        }
        endObservers.append(observer)
    }

    private func handleAudioInterruption(_ note: Notification) {
        guard let rawType = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: rawType) else { return }
        switch type {
        case .began:
            if isPlaying {
                pausedByInterruption = true
                manuallyPaused = false
                pauseForSystem()
            }
        case .ended:
            let rawOptions = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let options = AVAudioSession.InterruptionOptions(rawValue: rawOptions)
            let shouldResume = options.contains(.shouldResume)
            if pausedByInterruption && !manuallyPaused && shouldResume && currentSong != nil {
                try? AVAudioSession.sharedInstance().setActive(true)
                currentPlayer.play()
                fadingPlayer?.play()
                isPlaying = true
                updateNowPlaying()
            }
            pausedByInterruption = false
        @unknown default:
            break
        }
    }

    // MARK: - control remoto y pantalla de bloqueo

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in self?.play(); return .success }
        center.pauseCommand.addTarget { [weak self] _ in self?.pause(); return .success }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in self?.playPause(); return .success }
        center.nextTrackCommand.addTarget { [weak self] _ in self?.next(); return .success }
        center.previousTrackCommand.addTarget { [weak self] _ in self?.previous(); return .success }
        center.seekForwardCommand.addTarget { [weak self] event in
            let event = event as? MPSeekCommandEvent
            if event?.type == .beginSeeking { self?.seek(to: (self?.progress ?? 0) + 15) }
            return .success
        }
        center.seekBackwardCommand.addTarget { [weak self] event in
            let event = event as? MPSeekCommandEvent
            if event?.type == .beginSeeking { self?.seek(to: (self?.progress ?? 0) - 15) }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            self?.seek(to: event.positionTime)
            return .success
        }
        // iOS only exposes the system feedback glyph; cannot force star or left placement.
        center.likeCommand.isEnabled = currentSong != nil
        center.likeCommand.localizedTitle = L("favorites")
        center.likeCommand.localizedShortTitle = L("favorites")
        center.likeCommand.addTarget { [weak self] _ in
            guard let self, let song = self.currentSong else { return .noActionableNowPlayingItem }
            self.store.toggleFavorite(song.id)
            self.syncFavoriteCommand()
            return .success
        }
        syncFavoriteCommand()
    }

    private func syncFavoriteCommand() {
        let command = MPRemoteCommandCenter.shared().likeCommand
        let active = currentSong.map { store.isFavorite($0.id) } ?? false
        command.isEnabled = currentSong != nil
        if command.isActive != active { command.isActive = active }
    }

    private func updateNowPlaying(elapsed: Double? = nil) {
        guard let song = currentSong else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.displayTitle,
            MPMediaItemPropertyArtist: song.displayArtist,
            MPMediaItemPropertyAlbumTitle: song.displayAlbum,
            MPMediaItemPropertyPlaybackDuration: max(0, duration > 0 ? duration : song.duration),
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed ?? progress,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if nowPlayingArtworkID != song.id {
            nowPlayingArtworkID = song.id
            nowPlayingArtwork = ArtworkCache.shared.image(song.artworkData, pixels: 800).map { image in
                MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            }
        }
        if let artwork = nowPlayingArtwork { info[MPMediaItemPropertyArtwork] = artwork }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        syncFavoriteCommand()
    }

    func refreshSettings() {
        setShuffle(settings.shuffle)
        repeatMode = settings.repeatMode
    }
}
