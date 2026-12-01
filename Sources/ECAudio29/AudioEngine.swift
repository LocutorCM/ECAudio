import Foundation
import AVFoundation
import AudioToolbox
import CoreAudio
import Darwin

final class ECAudioEngine {
    private final class AudioClip {
        let id: String
        let player: AVAudioPlayerNode
        let pitchUnit: AVAudioUnitTimePitch
        let file: AVAudioFile
        let sourceURL: URL
        var timelineStartSeconds: Double
        var sourceStartFrame: AVAudioFramePosition
        var frameCount: AVAudioFrameCount

        init(id: String, player: AVAudioPlayerNode, pitchUnit: AVAudioUnitTimePitch, file: AVAudioFile, sourceURL: URL, timelineStartSeconds: Double, sourceStartFrame: AVAudioFramePosition, frameCount: AVAudioFrameCount) {
            self.id = id
            self.player = player
            self.pitchUnit = pitchUnit
            self.file = file
            self.sourceURL = sourceURL
            self.timelineStartSeconds = timelineStartSeconds
            self.sourceStartFrame = sourceStartFrame
            self.frameCount = frameCount
        }

        var durationSeconds: Double { Double(frameCount) / file.processingFormat.sampleRate }
        var sourceStartSeconds: Double { Double(sourceStartFrame) / file.processingFormat.sampleRate }
    }

    private struct PluginSlot {
        let unit: AVAudioUnit
        let manufacturer: UInt32
        let subtype: UInt32
        var bypassed: Bool
    }

    private struct Track {
        let sourceMixer: AVAudioMixerNode
        let mixer: AVAudioMixerNode
        let sendNode: AVAudioMixerNode
        let equalizer: AVAudioUnitEQ
        let compressor: AVAudioUnitEffect
        let timePitch: AVAudioUnitTimePitch
        var plugins: [PluginSlot]
        var outputGroup: String
        var inputChannel: Int
        var clips: [AudioClip]
        var volume: Float
        var pan: Float
        var isMuted: Bool
        var eqEnabled: Bool
        var compressorEnabled: Bool
    }

    private let engine = AVAudioEngine()
    private let auxMixer = AVAudioMixerNode()
    private let inputMonitorMixer = AVAudioMixerNode()
    private let auxReverb = AVAudioUnitReverb()
    private let masterEQ = AVAudioUnitEQ(numberOfBands: 3)
    private let masterLimiter: AVAudioUnitEffect = {
        let description = AudioComponentDescription(componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_PeakLimiter, componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        return AVAudioUnitEffect(audioComponentDescription: description)
    }()
    private var tracks: [String: Track] = [:]
    private var groupMixers: [String: AVAudioMixerNode] = [:]
    private var recordingFile: AVAudioFile?
    private var recordingURL: URL?
    private var recordingTrackID: String?
    private var recordingStartSeconds: Double = 0
    private var isRecording = false
    private var recordingContainer = "WAV"
    private var recordingBitDepth = "32 bits flotante"
    private var recordingChannels = "Estéreo"
    private var configuredSampleRate: Double = 44100
    private var lowLatencyEnabled = false
    private var highPrecisionEnabled = false
    private var latencyCompensationEnabled = true
    private var masterVolume: Float = 0.85
    private var masterMuted = false
    private var auxVolume: Float = 1
    private var auxMuted = false
    private var inputMonitoringEnabled = false
    private var loopEnabled = false
    private var loopStartSeconds: Double = 0
    private var loopEndSeconds: Double = 0
    private var isPlaying = false
    var onRecordingFinished: ((String, String, String, Double, Double, String) -> Void)?
    var onRecordingLevel: ((Float) -> Void)?
    var onOutputLevel: ((Float, Float) -> Void)?
    var onTrackLevel: ((String, Float) -> Void)?

    private var appliedSettings: [String: Any] = [:]

    func availableAudioDevices() -> [String: [[String: String]]] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr, size > 0 else { return ["input": [], "output": []] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids) == noErr else { return ["input": [], "output": []] }
        var inputs: [[String: String]] = [], outputs: [[String: String]] = []
        for id in ids {
            guard let name = deviceString(id, selector: kAudioObjectPropertyName), let uid = deviceString(id, selector: kAudioDevicePropertyDeviceUID) else { continue }
            var inputAddress = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioDevicePropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
            var outputAddress = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
            var inputSize: UInt32 = 0, outputSize: UInt32 = 0
            if AudioObjectGetPropertyDataSize(id, &inputAddress, 0, nil, &inputSize) == noErr && inputSize > 0 { inputs.append(["name": name, "uid": uid]) }
            if AudioObjectGetPropertyDataSize(id, &outputAddress, 0, nil, &outputSize) == noErr && outputSize > 0 { outputs.append(["name": name, "uid": uid]) }
        }
        return ["input": inputs.sorted { $0["name", default: ""] < $1["name", default: ""] }, "output": outputs.sorted { $0["name", default: ""] < $1["name", default: ""] }]
    }

    private func deviceString(_ device: AudioDeviceID, selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value: CFString = "" as CFString
        var size = UInt32(MemoryLayout<CFString>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value as String
    }

    private func deviceID(for uid: String) -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr, size > 0 else { return nil }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids) == noErr else { return nil }
        return ids.first { deviceString($0, selector: kAudioDevicePropertyDeviceUID) == uid }
    }

    func applySettings(_ settings: [String: Any]) throws {
        let wasRunning = engine.isRunning
        if wasRunning { engine.stop() }
        func assignDevice(_ uid: String?, to node: AVAudioIONode) throws {
            guard let uid, !uid.isEmpty, uid != "none" else { return }
            guard let id = deviceID(for: uid) else {
                throw NSError(domain: "ECAudio", code: 53, userInfo: [NSLocalizedDescriptionKey: "El dispositivo seleccionado ya no está disponible."])
            }
            guard let unit = node.audioUnit else {
                throw NSError(domain: "ECAudio", code: 54, userInfo: [NSLocalizedDescriptionKey: "No se pudo acceder al controlador del dispositivo de audio."])
            }
            var selectedID = id
            let status = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &selectedID, UInt32(MemoryLayout<AudioDeviceID>.size))
            guard status == noErr else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status), userInfo: [NSLocalizedDescriptionKey: "No se pudo seleccionar el dispositivo de audio."]) }
        }
        do {
            try assignDevice(settings["outputDevice"] as? String, to: engine.outputNode)
            try assignDevice(settings["inputDevice"] as? String, to: engine.inputNode)
            if (settings["inputDevice"] as? String) == "none" {
                if inputMonitoringEnabled { engine.disconnectNodeOutput(engine.inputNode) }
                inputMonitoringEnabled = false
            } else if inputMonitoringEnabled {
                engine.disconnectNodeOutput(engine.inputNode)
                let inputFormat=engine.inputNode.outputFormat(forBus:0)
                let monitorMode=settings["monitorMode"] as? String ?? "Software"
                if monitorMode.lowercased().contains("software") {
                    engine.connect(engine.inputNode,to:inputMonitorMixer,format:inputFormat)
                } else {
                    engine.connect(engine.inputNode,to:engine.mainMixerNode,format:inputFormat)
                }
            }
            let frameSizes: [UInt32] = [32,64,128,256,512,1024,2048,4096]
            let selectedIndex = max(0, min(frameSizes.count - 1, settings["bufferIdx"] as? Int ?? 2))
            let index = (settings["swLowLat"] as? Bool ?? false) ? min(selectedIndex, 1) : selectedIndex
            let selectedDevices = [
                (settings["outputDevice"] as? String).flatMap { deviceID(for: $0) },
                (settings["inputDevice"] as? String).flatMap { deviceID(for: $0) }
            ].compactMap { $0 }
            for device in Set(selectedDevices) {
                var bufferAddress = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyBufferFrameSize, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
                var frames = frameSizes[index]
                let bufferStatus = AudioObjectSetPropertyData(device, &bufferAddress, 0, nil, UInt32(MemoryLayout<UInt32>.size), &frames)
                guard bufferStatus == noErr else {
                    throw NSError(domain: NSOSStatusErrorDomain, code: Int(bufferStatus), userInfo: [NSLocalizedDescriptionKey: "El dispositivo no admite el tamaño de búfer seleccionado."])
                }
                if let sampleRate = settings["sampleRate"] as? Double {
                    var rateAddress = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyNominalSampleRate, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
                    var rate = sampleRate
                    let rateStatus = AudioObjectSetPropertyData(device, &rateAddress, 0, nil, UInt32(MemoryLayout<Double>.size), &rate)
                    guard rateStatus == noErr else {
                        throw NSError(domain: NSOSStatusErrorDomain, code: Int(rateStatus), userInfo: [NSLocalizedDescriptionKey: "El dispositivo no admite la frecuencia de muestreo seleccionada."])
                    }
                }
            }
            if wasRunning { try engine.start() }
        } catch {
            if wasRunning { try? engine.start() }
            throw error
        }
        appliedSettings.merge(settings) { _, new in new }
        recordingContainer = settings["recordFormat"] as? String ?? recordingContainer
        recordingBitDepth = settings["bitDepth"] as? String ?? recordingBitDepth
        recordingChannels = settings["recordChannels"] as? String ?? recordingChannels
        configuredSampleRate = settings["sampleRate"] as? Double ?? configuredSampleRate
        setLowLatencyMode(settings["swLowLat"] as? Bool ?? false)
        setHighPrecisionMode(settings["swPrecision"] as? Bool ?? false)
        latencyCompensationEnabled = settings["swLatency"] as? Bool ?? true
    }

    init() {
        engine.attach(auxMixer)
        engine.attach(inputMonitorMixer)
        engine.attach(auxReverb)
        engine.attach(masterEQ)
        engine.attach(masterLimiter)
        auxReverb.loadFactoryPreset(.mediumHall)
        auxReverb.wetDryMix = 0
        masterEQ.bypass = true
        masterLimiter.bypass = true
        engine.connect(auxMixer, to: auxReverb, format: nil)
        installMeterTap(on: auxMixer, identifier: "aux", bufferSize: 4096)
        engine.connect(auxReverb, to: engine.mainMixerNode, format: nil)
        engine.connect(inputMonitorMixer, to: engine.mainMixerNode, format: nil)
        engine.disconnectNodeOutput(engine.mainMixerNode)
        engine.connect(engine.mainMixerNode, to: masterEQ, format: nil)
        engine.connect(masterEQ, to: masterLimiter, format: nil)
        engine.connect(masterLimiter, to: engine.outputNode, format: nil)
        engine.mainMixerNode.outputVolume = 0.85
        engine.mainMixerNode.installTap(onBus: 0, bufferSize: 2048, format: nil) { [weak self] buffer, _ in
            guard let self, let channels = buffer.floatChannelData, buffer.frameLength > 0 else { return }
            let count = Int(buffer.frameLength), channelCount = Int(buffer.format.channelCount)
            func rms(_ channel: Int) -> Float {
                let index = min(max(0, channel), max(0, channelCount - 1))
                var sum: Float = 0
                for frame in 0..<count { sum += channels[index][frame] * channels[index][frame] }
                return sqrt(sum / Float(count))
            }
            self.onOutputLevel?(min(1, rms(0) * 4), min(1, rms(channelCount > 1 ? 1 : 0) * 4))
        }
    }

    @discardableResult
    func importAudio(url: URL, trackID: String, startSeconds: Double = 0, sourceStartSeconds: Double = 0, durationSeconds: Double? = nil, regionID: String = UUID().uuidString) throws -> String {
        let file = try AVAudioFile(forReading: url)
        let track = makeTrackIfNeeded(trackID)
        let sampleRate = file.processingFormat.sampleRate
        let sourceStart = max(0, min(file.length, AVAudioFramePosition(sourceStartSeconds * sampleRate)))
        let availableFrames = max(0, file.length - sourceStart)
        let requestedFrames = durationSeconds.map { AVAudioFramePosition(max(0, $0) * sampleRate) } ?? availableFrames
        let frames = AVAudioFrameCount(max(0, min(availableFrames, requestedFrames)))
        guard frames > 0 else {
            throw NSError(domain: "ECAudio", code: 62, userInfo: [NSLocalizedDescriptionKey: "La región de audio no contiene muestras válidas."])
        }
        let player = AVAudioPlayerNode()
        let pitchUnit = AVAudioUnitTimePitch()
        pitchUnit.overlap = highPrecisionEnabled ? 16 : 8
        pitchUnit.auAudioUnit.shouldBypassEffect = lowLatencyEnabled
        engine.attach(player); engine.attach(pitchUnit)
        engine.connect(player, to: pitchUnit, format: nil)
        engine.connect(pitchUnit, to: track.sourceMixer, format: nil)
        let clip = AudioClip(id: regionID, player: player, pitchUnit: pitchUnit, file: file, sourceURL: url, timelineStartSeconds: max(0, startSeconds), sourceStartFrame: sourceStart, frameCount: frames)
        var updated = track
        updated.clips.append(clip)
        tracks[trackID] = updated
        try startEngineIfNeeded()
        return regionID
    }

    func removeAudioRegion(trackID: String, regionID: String) {
        guard var track = tracks[trackID], let index = track.clips.firstIndex(where: { $0.id == regionID }) else { return }
        let clip = track.clips.remove(at: index)
        clip.player.stop()
        engine.disconnectNodeOutput(clip.player)
        engine.disconnectNodeOutput(clip.pitchUnit)
        engine.detach(clip.player); engine.detach(clip.pitchUnit)
        tracks[trackID] = track
    }

    @discardableResult
    func updateAudioRegion(trackID: String, regionID: String, startSeconds: Double, durationSeconds: Double) throws -> Double {
        guard var track = tracks[trackID], let clip = track.clips.first(where: { $0.id == regionID }) else {
            throw NSError(domain: "ECAudio", code: 65, userInfo: [NSLocalizedDescriptionKey: "No se encontró la región que intentas editar."])
        }
        let rate = clip.file.processingFormat.sampleRate
        let availableFrames = max(0, clip.file.length - clip.sourceStartFrame)
        let requestedFrames = AVAudioFramePosition(max(0, durationSeconds) * rate)
        let frameCount = AVAudioFrameCount(max(0, min(availableFrames, requestedFrames)))
        guard frameCount > 0 else {
            throw NSError(domain: "ECAudio", code: 66, userInfo: [NSLocalizedDescriptionKey: "La duración de la región debe ser mayor que cero."])
        }
        clip.timelineStartSeconds = max(0, startSeconds)
        clip.frameCount = frameCount
        tracks[trackID] = track
        return Double(frameCount) / rate
    }

    func splitAudioRegion(trackID: String, regionID: String, offsetSeconds: Double) throws -> [String] {
        guard var track = tracks[trackID], let index = track.clips.firstIndex(where: { $0.id == regionID }) else {
            throw NSError(domain: "ECAudio", code: 63, userInfo: [NSLocalizedDescriptionKey: "No se encontró la región seleccionada."])
        }
        let original = track.clips[index]
        let rate = original.file.processingFormat.sampleRate
        let splitFrames = AVAudioFramePosition(offsetSeconds * rate)
        let leftFrames = max(0, min(AVAudioFramePosition(original.frameCount), splitFrames))
        let rightFrames = AVAudioFramePosition(original.frameCount) - leftFrames
        guard leftFrames > 0, rightFrames > 0 else {
            throw NSError(domain: "ECAudio", code: 64, userInfo: [NSLocalizedDescriptionKey: "El punto de división debe quedar dentro de la región."])
        }
        original.player.stop()
        engine.disconnectNodeOutput(original.player); engine.disconnectNodeOutput(original.pitchUnit)
        engine.detach(original.player); engine.detach(original.pitchUnit)
        let leftID = UUID().uuidString
        let rightID = UUID().uuidString
        let leftPlayer = AVAudioPlayerNode(), rightPlayer = AVAudioPlayerNode()
        let leftPitch = AVAudioUnitTimePitch(), rightPitch = AVAudioUnitTimePitch()
        leftPitch.pitch = original.pitchUnit.pitch; rightPitch.pitch = original.pitchUnit.pitch
        leftPitch.overlap = highPrecisionEnabled ? 16 : 8; rightPitch.overlap = highPrecisionEnabled ? 16 : 8
        leftPitch.auAudioUnit.shouldBypassEffect = lowLatencyEnabled; rightPitch.auAudioUnit.shouldBypassEffect = lowLatencyEnabled
        engine.attach(leftPlayer); engine.attach(rightPlayer); engine.attach(leftPitch); engine.attach(rightPitch)
        engine.connect(leftPlayer, to: leftPitch, format: nil); engine.connect(leftPitch, to: track.sourceMixer, format: nil)
        engine.connect(rightPlayer, to: rightPitch, format: nil); engine.connect(rightPitch, to: track.sourceMixer, format: nil)
        let leftFile = try AVAudioFile(forReading: original.sourceURL)
        let rightFile = try AVAudioFile(forReading: original.sourceURL)
        let left = AudioClip(id: leftID, player: leftPlayer, pitchUnit: leftPitch, file: leftFile, sourceURL: original.sourceURL, timelineStartSeconds: original.timelineStartSeconds, sourceStartFrame: original.sourceStartFrame, frameCount: AVAudioFrameCount(leftFrames))
        let right = AudioClip(id: rightID, player: rightPlayer, pitchUnit: rightPitch, file: rightFile, sourceURL: original.sourceURL, timelineStartSeconds: original.timelineStartSeconds + Double(leftFrames) / rate, sourceStartFrame: original.sourceStartFrame + leftFrames, frameCount: AVAudioFrameCount(rightFrames))
        track.clips.replaceSubrange(index...index, with: [left, right])
        tracks[trackID] = track
        return [leftID, rightID]
    }

    func setRegionPitchSemitones(_ value: Float, trackID: String, regionID: String) {
        guard let clip = tracks[trackID]?.clips.first(where: { $0.id == regionID }) else { return }
        clip.pitchUnit.pitch = max(-1200, min(1200, value * 100))
    }

    func removeTrackAudio(trackID: String) {
        guard var track = tracks[trackID] else { return }
        for clip in track.clips {
            clip.player.stop()
            engine.disconnectNodeOutput(clip.player); engine.disconnectNodeOutput(clip.pitchUnit)
            engine.detach(clip.player); engine.detach(clip.pitchUnit)
        }
        track.clips.removeAll()
        tracks[trackID] = track
    }

    func clearAllAudioRegions() {
        for trackID in Array(tracks.keys) { removeTrackAudio(trackID: trackID) }
    }

    func setLoop(startSeconds: Double, endSeconds: Double) {
        loopStartSeconds = max(0, startSeconds)
        loopEndSeconds = max(loopStartSeconds + 0.05, endSeconds)
        loopEnabled = true
    }

    func clearLoop() { loopEnabled = false }

    func play(fromSeconds: Double = 0) throws {
        try startEngineIfNeeded()
        isPlaying = true
        var active: [(AudioClip, Track)] = []
        for (trackID, track) in tracks {
            for clip in track.clips {
                clip.player.stop()
                let rate = clip.file.processingFormat.sampleRate
                let clipStart = max(0, clip.timelineStartSeconds)
                let clipEnd = clipStart + clip.durationSeconds
                let playbackStart = max(max(0, fromSeconds), clipStart)
                guard playbackStart < clipEnd else { continue }
                if loopEnabled && clipStart <= loopStartSeconds && clipEnd > loopStartSeconds {
                    let offsetFrames = AVAudioFramePosition(max(0, playbackStart - clipStart) * rate)
                    let firstFrame = clip.sourceStartFrame + min(AVAudioFramePosition(clip.frameCount), offsetFrames)
                    scheduleLoopSegment(for: clip, firstFrame: firstFrame)
                } else {
                    let offsetFrames = AVAudioFramePosition(max(0, playbackStart - clipStart) * rate)
                    let requestedFrame = clip.sourceStartFrame + min(AVAudioFramePosition(clip.frameCount), offsetFrames)
                    let remaining = AVAudioFramePosition(clip.frameCount) - offsetFrames
                    if remaining > 0 {
                        let relativeStart = AVAudioFramePosition(max(0, playbackStart - fromSeconds) * rate)
                        let when = AVAudioTime(sampleTime: relativeStart, atRate: rate)
                        clip.player.scheduleSegment(clip.file, startingFrame: requestedFrame, frameCount: AVAudioFrameCount(remaining), at: when)
                    }
                }
                active.append((clip, track))
            }
        }
        let reportedLatency: (AudioClip, Track) -> TimeInterval = { clip, track in
            track.equalizer.latency + track.compressor.latency + track.timePitch.latency + clip.pitchUnit.latency + track.plugins.reduce(0) { $0 + $1.unit.latency }
        }
        let maximumLatency = latencyCompensationEnabled ? (active.map { reportedLatency($0.0, $0.1) }.max() ?? 0) : 0
        let commonHostTime = mach_absolute_time() + AVAudioTime.hostTime(forSeconds: 0.05)
        for (clip, track) in active {
            let additionalDelay = latencyCompensationEnabled ? max(0, maximumLatency - reportedLatency(clip, track)) : 0
            let start = AVAudioTime(hostTime: commonHostTime + AVAudioTime.hostTime(forSeconds: additionalDelay))
            clip.player.play(at: start)
        }
    }

    private func scheduleLoopSegment(for clip: AudioClip, firstFrame: AVAudioFramePosition? = nil) {
        guard loopEnabled else { return }
        let rate = clip.file.processingFormat.sampleRate
        let clipEndFrame = clip.sourceStartFrame + AVAudioFramePosition(clip.frameCount)
        let loopStartFrame = clip.sourceStartFrame + AVAudioFramePosition(max(0, loopStartSeconds - clip.timelineStartSeconds) * rate)
        let loopEndFrame = min(clipEndFrame, clip.sourceStartFrame + AVAudioFramePosition(max(0, loopEndSeconds - clip.timelineStartSeconds) * rate))
        let start = max(loopStartFrame, min(firstFrame ?? loopStartFrame, loopEndFrame))
        guard loopEndFrame > start else { return }
        clip.player.scheduleSegment(clip.file, startingFrame: start, frameCount: AVAudioFrameCount(loopEndFrame - start), at: nil, completionCallbackType: .dataPlayedBack) { [weak self, weak clip] _ in
            guard let self, let clip, self.loopEnabled, self.isPlaying else { return }
            self.scheduleLoopSegment(for: clip)
        }
    }

    func stopPlayback() {
        isPlaying = false
        for track in tracks.values { for clip in track.clips { clip.player.stop() } }
    }

    private func normalizedCopy(from sourceURL: URL) throws -> URL {
        let input = try AVAudioFile(forReading: sourceURL)
        let format = input.processingFormat
        let chunkSize: AVAudioFrameCount = 4096
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunkSize),
              format.commonFormat == .pcmFormatFloat32,
              let channels = buffer.floatChannelData else {
            throw NSError(domain: "ECAudio", code: 41, userInfo: [NSLocalizedDescriptionKey: "No se pudo normalizar este formato de audio."])
        }
        var peak: Float = 0
        while input.framePosition < input.length {
            let remaining = input.length - input.framePosition
            try input.read(into: buffer, frameCount: AVAudioFrameCount(min(Int64(chunkSize), Int64(remaining))))
            for channel in 0..<Int(format.channelCount) {
                for frame in 0..<Int(buffer.frameLength) { peak = max(peak, abs(channels[channel][frame])) }
            }
        }
        let gain: Float = peak > 0.000001 ? 0.98 / peak : 1
        input.framePosition = 0
        let targetURL = sourceURL.deletingLastPathComponent().appendingPathComponent(sourceURL.deletingPathExtension().lastPathComponent + "-normalized." + sourceURL.pathExtension)
        let output = try AVAudioFile(forWriting: targetURL, settings: input.fileFormat.settings)
        let outputBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunkSize)!
        while input.framePosition < input.length {
            let remaining = input.length - input.framePosition
            try input.read(into: outputBuffer, frameCount: AVAudioFrameCount(min(Int64(chunkSize), Int64(remaining))))
            guard let outputChannels = outputBuffer.floatChannelData else { break }
            for channel in 0..<Int(format.channelCount) {
                for frame in 0..<Int(outputBuffer.frameLength) {
                    outputChannels[channel][frame] = max(-1, min(1, outputChannels[channel][frame] * gain))
                }
            }
            try output.write(from: outputBuffer)
        }
        return targetURL
    }

    func bounce(to url: URL, completion: @escaping (Result<Void, Error>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            var shouldRestartEngine = false
            do {
                guard !self.isRecording else {
                    throw NSError(domain: "ECAudio", code: 31, userInfo: [NSLocalizedDescriptionKey: "Detén la grabación antes de exportar."])
                }
                let audioTracks = self.tracks.values.filter { !$0.clips.isEmpty }
                guard !audioTracks.isEmpty else {
                    throw NSError(domain: "ECAudio", code: 32, userInfo: [NSLocalizedDescriptionKey: "No hay audio importado para exportar."])
                }
                let wasRunning = self.engine.isRunning
                shouldRestartEngine = wasRunning
                self.stopPlayback()
                self.engine.stop()
                let format = self.engine.mainMixerNode.outputFormat(forBus: 0)
                guard format.sampleRate > 0, format.channelCount > 0 else {
                    throw NSError(domain: "ECAudio", code: 33, userInfo: [NSLocalizedDescriptionKey: "No se pudo obtener el formato de salida."])
                }
                let duration = audioTracks.flatMap { $0.clips }.map { max(0, $0.timelineStartSeconds) + $0.durationSeconds }.max() ?? 0
                guard duration > 0 else {
                    throw NSError(domain: "ECAudio", code: 34, userInfo: [NSLocalizedDescriptionKey: "Los archivos no contienen audio válido."])
                }
                try self.engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)
                for track in audioTracks {
                    for clip in track.clips {
                        clip.player.stop()
                        let startFrame = AVAudioFramePosition(max(0, clip.timelineStartSeconds) * format.sampleRate)
                        clip.player.scheduleSegment(clip.file, startingFrame: clip.sourceStartFrame, frameCount: clip.frameCount, at: AVAudioTime(sampleTime: startFrame, atRate: format.sampleRate))
                        clip.player.play()
                    }
                }
                try self.engine.start()
                var output: AVAudioFile? = try AVAudioFile(forWriting: url, settings: format.settings)
                guard let buffer = AVAudioPCMBuffer(pcmFormat: self.engine.manualRenderingFormat, frameCapacity: self.engine.manualRenderingMaximumFrameCount) else {
                    throw NSError(domain: "ECAudio", code: 35, userInfo: [NSLocalizedDescriptionKey: "No se pudo crear el búfer de exportación."])
                }
                let totalFrames = AVAudioFramePosition(duration * format.sampleRate)
                while self.engine.manualRenderingSampleTime < totalFrames {
                    let remaining = totalFrames - self.engine.manualRenderingSampleTime
                    let frames = AVAudioFrameCount(min(Int64(self.engine.manualRenderingMaximumFrameCount), Int64(remaining)))
                    let status = try self.engine.renderOffline(frames, to: buffer)
                    switch status {
                    case .success:
                        if buffer.frameLength > 0 { try output?.write(from: buffer) }
                    case .insufficientDataFromInputNode:
                        throw NSError(domain: "ECAudio", code: 36, userInfo: [NSLocalizedDescriptionKey: "Faltan datos de audio para completar la exportación."])
                    case .cannotDoInCurrentContext:
                        Thread.sleep(forTimeInterval: 0.001)
                    case .error:
                        throw NSError(domain: "ECAudio", code: 37, userInfo: [NSLocalizedDescriptionKey: "El motor no pudo completar la exportación."])
                    @unknown default:
                        throw NSError(domain: "ECAudio", code: 38, userInfo: [NSLocalizedDescriptionKey: "Estado de exportación desconocido."])
                    }
                }
                output = nil
                if self.appliedSettings["swNorm"] as? Bool == true {
                    let normalizedURL = try self.normalizedCopy(from: url)
                    try FileManager.default.removeItem(at: url)
                    try FileManager.default.moveItem(at: normalizedURL, to: url)
                }
                self.engine.stop()
                for track in audioTracks { for clip in track.clips { clip.player.stop() } }
                self.engine.disableManualRenderingMode()
                if wasRunning { try self.engine.start() }
                DispatchQueue.main.async { completion(.success(())) }
            } catch {
                self.engine.stop()
                for track in self.tracks.values { for clip in track.clips { clip.player.stop() } }
                if self.engine.manualRenderingMode != .realtime { self.engine.disableManualRenderingMode() }
                if shouldRestartEngine { try? self.engine.start() }
                DispatchQueue.main.async { completion(.failure(error)) }
            }
        }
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
                track.plugins.append(PluginSlot(unit: unit, manufacturer: manufacturer, subtype: subtype, bypassed: false))
                self.rebuildPluginChain(trackID: trackID, track: &track)
                self.tracks[trackID] = track
                completion(.success(unit.name))
            } catch { completion(.failure(error)) }
        }
    }


    private func rebuildPluginChain(trackID: String, track: inout Track) {
        engine.disconnectNodeOutput(track.timePitch)
        for slot in track.plugins { engine.disconnectNodeOutput(slot.unit) }
        var previous: AVAudioNode = track.timePitch
        for slot in track.plugins {
            slot.unit.auAudioUnit.shouldBypassEffect = lowLatencyEnabled || slot.bypassed
            engine.connect(previous, to: slot.unit, format: nil)
            previous = slot.unit
        }
        engine.connect(previous, to: track.mixer, format: nil)
    }

    func clearAllPlugins() {
        for trackID in Array(tracks.keys) {
            guard var track = tracks[trackID] else { continue }
            for slot in track.plugins { engine.disconnectNodeOutput(slot.unit); engine.detach(slot.unit) }
            track.plugins.removeAll()
            rebuildPluginChain(trackID: trackID, track: &track)
            tracks[trackID] = track
        }
    }

    func pluginSnapshot() -> [String: [[String: Any]]] {
        var result: [String: [[String: Any]]] = [:]
        for (trackID, track) in tracks {
            result[trackID] = track.plugins.map { slot in
                ["manufacturer": String(slot.manufacturer), "subtype": String(slot.subtype),
                 "name": slot.unit.name, "bypassed": slot.bypassed,
                "parameters": (slot.unit.auAudioUnit.parameterTree?.allParameters ?? []).map { parameter in
                    ["address": Int(parameter.address), "value": Double(parameter.value)] as [String: Any]
                }]
            }
        }
        return result
    }

    func pluginChain(trackID: String) -> [[String: Any]] {
        guard let track = tracks[trackID] else { return [] }
        return track.plugins.enumerated().map { index, slot in
            ["index": index, "name": slot.unit.name, "manufacturer": String(slot.manufacturer),
             "subtype": String(slot.subtype), "bypassed": slot.bypassed]
        }
    }

    func setPluginBypass(trackID: String, index: Int, bypassed: Bool) {
        guard var track = tracks[trackID], track.plugins.indices.contains(index) else { return }
        track.plugins[index].bypassed = bypassed
        track.plugins[index].unit.auAudioUnit.shouldBypassEffect = lowLatencyEnabled || bypassed
        tracks[trackID] = track
    }

    func removePlugin(trackID: String, index: Int) {
        guard var track = tracks[trackID], track.plugins.indices.contains(index) else { return }
        let removed = track.plugins.remove(at: index)
        engine.disconnectNodeOutput(removed.unit)
        engine.detach(removed.unit)
        rebuildPluginChain(trackID: trackID, track: &track)
        tracks[trackID] = track
    }

    func movePlugin(trackID: String, from: Int, to: Int) {
        guard var track = tracks[trackID], track.plugins.indices.contains(from),
              to >= 0, to < track.plugins.count, from != to else { return }
        let slot = track.plugins.remove(at: from)
        track.plugins.insert(slot, at: to)
        rebuildPluginChain(trackID: trackID, track: &track)
        tracks[trackID] = track
    }

    func requestPluginViewController(trackID: String, index: Int, completion: @escaping (NSViewController?) -> Void) {
        guard let track = tracks[trackID], track.plugins.indices.contains(index) else {
            completion(nil)
            return
        }
        track.plugins[index].unit.auAudioUnit.requestViewController(completionHandler: completion)
    }

    func pluginParameters(trackID: String, index: Int) -> [[String: Any]] {
        guard let track = tracks[trackID], track.plugins.indices.contains(index),
              let tree = track.plugins[index].unit.auAudioUnit.parameterTree else { return [] }
        return tree.allParameters.map { parameter in
            ["address": Int(parameter.address), "name": parameter.displayName,
             "value": Double(parameter.value), "min": Double(parameter.minValue),
             "max": Double(parameter.maxValue), "unit": parameter.unitName]
        }
    }

    func setPluginParameter(trackID: String, index: Int, address: AUParameterAddress, value: Float) {
        guard let track = tracks[trackID], track.plugins.indices.contains(index),
              let parameter = track.plugins[index].unit.auAudioUnit.parameterTree?.parameter(withAddress: address) else { return }
        parameter.value = min(parameter.maxValue, max(parameter.minValue, value))
    }

    func restorePluginChain(_ saved: [String: [[String: Any]]], completion: @escaping () -> Void) {
        let group = DispatchGroup()
        for (trackID, entries) in saved {
            for entry in entries {
                guard let manufacturerText = entry["manufacturer"] as? String,
                      let subtypeText = entry["subtype"] as? String,
                      let manufacturer = UInt32(manufacturerText), let subtype = UInt32(subtypeText) else { continue }
                group.enter()
                loadAudioUnit(manufacturer: manufacturer, subtype: subtype, trackID: trackID) { [weak self] result in
                    if case .success = result {
                        let index = max(0, (self?.pluginChain(trackID: trackID).count ?? 1) - 1)
                        if entry["bypassed"] as? Bool == true {
                            self?.setPluginBypass(trackID: trackID, index: index, bypassed: true)
                        }
                        let parameters = entry["parameters"] as? [[String: Any]] ?? []
                        for parameter in parameters {
                            guard let address = parameter["address"] as? UInt64,
                                  let value = parameter["value"] as? Double else { continue }
                            self?.setPluginParameter(trackID: trackID, index: index, address: AUParameterAddress(address), value: Float(value))
                        }
                    }
                    group.leave()
                }
            }
        }
        group.notify(queue: .main, execute: completion)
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

    func setAuxReverb(_ enabled: Bool) {
        auxReverb.wetDryMix = enabled ? 28 : 0
    }

    func setMasterEQEnabled(_ enabled: Bool) {
        masterEQ.bypass = !enabled
    }

    func setMasterLimiterEnabled(_ enabled: Bool) {
        masterLimiter.bypass = !enabled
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
        engine.connect(track.mixer, to: [
            AVAudioConnectionPoint(node: destination, bus: 0),
            AVAudioConnectionPoint(node: track.sendNode, bus: 0)
        ], fromBus: 0, format: nil)
        track.outputGroup = group
        tracks[trackID] = track
    }

    func testOutput() throws {
        try startEngineIfNeeded()
        let outputFormat = engine.mainMixerNode.outputFormat(forBus: 0)
        let sampleRate = outputFormat.sampleRate > 0 ? outputFormat.sampleRate : 44100
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: max(1, outputFormat.channelCount)) else {
            throw NSError(domain: "ECAudio", code: 51, userInfo: [NSLocalizedDescriptionKey: "No se pudo preparar el tono de prueba."])
        }
        let frameCount = AVAudioFrameCount(sampleRate * 1.6)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount), let channels = buffer.floatChannelData else {
            throw NSError(domain: "ECAudio", code: 52, userInfo: [NSLocalizedDescriptionKey: "No se pudo crear el tono de prueba."])
        }
        buffer.frameLength = frameCount
        for frame in 0..<Int(frameCount) {
            let time = Double(frame) / sampleRate
            let frequency = time < 0.8 ? 440.0 : 880.0
            let localTime = time < 0.8 ? time : time - 0.8
            let envelope = min(1, min(time / 0.03, (1.6 - time) / 0.08))
            let value = Float(sin(2 * Double.pi * frequency * localTime) * 0.18 * max(0, envelope))
            for channel in 0..<Int(format.channelCount) { channels[channel][frame] = value }
        }
        let player = AVAudioPlayerNode()
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        player.scheduleBuffer(buffer, at: nil, options: []) { [weak self, weak player] in
            guard let self, let player else { return }
            DispatchQueue.main.async {
                player.stop()
                self.engine.disconnectNodeOutput(player)
                self.engine.detach(player)
            }
        }
        player.play()
    }

    func ensureTrack(_ trackID: String) { _ = makeTrackIfNeeded(trackID) }

    func setInputChannel(_ channel: Int, trackID: String) {
        var track = makeTrackIfNeeded(trackID)
        track.inputChannel = max(0, min(63, channel))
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

    func setHighPrecisionMode(_ enabled: Bool) {
        highPrecisionEnabled = enabled
        for track in tracks.values {
            track.timePitch.overlap = enabled ? 16 : 8
            for clip in track.clips { clip.pitchUnit.overlap = enabled ? 16 : 8 }
        }
    }

    func setLowLatencyMode(_ enabled: Bool) {
        lowLatencyEnabled = enabled
        for track in tracks.values {
            track.equalizer.bypass = !track.eqEnabled || enabled
            track.compressor.bypass = !track.compressorEnabled || enabled
            track.plugins.forEach { $0.unit.auAudioUnit.shouldBypassEffect = enabled || $0.bypassed }
            track.clips.forEach { $0.pitchUnit.auAudioUnit.shouldBypassEffect = enabled }
        }
    }

    func setEQEnabled(_ enabled: Bool, trackID: String) {
        var track = makeTrackIfNeeded(trackID)
        track.eqEnabled = enabled
        track.equalizer.bypass = !enabled || lowLatencyEnabled
        tracks[trackID] = track
    }

    func setCompressorEnabled(_ enabled: Bool, trackID: String) {
        var track = makeTrackIfNeeded(trackID)
        track.compressorEnabled = enabled
        track.compressor.bypass = !enabled || lowLatencyEnabled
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

    func applyMixerState(_ state: [String: Any]) {
        let trackStates = state["tracks"] as? [String: [String: Any]] ?? [:]
        for (id, values) in trackStates {
            ensureTrack(id)
            if let volume = values["volume"] as? Double { setVolume(Float(volume), trackID: id) }
            if let pan = values["pan"] as? Double { setPan(Float(pan), trackID: id) }
            if let muted = values["muted"] as? Bool { setMuted(muted, trackID: id) }
            if let send = values["send"] as? Double { setSendLevel(Float(send), trackID: id) }
            if let group = values["group"] as? String { setGroup(group, trackID: id) }
            if let eq = values["eq"] as? Bool { setEQEnabled(eq, trackID: id) }
            if let compressor = values["compressor"] as? Bool { setCompressorEnabled(compressor, trackID: id) }
        }
        if let aux = state["aux"] as? [String: Any] {
            if let volume = aux["volume"] as? Double { setAuxVolume(Float(volume)) }
            if let pan = aux["pan"] as? Double { setAuxPan(Float(pan)) }
            if let muted = aux["muted"] as? Bool { setAuxMuted(muted) }
            if let reverb = aux["reverb"] as? Bool { setAuxReverb(reverb) }
        }
        if let master = state["master"] as? [String: Any] {
            if let volume = master["volume"] as? Double { setMasterVolume(Float(volume)) }
            if let pan = master["pan"] as? Double { setMasterPan(Float(pan)) }
            if let muted = master["muted"] as? Bool { setMasterMuted(muted) }
            if let eq = master["eq"] as? Bool { setMasterEQEnabled(eq) }
            if let limiter = master["limiter"] as? Bool { setMasterLimiterEnabled(limiter) }
        }
        if let solo = state["solo"] as? String, !solo.isEmpty {
            for id in Array(tracks.keys) {
                let manuallyMuted = trackStates[id]?["muted"] as? Bool ?? tracks[id]?.isMuted ?? false
                setMuted(manuallyMuted || solo == "aux" || id != solo, trackID: id)
            }
            let auxManuallyMuted = (state["aux"] as? [String: Any])?["muted"] as? Bool ?? false
            setAuxMuted(auxManuallyMuted || solo != "aux")
        }
    }

    func resetMixer() {
        for id in Array(tracks.keys) {
            guard var track = tracks[id] else { continue }
            track.volume = 1; track.pan = 0; track.isMuted = false
            track.eqEnabled = false; track.compressorEnabled = false; track.outputGroup = "Stereo Out"
            track.equalizer.bypass = true; track.compressor.bypass = true
            track.mixer.outputVolume = 1; track.mixer.pan = 0; track.sendNode.outputVolume = 0
            engine.disconnectNodeOutput(track.mixer)
            engine.connect(track.mixer, to: [
                AVAudioConnectionPoint(node: engine.mainMixerNode, bus: 0),
                AVAudioConnectionPoint(node: track.sendNode, bus: 0)
            ], fromBus: 0, format: nil)
            tracks[id] = track
        }
        masterVolume = 0.85; masterMuted = false
        auxVolume = 1; auxMuted = false
        engine.mainMixerNode.outputVolume = masterVolume; engine.mainMixerNode.pan = 0
        auxMixer.outputVolume = auxVolume; auxMixer.pan = 0; auxReverb.wetDryMix = 0
        masterEQ.bypass = true; masterLimiter.bypass = true
    }

    func setInputMonitoring(_ enabled: Bool) throws {
        if enabled && (appliedSettings["inputDevice"] as? String) == "none" {
            throw NSError(domain: "ECAudio", code: 13, userInfo: [NSLocalizedDescriptionKey: "Selecciona un dispositivo de entrada en Ajustes."])
        }
        guard inputMonitoringEnabled != enabled else { return }
        try startEngineIfNeeded()
        let input = engine.inputNode
        if enabled {
            let format = input.outputFormat(forBus: 0)
            guard format.channelCount > 0, format.sampleRate > 0 else {
                throw NSError(domain: "ECAudio", code: 11, userInfo: [NSLocalizedDescriptionKey: "No hay una entrada de micrófono disponible."])
            }
            let monitorMode=appliedSettings["monitorMode"] as? String ?? "Software"
            if monitorMode.lowercased().contains("software") {
                engine.connect(input,to:inputMonitorMixer,format:format)
            } else {
                engine.connect(input,to:engine.mainMixerNode,format:format)
            }
        } else {
            engine.disconnectNodeOutput(input)
        }
        inputMonitoringEnabled = enabled
    }

    func startRecording(trackID: String, startSeconds: Double = 0) throws {
        guard !isRecording else { return }
        if (appliedSettings["inputDevice"] as? String) == "none" {
            throw NSError(domain: "ECAudio", code: 12, userInfo: [NSLocalizedDescriptionKey: "Selecciona un dispositivo de entrada en Ajustes para grabar."])
        }
        try startEngineIfNeeded()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else {
            throw NSError(domain: "ECAudio", code: 10, userInfo: [NSLocalizedDescriptionKey: "No hay una entrada de audio disponible."])
        }
        let channelIndex = tracks[trackID]?.inputChannel ?? 0
        guard channelIndex < Int(format.channelCount) else {
            throw NSError(domain: "ECAudio", code: 14, userInfo: [NSLocalizedDescriptionKey: "La entrada seleccionada no existe en el dispositivo de audio activo."])
        }
        guard let monoFormat = AVAudioFormat(standardFormatWithSampleRate: format.sampleRate, channels: 1) else {
            throw NSError(domain: "ECAudio", code: 15, userInfo: [NSLocalizedDescriptionKey: "No se pudo preparar el canal de entrada seleccionado."])
        }
        let directory = FileManager.default.urls(for: .musicDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let folder = directory.appendingPathComponent("EC Audio 29 Recordings", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let fileExtension: String
        switch recordingContainer.lowercased() {
        case "aiff": fileExtension = "aiff"
        case "caf": fileExtension = "caf"
        default: fileExtension = "wav"
        }
        let url = folder.appendingPathComponent("EC-Audio-\(Int(Date().timeIntervalSince1970)).\(fileExtension)")
        let bits = recordingBitDepth.contains("16") ? 16 : (recordingBitDepth.contains("24") ? 24 : 32)
        let isFloat = recordingBitDepth.lowercased().contains("flotante")
        let targetChannels = recordingChannels.lowercased().contains("mono") ? 1 : max(1, min(2, Int(format.channelCount)))
        let fileSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: configuredSampleRate,
            AVNumberOfChannelsKey: max(1, targetChannels),
            AVLinearPCMBitDepthKey: bits,
            AVLinearPCMIsFloatKey: isFloat,
            AVLinearPCMIsBigEndianKey: fileExtension == "aiff",
            AVLinearPCMIsNonInterleaved: false
        ]
        let file = try AVAudioFile(forWriting: url, settings: fileSettings)
        let targetFormat = file.processingFormat
        let converter = AVAudioConverter(from: monoFormat, to: targetFormat)
        recordingFile = file
        recordingURL = url
        recordingTrackID = trackID
        let latencySetting=appliedSettings["recordLatency"] as? String ?? "Automático"
        let latencySamples: Double
        if latencySetting == "Automático" {
            let sizes=[32.0,64.0,128.0,256.0,512.0,1024.0,2048.0,4096.0]
            var index=max(0,min(7,appliedSettings["bufferIdx"] as? Int ?? 2))
            if lowLatencyEnabled { index=min(index,1) }
            latencySamples=sizes[index]
        } else {
            latencySamples=latencySetting.split(whereSeparator:{ !$0.isNumber && $0 != "-" && $0 != "+" }).compactMap{Double($0)}.first ?? 0
        }
        recordingStartSeconds=max(0,startSeconds-latencySamples/max(1,configuredSampleRate))
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buffer, _ in
            guard let self, let output = self.recordingFile,
                  let sourceChannels = buffer.floatChannelData,
                  let mono = AVAudioPCMBuffer(pcmFormat: monoFormat, frameCapacity: buffer.frameLength),
                  let monoChannels = mono.floatChannelData else { return }
            mono.frameLength = buffer.frameLength
            let sourceChannel = min(channelIndex, Int(buffer.format.channelCount) - 1)
            for frame in 0..<Int(buffer.frameLength) {
                monoChannels[0][frame] = sourceChannels[sourceChannel][frame]
            }
            do {
                if let converter {
                    let capacity = AVAudioFrameCount(Double(mono.frameLength) * targetFormat.sampleRate / monoFormat.sampleRate) + 32
                    if let converted = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) {
                        var conversionError: NSError?
                        var provided = false
                        converter.convert(to: converted, error: &conversionError) { _, status in
                            if provided { status.pointee = .noDataNow; return nil }
                            provided = true
                            status.pointee = .haveData
                            return mono
                        }
                        if converted.frameLength > 0 { try output.write(from: converted) }
                        if let conversionError { throw conversionError }
                    }
                } else {
                    try output.write(from: mono)
                }
            } catch { NSLog("EC Audio recording write error: %@", error.localizedDescription) }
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
        let duration = recordingFile.map { Double($0.length) / $0.processingFormat.sampleRate } ?? 0
        isRecording = false
        recordingFile = nil
        if let url = recordingURL, let id = recordingTrackID {
            var regionID = UUID().uuidString
            do { regionID = try importAudio(url: url, trackID: id, startSeconds: recordingStartSeconds) }
            catch { NSLog("Could not load recorded audio: %@", error.localizedDescription) }
            onRecordingFinished?(url.path, url.lastPathComponent, id, duration, recordingStartSeconds, regionID)
        }
        recordingURL = nil
        recordingTrackID = nil
    }

    private static func meterLevel(from buffer: AVAudioPCMBuffer) -> Float {
        guard let channels = buffer.floatChannelData else { return 0 }
        let frameCount = Int(buffer.frameLength)
        let channelCount = Int(buffer.format.channelCount)
        guard frameCount > 0, channelCount > 0 else { return 0 }
        var sumSquares: Float = 0
        for channel in 0..<channelCount {
            let samples = channels[channel]
            for frame in 0..<frameCount {
                let sample = samples[frame]
                sumSquares += sample * sample
            }
        }
        let meanSquare = sumSquares / Float(frameCount * channelCount)
        return min(1, sqrt(meanSquare) * 4)
    }

    private func installMeterTap(on mixer: AVAudioMixerNode, identifier: String, bufferSize: AVAudioFrameCount) {
        mixer.installTap(onBus: 0, bufferSize: bufferSize, format: nil) { [weak self] (buffer: AVAudioPCMBuffer, _: AVAudioTime) in
            guard let self else { return }
            let level = Self.meterLevel(from: buffer)
            self.onTrackLevel?(identifier, level)
        }
    }

    private func makeTrackIfNeeded(_ id: String) -> Track {
        if let existing = tracks[id] { return existing }
        let sourceMixer = AVAudioMixerNode()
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
        timePitch.overlap = highPrecisionEnabled ? 16 : 8
        let mixer = AVAudioMixerNode()
        let sendNode = AVAudioMixerNode()
        sendNode.outputVolume = 0
        engine.attach(sourceMixer)
        engine.attach(equalizer)
        engine.attach(compressor)
        engine.attach(timePitch)
        engine.attach(mixer)
        engine.attach(sendNode)
        engine.connect(sourceMixer, to: equalizer, format: nil)
        engine.connect(equalizer, to: compressor, format: nil)
        engine.connect(compressor, to: timePitch, format: nil)
        engine.connect(timePitch, to: mixer, format: nil)
        engine.connect(mixer, to: [
            AVAudioConnectionPoint(node: engine.mainMixerNode, bus: 0),
            AVAudioConnectionPoint(node: sendNode, bus: 0)
        ], fromBus: 0, format: nil)
        installMeterTap(on: mixer, identifier: id, bufferSize: 4096)
        engine.connect(sendNode, to: auxMixer, format: nil)
        let created = Track(sourceMixer: sourceMixer, mixer: mixer, sendNode: sendNode, equalizer: equalizer, compressor: compressor, timePitch: timePitch, plugins: [], outputGroup: "Stereo Out", inputChannel: 0, clips: [], volume: 1, pan: 0, isMuted: false, eqEnabled: false, compressorEnabled: false)
        tracks[id] = created
        return created
    }

    private func startEngineIfNeeded() throws {
        if !engine.isRunning { try engine.start() }
    }
}
