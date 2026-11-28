import Foundation
import AVFoundation
import MediaPlayer
import SwiftUI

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
    private var boundaryObserver: Any?
    private var endObservers: [NSObjectProtocol] = []
    private var configured = false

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
        observeEnd(on: deckA)
        observeEnd(on: deckB)
    }

    // MARK: - transporte

    func play(song: Song, context: [Song], name: String = "") {
        setup()
        let list = context.isEmpty ? [song] : context
        queue = list
        currentIndex = max(0, list.firstIndex(where: { $0.id == song.id }) ?? 0)
        contextName = name
        start(song: song, crossfade: false)
    }

    func toggle() {
        guard currentSong != nil else { return }
        if isPlaying { currentPlayer.pause() } else { currentPlayer.play() }
        isPlaying.toggle()
        updateNowPlaying()
    }

    func playPause() {
        if currentSong == nil { return }
        if isPlaying { pause() } else { play() }
    }

    func play() {
        guard currentSong != nil else { return }
        setup()
        currentPlayer.play()
        isPlaying = true
        updateNowPlaying()
    }

    func pause() {
        currentPlayer.pause()
        isPlaying = false
        updateNowPlaying()
    }

    func stop() {
        deckA.pause()
        deckB.pause()
        isPlaying = false
        currentSong = nil
        progress = 0
        duration = 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    func next(auto: Bool = false) {
        guard !queue.isEmpty else { return }
        if auto && repeatMode == .one {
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
                return
            } else { next = 0 }
        }
        currentIndex = next
        start(song: queue[next], crossfade: true)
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
        start(song: queue[index], crossfade: true)
    }

    func seek(to seconds: Double) {
        let time = cm(seconds)
        currentPlayer.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            DispatchQueue.main.async { self?.progress = seconds }
        }
        updateNowPlaying(elapsed: seconds)
    }

    func playNext(song: Song) {
        if queue.isEmpty { play(song: song, context: [song]); return }
        queue.insert(song, at: min(currentIndex + 1, queue.count))
    }

    func removeFromQueue(id: String) {
        guard let index = queue.firstIndex(where: { $0.id == id }), index != currentIndex else { return }
        queue.remove(at: index)
        if index < currentIndex { currentIndex -= 1 }
    }

    func clearUpcoming() {
        if currentIndex + 1 < queue.count { queue.removeSubrange((currentIndex + 1)..<queue.count) }
    }

    func setShuffle(_ enabled: Bool) {
        shuffle = enabled
        guard enabled, !queue.isEmpty else { return }
        let head = Array(queue.prefix(currentIndex + 1))
        var tail = Array(queue.dropFirst(currentIndex + 1))
        tail.shuffle()
        queue = head + tail
    }

    // MARK: - motor de crossfade

    private func start(song: Song, crossfade: Bool) {
        removeBoundary()
        let outgoing = currentPlayer
        let incoming = inactivePlayer
        let fade = crossfade && settings.crossfadeEnabled ? min(max(0, settings.crossfadeSeconds), 12) : 0
        let canCrossfade = fade > 0 && outgoing.currentItem != nil && isPlaying

        if canCrossfade, let previous = currentSong {
            let outTime = outgoing.currentTime()
            if let fadeOutItem = makeItem(for: previous, fadeIn: 0, fadeOut: fade, fadeOutStart: outTime.seconds) {
                outgoing.replaceCurrentItem(with: fadeOutItem)
                fadeOutItem.seek(to: outTime, toleranceBefore: .zero, toleranceAfter: .zero) { _ in }
            }
            if let inItem = makeItem(for: song, fadeIn: fade, fadeOut: fadeOutDuration(for: song)) {
                incoming.replaceCurrentItem(with: inItem)
            }
            incoming.volume = volume
            incoming.play()
            active = active == 0 ? 1 : 0
            scheduleCrossfadeEnd(incoming: incoming, outgoing: outgoing, after: fade)
        } else {
            outgoing.pause()
            if let item = makeItem(for: song, fadeIn: fadeInDuration(for: song),
                                   fadeOut: crossfade ? fadeOutDuration(for: song) : fadeOutDuration(for: song)) {
                incoming.replaceCurrentItem(with: item)
            }
            incoming.volume = volume
            incoming.play()
            active = active == 0 ? 1 : 0
        }

        currentSong = song
        duration = song.duration
        progress = 0
        isPlaying = true
        observeTime(on: currentPlayer)
        observeNaturalEnd(on: currentPlayer, song: song)
        updateNowPlaying()
    }

    private func makeItem(for song: Song, fadeIn: Double, fadeOut: Double, fadeOutStart: Double? = nil) -> AVPlayerItem? {
        guard let url = song.fileURL(store.musicDirectory) as URL?,
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        let asset = AVAsset(url: url)
        let item = AVPlayerItem(asset: asset)
        guard let track = asset.tracks(withMediaType: .audio).first else { return item }
        let mix = AVMutableAudioMix()
        let params = AVMutableAudioMixInputParameters(track: track)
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

    private func scheduleCrossfadeEnd(incoming: AVPlayer, outgoing: AVPlayer, after fade: Double) {
        let observer = incoming.addBoundaryTimeObserver(forTimes: [NSValue(time: cm(max(0.1, fade - 0.05)))], queue: .main) { [weak self] in
            outgoing.pause()
            self?.removeBoundary()
        }
        boundaryObserver = observer
    }

    private func removeBoundary() {
        if let observer = boundaryObserver {
            currentPlayer.removeTimeObserver(observer)
            deckA.removeTimeObserver(observer)
            deckB.removeTimeObserver(observer)
            boundaryObserver = nil
        }
    }

    private func observeTime(on player: AVPlayer) {
        if let old = timeObserver {
            deckA.removeTimeObserver(old)
            deckB.removeTimeObserver(old)
        }
        timeObserver = player.addPeriodicTimeObserver(forInterval: cm(0.25), queue: .main) { [weak self] time in
            guard let self = self else { return }
            let elapsed = time.seconds.isFinite ? time.seconds : 0
            self.progress = elapsed
            let total = player.currentItem?.duration.seconds ?? self.duration
            if total.isFinite && total > 0 { self.duration = total }
            self.updateNowPlaying(elapsed: elapsed)
        }
    }

    private func observeEnd(on player: AVPlayer) {
        let observer = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime,
                                                             object: nil, queue: .main) { [weak self] note in
            guard let self = self, note.object as? AVPlayerItem === player.currentItem else { return }
            if self.settings.crossfadeEnabled && self.settings.crossfadeSeconds > 0 { return }
            self.next(auto: true)
        }
        endObservers.append(observer)
    }

    private func observeNaturalEnd(on player: AVPlayer, song: Song) {
        guard settings.crossfadeEnabled, settings.crossfadeSeconds > 0, song.duration > settings.crossfadeSeconds + 1 else { return }
        let point = cm(song.duration - min(settings.crossfadeSeconds, 12))
        let observer = player.addBoundaryTimeObserver(forTimes: [NSValue(time: point)], queue: .main) { [weak self] in
            guard let self = self, self.currentSong?.id == song.id else { return }
            self.next(auto: true)
        }
        boundaryObserver = observer
    }

    private func applyVolume() {
        deckA.volume = volume
        deckB.volume = volume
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
        if let data = song.artworkData, let image = UIImage(data: data) {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    func refreshSettings() {
        volume = settings.volume
        shuffle = settings.shuffle
        repeatMode = settings.repeatMode
    }
}
