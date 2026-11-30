import Foundation
import CoreAudio
import Darwin

public struct Bits: Hashable, Sendable {
  public let bitDepth: Int
  public let sampleRateHz: Int
  public let isFloat: Bool
  public let channels: Int

  public init(bitDepth: Int, sampleRateHz: Int, isFloat: Bool, channels: Int) {
    self.bitDepth = bitDepth
    self.sampleRateHz = sampleRateHz
    self.isFloat = isFloat
    self.channels = channels
  }
}

public enum BitPerfectVerdict: Equatable, Sendable {
  case bitPerfect
  case resampled(from: Int, to: Int)
  case converted
}

public enum AudioDevice {
  public static func nearestRate(target: Double, among rates: [Double]) -> Double {
    guard let best = rates.min(by: { abs($0 - target) < abs($1 - target) }) else { return target }
    return best
  }

  public static func verdict(file: Bits, device: Bits) -> BitPerfectVerdict {
    if file.sampleRateHz != device.sampleRateHz {
      return .resampled(from: file.sampleRateHz, to: device.sampleRateHz)
    }
    if file.isFloat != device.isFloat || file.bitDepth != device.bitDepth
        || file.channels != device.channels {
      return .converted
    }
    return .bitPerfect
  }

  public static func defaultOutputDevice() -> AudioDeviceID? {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDefaultOutputDevice,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var device = AudioDeviceID(0)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),
                                            &address, 0, nil, &size, &device)
    return status == noErr && device != 0 ? device : nil
  }

  @discardableResult
  public static func takeHogMode(_ device: AudioDeviceID) -> Bool {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyHogMode,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var pid: pid_t = getpid()
    return AudioObjectSetPropertyData(device, &address, 0, nil,
                                      UInt32(MemoryLayout<pid_t>.size), &pid) == noErr
  }

  @discardableResult
  public static func releaseHogMode(_ device: AudioDeviceID) -> Bool {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyHogMode,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var pid: pid_t = -1
    return AudioObjectSetPropertyData(device, &address, 0, nil,
                                      UInt32(MemoryLayout<pid_t>.size), &pid) == noErr
  }

  public static func nominalSampleRate(_ device: AudioDeviceID) -> Double? {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyNominalSampleRate,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var rate = Float64(0)
    var size = UInt32(MemoryLayout<Float64>.size)
    let status = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &rate)
    return status == noErr ? rate : nil
  }

  @discardableResult
  public static func setNominalSampleRate(_ device: AudioDeviceID, _ rate: Double) -> Bool {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyNominalSampleRate,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var value = rate
    return AudioObjectSetPropertyData(device, &address, 0, nil,
                                      UInt32(MemoryLayout<Double>.size), &value) == noErr
  }

  public static func deviceStreamFormat(_ device: AudioDeviceID) -> Bits? {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyStreamFormat,
      mScope: kAudioDevicePropertyScopeOutput,
      mElement: kAudioObjectPropertyElementMain)
    var asbd = AudioStreamBasicDescription()
    var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
    guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &asbd) == noErr else {
      return nil
    }
    return Bits(bitDepth: Int(asbd.mBitsPerChannel),
                sampleRateHz: Int(asbd.mSampleRate),
                isFloat: asbd.mFormatFlags & kAudioFormatFlagIsFloat != 0,
                channels: Int(asbd.mChannelsPerFrame))
  }

  public static func availableRates(_ device: AudioDeviceID) -> [Double] {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyAvailableNominalSampleRates,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var size = UInt32(0)
    guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr, size > 0 else {
      return []
    }
    let count = Int(size) / MemoryLayout<AudioValueRange>.size
    var ranges = [AudioValueRange](repeating: AudioValueRange(mMinimum: 0, mMaximum: 0),
                                   count: count)
    guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &ranges) == noErr else {
      return []
    }
    return ranges.flatMap { $0.mMinimum == $0.mMaximum ? [$0.mMinimum] : [$0.mMinimum, $0.mMaximum] }
  }
}
