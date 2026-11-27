# Initial validation — 27 November 2026

- Swift 6.4.2, arm64, native app and standalone MLX OCR worker compile successfully.
- Four XCTest cases pass: retention and recovery after a long absence, pinned/active note protection, Unicode atomic persistence and corruption reporting, clipboard conflict and OCR cleanup.
- Full app signed with Developer ID Application: Magnus Ølstad (PCH68B9LFA), hardened runtime.
- Bundle audit passes: required executables, model runtime resources, Apple silicon architecture, no developer-machine paths, all dynamic dependencies resolvable, and strict recursive signature verification.
- Actual OCR inference passed using Folio’s pinned LightOnOCR-3-1B snapshot read-only, without model downloading or Folio changes. Synthetic image included English, number 42, and Norwegian æ ø å; all were transcribed correctly. Cold process including loading and inference: approximately 12 seconds. This is one smoke test, not a performance benchmark.
- App launch command succeeded. Native UI automation timed out; interactive acceptance in ACCEPTANCE.md remains pending.
- Apple notarization and clean-machine Gatekeeper acceptance remain pending signing-secret setup and a release dry run. No release has been published.
