# Hog mode — Mac16,8, macOS 27.2.1 (historical)

Method: the plan's spike ran as a temporary `PlaybackTests` test (no Xcode or
`App` target in this environment), calling `AudioDevice.defaultOutputDevice()`,
`takeHogMode`, `availableRates`, `setNominalSampleRate(device, 96_000)`,
`deviceStreamFormat` and `releaseHogMode`.

Measured output (default output device, internal speakers):

```
rate before: 48000.0
format: Bits(bitDepth: 32, sampleRateHz: 48000, isFloat: true, channels: 2)
```

This spike informed the original macOS bit-perfect design. V1 plays through
AVPlayer over HTTP and does not take hog mode; the note is kept as a record.
