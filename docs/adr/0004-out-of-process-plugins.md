# Out-of-process plugins with explicit grants

## Context

The user wants to add providers and modify the app. Loading third-party code
in-process (dylibs or JavaScriptCore) weakens the hardened runtime, lets a plugin
crash or spy on the app, and ties the ABI to Swift's memory layout. At the same
time, most new providers are just "an HTTP endpoint with a mapping", which needs
no code at all.

## Decision

Two levels. Declarative manifests (JSON with URL, query and JSONPath) for
providers with an API. Out-of-process scripts (JSON-RPC over stdio, JS or any
language) for real logic. Plugins **do not have their own network**: every
request goes through the host via `net.get`, which applies a host allowlist;
credentials are handed to the plugin only with a prior grant, and disk access
stays inside `plugins/<id>`.

## Consequences

- A broken plugin cannot take the app down: crash or timeout → `SIGKILL`,
  provider degraded for the session.
- The cost of a versioned protocol is paid forever; the ABI is documented when it
  stabilizes, not before.
- A plugin with a credential grant is as dangerous as the user allows: the grant
  is explicit, revocable and visible in the UI.

**Status:** superseded. V1 plugins are plain HTTP servers installed by manifest
URL (see docs/plugins.md); the app runs no third-party code and stores no
credentials.
