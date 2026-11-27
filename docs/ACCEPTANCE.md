# Manual acceptance

Automated core tests and complete bundle compilation do not establish interactive behavior. Before the first release, check:

- First launch, both default hotkeys, recording replacements, collisions, and restoration after an unavailable replacement.
- Notification-style cards follow system light/dark appearance and Reduce Transparency. Two history cards remain visible before the stack fades; scrolling reaches all older notes. Hover crosses clear without overlapping text; each copy icon works independently; the restore menu opens from the writing card.
- A fresh writing card focuses on every opening; ⌘N starts another note; clicking a saved note edits it without renewing its expiry until text changes.
- Notes focus immediately; typing, Unicode, paste, copy, pin, recovery, dismissal, and relaunch persistence.
- Seven-day expiry/recovery semantics; actively edited and pinned notes remain; empty drafts disappear.
- Screen permission grant/denial, Escape cancellation, repeated capture, Retina and non-Retina displays, monitors arranged above/left, and unplugged displays.
- Notes and capture over another app's full-screen Space; restore typing focus after dismissal.
- Model install, cancellation, retry after interrupted download, offline OCR, helper crash, timeout, and memory pressure.
- Screenshots of Norwegian, code, small UI text, tables, empty regions, and long text. Record cold/warm latency and peak memory; check hallucinations and truncation.
- Clipboard changes during inference stay intact; last result remains available from the menu.
- Developer ID dry run, notarization, stapling, and installation on a clean macOS 14+ machine.
