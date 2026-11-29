import Foundation
import MediaPlayer

#if canImport(UIKit)
import UIKit
#endif

/// 系统媒体会话桥接：锁屏、控制中心、耳机线控、蓝牙断连、系统中断。
/// 对应 `frontend/lib/services/audio_handler.dart`。
@MainActor
final class NowPlayingBridge {
    enum Command {
        case play, pause, toggle, next, previous
    }

    var onCommand: ((Command) -> Void)?

    #if os(iOS)
    private var interruptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?
    #endif

    private var currentSongTitle = ""
    private var currentArtist = ""

    init() {
        configureRemoteCommands()
        registerNotifications()
        observeInterruptions()
    }

    deinit {
        #if os(iOS)
        if let interruptionObserver {
            NotificationCenter.default.removeObserver(interruptionObserver)
        }
        if let routeChangeObserver {
            NotificationCenter.default.removeObserver(routeChangeObserver)
        }
        #endif
    }

    // MARK: - 远程命令

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.togglePlayPauseCommand.isEnabled = true
        center.nextTrackCommand.isEnabled = true
        center.previousTrackCommand.isEnabled = true

        center.playCommand.addTarget { [weak self] _ in
            self?.onCommand?(.play)
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            self?.onCommand?(.pause)
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            self?.onCommand?(.toggle)
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            self?.onCommand?(.next)
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            self?.onCommand?(.previous)
            return .success
        }
    }

    /// 系统中断（来电、闹钟）与蓝牙/耳机拔出。用户主动暂停时不会被这里意外恢复。
    private func observeInterruptions() {
        #if os(iOS)
        let center = NotificationCenter.default
        interruptionObserver = center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self,
                  let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw)
            else { return }
            Task { @MainActor in
                switch type {
                case .began:
                    self.shouldResumeAfterInterruption = self.isPlaying
                    self.onCommand?(.pause)
                case .ended:
                    let optionsRaw = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                    let options = AVAudioSession.InterruptionOptions(rawValue: optionsRaw)
                    if self.shouldResumeAfterInterruption && options.contains(.shouldResume) {
                        self.onCommand?(.play)
                    }
                @unknown default:
                    break
                }
            }
        }
        routeChangeObserver = center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self,
                  let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: raw),
                  reason == .oldDeviceUnavailable
            else { return }
            // 耳机拔出：按系统惯例暂停，避免外放。
            Task { @MainActor in self.onCommand?(.pause) }
        }
        #endif
    }

    private var shouldResumeAfterInterruption = false

    private func registerNotifications() {
        #if os(macOS)
        // macOS 侧通过 MPRemoteCommandCenter 已经能接收媒体键，无需额外注册。
        #endif
    }

    // MARK: - 信息发布

    private var isPlaying = false

    func update(song: Song, duration: TimeInterval, elapsed: TimeInterval, rate: Double, artwork: MPMediaItemArtwork?) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.name,
            MPMediaItemPropertyArtist: song.artist,
            MPMediaItemPropertyAlbumTitle: song.album,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: rate,
        ]
        if duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }
        if let artwork {
            info[MPMediaItemPropertyArtwork] = artwork
        }
        currentSongTitle = song.name
        currentArtist = song.artist
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        isPlaying = rate > 0
    }

    func setElapsed(_ elapsed: TimeInterval) {
        guard var info = MPNowPlayingInfoCenter.default().nowPlayingInfo else { return }
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = elapsed
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    func setPlaybackRate(_ rate: Double) {
        isPlaying = rate > 0
        guard var info = MPNowPlayingInfoCenter.default().nowPlayingInfo else { return }
        info[MPNowPlayingInfoPropertyPlaybackRate] = rate
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    func setArtwork(_ artwork: MPMediaItemArtwork?) {
        guard var info = MPNowPlayingInfoCenter.default().nowPlayingInfo else { return }
        if let artwork {
            info[MPMediaItemPropertyArtwork] = artwork
        } else {
            info.removeValue(forKey: MPMediaItemPropertyArtwork)
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    func clear() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }
}

#if os(iOS)
import AVFoundation
#endif
