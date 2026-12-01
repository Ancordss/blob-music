# Audio never crosses IPC; transports declare capabilities

## Context

There are four ways to get audio (local file, direct URL, extracted stream, DRM
SDK) with incompatible guarantees. Two tempting ideas were rejected: moving
transports into plugin processes (total freedom, but samples over a pipe = latency,
no hog mode, no bit-perfect) and hiding differences behind a "uniform" interface
(the UI would lie: promising EQ where there is none).

## Decision

Every `Transport` produces audio in-process and declares `TransportCapabilities`.
Any undeclared operation **throws** `TransportError.unsupported`; it is never a
silent no-op. The UI builds controls and the sources panel from those
capabilities, not from a per-provider table.

Transports are not plugin-extensible in V1: they stay first-party behind a
protocol.

## Consequences

- A plugin cannot provide playback; it can provide sources.
- The conformance suite is mandatory: it is the only way the capabilities panel
  tells the truth.
- `isBitPerfect` is reported per session, based on what the device actually
  accepted.

**Status:** the playback engine in V1 is AVPlayer over HTTP; the capability
model survives, the bit-perfect claims do not.
