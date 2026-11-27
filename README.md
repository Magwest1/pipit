# Pipit

A small native macOS companion for catching text and keeping fleeting notes.

Swift + AppKit, inspired by [Possum](https://github.com/Magwest1/possum) and Folio.
Requires Apple silicon and macOS 14 or later.

## Development status

Initial implementation. Screenshots, clipboard behavior, focus across Spaces, and model performance need hands-on acceptance on your Mac. Development builds are ad-hoc signed. A distributable release is published only after Developer ID signing and successful Apple notarization.

## Features

- **⇧⌘1:** a wider, translucent scratchpad anchored at the top right of the current screen. A fresh writing card opens above a scrollable stack, with two saved cards visible and older cards fading at the edge.
- Hover a card to reveal its larger floating controls: copy at the lower right, a clear cross, and the writing card’s restore menu at the upper right. Controls use native Liquid Glass on macOS 26 and later. Click a saved card’s text to edit it. Use ⌘N for a fresh note; right-click for clipboard import, Keep, and Copy & Clear.
- **⇧⌘2:** select a screen region, run local LightOnOCR-3-1B through MLX, and copy the completed result.
- Customizable shortcuts in Settings, with conflict handling.
- Unpinned notes clear after seven days without editing or copying; recover them for another seven days. Pinned and actively edited notes stay.
- Autosave across restarts. Opening the panel does not renew every note's lifetime.
- Clipboard changes made while OCR runs are preserved; use Copy Last OCR Result from the menu.
- Launch at login. No account or server required.

Choose **Install OCR Model** from the menu to download the pinned model (approximately 2.02 GB). OCR then loads only local model files. macOS screen-recording permission is requested when you first capture. Screenshots are temporary and deleted when processing finishes or is cancelled. The idle OCR worker unloads after 60 seconds and under memory pressure.

Notes live in `~/Library/Application Support/Pipit/notes.json`; models live in `~/Library/Application Support/Pipit/Models`. The app imports clipboard text only when asked; it does not maintain clipboard history. OCR produces Markdown. Last OCR text is held only in memory until quit.

## Build

Use Xcode with Swift 6.1 or newer and the `swiftbuild` backend. The pinned runtime has been developed with Swift 6.4. The first OCR build downloads the official checksummed Cmlx binary and pinned upstream sources; model weights are not included.

```sh
make test
make build
open build/Pipit.app
```

For a scratchpad-only development build: `SKIP_OCR=1 scripts/build-app.sh`. Release and CI always build the OCR worker.

## Releases

See [docs/RELEASING.md](docs/RELEASING.md) for the Possum-style release-please, Developer ID signing, notarization, DMG/ZIP packaging, and one-time secret setup.

## Architecture

- `PipitCore`: persistence, retention rules, OCR cleanup, and clipboard conflict policy.
- `Pipit`: AppKit menu bar, global Carbon hotkeys, SwiftUI scratchpad in an NSPanel, ScreenCaptureKit region capture, worker lifecycle.
- `PipitOCR`: an unprivileged, embedded Swift MLX worker communicating over JSONL stdin/stdout. No network listener.
- `OCRWorker/Patches`: Folio's compatibility patch for pinned MLXVLM Mistral3 support. No audio, embedding, or chat models are included.

## License

MIT. LightOnOCR model weights use Apache 2.0. See [docs/THIRD_PARTY.md](docs/THIRD_PARTY.md).
