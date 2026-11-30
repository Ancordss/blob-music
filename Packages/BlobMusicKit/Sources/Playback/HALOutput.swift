import Foundation
import AVFoundation
import AudioToolbox
import CoreAudio
import Core

public final class HALOutput: Transport, @unchecked Sendable {
  public let capabilities: TransportCapabilities = [.seek, .rateMatch, .hostQueue]
  public private(set) var isBitPerfect = false

  private var unit: AudioUnit?
  private var device: AudioDeviceID = 0
  private var file: AVAudioFile?
  private var ring: PCMRing?
  private var producer: Task<Void, Never>?
  private var segmentStartMs = 0
  private var channels = 2
  private var sampleRate: Double = 44_100
  private var fileBits = Bits(bitDepth: 0, sampleRateHz: 0, isFloat: true, channels: 2)

  private let continuation: AsyncStream<TransportEvent>.Continuation
  public let events: AsyncStream<TransportEvent>

  public init() {
    var continuation: AsyncStream<TransportEvent>.Continuation!
    events = AsyncStream { continuation = $0 }
    self.continuation = continuation
  }

  public var positionMs: Int { get async { segmentStartMs } }

  public func load(_ candidate: Candidate, startAt ms: Int) async throws {
    let url = URL(fileURLWithPath: candidate.source.providerRef)
    guard FileManager.default.fileExists(atPath: url.path) else {
      throw TransportError.fileMissing(url.path)
    }
    await stop()

    let opened = try AVAudioFile(forReading: url)
    file = opened
    sampleRate = opened.processingFormat.sampleRate
    channels = Int(opened.processingFormat.channelCount)
    fileBits = Bits(bitDepth: candidate.source.tier.bitDepth,
                    sampleRateHz: candidate.source.tier.sampleRateHz,
                    isFloat: false,
                    channels: channels)

    guard let output = AudioDevice.defaultOutputDevice() else {
      throw TransportError.deviceRejected("sin dispositivo de salida")
    }
    device = output
    let gotHog = AudioDevice.takeHogMode(output)
    var rateOK = AudioDevice.setNominalSampleRate(output, sampleRate)
    if rateOK { rateOK = await waitForRate(output, sampleRate) }
    if !rateOK {
      let fallback = AudioDevice.nearestRate(target: sampleRate,
                                             among: AudioDevice.availableRates(output))
      if fallback != sampleRate, AudioDevice.setNominalSampleRate(output, fallback),
         await waitForRate(output, fallback) {
        rateOK = false
        continuation.yield(.resampled(from: Int(sampleRate), to: Int(fallback)))
      }
    }

    let deviceBits = AudioDevice.deviceStreamFormat(output)
      ?? Bits(bitDepth: 0, sampleRateHz: Int(sampleRate), isFloat: true, channels: channels)
    let verdict = AudioDevice.verdict(file: fileBits, device: deviceBits)
    isBitPerfect = gotHog && rateOK && verdict == .bitPerfect

    do {
      try makeUnit()
      startProducer(from: max(0, ms))
    } catch {
      await stop()
      throw error
    }
    guard AudioUnitInitialize(unit!) == noErr else {
      await stop()
      throw TransportError.deviceRejected("no se pudo inicializar el AudioUnit")
    }
  }

  public func play() async throws {
    guard let unit else { throw TransportError.playbackFailed("nada cargado") }
    guard AudioOutputUnitStart(unit) == noErr else {
      throw TransportError.playbackFailed("no arrancó")
    }
  }

  public func pause() async {
    if let unit { AudioOutputUnitStop(unit) }
  }

  public func seek(to ms: Int) async throws {
    guard capabilities.contains(.seek) else { throw TransportError.unsupported(.seek) }
    guard file != nil else { throw TransportError.playbackFailed("nada cargado") }
    producer?.cancel()
    ring = nil
    startProducer(from: max(0, ms))
  }

  public func setVolume(_ value: Float) async throws {
    throw TransportError.unsupported(.setVolume)
  }

  public func stop() async {
    producer?.cancel()
    producer = nil
    if let unit {
      AudioOutputUnitStop(unit)
      AudioUnitUninitialize(unit)
      AudioComponentInstanceDispose(unit)
    }
    unit = nil
    ring = nil
    file = nil
    if device != 0 { AudioDevice.releaseHogMode(device) }
    device = 0
    isBitPerfect = false
    continuation.yield(.stopped)
  }

  // MARK: - private

  /// El cambio de rate del dispositivo es asíncrono: `setNominalSampleRate`
  /// devuelve `true` antes de que el hardware lo refleje, así que hay que
  /// esperar la confirmación antes de leer el ASBD y decidir el veredicto.
  private func waitForRate(_ device: AudioDeviceID, _ rate: Double) async -> Bool {
    for _ in 0..<40 {
      if AudioDevice.nominalSampleRate(device) == rate { return true }
      try? await Task.sleep(nanoseconds: 20_000_000)
    }
    return AudioDevice.nominalSampleRate(device) == rate
  }

  private func makeUnit() throws {
    var description = AudioComponentDescription(
      componentType: kAudioUnitType_Output,
      componentSubType: kAudioUnitSubType_HALOutput,
      componentManufacturer: kAudioUnitManufacturer_Apple,
      componentFlags: 0, componentFlagsMask: 0)
    guard let component = AudioComponentFindNext(nil, &description) else {
      throw TransportError.deviceRejected("sin componente HAL")
    }
    var created: AudioUnit?
    guard AudioComponentInstanceNew(component, &created) == noErr, let created else {
      throw TransportError.deviceRejected("no se pudo crear el AudioUnit")
    }
    unit = created

    var deviceID = device
    guard AudioUnitSetProperty(created, kAudioOutputUnitProperty_CurrentDevice,
                               kAudioUnitScope_Global, 0, &deviceID,
                               UInt32(MemoryLayout<AudioDeviceID>.size)) == noErr else {
      throw TransportError.deviceRejected("HAL rechazó el dispositivo")
    }

    var format = AudioStreamBasicDescription(
      mSampleRate: sampleRate,
      mFormatID: kAudioFormatLinearPCM,
      mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
      mBytesPerPacket: UInt32(4 * channels),
      mFramesPerPacket: 1,
      mBytesPerFrame: UInt32(4 * channels),
      mChannelsPerFrame: UInt32(channels),
      mBitsPerChannel: 32,
      mReserved: 0)
    guard AudioUnitSetProperty(created, kAudioUnitProperty_StreamFormat,
                               kAudioUnitScope_Input, 0, &format,
                               UInt32(MemoryLayout<AudioStreamBasicDescription>.size)) == noErr
    else {
      throw TransportError.deviceRejected("formato rechazado")
    }

    var callback = AURenderCallbackStruct(
      inputProc: { inRefCon, _, _, _, frames, ioData in
        guard let ioData else { return noErr }
        let output = Unmanaged<HALOutput>.fromOpaque(inRefCon).takeUnretainedValue()
        return output.render(frames: frames, ioData: ioData)
      },
      inputProcRefCon: Unmanaged.passUnretained(self).toOpaque())
    guard AudioUnitSetProperty(created, kAudioUnitProperty_SetRenderCallback,
                               kAudioUnitScope_Input, 0, &callback,
                               UInt32(MemoryLayout<AURenderCallbackStruct>.size)) == noErr else {
      throw TransportError.deviceRejected("HAL rechazó el callback")
    }
  }

  private func startProducer(from ms: Int) {
    guard file != nil else { return }
    segmentStartMs = ms
    let ring = PCMRing(capacity: max(1, Int(sampleRate) * channels * 2))
    self.ring = ring
    file?.framePosition = AVAudioFramePosition(Double(ms) / 1000 * sampleRate)

    let signal = continuation
    let channelCount = channels
    producer = Task.detached(priority: .userInitiated) { [self] in
      guard let file = self.file else { return }
      while !Task.isCancelled, file.framePosition < file.length {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                            frameCapacity: 2048) else { break }
        do { try file.read(into: buffer, frameCount: 2048) } catch { break }
        guard buffer.frameLength > 0, let data = buffer.floatChannelData else { break }
        let frames = Int(buffer.frameLength)
        var interleaved = [Float](repeating: 0, count: frames * channelCount)
        for frame in 0..<frames {
          for channel in 0..<channelCount {
            interleaved[frame * channelCount + channel] = data[channel][frame]
          }
        }
        while ring.write(interleaved) < interleaved.count && !Task.isCancelled {
          try? await Task.sleep(nanoseconds: 2_000_000)
        }
      }
      if !Task.isCancelled { signal.yield(.ended) }
    }
  }

  fileprivate func render(frames: AVAudioFrameCount,
                          ioData: UnsafeMutablePointer<AudioBufferList>) -> OSStatus {
    guard let ring else { return noErr }
    let buffers = UnsafeMutableAudioBufferListPointer(ioData)
    let samples = ring.read(count: Int(frames) * channels)
    guard !samples.isEmpty, let first = buffers.first,
          let target = first.mData?.assumingMemoryBound(to: Float.self) else { return noErr }
    for i in 0..<samples.count { target[i] = samples[i] }
    segmentStartMs += Int(Double(samples.count / max(1, channels)) / sampleRate * 1000)
    return noErr
  }
}
