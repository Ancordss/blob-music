import Testing
@testable import Playback

@Suite("AudioDeviceTests")
struct AudioDeviceTests {
  @Test func nearestRatePicksClosest() {
    let rates: [Double] = [44_100, 48_000, 96_000]
    #expect(AudioDevice.nearestRate(target: 88_200, among: rates) == 96_000)
    #expect(AudioDevice.nearestRate(target: 44_100, among: rates) == 44_100)
  }

  @Test func nearestRateWithNoRatesReturnsTarget() {
    #expect(AudioDevice.nearestRate(target: 48_000, among: []) == 48_000)
  }

  @Test func nearestRateTieIsDeterministic() {
    #expect(AudioDevice.nearestRate(target: 72_000, among: [48_000, 96_000]) == 48_000)
  }

  @Test func verdictComparesRateThenFormat() {
    let file = Bits(bitDepth: 24, sampleRateHz: 96_000, isFloat: false, channels: 2)
    #expect(AudioDevice.verdict(file: file, device: file) == .bitPerfect)
    let lower = Bits(bitDepth: 24, sampleRateHz: 48_000, isFloat: false, channels: 2)
    #expect(AudioDevice.verdict(file: file, device: lower) == .resampled(from: 96_000, to: 48_000))
    let asFloat = Bits(bitDepth: 32, sampleRateHz: 96_000, isFloat: true, channels: 2)
    #expect(AudioDevice.verdict(file: file, device: asFloat) == .converted)
  }
}
