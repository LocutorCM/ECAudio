import Foundation
import AVFoundation

final class ECAudioEngine {
    private struct Track {
        let player: AVAudioPlayerNode
        let mixer: AVAudioMixerNode
        var file: AVAudioFile?
        var sourceURL: URL?
        var volume: Float
        var pan: Float
        var isMuted: Bool
    }

    private let engine = AVAudioEngine()
    private var tracks: [String: Track] = [:]
    private var recordingFile: AVAudioFile?
    private var recordingURL: URL?
    private var recordingTrackID: String?
    private var isRecording = false
    var onRecordingFinished: ((String, String) -> Void)?

    init() {
        engine.mainMixerNode.outputVolume = 0.85
    }

    func importAudio(url: URL, trackID: String) throws {
        let file = try AVAudioFile(forReading: url)
        let track = makeTrackIfNeeded(trackID)
        track.player.stop()
        tracks[trackID] = Track(player: track.player, mixer: track.mixer, file: file, sourceURL: url, volume: track.volume, pan: track.pan, isMuted: track.isMuted)
        try startEngineIfNeeded()
    }

    func play() throws {
        try startEngineIfNeeded()
        for track in tracks.values {
            guard let file = track.file else { continue }
            track.player.stop()
            track.player.scheduleFile(file, at: nil)
            track.player.play()
        }
    }

    func stopPlayback() {
        for track in tracks.values { track.player.stop() }
    }

    func setVolume(_ value: Float, trackID: String) {
        var track = makeTrackIfNeeded(trackID)
        track.volume = max(0, min(1.5, value))
        track.mixer.outputVolume = track.isMuted ? 0 : track.volume
        tracks[trackID] = track
    }

    func setPan(_ value: Float, trackID: String) {
        var track = makeTrackIfNeeded(trackID)
        track.pan = max(-1, min(1, value))
        track.mixer.pan = track.pan
        tracks[trackID] = track
    }

    func setMuted(_ muted: Bool, trackID: String) {
        var track = makeTrackIfNeeded(trackID)
        track.isMuted = muted
        track.mixer.outputVolume = muted ? 0 : track.volume
        tracks[trackID] = track
    }

    func setMasterVolume(_ value: Float) {
        engine.mainMixerNode.outputVolume = max(0, min(1.5, value))
    }

    func startRecording(trackID: String) throws {
        guard !isRecording else { return }
        try startEngineIfNeeded()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else {
            throw NSError(domain: "ECAudio", code: 10, userInfo: [NSLocalizedDescriptionKey: "No hay una entrada de audio disponible."])
        }
        let directory = FileManager.default.urls(for: .musicDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let folder = directory.appendingPathComponent("EC Audio 29 Recordings", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("EC-Audio-\(Int(Date().timeIntervalSince1970)).caf")
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        recordingFile = file
        recordingURL = url
        recordingTrackID = trackID
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buffer, _ in
            guard let self, let output = self.recordingFile else { return }
            do { try output.write(from: buffer) } catch { NSLog("EC Audio recording write error: %@", error.localizedDescription) }
        }
        isRecording = true
    }

    func stopRecording() {
        guard isRecording else { return }
        engine.inputNode.removeTap(onBus: 0)
        isRecording = false
        recordingFile = nil
        if let url = recordingURL, let id = recordingTrackID {
            do { try importAudio(url: url, trackID: id) }
            catch { NSLog("Could not load recorded audio: %@", error.localizedDescription) }
            onRecordingFinished?(url.path, url.lastPathComponent)
        }
        recordingURL = nil
        recordingTrackID = nil
    }

    private func makeTrackIfNeeded(_ id: String) -> Track {
        if let existing = tracks[id] { return existing }
        let player = AVAudioPlayerNode()
        let mixer = AVAudioMixerNode()
        engine.attach(player)
        engine.attach(mixer)
        engine.connect(player, to: mixer, format: nil)
        engine.connect(mixer, to: engine.mainMixerNode, format: nil)
        let created = Track(player: player, mixer: mixer, file: nil, sourceURL: nil, volume: 1, pan: 0, isMuted: false)
        tracks[id] = created
        return created
    }

    private func startEngineIfNeeded() throws {
        if !engine.isRunning { try engine.start() }
    }
}
