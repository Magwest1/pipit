# Pipit

A small native macOS companion for catching text and keeping fleeting notes.

Swift + AppKit, inspired by [Possum](https://github.com/Magwest1/possum) and Folio.
Requires Apple silicon and macOS 14 or later.

## Development status

Initial implementation. Screenshots, clipboard behavior, focus across Spaces, and model performance need hands-on acceptance on your Mac. Development builds are ad-hoc signed. A distributable release is published only after Developer ID signing and successful Apple notarization.

## Features

- **⇧⌘1:** a wider, translucent scratchpad anchored at the right, filling the screen’s available height. An unfinished draft sits above saved cards, with a bottom fade when more cards remain below the scroll edge.
- **⌘Enter:** save the draft into the stack and focus a fresh one. Hiding or swiping the draft preserves it in edit, including across app restarts. Return and Shift–Enter insert line breaks.
- Swipe the top draft **left** for **Copy / Archive**, or **right** to hide the notes while preserving the draft.
- Swipe a saved card **right** to move it to the restore archive. Swipe **left** to reveal a small, text-only **Copy / Archive** tray. Archive slides the notes left and opens a full-height, independently scrollable recovery stack on the right. Restore brings a card back without disturbing the draft; Close or Escape dismisses the archive.
- Scrolling continues across the transparent spaces between cards. Horizontal swipes follow macOS scrolling preferences and remain attached to their starting card until the gesture ends.
- On a mouse, drag the card’s edge to swipe; drag within its text to select. Saved text edits directly in place, with ordinary ⌘C and undo. Option-scroll moves within a long note; normal scrolling moves through the stack.
- Right-click the card’s edge for Keep/Unpin and other note actions. **Restore Notes…** in the menu bar reaches the archive even when the saved stack is empty.
- **⇧⌘2:** select a screen region, run local LightOnOCR-3-1B through MLX, copy the completed result, and automatically save it as a note.
- Native Settings from the menu bar or **⌘,**, with customizable shortcuts and conflict handling.
- **⌃⌘B:** black out external displays mirroring the built-in screen; press again to restore their original color output. The connection, resolution, and built-in screen layout stay unchanged. **Black Out External Displays / Restore External Displays** is also in the menu bar, with the current shortcut hint. The menu bar icon changes during blackout. Customize the shortcut in Settings (⌃⌘B also belongs to Xcode’s Analyze action).
- Choose when inactive notes archive and when archived notes permanently delete: **1h, 12h, 1d, 7d, 30d, 90d, 1y, or Never** for each stage. Both default to seven days. Editing or copying renews inactivity; unfinished drafts, pinned notes, and actively edited notes stay. Changes apply immediately.
- Autosave across restarts. Opening the panel does not renew every note's lifetime.
- Clipboard changes made while OCR runs are preserved; use Copy Last OCR Result from the menu.
- Daily native update checks for GitHub releases. A blue dot appears on the menu bar icon when an update is available. Click **Update to Pipit…** in the menu once; Pipit downloads, verifies, installs, and relaunches automatically. Progress and failures appear in the menu. **Check for Updates…**, **Check for Updates Daily**, and GitHub release notes are in the menu.
- Launch at login. No account or server required.

Choose **Install OCR Model** from the menu to download the pinned model (approximately 2.02 GB). OCR then loads only local model files. macOS screen-recording permission is requested when you first capture. Screenshots are temporary and deleted when processing finishes or is cancelled. The idle OCR worker unloads after 60 seconds and under memory pressure.

Notes default to `~/Library/Application Support/Pipit/notes.json`; `draft.json` remembers which note is unfinished. Choose a different notes folder in Settings to move notes, the archive, and the unfinished draft together. Existing note files in a destination folder are never overwritten. If note files change or disappear outside Pipit, autosave stops and shows an error so those changes are preserved; copy any unsaved text before reopening the app. Corrupt notes or draft metadata are preserved and reported. Models live in `~/Library/Application Support/Pipit/Models`. The app imports clipboard text only when asked; it does not maintain clipboard history. OCR produces Markdown. Every successful, nonempty OCR result is saved as a note in your chosen notes folder, including when the clipboard changes during processing. The last result also stays available in the menu until quit.

## Build

Blackout uses per-display software gamma control and requires a built-in screen with a wired, mirrored external display. Compatibility varies by Mac, macOS, display, and HDR mode; visually test a new setup before relying on blackout. A successful system call cannot prove that the physical display is black. Other brightness/color apps or system changes can override it. Pipit reapplies an active blackout on wake, but a flash during waking cannot be ruled out. Normal quit and update relaunch restore output. Ending mirroring restores connected affected displays; unplugging ends blackout for that display, and a later connection starts normally. Blackout is not remembered across app restarts.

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
