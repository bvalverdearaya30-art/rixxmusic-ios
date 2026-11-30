import Foundation
import AVFoundation
import MediaPlayer
import UIKit

func cm(_ seconds: Double) -> CMTime { CMTime(seconds: max(0, seconds), preferredTimescale: 1000) }

final class AudioEngine: NSObject, ObservableObject {
    static let shared = AudioEngine()

    @Published var currentSong: Song?
    @Published var isPlaying = false
    @Published var progress: Double = 0
    @Published var duration: Double = 0
    @Published var queue: [Song] = []
    @Published var currentIndex = 0
    @Published var shuffle = false
    @Published var repeatMode: RepeatMode = .off
    @Published var volume: Float = 1 { didSet { applyVolume() } }
    @Published var contextName = ""
    @Published var showFullPlayer = false

    private var deckA = AVPlayer()
    private var deckB = AVPlayer()
    private var active = 0
    private var timeObserver: Any?
    private var observerPlayer: AVPlayer?
    private var fadingPlayer: AVPlayer?
    private var fadeStart: Double = 0
    private var fadeLength: Double = 0
    private var preparedID: String?
    private var endObservers: [NSObjectProtocol] = []
    private var configured = false
    private var lastNowPlayingSecond: Int = -1
    private var lastProgressPublish: Double = 0

    private var store: LibraryStore { LibraryStore.shared }
    private var settings: AppSettings { store.settings }
    private var currentPlayer: AVPlayer { active == 0 ? deckA : deckB }
    private var inactivePlayer: AVPlayer { active == 0 ? deckB : deckA }

    func setup() {
        guard !configured else { return }
        configured = true
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.allowBluetoothA2DP, .allowBluetoothHFP])
        try? session.setActive(true)
        deckA.volume = volume
        deckB.volume = volume
        deckA.automaticallyWaitsToMinimizeStalling = false
        deckB.automaticallyWaitsToMinimizeStalling = false
        configureRemoteCommands()
        observeEnd(on: deckA)
        observeEnd(on: deckB)
    }

    // MARK: - transporte

    func play(song: Song, context: [Song], name: String = "") {
        setup()
        let list = context.isEmpty ? [song] : context
        preparedID = nil
        queue = list
        currentIndex = max(0, list.firstIndex(where: { $0.id == song.id }) ?? 0)
        contextName = name
        start(song: song, crossfade: false)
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
        currentPlayer.play()
        fadingPlayer?.play()
        isPlaying = true
        updateNowPlaying(force: true)
    }

    func pause() {
        currentPlayer.pause()
        fadingPlayer?.pause()
        isPlaying = false
        updateNowPlaying(force: true)
    }

    func stop() {
        finishFade()
        if let token = timeObserver { observerPlayer?.removeTimeObserver(token); timeObserver = nil; observerPlayer = nil }
        deckA.pause(); deckB.pause()
        deckA.replaceCurrentItem(with: nil); deckB.replaceCurrentItem(with: nil)
        isPlaying = false
        currentSong = nil
        progress = 0
        duration = 0
        preparedID = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    func next(auto: Bool = false) {
        guard !queue.isEmpty else { return }
        if auto && repeatMode == .one {
            finishFade()
            seek(to: 0)
            play()
            return
        }
        var next = currentIndex + 1
        if next >= queue.count {
            if repeatMode == .all { next = 0 }
            else if auto {
                pause()
                progress = 0
                currentPlayer.seek(to: .zero)
                updateNowPlaying(force: true)
                return
            } else { next = 0 }
        }
        currentIndex = next
        start(song: queue[next], crossfade: !auto ? false : true)
    }

    func previous() {
        guard !queue.isEmpty else { return }
        if progress > 3 {
            seek(to: 0)
            return
        }
        var index = currentIndex - 1
        if index < 0 { index = repeatMode == .all ? queue.count - 1 : 0 }
        currentIndex = index
        start(song: queue[index], crossfade: false)
    }

    func seek(to seconds: Double) {
        finishFade()
        let time = cm(max(0, min(seconds, duration > 0 ? duration : (currentSong?.duration ?? seconds))))
        currentPlayer.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            DispatchQueue.main.async { self?.progress = seconds }
        }
        progress = seconds
        updateNowPlaying(elapsed: seconds, force: true)
        prepareNextIfNeeded()
    }

    func playNext(song: Song) {
        if queue.isEmpty { play(song: song, context: [song]); return }
        let insertAt = min(currentIndex + 1, queue.count)
        queue.insert(song, at: insertAt)
        if insertAt == currentIndex + 1 { preparedID = nil; prepareNextIfNeeded() }
    }

    func removeFromQueue(id: String) {
        guard let index = queue.firstIndex(where: { $0.id == id }), index != currentIndex else { return }
        queue.remove(at: index)
        if index < currentIndex { currentIndex -= 1 }
        if index == currentIndex + 1 { preparedID = nil; prepareNextIfNeeded() }
    }

    func clearUpcoming() {
        if currentIndex + 1 < queue.count { queue.removeSubrange((currentIndex + 1)..<queue.count) }
        preparedID = nil
        inactivePlayer.replaceCurrentItem(with: nil)
    }

    func moveQueue(from source: IndexSet, to destination: Int) {
        guard !queue.isEmpty else { return }
        let currentID = currentSong?.id ?? queue[currentIndex].id
        var newQueue = queue
        newQueue.move(fromOffsets: source, toOffset: destination)
        guard let newIndex = newQueue.firstIndex(where: { $0.id == currentID }) else { return }
        queue = newQueue
        currentIndex = newIndex
        preparedID = nil
        prepareNextIfNeeded()
    }

    func setShuffle(_ enabled: Bool) {
        shuffle = enabled
        store.updateSettings { $0.shuffle = enabled }
        guard enabled, !queue.isEmpty else { return }
        let head = Array(queue.prefix(currentIndex + 1))
        var tail = Array(queue.dropFirst(currentIndex + 1))
        tail.shuffle()
        queue = head + tail
        preparedID = nil
        prepareNextIfNeeded()
    }

    // MARK: - motor de crossfade

    private func nextAutomaticIndex() -> Int? {
        guard !queue.isEmpty, repeatMode != .one else { return nil }
        if currentIndex + 1 < queue.count { return currentIndex + 1 }
        return repeatMode == .all ? 0 : nil
    }

    private func finishFade() {
        fadingPlayer?.pause()
        if let fading = fadingPlayer, fading !== currentPlayer { fading.replaceCurrentItem(with: nil) }
        fadingPlayer = nil
        fadeLength = 0
        currentPlayer.volume = volume
    }

    private func prepareNextIfNeeded() {
        guard fadingPlayer == nil, let index = nextAutomaticIndex() else { return }
        let song = queue[index]
        guard preparedID != song.id else { return }
        let nextItem = makeItem(for: song, fadeIn: 0, fadeOut: fadeOutDuration(for: song))
        inactivePlayer.replaceCurrentItem(with: nextItem)
        preparedID = song.id
        if inactivePlayer.status == .readyToPlay { inactivePlayer.preroll(atRate: 1) { _ in } }
    }

    private func start(song: Song, crossfade: Bool) {
        if fadingPlayer != nil { finishFade() }
        let outgoing = currentPlayer, incoming = inactivePlayer
        let remaining = max(0, duration - outgoing.currentTime().seconds)
        let requested = crossfade && settings.crossfadeEnabled ? min(max(0, settings.crossfadeSeconds), 30) : 0
        let songDur = song.duration > 0 ? song.duration : 30
        let fade = min(requested, min(remaining.isFinite ? remaining : 0, songDur / 2))
        let canFade = fade > 0.15 && outgoing.currentItem != nil && isPlaying

        let item: AVPlayerItem?
        if preparedID == song.id, incoming.currentItem != nil {
            // Rebuild with proper fade-in when not crossfading.
            if !canFade && settings.fadeInEnabled {
                item = makeItem(for: song, fadeIn: fadeInDuration(for: song), fadeOut: fadeOutDuration(for: song))
            } else {
                item = incoming.currentItem
            }
        } else {
            item = makeItem(for: song, fadeIn: canFade ? 0 : fadeInDuration(for: song), fadeOut: fadeOutDuration(for: song))
        }
        guard let resolvedItem = item else { return }
        if incoming.currentItem !== resolvedItem { incoming.replaceCurrentItem(with: resolvedItem) }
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
        currentSong = song
        duration = song.duration
        progress = 0
        lastProgressPublish = 0
        isPlaying = true
        incoming.play()
        observeTime(on: incoming)
        updateNowPlaying(force: true)
        if !canFade { prepareNextIfNeeded() }
    }

    private func makeItem(for song: Song, fadeIn: Double, fadeOut: Double, fadeOutStart: Double? = nil) -> AVPlayerItem? {
        let url = song.fileURL(store.musicDirectory)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: false])
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 2
        guard let track = asset.tracks(withMediaType: .audio).first else { return item }
        let mix = AVMutableAudioMix()
        let params = AVMutableAudioMixInputParameters(track: track)
        params.audioTapProcessor = Equalizer.shared.makeTap()
        if fadeIn > 0 {
            params.setVolumeRamp(fromStartVolume: 0, toEndVolume: 1,
                                 timeRange: CMTimeRange(start: .zero, duration: cm(fadeIn)))
        }
        if fadeOut > 0 {
            let total = asset.duration.seconds.isFinite ? asset.duration.seconds : song.duration
            let start = max(0, fadeOutStart ?? (total - fadeOut))
            if total > 0 {
                params.setVolumeRamp(fromStartVolume: 1, toEndVolume: 0,
                                     timeRange: CMTimeRange(start: cm(start), duration: cm(fadeOut)))
            }
        }
        mix.inputParameters = [params]
        item.audioMix = mix
        return item
    }

    private func fadeInDuration(for song: Song) -> Double {
        let dur = song.duration > 0 ? song.duration : 30
        return settings.fadeInEnabled ? min(max(0, settings.fadeInSeconds), dur / 2) : 0
    }

    private func fadeOutDuration(for song: Song) -> Double {
        let dur = song.duration > 0 ? song.duration : 30
        return settings.fadeOutEnabled ? min(max(0, settings.fadeOutSeconds), dur / 2) : 0
    }

    private func observeTime(on player: AVPlayer) {
        if let old = timeObserver { observerPlayer?.removeTimeObserver(old) }
        observerPlayer = player
        // 4Hz is enough for UI responsiveness without flooding SwiftUI with 20 updates/sec.
        timeObserver = player.addPeriodicTimeObserver(forInterval: cm(0.25), queue: .main) { [weak self, weak player] time in
            guard let self = self, let player = player, player === self.currentPlayer, self.currentSong != nil else { return }
            let elapsed = time.seconds.isFinite ? time.seconds : 0
            let total = player.currentItem?.duration.seconds ?? self.duration
            if total.isFinite && total > 0, abs(self.duration - total) > 0.5 { self.duration = total }

            if let outgoing = self.fadingPlayer {
                let fraction = max(0, min(1, (outgoing.currentTime().seconds - self.fadeStart) / self.fadeLength))
                if fraction.isFinite {
                    outgoing.volume = self.volume * Float(1 - fraction)
                    player.volume = self.volume * Float(fraction)
                    if fraction >= 0.999 { self.finishFade(); self.prepareNextIfNeeded() }
                }
            } else if self.isPlaying {
                self.prepareNextIfNeeded()
                let fade = min(max(0, self.settings.crossfadeSeconds), 30)
                let remaining = self.duration - elapsed
                if self.settings.crossfadeEnabled, fade > 0, elapsed > 0.1, remaining > 0, remaining <= fade,
                   let index = self.nextAutomaticIndex(),
                   self.preparedID == self.queue[index].id,
                   self.inactivePlayer.currentItem?.status == .readyToPlay {
                    self.currentIndex = index
                    self.start(song: self.queue[index], crossfade: true)
                    return
                }
            }

            // Publish progress at 4Hz max; views that don't need it should avoid observing it.
            if abs(elapsed - self.lastProgressPublish) >= 0.2 {
                self.lastProgressPublish = elapsed
                self.progress = elapsed
            }
            self.updateNowPlaying(elapsed: elapsed)
        }
    }

    private func observeEnd(on player: AVPlayer) {
        let observer = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self, weak player] note in
            guard let self = self, let player = player, note.object as? AVPlayerItem === player.currentItem else { return }
            if player === self.fadingPlayer { self.finishFade(); self.prepareNextIfNeeded(); return }
            guard player === self.currentPlayer, self.isPlaying else { return }
            self.next(auto: true)
        }
        endObservers.append(observer)
    }

    private func applyVolume() {
        if let outgoing = fadingPlayer, fadeLength > 0 {
            let f = max(0, min(1, (outgoing.currentTime().seconds - fadeStart) / fadeLength))
            if f.isFinite { outgoing.volume = volume * Float(1 - f); currentPlayer.volume = volume * Float(f) }
        } else {
            deckA.volume = volume; deckB.volume = volume
        }
    }

    // MARK: - control remoto y pantalla de bloqueo

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.togglePlayPauseCommand.isEnabled = true
        center.nextTrackCommand.isEnabled = true
        center.previousTrackCommand.isEnabled = true
        center.changePlaybackPositionCommand.isEnabled = true

        center.playCommand.addTarget { [weak self] _ in self?.play(); return .success }
        center.pauseCommand.addTarget { [weak self] _ in self?.pause(); return .success }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in self?.playPause(); return .success }
        center.nextTrackCommand.addTarget { [weak self] _ in self?.next(); return .success }
        center.previousTrackCommand.addTarget { [weak self] _ in self?.previous(); return .success }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            self?.seek(to: event.positionTime)
            return .success
        }
    }

    private func updateNowPlaying(elapsed: Double? = nil, force: Bool = false) {
        guard let song = currentSong else { return }
        let currentSecond = Int(elapsed ?? progress)
        if !force, currentSecond == lastNowPlayingSecond { return }
        lastNowPlayingSecond = currentSecond
        buildNowPlayingInfo(song: song, elapsed: elapsed ?? progress)
    }

    private func buildNowPlayingInfo(song: Song, elapsed: Double) {
        let artworkKey = song.artworkKey
        let title = song.displayTitle
        let artist = song.displayArtist
        let album = song.displayAlbum
        let dur = max(0, duration > 0 ? duration : song.duration)
        let playing = isPlaying
        DispatchQueue.global(qos: .utility).async {
            var info: [String: Any] = [
                MPMediaItemPropertyTitle: title,
                MPMediaItemPropertyArtist: artist,
                MPMediaItemPropertyAlbumTitle: album,
                MPMediaItemPropertyPlaybackDuration: dur,
                MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
                MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0
            ]
            if let img = ArtworkStore.shared.image(for: artworkKey, pointSize: 512) {
                info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
            }
            DispatchQueue.main.async {
                MPNowPlayingInfoCenter.default().nowPlayingInfo = info
            }
        }
    }

    func refreshSettings() {
        let s = store.settings
        volume = s.volume
        shuffle = s.shuffle
        repeatMode = s.repeatMode
    }
}
