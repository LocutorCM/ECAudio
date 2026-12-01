import Foundation
import AVFoundation
import AudioToolbox

final class ECAudioEngine {
    private struct Track {
        let player: AVAudioPlayerNode
        let mixer: AVAudioMixerNode
        let sendNode: AVAudioMixerNode
        let equalizer: AVAudioUnitEQ
        let compressor: AVAudioUnitEffect
        let timePitch: AVAudioUnitTimePitch
        var plugins: [AVAudioUnit]
        var outputGroup: String
        var file: AVAudioFile?
        var sourceURL: URL?
        var volume: Float
        var pan: Float
        var isMuted: Bool
        var eqEnabled: Bool
        var compressorEnabled: Bool
    }

    private let engine = AVAudioEngine()
    private let auxMixer = AVAudioMixerNode()
    private var tracks: [String: Track] = [:]
    private var groupMixers: [String: AVAudioMixerNode] = [:]
    private var recordingFile: AVAudioFile?
    private var recordingURL: URL?
    private var recordingTrackID: String?
    private var isRecording = false
    private var masterVolume: Float = 0.85
    private var masterMuted = false
    private var auxVolume: Float = 1
    private var auxMuted = false
    private var inputMonitoringEnabled = false
    private var loopEnabled = false
    private var loopStartSeconds: Double = 0
    private var loopEndSeconds: Double = 0
    private var isPlaying = false
    var onRecordingFinished: ((String, String, String) -> Void)?
    var onRecordingLevel: ((Float) -> Void)?

    init() {
        engine.attach(auxMixer)
        engine.connect(auxMixer, to: engine.mainMixerNode, format: nil)
        engine.mainMixerNode.outputVolume = 0.85
    }

    func importAudio(url: URL, trackID: String) throws {
        let file = try AVAudioFile(forReading: url)
        let track = makeTrackIfNeeded(trackID)
        track.player.stop()
        tracks[trackID] = Track(player: track.player, mixer: track.mixer, sendNode: track.sendNode, equalizer: track.equalizer, compressor: track.compressor, timePitch: track.timePitch, plugins: track.plugins, outputGroup: track.outputGroup, file: file, sourceURL: url, volume: track.volume, pan: track.pan, isMuted: track.isMuted, eqEnabled: track.eqEnabled, compressorEnabled: track.compressorEnabled)
        try startEngineIfNeeded()
    }

    func setLoop(startSeconds: Double, endSeconds: Double) {
        loopStartSeconds = max(0, startSeconds)
        loopEndSeconds = max(loopStartSeconds + 0.05, endSeconds)
        loopEnabled = true
    }

    func clearLoop() { loopEnabled = false }

    func play() throws {
        try startEngineIfNeeded()
        isPlaying = true
        for (id, track) in tracks {
            guard let file = track.file else { continue }
            track.player.stop()
            if loopEnabled { scheduleLoopSegment(for: track.player, file: file, trackID: id) }
            else { track.player.scheduleFile(file, at: nil) }
            track.player.play()
        }
    }

    private func scheduleLoopSegment(for player: AVAudioPlayerNode, file: AVAudioFile, trackID: String) {
        guard loopEnabled else { return }
        let rate = file.processingFormat.sampleRate
        let start = AVAudioFramePosition(loopStartSeconds * rate)
        let end = min(file.length, AVAudioFramePosition(loopEndSeconds * rate))
        guard end > start else { player.scheduleFile(file, at: nil); return }
        player.scheduleSegment(file, startingFrame: start, frameCount: AVAudioFrameCount(end - start), at: nil, completionCallbackType: .dataPlayedBack) { [weak self, weak player] _ in
            guard let self, let player, self.loopEnabled, self.isPlaying else { return }
            self.scheduleLoopSegment(for: player, file: file, trackID: trackID)
        }
    }

    func stopPlayback() {
        isPlaying = false
        for track in tracks.values { track.player.stop() }
    }

    func availableAudioUnits() -> [[String: String]] {
        var result: [[String: String]] = []
        var description = AudioComponentDescription(componentType: kAudioUnitType_Effect, componentSubType: 0, componentManufacturer: 0, componentFlags: 0, componentFlagsMask: 0)
        var component: AudioComponent? = AudioComponentFindNext(nil, &description)
        while let current = component {
            var info = AudioComponentDescription()
            AudioComponentGetDescription(current, &info)
            var name: Unmanaged<CFString>?
            AudioComponentCopyName(current, &name)
            let title = (name?.takeRetainedValue() as String?) ?? "Audio Unit"
            let manufacturer = String(format: "%08X", info.componentManufacturer)
            result.append(["name": title, "manufacturer": manufacturer, "type": String(info.componentType), "subtype": String(info.componentSubType)])
            component = AudioComponentFindNext(current, &description)
        }
        return result.sorted { $0["manufacturer", default: ""] == $1["manufacturer", default: ""] ? $0["name", default: ""] < $1["name", default: ""] : $0["manufacturer", default: ""] < $1["manufacturer", default: ""] }
    }

    func loadAudioUnit(manufacturer: UInt32, subtype: UInt32, trackID: String, completion: @escaping (Result<String, Error>) -> Void) {
        var description = AudioComponentDescription(componentType: kAudioUnitType_Effect, componentSubType: subtype, componentManufacturer: manufacturer, componentFlags: 0, componentFlagsMask: 0)
        guard AudioComponentFindNext(nil, &description) != nil else {
            completion(.failure(NSError(domain: "ECAudio", code: 21, userInfo: [NSLocalizedDescriptionKey: "No se encontró el Audio Unit seleccionado."])))
            return
        }
        AVAudioUnit.instantiate(with: description, options: []) { [weak self] unit, error in
            guard let self, let unit else {
                completion(.failure(error ?? NSError(domain: "ECAudio", code: 22, userInfo: [NSLocalizedDescriptionKey: "No se pudo cargar el plugin."])))
                return
            }
            do {
                try self.startEngineIfNeeded()
                var track = self.makeTrackIfNeeded(trackID)
                self.engine.attach(unit)
                self.engine.disconnectNodeOutput(track.timePitch)
                if let previous = track.plugins.last {
                    self.engine.disconnectNodeOutput(previous)
                    self.engine.connect(track.timePitch, to: previous, format: nil)
                    self.engine.connect(previous, to: unit, format: nil)
                } else {
                    self.engine.connect(track.timePitch, to: unit, format: nil)
                }
                self.engine.connect(unit, to: track.mixer, format: nil)
                track.plugins.append(unit)
                self.tracks[trackID] = track
                completion(.success(unit.name))
            } catch { completion(.failure(error)) }
        }
    }

    func setPitchSemitones(_ value: Float, trackID: String) {
        var track = makeTrackIfNeeded(trackID)
        track.timePitch.pitch = max(-1200, min(1200, value * 100))
        tracks[trackID] = track
    }

    func setSendLevel(_ value: Float, trackID: String) {
        var track = makeTrackIfNeeded(trackID)
        track.sendNode.outputVolume = max(0, min(1.5, value))
        tracks[trackID] = track
    }

    func setAuxVolume(_ value: Float) {
        auxVolume = max(0, min(1.5, value))
        auxMixer.outputVolume = auxMuted ? 0 : auxVolume
    }

    func setAuxMuted(_ muted: Bool) {
        auxMuted = muted
        auxMixer.outputVolume = muted ? 0 : auxVolume
    }

    func setAuxPan(_ value: Float) {
        auxMixer.pan = max(-1, min(1, value))
    }

    func setGroup(_ group: String, trackID: String) {
        var track = makeTrackIfNeeded(trackID)
        let destination: AVAudioMixerNode
        if group == "Stereo Out" {
            destination = engine.mainMixerNode
        } else {
            if let existing = groupMixers[group] {
                destination = existing
            } else {
                let bus = AVAudioMixerNode()
                engine.attach(bus)
                engine.connect(bus, to: engine.mainMixerNode, format: nil)
                groupMixers[group] = bus
                destination = bus
            }
        }
        engine.disconnectNodeOutput(track.mixer)
        engine.connect(track.mixer, to: destination, format: nil)
        engine.connect(track.mixer, to: track.sendNode, format: nil)
        track.outputGroup = group
        tracks[trackID] = track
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

    func setEQEnabled(_ enabled: Bool, trackID: String) {
        var track = makeTrackIfNeeded(trackID)
        track.eqEnabled = enabled
        track.equalizer.bypass = !enabled
        tracks[trackID] = track
    }

    func setCompressorEnabled(_ enabled: Bool, trackID: String) {
        var track = makeTrackIfNeeded(trackID)
        track.compressorEnabled = enabled
        track.compressor.bypass = !enabled
        tracks[trackID] = track
    }

    func setEQBand(_ band: Int, frequency: Float, gain: Float, trackID: String) {
        var track = makeTrackIfNeeded(trackID)
        guard band >= 0, band < track.equalizer.bands.count else { return }
        let filter = track.equalizer.bands[band]
        filter.frequency = max(20, min(20_000, frequency))
        filter.gain = max(-24, min(24, gain))
        filter.filterType = .parametric
        tracks[trackID] = track
    }

    func setMasterVolume(_ value: Float) {
        masterVolume = max(0, min(1.5, value))
        engine.mainMixerNode.outputVolume = masterMuted ? 0 : masterVolume
    }

    func setMasterPan(_ value: Float) {
        engine.mainMixerNode.pan = max(-1, min(1, value))
    }

    func setMasterMuted(_ muted: Bool) {
        masterMuted = muted
        engine.mainMixerNode.outputVolume = muted ? 0 : masterVolume
    }

    func setInputMonitoring(_ enabled: Bool) throws {
        guard inputMonitoringEnabled != enabled else { return }
        try startEngineIfNeeded()
        let input = engine.inputNode
        if enabled {
            let format = input.outputFormat(forBus: 0)
            guard format.channelCount > 0, format.sampleRate > 0 else {
                throw NSError(domain: "ECAudio", code: 11, userInfo: [NSLocalizedDescriptionKey: "No hay una entrada de micrófono disponible."])
            }
            engine.connect(input, to: engine.mainMixerNode, format: format)
        } else {
            engine.disconnectNodeOutput(input)
        }
        inputMonitoringEnabled = enabled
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
            let samples = buffer.floatChannelData
            if let channel = samples?.pointee, buffer.frameLength > 0 {
                var sum: Float = 0
                for index in 0..<Int(buffer.frameLength) { sum += channel[index] * channel[index] }
                let rms = sqrt(sum / Float(buffer.frameLength))
                self.onRecordingLevel?(min(1, rms * 4))
            }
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
            onRecordingFinished?(url.path, url.lastPathComponent, id)
        }
        recordingURL = nil
        recordingTrackID = nil
    }

    private func makeTrackIfNeeded(_ id: String) -> Track {
        if let existing = tracks[id] { return existing }
        let player = AVAudioPlayerNode()
        let equalizer = AVAudioUnitEQ(numberOfBands: 3)
        let dynamicsDescription = AudioComponentDescription(
            componentType: kAudioUnitType_Effect,
            componentSubType: kAudioUnitSubType_DynamicsProcessor,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0,
            componentFlagsMask: 0
        )
        let compressor = AVAudioUnitEffect(audioComponentDescription: dynamicsDescription)
        equalizer.bypass = true
        compressor.bypass = true
        let timePitch = AVAudioUnitTimePitch()
        timePitch.pitch = 0
        let mixer = AVAudioMixerNode()
        let sendNode = AVAudioMixerNode()
        sendNode.outputVolume = 0
        engine.attach(player)
        engine.attach(equalizer)
        engine.attach(compressor)
        engine.attach(timePitch)
        engine.attach(mixer)
        engine.attach(sendNode)
        engine.connect(player, to: equalizer, format: nil)
        engine.connect(equalizer, to: compressor, format: nil)
        engine.connect(compressor, to: timePitch, format: nil)
        engine.connect(timePitch, to: mixer, format: nil)
        engine.connect(mixer, to: engine.mainMixerNode, format: nil)
        engine.connect(mixer, to: sendNode, format: nil)
        engine.connect(sendNode, to: auxMixer, format: nil)
        let created = Track(player: player, mixer: mixer, sendNode: sendNode, equalizer: equalizer, compressor: compressor, timePitch: timePitch, plugins: [], outputGroup: "Stereo Out", file: nil, sourceURL: nil, volume: 1, pan: 0, isMuted: false, eqEnabled: false, compressorEnabled: false)
        tracks[id] = created
        return created
    }

    private func startEngineIfNeeded() throws {
        if !engine.isRunning { try engine.start() }
    }
}
