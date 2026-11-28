# Pipit

A small native macOS companion for catching text and keeping fleeting notes.

Swift + AppKit, inspired by [Possum](https://github.com/Magwest1/possum) and Folio.
Requires Apple silicon and macOS 14 or later.

## Development status

Initial implementation. Screenshots, clipboard behavior, focus across Spaces, and model performance need hands-on acceptance on your Mac. Development builds are ad-hoc signed. A distributable release is published only after Developer ID signing and successful Apple notarization.

## Features

- **⇧⌘1:** a wider, translucent scratchpad anchored at the top right. An unfinished draft sits above two visible saved cards, with older cards fading at the scroll edge.
- **⌘Enter:** save the draft into the stack and focus a fresh one. Hiding or swiping the draft preserves it in edit, including across app restarts. Return and Shift–Enter insert line breaks.
- Swipe the top draft **left** for **Copy / Archive**, or **right** to hide the notes while preserving the draft.
- Swipe a saved card **right** to move it to the seven-day restore archive. Swipe **left** to reveal a small, text-only **Copy / Archive** tray. Archive slides the notes left and opens a full-height, independently scrollable recovery stack on the right. Restore brings a card back without disturbing the draft; Close or Escape dismisses the archive.
- Scrolling continues across the transparent spaces between cards. Horizontal swipes follow macOS scrolling preferences and remain attached to their starting card until the gesture ends.
- On a mouse, drag the card’s edge to swipe; drag within its text to select. Saved text edits directly in place, with ordinary ⌘C and undo. Option-scroll moves within a long note; normal scrolling moves through the stack.
- Right-click the card’s edge for Keep/Unpin and other note actions. **Restore Notes…** in the menu bar reaches the archive even when the saved stack is empty.
- **⇧⌘2:** select a screen region, run local LightOnOCR-3-1B through MLX, and copy the completed result.
- Customizable shortcuts in Settings, with conflict handling.
- Unpinned notes clear after seven days without editing or copying; recover them for another seven days. Pinned and actively edited notes stay.
- Autosave across restarts. Opening the panel does not renew every note's lifetime.
- Clipboard changes made while OCR runs are preserved; use Copy Last OCR Result from the menu.
- Launch at login. No account or server required.

Choose **Install OCR Model** from the menu to download the pinned model (approximately 2.02 GB). OCR then loads only local model files. macOS screen-recording permission is requested when you first capture. Screenshots are temporary and deleted when processing finishes or is cancelled. The idle OCR worker unloads after 60 seconds and under memory pressure.

Notes live in `~/Library/Application Support/Pipit/notes.json`; `draft.json` remembers which note is unfinished; models live in `~/Library/Application Support/Pipit/Models`. The app imports clipboard text only when asked; it does not maintain clipboard history. OCR produces Markdown. Last OCR text is held only in memory until quit.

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
